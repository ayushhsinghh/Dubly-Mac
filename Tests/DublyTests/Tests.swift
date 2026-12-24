import Testing
import SwiftUI
import AVFoundation
import AudioBridge
@testable import Dubly

struct Tests {
    @Test @MainActor func testResizeBothEdgesAndRestoreWidth() throws {
        let app = NSApplication.shared
        let suite = "Dubly.Resize." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = Session(preferences: defaults)
        model.options.language = "en"
        model.appearance.fontSize = 36
        model.setSubtitles(enabled: true, style: .translated)
        let existing = Set(app.windows.map(ObjectIdentifier.init))
        model.previewSubtitles()
        #expect(!model.customizing)
        defer { model.stop() }
        let panel = try #require(app.windows.first {
            !existing.contains(ObjectIdentifier($0)) && $0.isVisible && $0 is SubtitlePanel
        } as? SubtitlePanel)
        let screen = try #require(panel.screen)
        let start = panel.frame
        func resize(left: Bool, delta: CGFloat) {
            let x = left ? 5 : panel.frame.width - 5
            let target = CGPoint(x: panel.frame.minX + x + delta, y: panel.frame.midY)
            panel.beginDrag(at: CGPoint(x: x, y: panel.frame.height/2))
            panel.moveDrag(to: target)
            panel.finishDrag(at: target)
        }
        resize(left: true, delta: 75)
        #expect(panel.frame.maxX == start.maxX)
        #expect(panel.frame.width == start.width - 75)
        let fixedLeft = panel.frame.minX
        resize(left: false, delta: -2000)
        #expect(panel.frame.width == 240)
        #expect(panel.frame.minX == fixedLeft)
        #expect(panel.frame.height > start.height)
        resize(left: false, delta: 2000)
        #expect(panel.frame.maxX == screen.visibleFrame.maxX)
        #expect(panel.frame.minX == fixedLeft)
        resize(left: true, delta: -2000)
        #expect(panel.frame.minX == screen.visibleFrame.minX)
        #expect(panel.frame.width == screen.visibleFrame.width)
        resize(left: true, delta: screen.visibleFrame.width - 420)
        #expect(panel.frame.width == 420)
        let restored = Session(preferences: defaults)
        #expect(restored.appearance.width == 420)
        #expect(restored.appearance.position == model.appearance.position)
        let savedPosition = model.appearance.position
        model.appearance.width = nil
        #expect(panel.frame.width == start.width)
        #expect(savedPosition == model.appearance.position)
    }

    @Test func testWidthMigrationAndDisplayLimits() throws {
        let old = Data(#"{"fontSize":29,"opacity":0.45}"#.utf8)
        var layout = try JSONDecoder().decode(SubtitleAppearance.self, from: old)
        #expect(layout.width == nil)
        #expect(layout.fontSize == 29 && layout.opacity == 0.45)
        let area = CGRect(x: -1200, y: 0, width: 1200, height: 720)
        #expect(layout.resolvedWidth(in: area) == 780)
        layout.width = 1600
        #expect(layout.resolvedWidth(in: area) == 1200)
        #expect(layout.width == 1600)
    }

    @Test func testSubtitleBoundsAcrossDisplays() {
        let area = CGRect(x: -1600, y: 50, width: 1600, height: 900)
        let frame = CGRect(x: -1850, y: 905, width: 780, height: 80)
        let position = SubtitlePosition(frame: frame, area: area, display: 45)
        #expect(position.x == 0 && position.y == 1)
        let size = CGSize(width: 680, height: 200)
        #expect(position.origin(size: size, area: area) == CGPoint(x: -1600, y: 750))
        let other = CGRect(x: 0, y: 0, width: 1280, height: 720)
        #expect(position.origin(size: size, area: other) == CGPoint(x: 0, y: 520))
    }

    @Test @MainActor func testSubtitleDragAndRestore() throws {
        let app = NSApplication.shared
        let area = try #require(NSScreen.main?.visibleFrame)
        let suite = "Dubly.Tests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = Session(preferences: defaults)
        model.setSubtitles(enabled: true, style: .translated)
        defer { model.stop() }
        let existing = Set(app.windows.map(ObjectIdentifier.init))
        model.customize(true)
        let overlay = try #require(app.windows.first {
            !existing.contains(ObjectIdentifier($0)) && $0.isVisible && $0 is SubtitlePanel
        } as? SubtitlePanel)
        #expect(!overlay.ignoresMouseEvents)
        let height = overlay.frame.height
        model.appearance.fontSize = 40
        model.appearance.opacity = 0
        #expect(overlay.frame.height > height)
        let cursor = CGPoint(x: area.minX + 60, y: area.minY + 230)
        overlay.beginDrag(at: CGPoint(x: 20, y: 30))
        overlay.moveDrag(to: cursor)
        overlay.finishDrag(at: cursor)
        #expect(abs(overlay.frame.minX - area.minX - 40) < 2)
        #expect(abs(overlay.frame.minY - area.minY - 200) < 2)
        let restored = Session(preferences: defaults)
        #expect(restored.appearance == model.appearance)
        #expect(restored.appearance.position != nil)
        #expect(restored.appearance.opacity == 0 && restored.appearance.fontSize == 40)
        model.customize(false)
        #expect(!overlay.isVisible)
        restored.previewSubtitles()
        defer { restored.stop() }
        let preview = try #require(app.windows.first { $0 is SubtitlePanel && $0.isVisible })
        #expect(!preview.ignoresMouseEvents)
        #expect(preview.frame == overlay.frame)
    }

    @Test func testAppearanceDefaultsForOldPreferences() throws {
        let original = try JSONEncoder().encode(Options())
        let restored = try JSONDecoder().decode(Options.self, from: original)
        #expect(restored.subtitleAppearance == nil)
        #expect(SubtitleAppearance().fontSize == 22)
        #expect(SubtitleAppearance().opacity == 0.83)
    }

    @Test func testSubtitlePreferencesAndUpgrade() throws {
        var options = Options()
        #expect(!options.captions)
        #expect(options.style == .translated)
        options.captions = true // Simulate a pre-picker bilingual preference.
        options.language = "fr"
        let restored = try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(options))
        #expect(restored.style == .bilingual)
        #expect(restored.language == "fr")
        options.setSubtitles(enabled: true, style: .translated)
        #expect(options.captions && options.style == .translated)
        options.setSubtitles(enabled: false, style: .bilingual)
        let off = try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(options))
        #expect(!off.captions && off.style == .bilingual)
    }

    @Test func testSubtitleTranscriptionRequests() throws {
        for style in [SubtitleStyle.translated, .bilingual] {
            for enabled in [true, false] {
                let json = try Gemini.setup(language: "hi", voice: "", captions: enabled, style: style)
                let obj = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
                let setup = try #require(obj["setup"] as? [String: Any])
                #expect((setup["outputAudioTranscription"] != nil) == enabled)
                #expect((setup["inputAudioTranscription"] != nil) == (enabled && style == .bilingual))
                let config = try #require(setup["generationConfig"] as? [String:Any])
                #expect(config["responseModalities"] as? [String] == ["AUDIO"])
            }
        }
    }

    @Test @MainActor func testKeyPaste() throws {
        _ = NSApplication.shared
        let menu = Delegate.editingMenu()
        let edit = try #require(menu.items.last?.submenu)
        let paste = try #require(edit.items.first { $0.keyEquivalent == "v" })
        #expect(paste.action == #selector(NSText.paste(_:)))
        #expect(paste.keyEquivalentModifierMask == .command)
        #expect(paste.target == nil)
        let model = Session(preferences: nil)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("  dummy-test-key\n", forType: .string)
        model.pasteKey(from: board)
        #expect(model.secret == "dummy-test-key")
        #expect(model.message.isEmpty)
        board.clearContents()
        model.pasteKey(from: board)
        #expect(model.secret == "dummy-test-key")
        #expect(!model.message.isEmpty)
    }

    @Test @MainActor func testPreviewMovesDirectlyAndHidesOnDisable() throws {
        let app = NSApplication.shared
        let model = Session(preferences: nil)
        let existing = Set(app.windows.map(ObjectIdentifier.init))
        model.setSubtitles(enabled: true, style: .translated)
        defer { model.stop() }
        model.previewSubtitles()
        let panel = try #require(app.windows.first {
            !existing.contains(ObjectIdentifier($0)) && $0.isVisible && $0 is SubtitlePanel
        } as? SubtitlePanel)
        #expect(!panel.ignoresMouseEvents)
        #expect(!model.customizing)
        let start = panel.frame
        let anchor = CGPoint(x: start.width/2, y: start.height/2)
        let target = CGPoint(x: start.midX, y: start.midY + 40)
        panel.beginDrag(at: anchor)
        panel.moveDrag(to: target)
        panel.finishDrag(at: target)
        #expect(abs(panel.frame.minY - start.minY - 40) < 2)
        #expect(model.appearance.position != nil)
        #expect(model.appearance.width == nil)
        panel.beginDrag(at: CGPoint(x: 3, y: 12))
        panel.finishDrag(at: target)
        #expect(model.appearance.width == nil)
        #expect(panel.level == .floating)
        #expect(panel.frame.height > 36)
        #expect(!model.active)
        model.toggleCaptions()
        #expect(!panel.isVisible)
    }

    @Test @MainActor func testIncomingCaptionsDuringDirectDrag() throws {
        let app = NSApplication.shared
        let existing = Set(app.windows.map(ObjectIdentifier.init))
        let subtitles = Subtitles()
        defer { subtitles.hide() }
        var appearance = SubtitleAppearance(opacity: 0, width: 300)
        subtitles.configure(appearance, editing: false)
        subtitles.onDrop = { [weak subtitles] position, _ in
            appearance.position = position
            subtitles?.configure(appearance, editing: false)
        }
        subtitles.show(source: "", translation: "Hello")
        let panel = try #require(app.windows.first {
            !existing.contains(ObjectIdentifier($0)) && $0.isVisible && $0 is SubtitlePanel
        } as? SubtitlePanel)
        #expect(!panel.editing && !panel.ignoresMouseEvents)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.canBecomeKey && !panel.canBecomeMain)
        let target = CGPoint(x: panel.frame.midX, y: panel.frame.minY + 95)
        panel.beginDrag(at: CGPoint(x: 150, y: 15))
        panel.moveDrag(to: target)
        let moved = panel.frame
        subtitles.show(source: "New source", translation: "A new translation arrives while dragging.")
        #expect(panel.frame == moved)
        #expect(subtitles.dragging)
        panel.finishDrag(at: target)
        #expect(!subtitles.dragging)
        #expect(panel.frame.height > moved.height)
        #expect(appearance.position != nil)
        #expect(panel.frame.width == 300)
    }

    @Test @MainActor func testControlsPreservePlayerFocus() throws {
        let app = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let model = Session(preferences: nil)
        model.settings = false
        let controls = ControlsPanel(model: model)
        defer { controls.dismiss() }
        let previous = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let key = app.keyWindow
        controls.present(at: CGRect(x: screen.frame.maxX - 30, y: screen.visibleFrame.maxY, width: 24, height: 22), on: screen)
        #expect(controls.styleMask.contains(.nonactivatingPanel))
        #expect(controls.becomesKeyOnlyIfNeeded)
        #expect(!controls.canBecomeKey && !controls.canBecomeMain)
        #expect(controls.frame.width == 365)
        #expect(controls.frame.height > 300)
        #expect(controls.frame.maxX <= screen.visibleFrame.maxX)
        #expect(app.keyWindow === key)
        #expect(NSWorkspace.shared.frontmostApplication?.processIdentifier == previous)
        model.settings = true
        #expect(controls.canBecomeKey)
        model.secret = "placeholder"
        controls.dismiss()
        #expect(model.secret.isEmpty && !controls.isVisible)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["DUBLY_TEST_CLIP"] != nil))
    @MainActor func testLocalVideoContinuesDuringPanelInteraction() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["DUBLY_TEST_CLIP"])
        let player = AVPlayer(url: URL(fileURLWithPath: path))
        player.isMuted = true
        defer { player.pause() }
        let screen = try #require(NSScreen.main)
        let model = Session(preferences: nil)
        model.settings = false
        let controls = ControlsPanel(model: model)
        let captions = Subtitles()
        defer { controls.dismiss(); captions.hide() }
        player.play()
        for _ in 0..<50 {
            if player.currentTime().seconds > 0 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let start = player.currentTime().seconds
        try #require(start > 0)
        let previous = NSWorkspace.shared.frontmostApplication?.processIdentifier
        controls.present(at: screen.visibleFrame, on: screen)
        captions.show(source: "", translation: "Offline playback check")
        let panel = try #require(NSApp.windows.compactMap { $0 as? SubtitlePanel }.first { $0.isVisible })
        let point = CGPoint(x: panel.frame.midX, y: panel.frame.midY + 10)
        panel.beginDrag(at: CGPoint(x: panel.frame.width/2, y: panel.frame.height/2))
        panel.moveDrag(to: point)
        panel.finishDrag(at: point)
        model.settings = true
        try await Task.sleep(for: .milliseconds(400))
        #expect(player.rate > 0)
        #expect(player.currentTime().seconds > start + 0.2)
        #expect(NSWorkspace.shared.frontmostApplication?.processIdentifier == previous)
    }

    @Test @MainActor func testOfflinePanelLayout() {
        _ = NSApplication.shared
        let model = Session(preferences: nil)
        for settings in [true,false] {
            if !settings { model.setSubtitles(enabled: true, style: .translated) }
            model.settings = settings
            let panel = NSHostingView(rootView:Panel(session:model))
            let size = panel.fittingSize
            print("Dubly panel settings=\(settings) size=\(size)")
            #expect(size.width == 365)
            #expect(size.height > 280 && size.height < 690)
        }
    }
    @Test func testOutputIdentificationWithoutCapture() {
        let engine = AVAudioEngine()
        _ = engine.outputNode
        #expect(HAL.output != 0)
        #expect(HAL.object(for:getpid()) != 0)
    }
    @Test func testInterleavedCapture() throws {
        let ring = try Ring(16,channels:2)
        let source = AVAudioFormat(commonFormat:.pcmFormatFloat32,sampleRate:48000,channels:2,interleaved:true)!
        let target = AVAudioFormat(standardFormatWithSampleRate:48000,channels:2)!
        let a = AVAudioPCMBuffer(pcmFormat:source,frameCapacity:8)!
        let b = AVAudioPCMBuffer(pcmFormat:target,frameCapacity:8)!
        a.frameLength = 8; b.frameLength = 8
        for i in 0..<16 { a.floatChannelData![0][i] = Float(i) }
        pipePush(ring.raw,a.audioBufferList)
        pipePull(ring.raw,b.mutableAudioBufferList,8)
        for i in 0..<8 {
            #expect(b.floatChannelData![0][i] == Float(2*i))
            #expect(b.floatChannelData![1][i] == Float(2*i+1))
        }
    }

    @Test func testLiveProtocol() throws {
        for voice in ["","Kore"] {
            let json = try Gemini.setup(language:"hi",voice:voice,captions:!voice.isEmpty)
            let obj = try #require(JSONSerialization.jsonObject(with:Data(json.utf8)) as? [String:Any])
            let setup = try #require(obj["setup"] as? [String:Any])
            #expect(setup["model"] as? String == "models/gemini-4-live-translate")
            let config = try #require(setup["generationConfig"] as? [String:Any])
            #expect(config["responseModalities"] as? [String] == ["AUDIO"])
            #expect((config["speechConfig"] == nil) == voice.isEmpty)
            #expect((setup["outputAudioTranscription"] == nil) == voice.isEmpty)
            #expect((config["translationConfig"] as? [String:Any])?["targetLanguageCode"] as? String == "hi")
        }
        let packet = try Gemini.packet(Data([0,1,2]))
        #expect(packet.contains("AAEC"))
        #expect(packet.contains("rate=16000"))
        let setup = try Gemini.decode(Data(#"{"setupComplete":{}}"#.utf8))
        #expect(setup.setupComplete != nil)
        let goAway = try Gemini.decode(Data(#"{"goAway":{"timeLeft":"12s"}}"#.utf8))
        #expect(goAway.goAway != nil)
        let response = try Gemini.decode(Data(#"{"serverContent":{"modelTurn":{"parts":[{"inlineData":{"mimeType":"audio/pcm;rate=24000","data":"AAEC"}}]},"outputTranscription":{"text":"Hello"}}}"#.utf8))
        #expect(response.serverContent?.modelTurn?.parts?.first?.inlineData?.data == Data([0,1,2]))
        #expect(response.serverContent?.outputTranscription?.text == "Hello")
    }

    // Render two real source nodes into memory. No output device is played or captured.
    @Test func testOfflineAudioEngine() throws {
        let engine = AVAudioEngine()
        let stereo = AVAudioFormat(standardFormatWithSampleRate:48000,channels:2)!
        let mono = AVAudioFormat(standardFormatWithSampleRate:24000,channels:1)!
        let original = try Ring(48000,channels:2), voice = try Ring(24000,channels:1)
        let a = original.node(stereo), b = voice.node(mono)
        engine.attach(a); engine.attach(b)
        engine.connect(a,to:engine.mainMixerNode,format:stereo)
        engine.connect(b,to:engine.mainMixerNode,format:mono)
        try engine.enableManualRenderingMode(.offline,format:stereo,maximumFrameCount:1024)
        try engine.start()
        defer { engine.stop() }
        let dry = AVAudioPCMBuffer(pcmFormat:stereo,frameCapacity:48000)!
        let wet = AVAudioPCMBuffer(pcmFormat:mono,frameCapacity:24000)!
        dry.frameLength = 48000; wet.frameLength = 24000
        for i in 0..<48000 {
            dry.floatChannelData![0][i] = 0.2
            dry.floatChannelData![1][i] = -0.2
        }
        for i in 0..<24000 { wet.floatChannelData![0][i] = 0.1 }
        pipePush(original.raw,dry.audioBufferList)
        pipePush(voice.raw,wet.audioBufferList)
        let result = AVAudioPCMBuffer(pcmFormat:stereo,frameCapacity:1024)!
        for _ in 0..<5 {
            let status = try engine.renderOffline(1024,to:result)
            #expect(status == .success)
        }
        let left = result.floatChannelData![0][500], right = result.floatChannelData![1][500]
        #expect(abs(left - right - 0.4) < 0.01)
        #expect(left + right > 0.1)
        b.volume = 0
        for _ in 0..<5 { _ = try engine.renderOffline(1024,to:result) }
        #expect(abs(result.floatChannelData![0][500] - 0.2) < 0.01)
        #expect(abs(result.floatChannelData![1][500] + 0.2) < 0.01)
    }

    @Test func testMixer() {
        var o = Options()
        #expect(o.originalGain(speaking:false) == o.original)
        #expect(o.originalGain(speaking:true) == o.original/4)
        o.duck = false
        #expect(o.originalGain(speaking:true) == o.original)
        o.muted = true
        #expect(o.originalGain(speaking:false) == 0)
    }

    @Test func testRingWrapAndSilence() throws {
        let ring = try Ring(11,channels:2)
        let format = AVAudioFormat(standardFormatWithSampleRate:48000,channels:2)!
        let a = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:8)!
        a.frameLength = 8
        for i in 0..<8 { a.floatChannelData![0][i] = Float(i); a.floatChannelData![1][i] = -Float(i) }
        let b = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:8)!
        b.frameLength = 8
        for _ in 0..<100 {
            pipePush(ring.raw,a.audioBufferList)
            pipePull(ring.raw,b.mutableAudioBufferList,8)
            for i in 0..<8 { #expect(b.floatChannelData![0][i] == Float(i)); #expect(b.floatChannelData![1][i] == -Float(i)) }
        }
        pipePull(ring.raw,b.mutableAudioBufferList,8)
        #expect(b.floatChannelData![1][7] == 0)
        #expect(pipeDrops(ring.raw) == 0)
        pipePush(ring.raw,a.audioBufferList); pipePush(ring.raw,a.audioBufferList)
        #expect(pipeDrops(ring.raw) == 8)
    }

    @Test func testConversionAndNoise() throws {
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let model = root.appendingPathComponent("Resources/gtcrn_simple.onnx").path
        for (rate,path) in [(44100.0,nil),(48000.0,nil),(48000.0,Optional(model))] {
            let encoder = try InputConverter(rate:rate,model:path)
            let length = Int(rate/50)
            let stereo = AVAudioPCMBuffer(pcmFormat:AVAudioFormat(standardFormatWithSampleRate:rate,channels:2)!,frameCapacity:UInt32(length))!
            stereo.frameLength = UInt32(length)
            var out = Data()
            let start = Date()
            for n in 0..<100 {
                for i in 0..<length {
                    let value = Float(0.3*sin(2*Double.pi*440*Double(i+n*length)/rate))
                    stereo.floatChannelData![0][i] = value
                    stereo.floatChannelData![1][i] = value
                }
                out.append(try encoder.encode(stereo))
            }
            let elapsed = Date().timeIntervalSince(start)
            print("Dubly benchmark rate=\(rate) GTCRN=\(path != nil) bytes=\(out.count) seconds=\(elapsed)")
            #expect((63000...64000).contains(out.count))
            #expect(out.contains { $0 != 0 })
            #expect(elapsed < 2)
            if path == nil {
                let samples = out.withUnsafeBytes { Array($0.bindMemory(to:Int16.self)) }
                let peak = samples.dropFirst(512).map { abs(Int($0)) }.max()!
                #expect((9700...10000).contains(peak))
            }
        }
    }
}
