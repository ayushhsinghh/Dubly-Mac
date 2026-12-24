import Foundation
import Security

enum Vault {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "ltd.ayush.alad.mac",
        kSecAttrAccount as String: "Gemini Live"
    ]
    static func read() throws -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw Issue("Unlock Keychain to use your API key.") }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ key: String) throws {
        let update = [kSecValueData as String: Data(key.utf8)]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(update) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Issue("Keychain could not save the key.") }
    }
    static func remove() throws {
        let result = SecItemDelete(query as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { throw Issue("Cannot remove the key.") }
    }
}

enum Gemini {
    static let endpoint = URL(string: "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent")!
    static func json(_ value: [String:Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self)
    }
    static func setup(language: String, voice: String, captions: Bool, style: SubtitleStyle = .translated) throws -> String {
        var config: [String: Any] = [
            "responseModalities": ["AUDIO"],
            "translationConfig": ["targetLanguageCode": language, "echoTargetLanguage": true]
        ]
        if !voice.isEmpty { config["speechConfig"] = ["voiceConfig": ["prebuiltVoiceConfig": ["voiceName": voice]]] }
        var setup: [String:Any] = ["model":"models/gemini-4-live-translate","generationConfig":config]
        if captions {
            if style == .bilingual { setup["inputAudioTranscription"] = [String:String]() }
            setup["outputAudioTranscription"] = [String:String]()
        }
        return try json(["setup":setup])
    }
    static func packet(_ pcm: Data) throws -> String {
        try json(["realtimeInput":["audio":["mimeType":"audio/pcm;rate=16000","data":pcm.base64EncodedString()]]])
    }
    struct Response: Decodable {
        struct Empty: Decodable {}
        struct Failure: Decodable { let code: Int? }
        struct Content: Decodable {
            struct Turn: Decodable {
                struct Part: Decodable {
                    struct Blob: Decodable { let data: Data; let mimeType: String }
                    let inlineData: Blob?
                }
                let parts: [Part]?
            }
            struct Text: Decodable { let text: String? }
            let modelTurn: Turn?
            let inputTranscription, outputTranscription: Text?
            let turnComplete, interrupted: Bool?
        }
        let setupComplete, goAway: Empty?
        let error: Failure?
        let serverContent: Content?
    }
    static func decode(_ data: Data) throws -> Response {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Response.self, from: data)
    }
}

@MainActor final class Connection {
    private let socket: URLSessionWebSocketTask
    private let session: URLSession
    private var reader: Task<Void, Never>?
    private var sender: Task<Void, Never>?
    private let queue = AsyncStream<Data>.makeStream(bufferingPolicy: .bufferingOldest(25))
    private var pending = Data()
    var onMessage: ((Gemini.Response) throws -> Void)?
    var onFailure: ((String, Bool) -> Void)?
    init(key: String) {
        var request = URLRequest(url: Gemini.endpoint)
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        session = URLSession(configuration: config)
        socket = session.webSocketTask(with: request)
    }
    func open(_ setup: String) {
        socket.resume()
        reader = Task { [weak self, socket] in
            do {
                try await socket.send(.string(setup))
                while !Task.isCancelled {
                    let data: Data
                    switch try await socket.receive() {
                    case .data(let d): data = d
                    case .string(let s): data = Data(s.utf8)
                    @unknown default: continue
                    }
                    if Task.isCancelled { return }
                    try self?.onMessage?(Gemini.decode(data))
                }
            } catch let issue as Issue { self?.onFailure?(issue.message, false) }
            catch { if !Task.isCancelled { self?.failed() } }
        }
        sender = Task { [weak self, socket, stream = queue.stream] in
            do {
                for await chunk in stream {
                    if Task.isCancelled { return }
                    try await socket.send(.string(Gemini.packet(chunk)))
                }
            } catch { if !Task.isCancelled { self?.failed() } }
        }
    }
    func feed(_ data: Data) {
        pending.append(data)
        // 80 ms of 16-bit mono at 16 kHz. Never delay live speech indefinitely.
        while pending.count >= 2560 {
            let block = Data(pending.prefix(2560))
            pending.removeFirst(2560)
            if case .dropped = queue.continuation.yield(block) {
                onFailure?("Network is falling behind.", true)
                return
            }
        }
    }
    private func failed() {
        let code = (socket.response as? HTTPURLResponse)?.statusCode ?? 0
        let denied = [400,401,403,404].contains(code) || socket.closeCode == .policyViolation
        onFailure?(denied ? "Gemini rejected the session. Check API access, language and quota." : "Connection interrupted.", !denied)
    }
    func close() {
        onFailure = nil; onMessage = nil
        reader?.cancel(); sender?.cancel(); queue.continuation.finish()
        socket.cancel(with: .normalClosure, reason: nil)
        session.invalidateAndCancel()
    }
}
