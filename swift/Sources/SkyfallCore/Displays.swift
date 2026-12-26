import AppKit
import CoreGraphics
import Foundation

// ---------------------------------------------------------------------------
// Displays: capture and click on the screen that owns the target window
//
// Vision used to capture only the main display. A window on a second monitor
// produced click points in the wrong place. The target display is the one
// that contains the front window; capture and grid mapping both use it.
// ---------------------------------------------------------------------------

public struct DisplayGeometry: Sendable, Equatable {
    public var id: CGDirectDisplayID
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    /// 1-based index for `screencapture -D`. Main display is 1.
    public var captureIndex: Int

    public init(
        id: CGDirectDisplayID, x: Double, y: Double, width: Double, height: Double,
        captureIndex: Int
    ) {
        self.id = id
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.captureIndex = captureIndex
    }

    public func contains(x: Double, y: Double) -> Bool {
        x >= self.x && y >= self.y && x < self.x + width && y < self.y + height
    }
}

/// Active displays, main first, then the rest in the order CoreGraphics lists
/// them. `screencapture -D` numbers from 1 with the main display as 1.
public func activeDisplays() -> [DisplayGeometry] {
    var count: UInt32 = 0
    CGGetActiveDisplayList(0, nil, &count)
    guard count > 0 else { return [] }
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    CGGetActiveDisplayList(count, &ids, &count)
    let main = CGMainDisplayID()
    let ordered = ids.sorted { a, b in
        if a == main { return true }
        if b == main { return false }
        return a < b
    }
    return ordered.enumerated().map { index, id in
        let bounds = CGDisplayBounds(id)
        return DisplayGeometry(
            id: id,
            x: bounds.origin.x, y: bounds.origin.y,
            width: bounds.size.width, height: bounds.size.height,
            captureIndex: index + 1
        )
    }
}

public func mainDisplayGeometry() -> DisplayGeometry {
    if let main = activeDisplays().first { return main }
    let bounds = CGDisplayBounds(CGMainDisplayID())
    return DisplayGeometry(
        id: CGMainDisplayID(),
        x: bounds.origin.x, y: bounds.origin.y,
        width: max(bounds.size.width, 1), height: max(bounds.size.height, 1),
        captureIndex: 1
    )
}

/// Pick the display that owns `window` (in Quartz top-left points), else the
/// display under `mouse` (AppKit global points, bottom-left of `displays[0]`),
/// else `displays[0]`.
func resolveTargetDisplay(
    displays: [DisplayGeometry], window: CGRect?, mouse: CGPoint
) -> DisplayGeometry? {
    guard let main = displays.first else { return nil }
    if let window {
        let cx = window.midX
        let cy = window.midY
        if let match = displays.first(where: { $0.contains(x: cx, y: cy) }) {
            return match
        }
    }
    // NSEvent.mouseLocation origin is the bottom-left of the main display;
    // CGDisplayBounds origin is the top-left of the main display.
    let cgY = main.height - mouse.y
    if let match = displays.first(where: { $0.contains(x: mouse.x, y: cgY) }) {
        return match
    }
    return main
}

/// The display that owns the front window of `pid`, else the display under
/// the pointer, else the main display.
public func targetDisplay(pid: pid_t? = nil) -> DisplayGeometry {
    let displays = activeDisplays()
    guard !displays.isEmpty else { return mainDisplayGeometry() }
    let window = pid.flatMap { frontWindowFrame(pid: $0) }
    return resolveTargetDisplay(displays: displays, window: window, mouse: NSEvent.mouseLocation) ?? displays[0]
}

/// True when `frame` is large enough to be a real app window rather than a
/// tooltip or tiny overlay.
func isUsableWindowFrame(_ frame: CGRect) -> Bool {
    frame.width >= 100 && frame.height >= 60
}

/// The window to treat as front: Accessibility's focused (or main) window
/// when it has a usable frame, else the first usable window CoreGraphics
/// lists front to back.
func pickFrontWindowFrame(focused: CGRect?, listed: [CGRect]) -> CGRect? {
    if let focused, isUsableWindowFrame(focused) { return focused }
    return listed.first(where: isUsableWindowFrame)
}

/// Frontmost on-screen window of `pid` in Quartz global points.
public func frontWindowFrame(pid: pid_t) -> CGRect? {
    // The first layer-0 window in the CoreGraphics list can be a helper
    // window (a title-bar overlay, a small panel) that is not the app's
    // window. Accessibility knows the focused window.
    if let focused = focusedWindowFrame(pid: pid), isUsableWindowFrame(focused) {
        return focused
    }
    let info = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
    ) as? [[String: Any]] ?? []
    let listed = info.compactMap { window -> CGRect? in
        guard let owner = window[kCGWindowOwnerPID as String] as? pid_t, owner == pid else { return nil }
        let layer = window[kCGWindowLayer as String] as? Int ?? 0
        guard layer == 0 else { return nil }
        guard let bounds = window[kCGWindowBounds as String] as? NSDictionary,
            let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
        else { return nil }
        return frame
    }
    return pickFrontWindowFrame(focused: nil, listed: listed)
}
