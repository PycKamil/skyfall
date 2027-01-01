import Foundation
import SkyfallVoice

// ---------------------------------------------------------------------------
// SpeechServer: a speech engine behind an address on this Mac.
//
// Any server with OpenAI's route for speech works: Skyfall sends each
// sentence as a WAV file to /v1/audio/transcriptions, and the server answers
// with {"text": "open safari"}. Sentences are still found by Silero VAD.
// ---------------------------------------------------------------------------

public enum SpeechServerError: Error, CustomStringConvertible, Equatable, Sendable {
    /// Not an address on this Mac.
    case badAddress
    /// The model runs on someone else's computer.
    case cloudModel
    case notRunning(String)
    case timedOut(String)
    /// It has no route for speech.
    case noSpeech
    /// What the server says is wrong.
    case server(String)
    case unreadable

    public var description: String {
        switch self {
        case .badAddress: "the address is not one on this Mac"
        case .cloudModel: "that model does not run on this Mac"
        case .notRunning(let address): "nothing answers at \(address)"
        case .timedOut(let address): "\(address) took too long to answer"
        case .noSpeech: "this server does not turn speech into text"
        case .server(let message): message
        case .unreadable: "it sent an answer Skyfall does not understand"
        }
    }
}

/// One the person set up in Settings, under a name of their own.
public struct SavedSpeechServer: Codable, Hashable, Sendable {
    public let name: String
    public let address: String
    /// Empty for a server that has only one.
    public let model: String

    public init(name: String, address: String, model: String) {
        (self.name, self.address, self.model) = (name, address, model)
    }

    public func isSameServer(as other: Self) -> Bool { address == other.address && model == other.model }

