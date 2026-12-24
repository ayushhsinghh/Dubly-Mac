import SwiftUI

// Only explicit text editing should borrow keyboard focus from the player.
private final class KeyField: NSSecureTextField {
    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        super.mouseDown(with: event)
    }
}

private struct KeyInput: NSViewRepresentable {
    let placeholder: String
    @Binding var text: String

    final class Coordinator: NSObject, NSTextFieldDelegate {
        let text: Binding<String>
        init(_ text: Binding<String>) { self.text = text }
        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? KeyField else { return }
            text.wrappedValue = field.stringValue
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator($text) }
    func makeNSView(context: Context) -> KeyField {
        let field = KeyField()
        field.bezelStyle = .roundedBezel
        field.delegate = context.coordinator
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }
    func updateNSView(_ field: KeyField, context: Context) {
        field.placeholderString = placeholder
        if field.stringValue != text { field.stringValue = text }
    }
}

struct Panel: View {
    @ObservedObject var session: Session
    private let languages = "af ar az bn bg ca zh hr cs da nl en et fi fr de el gu he hi hu id it ja kn ko lv lt ms ml mr ne no fa pl pt pa ro ru sk sl es sw sv ta te th tr uk ur vi".components(separatedBy:" ")
    private let voices = ["Puck","Kore","Aoede","Charon","Fenrir","Leda","Zephyr","Orus"]
    private var accent: Color { Color(red:0.04, green:0.52, blue:0.48) }
    private var modifier: String { ["⌥⌘","⇧⌘","⌃⌥"][min(2,max(0,session.options.modifier))] }
    private func language(_ code:String) -> String { Locale.current.localizedString(forLanguageCode:code)?.capitalized ?? code }

