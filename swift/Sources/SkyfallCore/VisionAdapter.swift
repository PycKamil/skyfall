import AppKit
import Foundation

// ---------------------------------------------------------------------------
// Optional vision answer adapter
//
// Visual question answering (VQA) can be served by a local OpenAI-compatible
// loopback server. This stays strictly separate from visual grounding
// (Model.ground / click coordinates): the adapter only answers questions
// about an image. The protocol stays open for future in-process backends.
// ---------------------------------------------------------------------------

/// A backend that answers questions about an image.
public protocol VisionAnswerer: AnyObject {
    var name: String { get }
    var cacheIdentity: String { get }
    var allowsLiveCapture: Bool { get }
    var highResolutionWindow: Bool { get }
    func answer(
        image: URL, question: String, progress: ReplyProgress?,
        cancellation: VisionCancellationToken?
    ) throws -> AnswerResult
    func answer(
        image: URL, question: String, progress: ReplyProgress?,
        cancellation: VisionCancellationToken?,
        beforeResume: (() throws -> Bool)?
    ) throws -> AnswerResult
}

extension VisionAnswerer {
    public var cacheIdentity: String { name }
    /// Adapters fail closed for live capture unless they explicitly opt in.
    public var allowsLiveCapture: Bool { false }
    public var highResolutionWindow: Bool { false }

    public func answer(image: URL, question: String, progress: ReplyProgress?) throws -> AnswerResult {
        try answer(image: image, question: question, progress: progress, cancellation: nil)
    }

    public func answer(image: URL, question: String) throws -> AnswerResult {
        try answer(image: image, question: question, progress: nil, cancellation: nil)
    }

    public func answer(
        image: URL, question: String, progress: ReplyProgress?,
        cancellation: VisionCancellationToken?,
        beforeResume: (() throws -> Bool)?
    ) throws -> AnswerResult {
        try answer(image: image, question: question, progress: progress, cancellation: cancellation)
    }
}

public enum VisionAdapterError: Error, LocalizedError, Equatable, Sendable {
    case cancelled
    case configurationChanged
    case unavailable(String)

    public var errorDescription: String? {
        switch self {
        case .cancelled: return "vision request cancelled"
        case .configurationChanged: return "vision server settings changed"
        case .unavailable(let message): return message
        }
    }
}

/// Cancels one in-flight vision answer and tells the transport to abort.
public final class VisionCancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var handlers: [@Sendable () -> Void] = []

    public init() {}

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    public func cancel() {
        lock.lock()
        if cancelled {
            lock.unlock()
            return
        }
        cancelled = true
        let pending = handlers
        handlers = []
        lock.unlock()
        for handler in pending { handler() }
    }

    public func onCancel(_ handler: @escaping @Sendable () -> Void) {
        lock.lock()
        if cancelled {
            lock.unlock()
            handler()
            return
        }
        handlers.append(handler)
        lock.unlock()
    }

    @discardableResult
    func ifActive(_ work: () -> Void) -> Bool {
        lock.withLock {
            guard !cancelled else { return false }
            work()
            return true
        }
    }
}

/// Configuration for a local OpenAI-compatible vision server.
public struct LocalVisionServerConfig: Equatable, Sendable {
    public let url: URL
    public let model: String
    public let timeoutSeconds: TimeInterval
    public let maxTokens: Int
    public let allowLiveScreen: Bool
    public let highResolutionWindow: Bool

