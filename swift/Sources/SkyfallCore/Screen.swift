import AppKit
import CoreGraphics
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

// ---------------------------------------------------------------------------
// Screen capture, display geometry, and 0-1000 grid -> points conversion.
// Captured in this process: starting `screencapture` and `sips` for it took
// about half a second per request.
// ---------------------------------------------------------------------------

let screencapturePath = "/usr/sbin/screencapture"

/// Convert a model grounding point (0-1000 grid, y first) to screen points
/// local to the captured display. Add the display origin for global points.
public func gridToPoints(y: Int64, x: Int64, width: Double, height: Double) -> (x: Double, y: Double) {
    (Double(x) / 1000.0 * width, Double(y) / 1000.0 * height)
}

/// Main display size in points (CoreGraphics `CGDisplayBounds(CGMainDisplayID())`).
public func mainDisplayPoints() throws -> (Double, Double) {
    let bounds = CGDisplayBounds(CGMainDisplayID())
    guard bounds.size.width > 0.0, bounds.size.height > 0.0 else {
        throw SkyfallError("CoreGraphics reported a zero-sized main display")
    }
    return (bounds.size.width, bounds.size.height)
}

/// Size of `display` in points.
public func displayPoints(_ display: DisplayGeometry) throws -> (Double, Double) {
    guard display.width > 0.0, display.height > 0.0 else {
        throw SkyfallError("CoreGraphics reported a zero-sized display")
    }
    return (display.width, display.height)
}

/// Pixel size of an image file.
public func imagePixelSize(_ path: URL) throws -> (Double, Double) {
    guard let source = CGImageSourceCreateWithURL(path as CFURL, nil),
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
        let width = properties[kCGImagePropertyPixelWidth] as? Double,
        let height = properties[kCGImagePropertyPixelHeight] as? Double
    else { throw SkyfallError("no pixel size in \(path.path)") }
    return (width, height)
}

private func temporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("skyfall-screen-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

/// Hands a completion handler's result to the thread waiting for it.
private final class CaptureBox: @unchecked Sendable {
    private let lock = NSLock()
    private let done = DispatchSemaphore(value: 0)
    private var image: CGImage?

    func finish(_ image: CGImage?) {
        lock.withLock { self.image = image }
        done.signal()
    }

    func wait(seconds: Double) -> CGImage? {
        _ = done.wait(timeout: .now() + seconds)
        return lock.withLock { image }
    }
}

/// The display at up to `maxWidth` pixels, without Skyfall's own windows; nil
/// when ScreenCaptureKit refuses or does not answer in time. With `area`, only
/// that part of the display, in points from its top left.
func screenImage(_ display: DisplayGeometry, maxWidth: UInt32, area: CGRect? = nil) -> CGImage? {
    let size = area?.size ?? CGSize(width: display.width, height: display.height)
    let box = CaptureBox()
    SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, _ in
        guard let content, let target = content.displays.first(where: { $0.displayID == display.id }) else {
            return box.finish(nil)
        }
        let own = content.applications.filter { $0.processID == getpid() }
        let filter = SCContentFilter(display: target, excludingApplications: own, exceptingWindows: [])
        let native = size.width * Double(filter.pointPixelScale)
        let width = min(Double(maxWidth), native)
        let configuration = SCStreamConfiguration()
        configuration.width = Int(width)
        configuration.height = Int((width * size.height / size.width).rounded())
        if let area { configuration.sourceRect = area }
        configuration.showsCursor = false
        SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) { image, _ in
            box.finish(image)
        }
    }
    return box.wait(seconds: 3)
}

/// The display by way of `screencapture`, for when ScreenCaptureKit fails.
private func screenImageFromTool(_ display: DisplayGeometry, maxWidth: UInt32, directory: URL) throws -> CGImage {
    let path = directory.appendingPathComponent("full.jpg")
    defer { try? FileManager.default.removeItem(at: path) }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: screencapturePath)
    process.arguments = ["-x", "-t", "jpg", "-D", String(display.captureIndex), path.path]
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0, let source = CGImageSourceCreateWithURL(path as CFURL, nil) else {
        throw SkyfallError("macOS screen capture failed; check Screen Recording permission")
    }
    let (width, height) = try imagePixelSize(path)
    let scale = min(1, Double(maxWidth) / width)
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: max(width, height) * scale,
    ] as CFDictionary) else { throw SkyfallError("could not read the screen capture") }
    return image
}