    private func icon(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .help(Text(title))
    }

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:10) {
                Image(systemName:"waveform").font(.system(size:19, weight:.medium)).foregroundStyle(.white)
                    .frame(width:36,height:36).background(accent.gradient,in:RoundedRectangle(cornerRadius:11))
                VStack(alignment:.leading,spacing:2) {
                    Text("Dubly").font(.system(size:16,weight:.bold)).tracking(0.8)
                    Text(session.customizing ? "Subtitle appearance" : session.settings ? "Settings" : "Gemini 4 Live Translate").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing:5) {
                    Circle().fill(session.live ? .green : session.active ? .orange : .secondary).frame(width:7,height:7)
                    Text(session.status).font(.caption.weight(.medium))
                }
            }
            Divider()
            if session.customizing { subtitleControls }
            else if session.settings { settings }
            else { translate }
            if !session.message.isEmpty {
                Label(session.message,systemImage:"exclamationmark.triangle").foregroundStyle(.orange).font(.callout).fixedSize(horizontal:false, vertical:true)
            }
            Divider()
            HStack {
                if session.customizing {
                    Button("Done") { session.customize(false) }.fontWeight(.semibold)
                } else {
                    icon(session.settings ? "Translation" : "Settings", session.settings ? "chevron.left" : "gearshape") {
                        session.secret = ""
                        session.settings.toggle()
                        session.message = ""
                    }
                }
                if !session.settings && !session.customizing {
                    icon("Audio privacy and API charges", "info.circle") { session.showingAudioInfo.toggle() }
                        .popover(isPresented: $session.showingAudioInfo) {
                            Text(session.source == 0
                                 ? "Google receives all system audio except Dubly while translation is active. API charges may apply."
                                 : "Google receives audio from the selected app while translation is active. API charges may apply.")
                                .frame(width: 230, alignment: .leading).padding()
                        }
                }
                Spacer()
                if session.live { Text("\(session.queued) ms queued").font(.caption).monospacedDigit().foregroundStyle(.secondary) }
                Spacer()
                icon("Quit Dubly", "power") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
            }.buttonStyle(.plain).foregroundStyle(.secondary)
        }.padding(20).frame(width:365).tint(accent)
        .onDisappear { session.secret = "" }
    }

    @ViewBuilder private var subtitleControls: some View {
        VStack(spacing: 6) {
            HStack {
                Label("Font size", systemImage: "textformat.size")
                Spacer()
                Text("\(Int(session.appearance.fontSize)) pt").monospacedDigit()
            }
            Slider(value: $session.appearance.fontSize, in: 14...48, step: 1)
                .accessibilityLabel("Subtitle font size")
        }
        VStack(spacing: 6) {
            HStack {
                Label("Background opacity", systemImage: "circle.lefthalf.filled")
                Spacer()
                Text(session.appearance.opacity.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
            }
            Slider(value: $session.appearance.opacity, in: 0...1, step: 0.01)
                .accessibilityLabel("Subtitle background opacity")
        }
        HStack {
            icon("Reset position", "scope") { session.appearance.position = nil }
            icon("Reset width", "arrow.left.and.right") { session.appearance.width = nil }
            Spacer()
            Button("Restore defaults") { session.appearance = SubtitleAppearance() }
        }.controlSize(.small)
        if session.active {
            Button("Stop translation") { session.stop() }.tint(.red)
        }
    }

    @ViewBuilder private var translate: some View {
        Grid(alignment:.leading,horizontalSpacing:16,verticalSpacing:12) {
            GridRow {
                Label("Source", systemImage:"speaker.wave.2")
                HStack {
                    Picker("Source",selection:$session.source) {
                        Text("All system audio").tag(Int32(0))
                        ForEach(session.sources) { Text($0.name).tag($0.id) }
                    }.labelsHidden()
                    icon("Refresh audio sources", "arrow.clockwise") { session.refresh() }
                }
            }
            GridRow {
                Label("Language",systemImage:"globe")
                Picker("Language",selection:$session.options.language) {
                    ForEach(languages.sorted { language($0)<language($1) },id: \.self) { Text(language($0)).tag($0) }
                }.labelsHidden()
            }
            GridRow {
                Label("Voice",systemImage:"person.wave.2")
                Picker("Voice",selection:$session.options.voice) {
                    Text("Original speaker").tag("")
                    ForEach(voices,id: \.self) { Text($0).tag($0) }
                }.labelsHidden()
            }
        }.disabled(session.active)
        Divider()
        level("Translation", $session.options.translated, false)
        level("Original", $session.options.original, true)
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("Lower original volume")
                Spacer()
                Toggle("Lower original volume", isOn: $session.options.duck).labelsHidden()
            }
                .help("Lower original audio while the translation plays")
            HStack {
                Text("Noise reduction")
                Spacer()
                Toggle("Noise reduction", isOn: $session.options.noise).labelsHidden()
            }.disabled(session.active)
            HStack {
                Text("Floating subtitles")
                Spacer()
                if session.options.captions {
                    icon("Customize", "slider.horizontal.3") { session.customize(true) }
                    if !session.active {
                        icon("Preview", "eye") { session.previewSubtitles() }
                    }
                }
                Toggle("Floating subtitles", isOn: Binding(
                    get: { session.options.captions },
                    set: { session.setSubtitles(enabled: $0, style: session.options.style) }
                )).labelsHidden().help("Changing subtitle mode briefly reconnects active translation.")
            }
            if session.options.captions {
                Picker("Subtitle text", selection: Binding(
                    get: { session.options.style },
                    set: { session.setSubtitles(enabled: true, style: $0) }
                )) {
                    Text("Translation only").tag(SubtitleStyle.translated)
                    Text("Bilingual").tag(SubtitleStyle.bilingual)
                }.pickerStyle(.segmented).labelsHidden()
            }
        }.toggleStyle(.switch).controlSize(.small)
        Button { session.toggle() } label: {
            HStack {
                Image(systemName:session.active ? "stop.fill" : "play.fill")
                Text(session.active ? "Stop translation" : "Start translation").fontWeight(.semibold)
                Spacer()
                if session.options.shortcuts && session.hotkeyError.isEmpty { Text(modifier+"T").opacity(0.8) }
            }.padding(.horizontal,6).frame(height:26)
        }.buttonStyle(.borderedProminent).controlSize(.large).tint(session.active ? Color.red : accent)
    }
    private func level(_ title: String,_ value: Binding<Double>,_ original: Bool) -> some View {
        VStack(spacing:2) {
            HStack {
                Text(title).fontWeight(.medium)
                if original {
                    Button { session.options.muted.toggle() } label: {
                        Image(systemName:session.options.muted ? "speaker.slash.fill" : "speaker.wave.2")
                    }.buttonStyle(.plain).help("Mute or restore original audio")
                }
                Spacer()
                Text(original && session.options.muted ? "Muted" : value.wrappedValue.formatted(.percent.precision(.fractionLength(0))))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value:value,in:0...1).controlSize(.small).disabled(original && session.options.muted).accessibilityLabel(title)
        }
    }
    private func shortcut(_ title: String, _ key: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(modifier + key).monospaced().gridColumnAlignment(.trailing)
        }
    }

    @ViewBuilder private var settings: some View {
        Label("Gemini API key", systemImage: "key").font(.headline)
            .help("Stored in macOS Keychain")
        HStack {
            KeyInput(placeholder: session.keySaved ? "Enter a replacement key" : "Paste your API key", text: $session.secret)
                .frame(maxWidth: .infinity)
            icon("Paste", "doc.on.clipboard") { session.pasteKey(from: .general) }
        }
        HStack {
            Link(destination: URL(string:"https://aistudio.google.com/apikey")!) {
                Label("Get a key", systemImage: "arrow.up.right.square")
            }
            Spacer()
            if session.keySaved { Button("Remove",role:.destructive) { session.deleteKey() } }
            Button("Save key") { session.saveKey(session.secret); session.secret = "" }.buttonStyle(.borderedProminent).disabled(session.secret.isEmpty || session.active)
        }
        Divider()
        Toggle("Global shortcuts",isOn:$session.options.shortcuts).toggleStyle(.switch)
        if session.options.shortcuts {
            Picker("Modifier keys",selection:$session.options.modifier) {
                Text("⌥⌘").tag(0); Text("⇧⌘").tag(1); Text("⌃⌥").tag(2)
            }.pickerStyle(.segmented)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                shortcut("Start / stop", "T")
                shortcut("Mute original", "M")
                shortcut("Subtitles", "S")
                shortcut("Translation volume", "↑ ↓")
            }
            if !session.hotkeyError.isEmpty { Text(session.hotkeyError).foregroundStyle(.orange).font(.caption) }
        }
        if session.active { Button("Stop translation") { session.stop() } }
    }
}