    public init(
        address: String, model: String, timeoutSeconds: TimeInterval = 60,
        maxTokens: Int = Int(ANSWER_MAX_OUTPUT_TOKENS), allowLiveScreen: Bool = false,
        highResolutionWindow: Bool = false
    ) throws {
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedModel.isEmpty else {
            throw SkyfallError("vision server model must not be empty")
        }
        let loweredModel = trimmedModel.lowercased()
        guard !loweredModel.hasSuffix("-cloud"), !loweredModel.hasSuffix(":cloud") else {
            throw SkyfallError("cloud vision models are disabled; use a local model")
        }
        let loweredAddress = trimmedAddress.lowercased()
        guard loweredAddress.hasPrefix("http://") || loweredAddress.hasPrefix("https://") else {
            throw SkyfallError("vision server address must start with http:// or https://")
        }
        guard var components = URLComponents(string: trimmedAddress),
            let scheme = components.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            let host = components.host?.lowercased(), !host.isEmpty
        else {
            throw SkyfallError("invalid vision server address")
        }
        let localHosts: Set<String> = ["127.0.0.1", "localhost", "::1", "[::1]"]
        guard localHosts.contains(host) else {
            throw SkyfallError("vision server must be on loopback (127.0.0.1, localhost, or ::1)")
        }
        guard components.user == nil, components.password == nil else {
            throw SkyfallError("vision server address must not contain credentials")
        }
        guard components.query == nil, components.fragment == nil else {
            throw SkyfallError("vision server address must not contain a query or fragment")
        }
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        guard path.isEmpty || path == "/v1" else {
            throw SkyfallError("vision server address must be the server root or end with /v1")
        }
        components.path = ""
        components.percentEncodedPath = ""
        components.query = nil
        components.fragment = nil
        guard let root = components.url else {
            throw SkyfallError("invalid vision server address")
        }
        guard timeoutSeconds > 0 else {
            throw SkyfallError("vision server timeoutSeconds must be positive")
        }
        guard maxTokens > 0 else {
            throw SkyfallError("vision server maxTokens must be positive")
        }
        self.url = root
        self.model = trimmedModel
        self.timeoutSeconds = timeoutSeconds
        self.maxTokens = maxTokens
        self.allowLiveScreen = allowLiveScreen
        self.highResolutionWindow = highResolutionWindow
    }
}

private let VISION_ANSWER_SYSTEM_PROMPT = "Answer the user's question about the image accurately and concisely in plain text. Only state facts visible in the image. If the image does not contain enough information to answer, clearly say you cannot tell from the image rather than guessing."

private let VISION_REDIRECT_REFUSED_MESSAGE =
    "vision server redirect refused; Skyfall only sends vision requests to the configured loopback address"

/// Refuses every HTTP redirect so Skyfall only sends vision requests to the configured loopback address.
private final class VisionRedirectRefuser: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var refusedTaskIDs: Set<Int> = []

    func takeRefused(for taskID: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return refusedTaskIDs.remove(taskID) != nil
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        lock.lock()
        refusedTaskIDs.insert(task.taskIdentifier)
        lock.unlock()
        completionHandler(nil)
    }
}

private final class VisionResponseBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T?

    func set(_ newValue: T) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> T? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

/// A local OpenAI-compatible chat-completions server on the loopback interface.
public final class LocalVisionServer: VisionAnswerer, @unchecked Sendable {
    public let config: LocalVisionServerConfig
    private let session: URLSession
    private let redirectRefuser: VisionRedirectRefuser

    public var name: String { "local-vision-server:\(config.model)" }
    public var cacheIdentity: String {
        "local-vision-server|\(config.url.absoluteString)|\(config.model)"
    }
    public var allowsLiveCapture: Bool { config.allowLiveScreen }
    public var highResolutionWindow: Bool { config.highResolutionWindow }

    public init(config: LocalVisionServerConfig) {
        self.config = config
        let ephemeral = URLSessionConfiguration.ephemeral
        ephemeral.timeoutIntervalForRequest = config.timeoutSeconds
        ephemeral.timeoutIntervalForResource = config.timeoutSeconds
        ephemeral.connectionProxyDictionary = [:]
        let refuser = VisionRedirectRefuser()
        self.redirectRefuser = refuser
        self.session = URLSession(configuration: ephemeral, delegate: refuser, delegateQueue: nil)
    }

