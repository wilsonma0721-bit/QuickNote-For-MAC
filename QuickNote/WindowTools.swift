import AppKit

final class WindowTools: NSObject {
    private let panel: FloatingPanel
    private let content: NoteContentView
    private let defaults: UserDefaults
    private let snap = "QuickNote.snap"
    private let hide = "QuickNote.hideAtEdge"
    private let follow = "QuickNote.followScreen"
    private var settle: DispatchWorkItem?
    private var hideWork: DispatchWorkItem?
    private var dragging = false
    private var handle: NSPanel?
    private var cover: NSImageView?
    var onHide: (() -> Void)?
    var onReveal: (() -> Void)?
    var isPrivate: Bool { cover != nil }
    var isDocked: Bool { handle != nil }

    init(_ panel: FloatingPanel, _ content: NoteContentView, defaults: UserDefaults = .standard) {
        self.panel = panel
        self.content = content
        self.defaults = defaults
        super.init()
        panel.tools = self
        content.makeWindowMenu = { [weak self] in self?.menu() ?? NSMenu() }
        if let container = panel.contentView as? EdgeResizeContainerView {
            container.pointerChanged = { [weak self] inside in
                if inside { self?.hideWork?.cancel() } else { self?.scheduleHide() }
            }
        }
    }

    func menu() -> NSMenu {
        let menu = NSMenu()
        menu.command(Tools.privacy + "    ⇧⌘P", checked: isPrivate) { [weak self] in self?.togglePrivacy() }
        menu.command(Tools.through, checked: panel.ignoresMouseEvents) { [weak self] in self?.toggleThrough() }
        menu.addItem(.separator())
        for (title, key) in [(Tools.snap, snap), (Tools.autoHide, hide), (Tools.follow, follow)] {
            menu.command(title, checked: defaults.bool(forKey: key)) { [weak self] in self?.toggle(key) }
        }
        return menu
    }

    private func toggle(_ key: String) {
        let enabled = !defaults.bool(forKey: key)
        defaults.set(enabled, forKey: key)
        if key == hide && enabled { defaults.set(true, forKey: snap) }
        if key == snap && !enabled { defaults.set(false, forKey: hide) }
        if !defaults.bool(forKey: hide), isDocked { reveal() }
        if defaults.bool(forKey: snap), key != follow, panel.isVisible { snapToEdge() }
    }

    func toggleThrough() {
        if !panel.isVisible { onReveal?() }
        panel.ignoresMouseEvents.toggle()
        if panel.ignoresMouseEvents {
            hideWork?.cancel()
            panel.makeFirstResponder(nil)
            panel.resignKey()
        } else {
            panel.makeKey()
            if !isPrivate { content.focusEditor() }
        }
    }

