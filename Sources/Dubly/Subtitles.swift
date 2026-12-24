import SwiftUI

struct SubtitlePosition: Codable, Equatable {
    let display: UInt32
    let x: Double
    let y: Double

    // Relative travel keeps the overlay inside the screen when lines wrap or the font changes.
    init(frame: CGRect, area: CGRect, display: UInt32) {
        self.display = display
        x = min(1, max(0, (frame.minX - area.minX) / max(1, area.width - frame.width)))
        y = min(1, max(0, (frame.minY - area.minY) / max(1, area.height - frame.height)))
    }

    func origin(size: CGSize, area: CGRect) -> CGPoint {
        CGPoint(x: area.minX + x * max(0, area.width - size.width),
                y: area.minY + y * max(0, area.height - size.height))
    }
}

struct SubtitleAppearance: Codable, Equatable {
    var fontSize = 22.0
    var opacity = 0.83
    var position: SubtitlePosition?
    // Nil keeps the original automatic width for existing installations.
    var width: CGFloat?

    func resolvedWidth(in area: CGRect) -> CGFloat {
        let available = max(1, area.width)
        return min(available, max(240, width ?? min(780, available - 24)))
    }
}

private extension NSScreen {
    var displayNumber: UInt32 {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

private let gripWidth: CGFloat = 16

private final class SubtitleHost<Content: View>: NSHostingView<Content> {
    private var hoverArea: NSTrackingArea?
    private let grips = [CALayer(), CALayer()]

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
        // Caption updates replace the host even when the pointer stays still.
        if let window {
            showGrips(bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)))
        }
    }

    override func mouseEntered(with event: NSEvent) { showGrips(true) }
    override func mouseExited(with event: NSEvent) { showGrips(false) }

    private func showGrips(_ hovering: Bool) {
        guard let panel = window as? SubtitlePanel else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for (grip, x) in zip(grips, [6, bounds.width - 10]) {
            grip.isHidden = !(hovering || panel.dragging || panel.editing)
            grip.backgroundColor = NSColor.systemMint.cgColor
            grip.cornerRadius = 2
            grip.frame = CGRect(x: x, y: bounds.midY - 13, width: 4, height: 26)
            if grip.superlayer == nil { layer?.addSublayer(grip) }
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard window?.ignoresMouseEvents == false else { return }
        addCursorRect(bounds.insetBy(dx: gripWidth, dy: 0), cursor: .openHand)
        for x in [bounds.minX, bounds.maxX - gripWidth] {
            addCursorRect(CGRect(x: x, y: 0, width: gripWidth, height: bounds.height), cursor: .resizeLeftRight)
        }
    }
}

@MainActor final class SubtitlePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private enum Drag {
        case move(CGPoint)
        case resize(left: Bool, start: CGRect, mouseX: CGFloat, display: NSScreen)
    }
    var editing = false
    private var drag: Drag?
    private var initialFrame = CGRect.zero
    var dragging: Bool { drag != nil }
    var onUnchanged: (() -> Void)?
    var onResize: ((CGRect, NSScreen) -> Void)?
    var onDrop: ((SubtitlePosition, CGFloat?) -> Void)?

    func beginDrag(at localPoint: CGPoint) {
        guard !ignoresMouseEvents else { return }
        initialFrame = frame
        let left = localPoint.x <= gripWidth
        if let screen, left || localPoint.x >= frame.width - gripWidth {
            drag = .resize(left: left, start: frame, mouseX: frame.minX + localPoint.x, display: screen)
        } else {
            drag = .move(localPoint)
        }
    }

    func moveDrag(to point: CGPoint) {
        switch drag {
        case .move(let anchor):
            setFrameOrigin(CGPoint(x: point.x - anchor.x, y: point.y - anchor.y))
        case .resize(let left, let start, let mouseX, let display):
            let area = display.visibleFrame
            let limit = left ? start.maxX - area.minX : area.maxX - start.minX
            let delta = (point.x - mouseX).rounded()
            let width = min(limit, max(240, start.width + (left ? -delta : delta)))
            guard width > 0, width != frame.width else { return }
            var next = start
            next.size.width = width
            if left { next.origin.x = start.maxX - width }
            onResize?(next, display)
        case nil: break
        }
    }

    func finishDrag(at point: CGPoint) {
        guard let action = drag else { return }
        drag = nil
        guard frame != initialFrame else {
            onUnchanged?()
            return
        }
        let destination: NSScreen?
        let width: CGFloat?
        switch action {
        case .move:
            destination = NSScreen.screens.first { $0.frame.contains(point) } ?? screen
            width = nil
        case .resize(_, _, _, let display):
            destination = display
            width = frame.width
        }
        if let destination {
            onDrop?(SubtitlePosition(frame: frame, area: destination.visibleFrame, display: destination.displayNumber), width)
        }
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            beginDrag(at: event.locationInWindow)
        case .leftMouseDragged:
            moveDrag(to: NSEvent.mouseLocation)
        case .leftMouseUp:
            finishDrag(at: NSEvent.mouseLocation)
        default:
            super.sendEvent(event)
        }
    }
}