    init(config: LocalVisionServerConfig, sessionConfiguration: URLSessionConfiguration) {
        self.config = config
        let refuser = VisionRedirectRefuser()
        self.redirectRefuser = refuser
        self.session = URLSession(configuration: sessionConfiguration, delegate: refuser, delegateQueue: nil)
    }

    deinit {
        session.invalidateAndCancel()
    }

    public func answer(
        image: URL, question: String, progress: ReplyProgress?,
        cancellation: VisionCancellationToken?
    ) throws -> AnswerResult {
        try answer(
            image: image, question: question, progress: progress,
            cancellation: cancellation, beforeResume: nil
        )
    }

    public func answer(
        image: URL, question: String, progress: ReplyProgress?,
        cancellation: VisionCancellationToken?,
        beforeResume: (() throws -> Bool)?
    ) throws -> AnswerResult {
        if cancellation?.isCancelled == true {
            throw VisionAdapterError.cancelled
        }
        let started = DispatchTime.now()
        let imageData: Data
        do {
            imageData = try Data(contentsOf: image)
        } catch {
            throw SkyfallError("could not read image \(image.path): \(error.localizedDescription)")
        }
        let mime = visionImageMIME(data: imageData, path: image)
        let dataURL = "data:\(mime);base64,\(imageData.base64EncodedString())"
        let payload: JSONValue = .object([
            ("model", .string(config.model)),
            ("temperature", .number(0.0)),
            ("max_tokens", .int(config.maxTokens)),
            ("stream", .bool(false)),
            ("messages", .array([
                .object([
                    ("role", .string("system")),
                    ("content", .string(VISION_ANSWER_SYSTEM_PROMPT)),
                ]),
                .object([
                    ("role", .string("user")),
                    ("content", .array([
                        .object([
                            ("type", .string("image_url")),
                            ("image_url", .object([("url", .string(dataURL))])),
                        ]),
                        .object([
                            ("type", .string("text")),
                            ("text", .string(question)),
                        ]),
                    ])),
                ]),
            ])),
        ])
        guard let endpoint = URL(string: config.url.absoluteString + "/v1/chat/completions") else {
            throw SkyfallError("invalid vision server endpoint")
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = config.timeoutSeconds
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(JSON.stringify(payload).utf8)

        let semaphore = DispatchSemaphore(value: 0)
        let box = VisionResponseBox<(Data?, URLResponse?, (any Error)?)>()
        let task = session.dataTask(with: request) { data, response, error in
            box.set((data, response, error))
            semaphore.signal()
        }
        cancellation?.onCancel { task.cancel() }
        if cancellation?.isCancelled == true {
            task.cancel()
            throw VisionAdapterError.cancelled
        }
        if let beforeResume {
            let allowed: Bool
            do {
                allowed = try beforeResume()
            } catch {
                task.cancel()
                throw error
            }
            if !allowed {
                task.cancel()
                throw VisionAdapterError.configurationChanged
            }
        }
        if let cancellation {
            guard cancellation.ifActive({ task.resume() }) else {
                task.cancel()
                throw VisionAdapterError.cancelled
            }
        } else {
            task.resume()
        }
        semaphore.wait()
        guard let (data, response, error) = box.get() else {
            throw SkyfallError("vision server request produced no response")
        }
        if cancellation?.isCancelled == true || (error as? URLError)?.code == .cancelled {
            throw VisionAdapterError.cancelled
        }
        let wasRedirectRefused = redirectRefuser.takeRefused(for: task.taskIdentifier)
        if let error {
            if wasRedirectRefused {
                throw SkyfallError(VISION_REDIRECT_REFUSED_MESSAGE)
            }
            throw SkyfallError("vision server request failed: \(error.localizedDescription)")
        }
        guard let http = response as? HTTPURLResponse else {
            throw SkyfallError("vision server did not return an HTTP response")
        }
        let bodyData = data ?? Data()
        if (300..<400).contains(http.statusCode) {
            throw SkyfallError(VISION_REDIRECT_REFUSED_MESSAGE)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw SkyfallError("vision server returned HTTP \(http.statusCode)")
        }
        let text = try visionReplyText(from: bodyData)
        if cancellation?.isCancelled == true { throw VisionAdapterError.cancelled }
        let elapsed = elapsedMsPublic(started)
        if !text.isEmpty { progress?(text) }
        return AnswerResult(text: text, firstTokenMs: elapsed, totalMs: elapsed)
    }
}

private func visionImageMIME(data: Data, path: URL) -> String {
    let bytes = [UInt8](data.prefix(4))
    if bytes.count >= 4, bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47 {
        return "image/png"
    }
    if bytes.count >= 3, bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF {
        return "image/jpeg"
    }
    switch path.pathExtension.lowercased() {
    case "png": return "image/png"
    case "jpg", "jpeg": return "image/jpeg"
    default: return "image/jpeg"
    }
}

private func stripThinking(_ text: String) -> String {
    var result = text
    while let open = result.range(of: "<think>", options: .caseInsensitive),
        let close = result.range(of: "</think>", options: .caseInsensitive, range: open.upperBound..<result.endIndex)
    {
        result.removeSubrange(open.lowerBound..<close.upperBound)
    }
    if let open = result.range(of: "<think>", options: .caseInsensitive) {
        result.removeSubrange(open.lowerBound..<result.endIndex)
    }
    return result
}

private func visionReplyText(from data: Data) throws -> String {
    guard !data.isEmpty else {
        throw SkyfallError("vision server returned an empty reply")
    }
    let root: JSONValue
    do {
        root = try JSON.parse(String(decoding: data, as: UTF8.self))
    } catch {
        throw SkyfallError("vision server returned invalid JSON: \(error)")
    }
    guard let content = root.get("choices")?[0]?.get("message")?.get("content") else {
        throw SkyfallError("vision server response had no choices[0].message.content")
    }
    let raw: String
    if let string = content.stringValue {
        raw = string
    } else if let parts = content.arrayValue {
        var pieces: [String] = []
        for part in parts {
            guard part.get("type")?.stringValue == "text" else { continue }
            if let text = part.get("text")?.stringValue { pieces.append(text) }
        }
        raw = pieces.joined()
    } else {
        throw SkyfallError("vision server response content was neither a string nor text parts")
    }
    let text = stripThinking(raw).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else {
        throw SkyfallError("vision server returned an empty answer")
    }
    return text
}

/// UserDefaults is documented thread-safe but not marked Sendable.
private final class VisionDefaultsBox: @unchecked Sendable {
    let defaults: UserDefaults

