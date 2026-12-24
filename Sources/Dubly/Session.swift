import SwiftUI
import Combine

enum SubtitleStyle: String, Codable {
    case translated, bilingual
}

struct Options: Codable {
    // Optional so preferences saved before the subtitle picker still decode.
    var subtitleAppearance: SubtitleAppearance?
    private var subtitleStyle: SubtitleStyle?
    var style: SubtitleStyle { subtitleStyle ?? (captions ? .bilingual : .translated) }

    mutating func setSubtitles(enabled: Bool, style: SubtitleStyle) {
        subtitleStyle = style
        captions = enabled
    }

    var language = "hi", voice = ""
    var original = 0.22, translated = 0.9
    var muted = false, duck = true, noise = false, captions = false
    var shortcuts = true
    var modifier = 0
    func originalGain(speaking: Bool) -> Double {
        if muted { return 0 }
        return duck && speaking ? original * 0.25 : original
    }
}

@MainActor final class Session: ObservableObject {
    private let preferences: UserDefaults?
    @Published var options: Options {
        didSet {
            if let data = try? JSONEncoder().encode(options) { preferences?.set(data, forKey:"options.v1") }
            if options.modifier != oldValue.modifier || options.shortcuts != oldValue.shortcuts { configureKeys?() }
        }
    }
    @Published var source: Int32 = 0
    @Published var sources: [HAL.Source] = []
    @Published var status = "Ready"
    @Published var active = false
    @Published var live = false
    @Published var message = ""
    @Published var hotkeyError = ""
    @Published var queued = 0
    @Published var inputText = ""
    @Published var outputText = ""
    @Published var keySaved = UserDefaults.standard.bool(forKey: "hasKey")
    @Published var secret = ""
    @Published var settings = false
    @Published var showingAudioInfo = false
    var configureKeys: (() -> Void)?
    var showPanel: (() -> Void)?
    var stateChanged: (() -> Void)?
    private let overlay = Subtitles()
    @Published private(set) var customizing = false
    var appearance: SubtitleAppearance {
        get { options.subtitleAppearance ?? SubtitleAppearance() }
        set {
            options.subtitleAppearance = newValue
            overlay.configure(newValue, editing: customizing)
        }
    }
    func customize(_ enabled: Bool) {
        guard enabled != customizing, !enabled || options.captions else { return }
        preview?.cancel(); preview = nil
        customizing = enabled
        if !enabled && inputText.isEmpty && outputText.isEmpty { overlay.hide() }
        overlay.configure(appearance, editing: enabled)
        if enabled && inputText.isEmpty && outputText.isEmpty { showSample() }
    }
    private func showSample() {
        overlay.show(source: options.style == .bilingual ? "Welcome to Dubly." : "",
                     translation: options.language == "hi" ? "Dubly में आपका स्वागत है।" : "Translated subtitles appear here.")
    }
    private var key = ""
    private var link: Connection?
    private var audio: AudioPath?
    private var ticker: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var preview: Task<Void, Never>?
    private var attempts = 0
    private var lastVoice = Date.distantPast, lastCaption = Date.distantPast
    private var firstPacket = true, awaitingTurn = false, duckGain = 1.0
    private var sourceID: UInt32 = 0
    private var liveSince = Date.distantPast
    init(preferences: UserDefaults? = .standard) {
        self.preferences = preferences
        options = preferences?.data(forKey:"options.v1").flatMap { try? JSONDecoder().decode(Options.self, from:$0) } ?? Options()
        settings = !keySaved
        overlay.configure(appearance, editing: false)
        overlay.onDrop = { [weak self] position, width in
            guard let self else { return }
            var updated = self.appearance
            updated.position = position
            if let width { updated.width = width }
            self.appearance = updated
            if self.preview != nil { self.schedulePreviewDismissal() }
        }
    }
    func refresh() {
        sources = HAL.sources()
        if source != 0, !sources.contains(where: { $0.id == source }) {
            sources.append(.init(id: source, name: "Unavailable · \(source)"))
        }
    }
    func pasteKey(from clipboard: NSPasteboard) {
        guard let text = clipboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty, !text.contains(where: { $0.isWhitespace }) else {
            message = "Copy just the API key, then click Paste."
            return
        }
        secret = text
        message = ""
    }