    /// "localhost:50060 · whisper-tiny"
    public var detail: String {
        [address.replacing("http://", with: ""), model].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

public struct SpeechServer: Equatable, Sendable {
    /// Without /v1.
    public let url: URL
    /// Empty for a server that has only one.
    public let model: String

    /// "50060", ":50060" and "localhost:50060" are enough for `address`.
    /// A port alone means localhost: some servers listen only on ::1, others only on 127.0.0.1.
    public init(address: String, model: String = "") throws {
        let typed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let port = typed.hasPrefix(":") ? String(typed.dropFirst()) : typed
        let full = typed.contains("://") ? typed : Int(port) == nil ? "http://\(typed)" : "http://localhost:\(port)"
        guard var parts = URLComponents(string: full),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host?.lowercased(), ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host),
              parts.port.map({ (1...65535).contains($0) }) ?? true,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
        else { throw SpeechServerError.badAddress }
        // People copy the whole address out of a server's instructions.
        var path = parts.path
        for ending in ["/", "/audio/transcriptions", "/v1", "/"] where path.hasSuffix(ending) {
            path.removeLast(ending.count)
        }
        guard path.isEmpty else { throw SpeechServerError.badAddress }
        parts.path = ""
        guard let url = parts.url else { throw SpeechServerError.badAddress }

        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        // Ollama's names for models it passes on to its own computers.
        guard !name.lowercased().hasSuffix("-cloud"), !name.lowercased().hasSuffix(":cloud") else {
            throw SpeechServerError.cloudModel
        }
        self.url = url
        self.model = name
    }

    /// The one in use, or nil when none was set.
    public static func configured(_ settings: VoiceSettings = VoiceSettings()) -> SpeechServer? {
        guard let address = settings.speechServer else { return nil }
        return try? SpeechServer(address: address, model: settings.speechServerModel)
    }

    /// The models the server lists; none when it has no such list.
    public func models() async throws -> [String] {
        struct List: Decodable {
            struct Entry: Decodable { let id: String }
            let data: [Entry]
        }
        do {
            let data = try await send(URLRequest(url: url.appendingPathComponent("v1/models"), timeoutInterval: 15))
            return ((try? JSONDecoder().decode(List.self, from: data))?.data.map(\.id) ?? []).sorted()
        } catch SpeechServerError.noSpeech, SpeechServerError.server {
            return []
        }
    }

    /// Runs one second of silence through the model, which also loads it.
    public func test() async throws {
        _ = try await transcribe([Float](repeating: 0, count: 16_000), timeout: 120)
    }

    public func transcribe(_ samples: [Float], timeout: TimeInterval = 30) async throws -> String {
        let boundary = "skyfall-\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        // The field is required; a server with one model ignores it.
        field("model", model.isEmpty ? "whisper-1" : model)
        field("response_format", "json")
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\n".utf8))
        body.append(Data("Content-Type: audio/wav\r\n\r\n".utf8))
        // Some models lose the last word of a sound that ends with it.
        body.append(Self.wav(samples + [Float](repeating: 0, count: 8000)))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: url.appendingPathComponent("v1/audio/transcriptions"), timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let answer = try await sendWhenFree(request)
        guard let object = try? JSONSerialization.jsonObject(with: answer) as? [String: Any],
              let text = object["text"] as? String
        else { throw SpeechServerError.unreadable }
        return Self.words(text)
    }

    /// Whisper writes "[BLANK_AUDIO]" or "<|nospeech|>" where nobody spoke.
    static func words(_ text: String) -> String {
        text.replacing(#/<\|[^|]*\|>|\[[A-Z_ ]+\]/#, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 16 kHz mono, 16 bits.
    static func wav(_ samples: [Float]) -> Data {
        var data = Data(capacity: 44 + samples.count * 2)
        func number(_ value: some FixedWidthInteger) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let bytes = UInt32(samples.count * 2)
        data.append(Data("RIFF".utf8)); number(36 + bytes)
        data.append(Data("WAVEfmt ".utf8)); number(UInt32(16))
        number(UInt16(1)); number(UInt16(1))
        number(UInt32(16_000)); number(UInt32(32_000))
        number(UInt16(2)); number(UInt16(16))
        data.append(Data("data".utf8)); number(bytes)
        for sample in samples { number(Int16((max(-1, min(1, sample)) * 32_767).rounded())) }
        return data
    }

    /// Some servers take one recording at a time and refuse a second one. The
    /// unfinished sentence may still be there when the whole one comes.
    private func sendWhenFree(_ request: URLRequest) async throws -> Data {
        let giveUp = ContinuousClock.now + .seconds(10)
        while true {
            do {
                return try await send(request)
            } catch let SpeechServerError.server(message) where Self.saysBusy(message) && .now < giveUp {
                try await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    /// FluidVoice answers 400 and "Wait for the active local API transcription to finish."
    static func saysBusy(_ message: String) -> Bool { message.hasPrefix("Wait for ") || message == "HTTP 429" }

    private func send(_ request: URLRequest) async throws -> Data {
        let address = url.absoluteString
        let data: Data, response: URLResponse
        do {
            (data, response) = try await Self.session.data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw SpeechServerError.timedOut(address)
            case .cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet:
                throw SpeechServerError.notRunning(address)
            default: throw SpeechServerError.server(error.localizedDescription)
            }
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard !(200..<300).contains(status) else { return data }
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let message = (object?["error"] as? [String: Any])?["message"] as? String
            ?? object?["error"] as? String ?? object?["message"] as? String
        // Without words of its own, 404 is about the route and not about the model.
        if message == nil, [404, 405, 501].contains(status) { throw SpeechServerError.noSpeech }
        throw SpeechServerError.server(String((message ?? "HTTP \(status)").prefix(300)))
    }

    /// No cache, no cookies, no proxy, and no redirect to another computer.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.connectionProxyDictionary = [:]
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? { nil }
    }
}

/// The files that find where a sentence starts and ends.
public func hasVoiceDetector(modelsRoot: URL) -> Bool {
    sherpaLibraryPath(modelsRoot: modelsRoot) != nil
        && FileManager.default.fileExists(atPath: modelsRoot.appendingPathComponent("voice/silero_vad_v5.onnx").path)
}