    init(_ defaults: UserDefaults) {
        self.defaults = defaults
    }
}

/// User-facing Settings for the optional local vision-answering server.
public struct VisionAnswerSettings: Sendable {
    public static let enabledKey = "skyfall.visionEnabled"
    public static let serverKey = "skyfall.visionServer"
    public static let modelKey = "skyfall.visionModel"
    public static let allowLiveScreenKey = "skyfall.visionAllowLiveScreen"
    public static let allowLiveRecipientKey = "skyfall.visionAllowLiveScreenRecipient"
    public static let highResolutionKey = "skyfall.visionHighResolutionWindow"

    public enum Status: Equatable, Sendable {
        case disabled
        case overriddenByEnvironment
        case invalid(String)
        case readyExplicitOnly(model: String)
        case readyLiveWindow(model: String)
    }

    private let box: VisionDefaultsBox
    private var defaults: UserDefaults { box.defaults }

    public init(defaults: UserDefaults = .standard) {
        self.box = VisionDefaultsBox(defaults)
    }

    /// Credentials, a query or a fragment in a server URL are sensitive; such
    /// a value is never stored in defaults or returned by `server`.
    static func isSensitiveServerValue(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if let components = URLComponents(string: trimmed),
            components.user != nil || components.password != nil
                || components.query != nil || components.fragment != nil {
            return true
        }
        return trimmed.contains("@") || trimmed.contains("?") || trimmed.contains("#")
    }