/// Capture the target display as JPEG, at most `maxWidth` pixels wide.
/// Returns the image path and the temporary directory keeping it alive.
/// `display` defaults to the screen that owns the front window.
public func captureJPEG(
    maxWidth: UInt32, tempDir: URL? = nil, display: DisplayGeometry? = nil
) throws -> (path: URL, dir: URL) {
    let createdDirectory = tempDir == nil
    let directory = try tempDir ?? temporaryDirectory()
    do {
        let path = directory.appendingPathComponent("screen.jpg")
        let target = display ?? targetDisplay(
            pid: NSWorkspace.shared.frontmostApplication?.processIdentifier
        )
        let image = try screenImage(target, maxWidth: maxWidth)
            ?? screenImageFromTool(target, maxWidth: maxWidth, directory: directory)
        guard let file = CGImageDestinationCreateWithURL(path as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw SkyfallError("could not write the screen capture") }
        CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(file) else { throw SkyfallError("could not write the screen capture") }
        return (path, directory)
    } catch {
        if createdDirectory { try? FileManager.default.removeItem(at: directory) }
        throw error
    }
}

/// A window as CoreGraphics lists it on screen, front to back.
public struct OnScreenWindow: Equatable, Sendable {
    public var windowID: CGWindowID
    public var ownerPID: pid_t
    public var layer: Int
    public var frame: CGRect
    public var isOnScreen: Bool

    public init(
        windowID: CGWindowID, ownerPID: pid_t, layer: Int, frame: CGRect, isOnScreen: Bool = true
    ) {
        self.windowID = windowID
        self.ownerPID = ownerPID
        self.layer = layer
        self.frame = frame
        self.isOnScreen = isOnScreen
    }
}

/// The single on-screen window to capture for live vision, or why none is safe.
public enum WindowIsolationResult: Equatable, Sendable {
    case isolated(OnScreenWindow)
    case declined(String)
}

private func visionFramesNear(_ first: CGRect, _ second: CGRect) -> Bool {
    abs(first.minX - second.minX) <= 2
        && abs(first.minY - second.minY) <= 2
        && abs(first.width - second.width) <= 2
        && abs(first.height - second.height) <= 2
}

/// Pick the one on-screen window of `pid` that is the focused window. Fails
/// closed: an unverifiable or ambiguous match declines instead of falling
/// back to another window, and a hidden window within the frame tolerance
/// makes the match ambiguous.
func selectIsolatedWindow(
    pid: pid_t, focusedWindowFrame: CGRect?, focusedWindowID: CGWindowID? = nil,
    listed: [OnScreenWindow]
) -> WindowIsolationResult {
    let candidates = listed.filter {
        $0.ownerPID == pid && $0.layer == 0 && $0.isOnScreen && isUsableWindowFrame($0.frame)
    }
    if let focusedWindowID {
        guard let match = candidates.first(where: { $0.windowID == focusedWindowID }) else {
            return .declined("focused window is not on screen")
        }
        return .isolated(match)
    }
    guard let focusedWindowFrame else {
        return .declined("could not verify the focused window frame")
    }
    let near = listed.filter {
        $0.ownerPID == pid && $0.layer == 0 && visionFramesNear($0.frame, focusedWindowFrame)
    }
    let matches = near.filter { $0.isOnScreen && isUsableWindowFrame($0.frame) }
    if matches.isEmpty {
        return .declined("focused window does not match an on-screen window")
    }
    if matches.count > 1 {
        return .declined("multiple windows of the frontmost app share the same frame")
    }
    if near.contains(where: { !$0.isOnScreen }) {
        return .declined("focused window matches a hidden window")
    }
    return .isolated(matches[0])
}

