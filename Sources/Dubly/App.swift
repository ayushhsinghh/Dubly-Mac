import SwiftUI
import Carbon.HIToolbox

@main
enum DublyApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = Delegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

private final class ControlsHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var needsPanelToBecomeKey: Bool { false }
}

// A transient NSPopover can take keyboard focus even without NSApp.activate.
@MainActor final class ControlsPanel: NSPanel {
    private let model: Session
    private var outsideClick: Any?
    private var anchor: CGRect = .zero
    private var available: CGRect = .zero

    override var canBecomeMain: Bool { false }
    override var canBecomeKey: Bool { model.settings && !model.customizing }

    init(model: Session) {
        self.model = model
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        becomesKeyOnlyIfNeeded = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        let host = ControlsHost(rootView: Panel(session: model)
            .environment(\.controlActiveState, .active)
            .fixedSize()
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { [weak self] size in
                self?.place(size)
            })
        host.sizingOptions = [.intrinsicContentSize]
        contentView = host
    }

    private func place(_ size: CGSize) {
        guard !available.isEmpty, size.width > 0, size.height > 0 else { return }
        let x = max(available.minX, min(anchor.midX - size.width / 2, available.maxX - size.width))
        let y = max(available.minY, min(anchor.minY, available.maxY) - size.height - 4)
        let next = CGRect(origin: CGPoint(x: x.rounded(), y: y.rounded()), size: size)
        if frame != next { setFrame(next, display: true) }
    }

    func present(at rect: CGRect, on screen: NSScreen) {
        anchor = rect
        available = screen.visibleFrame.insetBy(dx: 6, dy: 0)
        if let contentView { place(contentView.fittingSize) }
        orderFrontRegardless()
        if outsideClick == nil {
            outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                guard let self, !self.model.customizing else { return }
                self.dismiss()
            }
        }
    }

    override func cancelOperation(_ sender: Any?) { dismiss() }

    func dismiss() {
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        outsideClick = nil
        orderOut(nil)
        model.secret = ""
        model.showingAudioInfo = false
        model.customize(false)
    }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    private let model = Session()
    private var item: NSStatusItem!
    private lazy var popup = ControlsPanel(model: model)
    private var shortcuts: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    // An accessory app has no storyboard to install the standard text editing shortcuts.
    static func editingMenu() -> NSMenu {
        let menu = NSMenu()
        let appMenu = NSMenu(title: "Dubly")
        appMenu.addItem(withTitle: "Quit Dubly", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: "Dubly", action: nil, keyEquivalent: "").submenu = appMenu
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        return menu
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.editingMenu()
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        model.stateChanged = { [weak self] in self?.updateIcon() }
        model.showPanel = { [weak self] in self?.show() }
        model.configureKeys = { [weak self] in self?.register() }
        updateIcon()
        var type = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard status == noErr && key.signature == 0x4455424C else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<Delegate>.fromOpaque(context).takeUnretainedValue()
            let id = key.id
            Task { @MainActor in owner.run(id) }
            return noErr
        },1,&type,Unmanaged.passUnretained(self).toOpaque(),&handler)
        register()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector:#selector(sleeping),name:NSWorkspace.willSleepNotification,object:nil)
        if !model.keySaved || CommandLine.arguments.contains("--show") { DispatchQueue.main.async { self.show() } }
    }
    @objc private func sleeping() { model.stop() }
    private func register() {
        shortcuts.forEach { UnregisterEventHotKey($0) }
        shortcuts.removeAll()
        model.hotkeyError = ""
        guard model.options.shortcuts else { return }
        let mods = [cmdKey | optionKey, cmdKey | shiftKey, controlKey | optionKey]
        for (index,key) in [kVK_ANSI_T,kVK_ANSI_M,kVK_ANSI_S,kVK_UpArrow,kVK_DownArrow].enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature:0x4455424C,id:UInt32(index))
            if RegisterEventHotKey(UInt32(key),UInt32(mods[min(2,max(0,model.options.modifier))]),id,GetApplicationEventTarget(),0,&ref) == noErr, let ref {
                shortcuts.append(ref)
            } else { model.hotkeyError = "A shortcut is in use. Try another modifier." }
        }
    }
    private func run(_ id: UInt32) {
        switch id {
        case 0: model.toggle()
        case 1: model.options.muted.toggle()
        case 2: model.toggleCaptions()
        case 3: model.options.translated = min(1,model.options.translated+0.05)
        case 4: model.options.translated = max(0,model.options.translated-0.05)
        default: break
        }
    }
    private func updateIcon() {
        let image = NSImage(systemSymbolName:model.active ? "waveform.circle.fill" : "waveform", accessibilityDescription:"Dubly")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.title = model.active ? (model.live ? " Live" : " …") : ""
        item.button?.toolTip = "Dubly · "+model.status
    }
    @objc private func toggle() { if popup.isVisible { popup.dismiss() } else { show() } }
    private func show() {
        guard let button = item.button, let window = button.window, let screen = window.screen ?? NSScreen.main else { return }
        model.refresh()
        popup.present(at: window.convertToScreen(button.convert(button.bounds, to: nil)), on: screen)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool) -> Bool { show(); return true }
    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
        shortcuts.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }
}