    @objc func togglePrivacy() {
        if let cover {
            content.isHidden = false
            cover.removeFromSuperview()
            self.cover = nil
            ClipboardHistory.shared.paused = false
            if !panel.ignoresMouseEvents && panel.isVisible { content.focusEditor() }
            return
        }
        guard let container = panel.contentView else { return }
        content.dismissHistory()
        QuickLookController.shared.closePreviewIfOpen(restoreFocus: false)
        panel.makeFirstResponder(nil)
        content.flushSave()
        ClipboardHistory.shared.paused = true
        // A low-resolution, softened still. The live text system is hidden and
        // does not receive input. No screen capture, pasteboard or disk access.
        let overlay = NSImageView(frame: container.bounds)
        overlay.autoresizingMask = [.width, .height]
        overlay.wantsLayer = true
        overlay.layer?.cornerRadius = 12
        overlay.layer?.masksToBounds = true
        overlay.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        overlay.imageScaling = .scaleAxesIndependently
        let size = NSSize(width: max(1, floor(content.bounds.width / 24)), height: max(1, floor(content.bounds.height / 24)))
        if let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
           let ctx = NSGraphicsContext(bitmapImageRep: bitmap), !content.bounds.isEmpty {
            ctx.cgContext.scaleBy(x: size.width / content.bounds.width, y: size.height / content.bounds.height)
            content.displayIgnoringOpacity(content.bounds, in: ctx)
            let image = NSImage(size: size)
            image.addRepresentation(bitmap)
            overlay.image = image
        }
        let reveal = NSButton(title: Tools.reveal, target: self, action: #selector(togglePrivacy))
        reveal.bezelStyle = .rounded
        reveal.sizeToFit()
        reveal.setFrameOrigin(NSPoint(x: (overlay.bounds.width - reveal.frame.width) / 2,
                                      y: (overlay.bounds.height - reveal.frame.height) / 2))
        reveal.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
        overlay.addSubview(reveal)
        container.addSubview(overlay)
        cover = overlay
        content.isHidden = true
    }

    static func snapped(_ frame: NSRect, in area: NSRect) -> NSRect {
        var f = frame
        if abs(f.minX - area.minX) <= 14 { f.origin.x = area.minX }
        else if abs(f.maxX - area.maxX) <= 14 { f.origin.x = area.maxX - f.width }
        if abs(f.minY - area.minY) <= 14 { f.origin.y = area.minY }
        else if abs(f.maxY - area.maxY) <= 14 { f.origin.y = area.maxY - f.height }
        return f
    }

    static func transferred(_ frame: NSRect, from old: NSRect, to area: NSRect) -> NSRect {
        var f = frame
        f.size.width = min(f.width, area.width)
        f.size.height = min(f.height, area.height)
        f.origin.x = max(area.minX, min(area.maxX - f.width, area.minX + frame.minX - old.minX))
        f.origin.y = max(area.minY, min(area.maxY - f.height, area.maxY - (old.maxY - frame.maxY) - f.height))
        return f
    }

    func prepareToShow() {
        removeHandle()
        panel.ignoresMouseEvents = false
        guard defaults.bool(forKey: follow), let old = panel.screen,
              let target = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }),
              target != old else { return }
        panel.setFrame(Self.transferred(panel.frame, from: old.visibleFrame, to: target.visibleFrame), display: false)
    }

    func beginTitleDrag() {
        dragging = defaults.bool(forKey: snap)
        moved()
    }

    func moved() {
        guard dragging else { return }
        settle?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if NSEvent.pressedMouseButtons & 1 != 0 { self.moved(); return }
            self.dragging = false
            self.snapToEdge()
        }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    private func snapToEdge() {
        guard let screen = panel.screen, panel.isVisible, defaults.bool(forKey: snap) else { return }
        let frame = Self.snapped(panel.frame, in: screen.visibleFrame)
        if frame != panel.frame { panel.setFrame(frame, display: true) }
        scheduleHide()
    }

    static func handleFrame(_ f: NSRect, in area: NSRect) -> NSRect? {
        if abs(f.minX - area.minX) < 1 || abs(f.maxX - area.maxX) < 1 {
            return NSRect(x: abs(f.minX - area.minX) < 1 ? area.minX : area.maxX - 6,
                          y: max(area.minY, min(f.midY - 40, area.maxY - 80)), width: 6, height: 80)
        }
        if abs(f.minY - area.minY) < 1 || abs(f.maxY - area.maxY) < 1 {
            return NSRect(x: max(area.minX, min(f.midX - 40, area.maxX - 80)),
                          y: abs(f.minY - area.minY) < 1 ? area.minY : area.maxY - 6, width: 80, height: 6)
        }
        return nil
    }

    func scheduleHide() {
        hideWork?.cancel()
        guard defaults.bool(forKey: hide), panel.isVisible else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.panel.frame.contains(NSEvent.mouseLocation),
                  !self.panel.ignoresMouseEvents, self.panel.isVisible,
                  !self.dragging, NSEvent.pressedMouseButtons == 0, NSApp.modalWindow == nil,
                  self.panel.attachedSheet == nil, !self.content.hasOpenHistory,
                  !QuickLookController.shared.isPreviewVisible, self.defaults.bool(forKey: self.hide),
                  let area = self.panel.screen?.visibleFrame,
                  let frame = Self.handleFrame(self.panel.frame, in: area) else { return }
            self.dock(at: frame)
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: work)
    }

    func dock(at frame: NSRect) {
        removeHandle()
        let grip = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        grip.level = .floating
        grip.collectionBehavior = panel.collectionBehavior
        grip.isOpaque = false
        grip.backgroundColor = .clear
        grip.hidesOnDeactivate = false
        let view = EdgeHandle(frame: NSRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.secondaryLabelColor.cgColor
        view.layer?.cornerRadius = 3
        view.onEnter = { [weak self] in self?.reveal() }
        grip.contentView = view
        onHide?()
        handle = grip
        grip.orderFrontRegardless()
    }

    func reveal() {
        removeHandle()
        onReveal?()
    }

    func removeHandle() {
        handle?.orderOut(nil)
        handle = nil
    }
}

private final class EdgeHandle: NSView {
    var onEnter: (() -> Void)?
    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseDown(with event: NSEvent) { onEnter?() }
}