    public var server: String {
        get {
            let raw = defaults.string(forKey: Self.serverKey) ?? ""
            return Self.isSensitiveServerValue(raw) ? "" : raw
        }
        nonmutating set {
            let stored = Self.isSensitiveServerValue(newValue) ? "" : newValue
            if newValue != server { clearLiveConsent() }
            defaults.set(stored, forKey: Self.serverKey)
        }
    }

    public var model: String {
        get { defaults.string(forKey: Self.modelKey) ?? "" }
        nonmutating set {
            if newValue != model { clearLiveConsent() }
            defaults.set(newValue, forKey: Self.modelKey)
        }
    }

    static func recipientToken(url: URL, model: String) -> String {
        JSON.stringify(.array([.string(url.absoluteString), .string(model)]))
    }

    /// The normalized server and model a GUI live-capture grant was given for.
    static func normalizedRecipient(defaults: UserDefaults) -> String? {
        let server = defaults.string(forKey: Self.serverKey) ?? ""
        let model = defaults.string(forKey: Self.modelKey) ?? ""
        guard let config = try? LocalVisionServerConfig(address: server, model: model) else {
            return nil
        }
        return recipientToken(url: config.url, model: config.model)
    }

    static func revokeLiveGrant(defaults: UserDefaults) {
        if defaults.object(forKey: Self.allowLiveScreenKey) != nil,
            VisionAdapterConfig.defaultsBool(defaults, key: Self.allowLiveScreenKey) {
            defaults.set(false, forKey: Self.allowLiveScreenKey)
        }
        if defaults.object(forKey: Self.allowLiveRecipientKey) != nil {
            defaults.removeObject(forKey: Self.allowLiveRecipientKey)
        }
    }

    private func clearLiveConsent() {
        Self.revokeLiveGrant(defaults: defaults)
    }

    /// The app's explicit Enable switch; legacy CLI defaults do not enable it.
    public var appEnabled: Bool {
        defaults.object(forKey: Self.enabledKey) != nil
            && VisionAdapterConfig.defaultsBool(defaults, key: Self.enabledKey)
    }

    /// The app's live grant, resolved strictly from explicit Enable and a
    /// recipient record matching the validated normalized destination.
    public var appAllowLiveScreen: Bool {
        guard case .localServer(let config)? = try? VisionAdapterConfig.configuredForApp(defaults: defaults)
        else { return false }
        return config.allowLiveScreen
    }

    @discardableResult
    public func grantLiveScreen(server: String, model: String) -> Bool {
        guard let displayed = try? LocalVisionServerConfig(address: server, model: model) else {
            Self.revokeLiveGrant(defaults: defaults)
            return false
        }
        let recipient = Self.recipientToken(url: displayed.url, model: displayed.model)
        let matchesDisplayed: (LocalVisionServerConfig) -> Bool = {
            $0.url == displayed.url && $0.model == displayed.model
        }
        guard case .localServer(let before)? = try? VisionAdapterConfig.configuredForApp(
            defaults: defaults
        ), matchesDisplayed(before) else {
            Self.revokeLiveGrant(defaults: defaults)
            return false
        }
        defaults.set(recipient, forKey: Self.allowLiveRecipientKey)
        defaults.set(true, forKey: Self.allowLiveScreenKey)
        guard case .localServer(let after)? = try? VisionAdapterConfig.configuredForApp(
            defaults: defaults
        ), after.allowLiveScreen, matchesDisplayed(after) else {
            Self.revokeLiveGrant(defaults: defaults)
            return false
        }
        return true
    }

