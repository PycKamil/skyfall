import Foundation

// ---------------------------------------------------------------------------
// EchoLibrary — dlopen bindings to libskyfall_echo.dylib
//
// The WebRTC echo canceller behind four C functions (echo/src/lib.rs, built by
// scripts/build_echo.sh). Without the file Skyfall listens as before.
// ---------------------------------------------------------------------------

public final class EchoLibrary: @unchecked Sendable {
    /// Samples in one call: 4 ms at 16 kHz.
    public static let block = 64
    private static let interface: UInt32 = 1

    typealias Create = @convention(c) (UInt32) -> OpaquePointer?
    typealias Process = @convention(c) (
        OpaquePointer, UnsafePointer<Float>, UnsafePointer<Float>, UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>
    ) -> Void
    typealias Free = @convention(c) (OpaquePointer) -> Void

    let create: Create
    let process: Process
    let free: Free

    public init(path: String) throws {
        // Never closed: Rust code keeps thread-local state.
        guard let handle = dlopen(path, RTLD_NOW | RTLD_LOCAL) else {
            throw SkyfallVoiceError("dlopen \(path): \(dlerror().map { String(cString: $0) } ?? "unknown error")")
        }
        func symbol<T>(_ name: String, as type: T.Type) throws -> T {
            guard let address = dlsym(handle, name) else { throw SkyfallVoiceError("missing symbol \(name) in \(path)") }
            return unsafeBitCast(address, to: type)
        }
        let version = try symbol("skyfall_echo_interface", as: (@convention(c) () -> UInt32).self)()
        guard version == Self.interface else {
            throw SkyfallVoiceError("\(path) has interface \(version), not \(Self.interface): run scripts/build_echo.sh")
        }
        create = try symbol("skyfall_echo_new", as: Create.self)
        process = try symbol("skyfall_echo_process", as: Process.self)
        free = try symbol("skyfall_echo_free", as: Free.self)
    }

    /// The app's own copy, or the one `scripts/build_echo.sh` made in this checkout; nil without either.
    public static let shared: EchoLibrary? = path().flatMap { try? EchoLibrary(path: $0.path) }

    static func path() -> URL? {
        if let override = ProcessInfo.processInfo.environment["SKYFALL_ECHO_LIB"] { return URL(fileURLWithPath: override) }
        let name = "libskyfall_echo.dylib"
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Frameworks/\(name)")
        if FileManager.default.fileExists(atPath: bundled.path) { return bundled }
        // Run from swift/.build: somewhere above is the checkout. Never for the app, which takes only its own.
        guard Bundle.main.bundleURL.pathExtension != "app" else { return nil }
        var folder = Bundle(for: EchoLibrary.self).bundleURL
        while folder.path != "/" {
            let built = folder.appendingPathComponent("echo/target/release/\(name)")
            if FileManager.default.fileExists(atPath: built.path) { return built }
            folder.deleteLastPathComponent()
        }
        return nil
    }
}