func visionWindowSize(_ size: CGSize, pixelScale: CGFloat, highResolution: Bool) -> CGSize? {
    guard size.width.isFinite, size.height.isFinite, pixelScale.isFinite,
          size.width > 0, size.height > 0, pixelScale > 0 else { return nil }
    let scale = highResolution
        ? min(pixelScale, CGFloat(VISION_MAX_WIDTH) / size.width)
        : min(pixelScale, 800 / size.width, 512 / size.height)
    let width = (size.width * scale).rounded()
    let height = (size.height * scale).rounded()
    guard width >= 1, height >= 1, height < CGFloat(Int.max) else { return nil }
    return CGSize(width: width, height: height)
}

/// `windowID` alone as ScreenCaptureKit captures it: its own backing store,
/// with no overlapping windows from other apps and no other window of the app.
func isolatedWindowImage(
    windowID: CGWindowID, ownerPID: pid_t, highResolution: Bool, cancellation: VisionCancellationToken?
) -> CGImage? {
    let box = CaptureBox()
    let discovery = VisionCancellationToken()
    cancellation?.onCancel { [weak box] in
        discovery.cancel()
        box?.finish(nil)
    }
    defer { discovery.cancel() }
    guard !discovery.isCancelled else { return nil }
    SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, _ in
        guard let content,
            let scWindow = content.windows.first(where: {
                $0.windowID == windowID && $0.owningApplication?.processID == ownerPID
            })
        else { return box.finish(nil) }
        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
        guard let size = visionWindowSize(
            scWindow.frame.size, pixelScale: CGFloat(filter.pointPixelScale), highResolution: highResolution
        ) else { return box.finish(nil) }
        let configuration = SCStreamConfiguration()
        configuration.width = Int(size.width)
        configuration.height = Int(size.height)
        configuration.showsCursor = false
        configuration.includeChildWindows = false
        discovery.ifActive {
            SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) { image, _ in
                box.finish(image)
            }
        }
    }
    return box.wait(seconds: 3)
}

/// A bound window target still matches only the same on-screen window of the
/// same app; a swap to another window of that app breaks the binding.
func visionWindowBindingMatches(
    expected: OnScreenWindow, current: OnScreenWindow?, pid: pid_t
) -> Bool {
    guard let current, expected.ownerPID == pid else { return false }
    return current == expected
}

public struct VisionWindowTarget: @unchecked Sendable {
    let window: OnScreenWindow
    let element: AXUIElement

    public static func current(pid: pid_t, title: String? = nil) -> Self? {
        guard pid > 0, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let target = try? focusedVisionWindow(pid: pid) else { return nil }
        if let title, !title.isEmpty,
           (axCopyAttribute(target.element, "AXTitle").0 as? String) != title { return nil }
        return target
    }

    func checkedFocus(pid: pid_t) -> FocusedField? {
        guard window.ownerPID == pid, let current = Self.current(pid: pid),
              visionWindowBindingMatches(expected: window, current: current.window, pid: pid),
              CFEqual(current.element, element) else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, axMessagingTimeout)
        guard let field = axCopyAttribute(app, "AXFocusedUIElement").0.flatMap(axElement(of:)),
              let owner = axCopyAttribute(field, "AXWindow").0.flatMap(axElement(of:)),
              CFEqual(owner, element), let role = axCopyAttribute(field, "AXRole").0 as? String,
              !role.isEmpty else { return nil }
        let (subrole, status) = axCopyAttribute(field, "AXSubrole")
        return visionFocusedField(role: role, subrole: subrole as? String, status: status)
    }
}

func visionFocusedField(role: String, subrole: String?, status: Int32) -> FocusedField? {
    guard !role.isEmpty, (status == AXError.success.rawValue && subrole != nil)
        || status == AXError.attributeUnsupported.rawValue else { return nil }
    return FocusedField(role: role, subrole: subrole, secure: isSecureField(role: role, subrole: subrole))
}