    public var allowLiveScreen: Bool {
        get {
            if defaults.object(forKey: Self.enabledKey) != nil
                || defaults.object(forKey: Self.allowLiveRecipientKey) != nil {
                return appAllowLiveScreen
            }
            return VisionAdapterConfig.defaultsBool(defaults, key: Self.allowLiveScreenKey)
        }
        nonmutating set {
            if newValue, let recipient = Self.normalizedRecipient(defaults: defaults) {
                defaults.set(recipient, forKey: Self.allowLiveRecipientKey)
                defaults.set(true, forKey: Self.allowLiveScreenKey)
            } else {
                Self.revokeLiveGrant(defaults: defaults)
            }
        }
    }

    public var highResolutionWindow: Bool {
        get { VisionAdapterConfig.defaultsBool(defaults, key: Self.highResolutionKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.highResolutionKey) }
    }

    /// Off unless explicitly enabled in Settings, or configured the old way
    /// with `defaults write ... skyfall.visionServer` and `skyfall.visionModel`.
    public var enabled: Bool {
        get {
            if defaults.object(forKey: Self.enabledKey) != nil {
                return VisionAdapterConfig.defaultsBool(defaults, key: Self.enabledKey)
            }
            return VisionAdapterConfig.nonEmpty(server) != nil
                || VisionAdapterConfig.nonEmpty(model) != nil || allowLiveScreen
        }
        nonmutating set {
            defaults.set(newValue, forKey: Self.enabledKey)
            if !newValue {
                Self.revokeLiveGrant(defaults: defaults)
            }
        }
    }

    /// Turn the adapter off and forget the server, model and live consent.
    public func disableAndClear() {
        Self.revokeLiveGrant(defaults: defaults)
        for key in [
            Self.allowLiveScreenKey, Self.allowLiveRecipientKey, Self.serverKey,
            Self.modelKey, Self.highResolutionKey, Self.enabledKey,
        ] {
            defaults.removeObject(forKey: key)
        }
    }

    public func status(environment: [String: String] = ProcessInfo.processInfo.environment) -> Status {
        let envServer = VisionAdapterConfig.nonEmpty(environment["SKYFALL_VISION_SERVER"])
        let envModel = VisionAdapterConfig.nonEmpty(environment["SKYFALL_VISION_MODEL"])
        let envAllowLive = VisionAdapterConfig.nonEmpty(environment["SKYFALL_VISION_ALLOW_LIVE_SCREEN"])
        if envServer != nil || envModel != nil || envAllowLive != nil {
            return .overriddenByEnvironment
        }
        guard enabled else { return .disabled }
        do {
            let config = try LocalVisionServerConfig(
                address: server, model: model, allowLiveScreen: allowLiveScreen
            )
            return allowLiveScreen
                ? .readyLiveWindow(model: config.model) : .readyExplicitOnly(model: config.model)
        } catch {
            return .invalid("\(error)")
        }
    }
}

/// How the vision answer adapter is configured.
public enum VisionAdapterConfig: Equatable, Sendable {
    case localServer(LocalVisionServerConfig)

    static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func parseBool(_ value: String?) -> Bool {
        guard let value = nonEmpty(value) else { return false }
        switch value.lowercased() {
        case "1", "true", "yes", "on": return true
        default: return false
        }
    }

    static func defaultsBool(_ defaults: UserDefaults, key: String) -> Bool {
        guard let object = defaults.object(forKey: key) else { return false }
        if let string = object as? String { return parseBool(string) }
        if let number = object as? NSNumber { return number.boolValue }
        if let bool = object as? Bool { return bool }
        return false
    }

    public static func configured(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        defaults: UserDefaults = .standard
    ) throws -> VisionAdapterConfig? {
        let envServer = nonEmpty(environment["SKYFALL_VISION_SERVER"])
        let envModel = nonEmpty(environment["SKYFALL_VISION_MODEL"])
        let envAllowLive = nonEmpty(environment["SKYFALL_VISION_ALLOW_LIVE_SCREEN"])
        if envServer != nil || envModel != nil || envAllowLive != nil {
            guard let server = envServer else {
                throw SkyfallError(
                    "SKYFALL_VISION_SERVER must be set when using SKYFALL_VISION_* environment variables"
                )
            }
            guard let model = envModel else {
                throw SkyfallError(
                    "SKYFALL_VISION_MODEL must be set when using SKYFALL_VISION_* environment variables"
                )
            }
            return .localServer(
                try LocalVisionServerConfig(
                    address: server, model: model, allowLiveScreen: parseBool(envAllowLive)
                )
            )
        }
        return try configuredDefaults(defaults: defaults, requireAppEnable: false)
    }