@MainActor final class Subtitles {
    private var panel: SubtitlePanel?
    var dragging: Bool { panel?.dragging == true }
    private var source = "", translation = ""
    private var appearance = SubtitleAppearance()
    var onDrop: ((SubtitlePosition, CGFloat?) -> Void)?
    private(set) var editing = false

    init() {
        NotificationCenter.default.addObserver(self, selector: #selector(redraw),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func configure(_ appearance: SubtitleAppearance, editing: Bool) {
        self.appearance = appearance
        self.editing = editing
        redraw()
    }

    func show(source: String, translation: String) {
        self.source = source
        self.translation = translation
        redraw()
    }

    @objc private func redraw() {
        guard panel?.dragging != true, !source.isEmpty || !translation.isEmpty else { return }
        let preferred = NSScreen.screens.first { $0.displayNumber == appearance.position?.display }
        guard let screen = preferred ?? NSScreen.main else { return }
        render(on: screen, layout: appearance)
    }

    private func render(on screen: NSScreen, layout: SubtitleAppearance) {
        let area = screen.visibleFrame
        let width = layout.resolvedWidth(in: area)
        let p = panel ?? SubtitlePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                       backing: .buffered, defer: false)
        p.becomesKeyOnlyIfNeeded = true
        p.hidesOnDeactivate = false
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.isOpaque = false
        p.hasShadow = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = false
        p.editing = editing
        p.onUnchanged = { [weak self] in self?.redraw() }
        p.sharingType = .none
        // Reflow the subtitles immediately. Only persist the final width and position on mouse-up.
        p.onResize = { [weak self] frame, display in
            guard let self else { return }
            var draft = self.appearance
            draft.width = frame.width
            draft.position = SubtitlePosition(frame: frame, area: display.visibleFrame, display: display.displayNumber)
            self.render(on: display, layout: draft)
        }
        p.onDrop = { [weak self] position, width in self?.onDrop?(position, width) }
        let font = appearance.fontSize
        let content = SubtitleHost(rootView: VStack(spacing: 6) {
            if !source.isEmpty {
                Text(verbatim: source).font(.system(size: max(12, (font * 0.73).rounded())))
                    .foregroundStyle(.white.opacity(0.82)).lineLimit(2)
            }
            if !translation.isEmpty {
                Text(verbatim: translation).font(.system(size: font, weight: .medium))
                    .foregroundStyle(.white).lineLimit(3)
            }
        }
        .multilineTextAlignment(.center).truncationMode(.head)
        .shadow(color: .black.opacity(0.9), radius: 2, y: 1)
        .padding(16).frame(width: width)
        // Keep the entire box hit-testable even with a visually clear background.
        .background(.black.opacity(max(0.01, appearance.opacity)), in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            if editing {
                RoundedRectangle(cornerRadius: 16).strokeBorder(.mint, lineWidth: 2)
            }
        })
        content.wantsLayer = true
        p.contentView = content
        let size = CGSize(width: width, height: min(area.height, content.fittingSize.height))
        let bottom = CGPoint(x: area.midX - width/2, y: min(area.minY + 64, area.maxY - size.height))
        let origin = layout.position?.origin(size: size, area: area) ?? bottom
        p.setFrame(NSRect(origin: origin, size: size), display: true)
        if !p.isVisible { p.orderFrontRegardless() }
        panel = p
    }

    func hide() {
        source = ""; translation = ""
        panel?.orderOut(nil); panel = nil
    }
}