private func focusedVisionWindow(pid: pid_t) throws -> VisionWindowTarget {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, axMessagingTimeout)
    guard let focused = axCopyAttributes(app, ["AXFocusedWindow"])["AXFocusedWindow"].flatMap(axElement(of:)),
          axCopyAttribute(focused, "AXMinimized").0 as? Bool == false,
          let frame = frameOfVisionWindow(focused) else {
        throw SkyfallError("live vision capture declined: could not verify focused window")
    }
    let windows = CGWindowListCopyWindowInfo(
        [.optionAll, .excludeDesktopElements], kCGNullWindowID
    ) as? [[String: Any]] ?? []
    let listed = windows.compactMap { window -> OnScreenWindow? in
        guard let number = window[kCGWindowNumber as String] as? CGWindowID,
            let owner = window[kCGWindowOwnerPID as String] as? pid_t,
            let bounds = window[kCGWindowBounds as String] as? NSDictionary,
            let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
        else { return nil }
        return OnScreenWindow(
            windowID: number, ownerPID: owner,
            layer: window[kCGWindowLayer as String] as? Int ?? 0, frame: frame,
            isOnScreen: window[kCGWindowIsOnscreen as String] as? Bool ?? false
        )
    }
    switch selectIsolatedWindow(
        pid: pid, focusedWindowFrame: frame, listed: listed
    ) {
    case .declined(let reason):
        throw SkyfallError("live vision capture declined: \(reason)")
    case .isolated(let window):
        return VisionWindowTarget(window: window, element: focused)
    }
}

private func frameOfVisionWindow(_ window: AXUIElement) -> CGRect? {
    let attrs = axCopyAttributes(window, ["AXPosition", "AXSize"])
    guard let position = axPoint(attrs["AXPosition"]), let size = axSize(attrs["AXSize"]) else { return nil }
    return CGRect(x: position.0, y: position.1, width: size.0, height: size.1)
}

func captureWindowJPEG(
    expected: VisionWindowTarget, highResolution: Bool, cancellation: VisionCancellationToken?
) throws -> (path: URL, dir: URL, display: DisplayGeometry) {
    let isolated = expected.window
    let pid = isolated.ownerPID
    let target = resolveTargetDisplay(
        displays: activeDisplays(), window: isolated.frame, mouse: NSEvent.mouseLocation
    ) ?? mainDisplayGeometry()
    _ = try displayPoints(target)
    guard let image = isolatedWindowImage(
        windowID: isolated.windowID, ownerPID: pid, highResolution: highResolution, cancellation: cancellation
    ) else {
        throw SkyfallError("could not capture the front window; check Screen Recording permission")
    }
    guard cancellation?.isCancelled != true, expected.checkedFocus(pid: pid)?.secure == false else {
        throw SkyfallError("live vision capture declined: focused window changed during capture")
    }
    let directory = try temporaryDirectory()
    do {
        let path = directory.appendingPathComponent("screen.jpg")
        guard let file = CGImageDestinationCreateWithURL(path as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw SkyfallError("could not write the screen capture") }
        CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(file) else { throw SkyfallError("could not write the screen capture") }
        return (path, directory, target)
    } catch {
        try? FileManager.default.removeItem(at: directory)
        throw error
    }
}

/// The front window of `pid` as a JPEG up to `maxWidth` pixels wide, whatever
/// lies over it. nil without the Screen Recording permission or a window.
public func windowPicture(pid: pid_t, maxWidth: Double = 1400) async -> Data? {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] ?? []
    // Front to back.
    let front = list.first { window in
        let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
        return window[kCGWindowOwnerPID as String] as? pid_t == pid && window[kCGWindowLayer as String] as? Int == 0
            && bounds["Width"] ?? 0 >= 100 && bounds["Height"] ?? 0 >= 60
    }
    guard let number = front?[kCGWindowNumber as String] as? CGWindowID,
        let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
        let window = content.windows.first(where: { $0.windowID == number })
    else { return nil }
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let configuration = SCStreamConfiguration()
    let width = min(maxWidth, window.frame.width * Double(filter.pointPixelScale))
    configuration.width = Int(width)
    configuration.height = Int((width * window.frame.height / window.frame.width).rounded())
    configuration.showsCursor = false
    guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    else { return nil }
    return NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
}