    func saveKey(_ value: String) {
        let clean = value.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !clean.isEmpty else { message = "Paste your Gemini API key."; return }
        do {
            try Vault.save(clean)
            UserDefaults.standard.set(true, forKey:"hasKey")
            keySaved = true; message = ""; settings = false
        } catch { message = error.localizedDescription }
    }
    func deleteKey() {
        do {
            stop()
            try Vault.remove()
            UserDefaults.standard.removeObject(forKey:"hasKey")
            keySaved = false; message = ""
        } catch { message = error.localizedDescription }
    }
    func toggle() {
        if active { stop(); return }
        do {
            guard let secret = try Vault.read(), !secret.isEmpty else {
                settings = true; message = "Save a Gemini API key first."; showPanel?(); return
            }
            sourceID = source == 0 ? 0 : HAL.object(for: source)
            if source != 0 && (sourceID == 0 || !HAL.sources().contains { $0.id == source }) {
                throw Issue("Play audio in the selected app, then refresh sources.")
            }
            clearText()
            key = secret; active = true; attempts = 0; message = ""
            connect()
        } catch { message = error.localizedDescription; showPanel?() }
    }
    func toggleCaptions() {
        setSubtitles(enabled: !options.captions, style: options.style)
    }
    func setSubtitles(enabled: Bool, style: SubtitleStyle) {
        guard enabled != options.captions || style != options.style else { return }
        customize(false)
        options.setSubtitles(enabled: enabled, style: style)
        clearText()
        if active { disconnect(); connect() }
    }
    func previewSubtitles() {
        guard !active, options.captions else { return }
        clearText()
        showSample()
        schedulePreviewDismissal()
    }
    private func schedulePreviewDismissal() {
        preview?.cancel()
        preview = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            guard let self else { return }
            if self.overlay.dragging {
                self.schedulePreviewDismissal()
                return
            }
            self.preview = nil
            self.overlay.hide()
        }
    }
    private func connect() {
        guard active else { return }
        if source != 0 && HAL.object(for: source) != sourceID { fail("The source closed. Select it again."); return }
        status = "Connecting…"; stateChanged?()
        let socket = Connection(key: key)
        link = socket
        socket.onFailure = { [weak self] reason, recover in
            if recover { self?.reconnect(reason) } else { self?.fail(reason) }
        }
        socket.onMessage = { [weak self] response in try self?.receive(response) }
        do { socket.open(try Gemini.setup(language: options.language, voice: options.voice, captions: options.captions, style: options.style)) }
        catch { fail("Cannot start translation."); return }
        ticker = Task { [weak self] in
            let start = Date()
            var ticks = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for:.milliseconds(50)) } catch { return }
                guard let self else { return }
                ticks += 1
                if !self.live && Date().timeIntervalSince(start) > 20 { self.reconnect("Gemini did not respond."); return }
                guard let audio = self.audio else { continue }
                if ticks % 10 == 0 {
                    if !audio.sourceExists(self.source) { self.fail("The selected process closed."); return }
                    if audio.changedDevice { self.reconnect("Sound output changed."); return }
                    if Date().timeIntervalSince(self.liveSince) > 30 { self.attempts = 0 }
                    if audio.dropped { self.reconnect("Audio buffer overflow."); return }
                    self.queued = audio.pendingMS
                }
                if audio.speaking { self.lastVoice = Date() }
                let target = self.options.originalGain(speaking: Date().timeIntervalSince(self.lastVoice) < 0.35)
                self.duckGain += (target - self.duckGain) * (target < self.duckGain ? 0.82 : 0.22)
                audio.levels(self.options.muted ? 0 : self.duckGain, self.options.translated)
                if !self.overlay.dragging && Date().timeIntervalSince(self.lastCaption) > 6 && (!self.inputText.isEmpty || !self.outputText.isEmpty) {
                    self.clearText()
                }
            }
        }
    }
    private func receive(_ response: Gemini.Response) throws {
        if let error = response.error {
            let code = error.code ?? 0
            if code >= 500 { reconnect("Gemini is unavailable.") }
            else { fail("Gemini error \(code). Check the key, language and quota.") }
            return
        }
        if response.goAway != nil { reconnect("Renewing session."); return }
        if response.setupComplete != nil && !live {
            let path = AudioPath()
            let model = Bundle.main.path(forResource:"gtcrn_simple", ofType:"onnx")
            if options.noise && model == nil { throw Issue("Noise reduction model missing.") }
            duckGain = options.originalGain(speaking: false)
            do {
                try path.start(pid: source, model: options.noise ? model : nil, dry: duckGain, wet: options.translated) { [weak self, weak path] result in
                    DispatchQueue.main.async {
                        guard let self, let path, self.audio === path else { return }
                        switch result {
                        case .success(let bytes): self.link?.feed(bytes)
                        case .failure(let error): self.fail(error.localizedDescription)
                        }
                    }
                }
            } catch { path.stop(); throw Issue(error.localizedDescription) }
            audio = path; liveSince = Date(); status = "Listening"; live = true; firstPacket = true; stateChanged?()
        }
        guard let content = response.serverContent, let audio else { return }
        for part in content.modelTurn?.parts ?? [] {
            guard let blob = part.inlineData, !blob.data.isEmpty else { continue }
            guard blob.mimeType.hasPrefix("audio/pcm"), !blob.mimeType.contains("rate=") || blob.mimeType.contains("rate=24000") else {
                throw Issue("Gemini returned an unsupported audio format.")
            }
            try audio.play(blob.data)
            if firstPacket { firstPacket = false; status = "Translating" }
        }
        if options.captions {
            if content.interrupted == true { clearText() }
            let a = options.style == .bilingual ? (content.inputTranscription?.text ?? "") : ""
            let b = content.outputTranscription?.text ?? ""
            if !a.isEmpty || !b.isEmpty {
                if awaitingTurn { inputText = ""; outputText = ""; awaitingTurn = false }
                inputText = String((inputText+a).suffix(170)); outputText = String((outputText+b).suffix(190))
                lastCaption = Date()
                overlay.show(source: inputText, translation: outputText)
            }
            if content.turnComplete == true { awaitingTurn = true }
        }
    }
    private func clearText() {
        preview?.cancel(); preview = nil
        inputText = ""; outputText = ""; awaitingTurn = false
        if customizing { showSample() } else { overlay.hide() }
    }
    private func disconnect() {
        ticker?.cancel(); retry?.cancel()
        audio?.stop(); audio = nil
        link?.close(); link = nil
        clearText(); live = false; queued = 0; lastVoice = .distantPast
        stateChanged?()
    }
    private func reconnect(_ reason: String) {
        disconnect()
        guard active, attempts < 6 else { fail(reason + " Start again when ready."); return }
        let wait = min(30, 1 << attempts)
        attempts += 1
        status = "Retry in \(wait)s"; message = reason
        retry = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(wait)) } catch { return }
            self?.message = ""; self?.connect()
        }
    }
    private func fail(_ reason: String) { stop(); message = reason; stateChanged?() }
    func stop() {
        customize(false)
        active = false; status = "Ready"; key = ""; message = ""
        disconnect()
    }
}