    /// App resolution: explicit Enable is required, legacy CLI defaults are
    /// ignored without mutation, and live consent needs a matching recipient.
    public static func configuredForApp(defaults: UserDefaults = .standard) throws -> VisionAdapterConfig? {
        try configuredDefaults(defaults: defaults, requireAppEnable: true)
    }

    private static func configuredDefaults(
        defaults: UserDefaults, requireAppEnable: Bool
    ) throws -> VisionAdapterConfig? {
        let enabledSet = defaults.object(forKey: VisionAnswerSettings.enabledKey) != nil
        let enabled = defaultsBool(defaults, key: VisionAnswerSettings.enabledKey)
        if !enabledSet,
            defaults.object(forKey: VisionAnswerSettings.allowLiveRecipientKey) != nil {
            VisionAnswerSettings.revokeLiveGrant(defaults: defaults)
        }
        if requireAppEnable {
            if !enabledSet { return nil }
            if !enabled {
                VisionAnswerSettings.revokeLiveGrant(defaults: defaults)
                return nil
            }
        } else if enabledSet, !enabled {
            VisionAnswerSettings.revokeLiveGrant(defaults: defaults)
            return nil
        }
        let defaultsServer = nonEmpty(defaults.string(forKey: VisionAnswerSettings.serverKey))
        let defaultsModel = nonEmpty(defaults.string(forKey: VisionAnswerSettings.modelKey))
        let defaultsAllowSet = defaults.object(forKey: VisionAnswerSettings.allowLiveScreenKey) != nil
        if !enabledSet && defaultsServer == nil && defaultsModel == nil && !defaultsAllowSet {
            return nil
        }
        guard let server = defaultsServer else {
            VisionAnswerSettings.revokeLiveGrant(defaults: defaults)
            throw SkyfallError("skyfall.visionServer must be set when using skyfall.vision* defaults")
        }
        guard let model = defaultsModel else {
            VisionAnswerSettings.revokeLiveGrant(defaults: defaults)
            throw SkyfallError("skyfall.visionModel must be set when using skyfall.vision* defaults")
        }
        let base: LocalVisionServerConfig
        do {
            base = try LocalVisionServerConfig(
                address: server, model: model,
                allowLiveScreen: false,
                highResolutionWindow: defaultsBool(defaults, key: VisionAnswerSettings.highResolutionKey)
            )
        } catch {
            VisionAnswerSettings.revokeLiveGrant(defaults: defaults)
            throw error
        }
        let expected = VisionAnswerSettings.recipientToken(url: base.url, model: base.model)
        let liveRequested = defaultsBool(defaults, key: VisionAnswerSettings.allowLiveScreenKey)
        let stored = defaults.string(forKey: VisionAnswerSettings.allowLiveRecipientKey)
        let liveAllowed: Bool
        if let stored {
            if liveRequested, stored == expected {
                liveAllowed = true
            } else {
                VisionAnswerSettings.revokeLiveGrant(defaults: defaults)
                liveAllowed = false
            }
        } else if liveRequested {
            if requireAppEnable || enabledSet {
                VisionAnswerSettings.revokeLiveGrant(defaults: defaults)
                liveAllowed = false
            } else {
                liveAllowed = true
            }
        } else {
            liveAllowed = false
        }
        return .localServer(
            try LocalVisionServerConfig(
                address: base.url.absoluteString, model: base.model,
                allowLiveScreen: liveAllowed,
                highResolutionWindow: base.highResolutionWindow
            )
        )
    }

    public static func resolve(
        server: String?, model: String?,
        allowLiveScreen: Bool = false,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        defaults: UserDefaults = .standard
    ) throws -> VisionAdapterConfig? {
        let trimmedServer = nonEmpty(server)
        let trimmedModel = nonEmpty(model)
        if trimmedServer != nil || trimmedModel != nil || allowLiveScreen {
            guard let server = trimmedServer else {
                throw SkyfallError(
                    "--vision-server must be set when using --vision-model or --vision-allow-live-screen"
                )
            }
            guard let model = trimmedModel else {
                throw SkyfallError("--vision-model must be set when using --vision-server")
            }
            return .localServer(
                try LocalVisionServerConfig(
                    address: server, model: model, allowLiveScreen: allowLiveScreen
                )
            )
        }
        return try configured(environment: environment, defaults: defaults)
    }

    public func makeAnswerer() throws -> any VisionAnswerer {
        switch self {
        case .localServer(let config):
            return LocalVisionServer(config: config)
        }
    }
}

public enum LiveVisionTargetStatus: Equatable, Sendable {
    case ready(pid: Int32)
    case denied(reason: String, note: String)
}

/// Fail-closed gate for live front-window capture: an adapter that did not
/// opt in, an unverifiable frontmost app or focused field, or a password
/// field denies the capture before any pixels are read.
func evaluateLiveVisionTarget(
    allowLiveCapture: Bool, expectedPid: Int32?, currentFrontPid: Int32?, focused: FocusedField?
) -> LiveVisionTargetStatus {
    guard allowLiveCapture else {
        return .denied(
            reason: "Live screen sharing to the local vision server is off. Pass an image file or opt in to live screen sharing.",
            note: "vision adapter: live capture disabled"
        )
    }
    guard let currentPid = currentFrontPid, currentPid > 0 else {
        return .denied(
            reason: "I couldn't verify which window is in front, so I won't send a live screenshot.",
            note: "vision adapter: unknown frontmost app"
        )
    }
    if let expectedPid, expectedPid > 0, currentPid != expectedPid {
        return .denied(
            reason: "The frontmost app changed before capture, so I won't send a live screenshot.",
            note: "vision adapter: frontmost app changed"
        )
    }
    guard let focused, !focused.role.isEmpty else {
        return .denied(
            reason: "I couldn't verify the focused field through Accessibility, so I won't send a live screenshot.",
            note: "vision adapter: unverified focus"
        )
    }
    if focused.secure || isSecureField(role: focused.role, subrole: focused.subrole) {
        return .denied(
            reason: "I won't inspect the screen while a password field is focused.",
            note: "vision adapter: skipped over secure field"
        )
    }
    return .ready(pid: currentPid)
}

/// Testable seam for live front-window capture; the default implementation
/// reads the live frontmost app, Accessibility focus, and screen capture.
struct LiveVisionCapture {
    var frontmostPid: () -> Int32?
    var focusedField: (Int32) -> FocusedField?
    var captureWindow: (Int32) throws -> VisionSource

    static func live(
        target: VisionWindowTarget?, highResolution: Bool, cancellation: VisionCancellationToken?
    ) -> LiveVisionCapture {
        LiveVisionCapture(
            frontmostPid: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
            focusedField: { pid in target?.checkedFocus(pid: pid) },
            captureWindow: { pid in
                guard let target, target.window.ownerPID == pid else {
                    throw SkyfallError("live vision capture declined: missing target")
                }
                let captured = try SkyfallCore.captureWindowJPEG(
                    expected: target, highResolution: highResolution, cancellation: cancellation
                )
                return VisionSource(
                    path: captured.path,
                    display: (captured.display.width, captured.display.height),
                    origin: (captured.display.x, captured.display.y),
                    captureDir: captured.dir,
                    screen: captured.display
                )
            }
        )
    }
}
