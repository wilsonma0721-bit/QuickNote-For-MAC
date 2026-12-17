//
//  FloatingPanel.swift
//  QuickNote
//
//  自由懸浮面板（精簡版）：
//  ・無邊框，四邊和四角由 EdgeResizeContainerView 處理縮放
//  ・移動：TitleBarDragView.mouseDown → window.performDrag(with:)，
//    交由 WindowServer 原生處理（全螢幕 2D、跨多螢幕、順滑跟手）
//  ・不再有右緣吸附、自訂縮放條、手寫座標運算
//

import AppKit
import Carbon.HIToolbox   // kVK_Return 等硬體鍵碼

final class FloatingPanel: NSPanel {

    weak var tools: WindowTools?
    static let minimumSize = NSSize(width: 280, height: 320)
    static let initialSize = NSSize(width: 360, height: 480)
    private var frameBeforeFill: NSRect?

    init(contentRect: NSRect) {
        // 不含 .resizable：原生邊框縮放會截胡事件並與 Auto Layout 打架，
        // 八方向縮放 100% 由 EdgeResizeContainerView 統一接管
        super.init(contentRect: contentRect,
                   styleMask: [.borderless,
                               .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)

        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        isOpaque = false
        // A completely transparent rounded cutout can pass the click to a window below.
        // Keep a nearly invisible backing under the corners as well as the content.
        backgroundColor = NSColor(white: 0.5, alpha: 0.015)
        hasShadow = true
        isMovable = true
        isMovableByWindowBackground = false   // 只允許標題列拖曳，防選字/拖檔誤移
        hidesOnDeactivate = false

        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = false        // 點任何區域立即成為 Key
        acceptsMouseMovedEvents = true        // 未聚焦也派送 mouseMoved → 邊緣游標即時切換
        animationBehavior = .none

        minSize = Self.minimumSize
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// 八方向縮放結束（mouseUp）回呼：控制器立即持久化 frame
    var onEdgeResizeEnded: (() -> Void)?

    // MARK: - Cmd+= / Cmd+- / Cmd+0 縮放、Cmd+V 智慧貼上

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // 只取四個核心修飾鍵，Caps Lock / Fn / 輸入法旗標不會干擾比對
        let coreMods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if tools?.isPrivate == true {
            if coreMods == [.command, .shift] && event.keyCode == kVK_ANSI_P { tools?.togglePrivacy() }
            return coreMods.contains(.command) && event.keyCode != kVK_ANSI_Q
        }
        // 焦點在查找條或任何行內輸入框（如工作區原地重命名 field editor）→ 放行給文字編輯
        if focusIsInActiveFieldEditor() {
            return super.performKeyEquivalent(with: event)
        }
        // LSUIElement + nonactivatingPanel：NSApp 未激活時主選單 key equivalent
        // 不可靠 → 以硬體 keyCode + coreMods 直接派發給 NoteContentView
        if dispatchPanelAction(for: event, flags: coreMods) {
            return true
        }
        // ⌘= / ⌘- / ⌘0：硬體 keyCode 精準比對（含小鍵盤）
        let key = Int(event.keyCode)
        if coreMods == .command || coreMods == [.command, .shift] {
            if key == kVK_ANSI_Equal || key == kVK_ANSI_KeypadPlus {
                scalePanel(by: 1.15)
                return true
            }
            if key == kVK_ANSI_Minus || key == kVK_ANSI_KeypadMinus {
                scalePanel(by: 1 / 1.15)
                return true
            }
        }
        if coreMods == .command {
            if key == kVK_ANSI_0 || key == kVK_ANSI_Keypad0 {
                resetPanelSize()
                return true
            }
            if isFocusInFileShelf() {
                // 列表焦點：硬體鍵碼直接派發，不依賴主選單與字元
                switch key {
                case kVK_ANSI_C:
                    noteContentView()?.copySelectedShelfFiles()
                    return true
                case kVK_ANSI_V:
                    _ = FileShelfStore.shared.addFromPasteboard(.general, ignoringText: true)
                    return true
                case kVK_ANSI_A:
                    noteContentView()?.selectAllShelfFiles()
                    return true
                default:
                    break
                }
            } else if key == kVK_ANSI_V {
                // 剪貼板是檔案/PDF/圖片 → 收進工作區；純文字 → 放行貼進編輯器
                if FileShelfStore.shared.addFromPasteboard(.general, ignoringText: false) {
                    noteContentView()?.keepShelfOpen()
                    return true
                }
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    /// 第一響應者是否位於 FileShelfView（已排除 field editor，不會誤攔重命名輸入）
    private func isFocusInFileShelf() -> Bool {
        var cur = firstResponder as? NSView
        while let c = cur {
            if c is FileShelfView { return true }
            cur = c.superview
        }
        return false
    }

    /// 硬體層派發：查找 / 匯出 PDF / 匯出 Markdown（⌘↩）
    /// 錄製快捷鍵期間（設定窗為 key window）不攔截，讓錄製監聽先拿到事件
    private func dispatchPanelAction(for event: NSEvent,
                                     flags: NSEvent.ModifierFlags) -> Bool {
        // 設定窗錄製中面板非 key window → 自然放行給錄製監聽
        guard isKeyWindow else { return false }
        let carbon = HotKeyCombo.carbonModifiers(from: flags)
        let code = UInt32(event.keyCode)
        func matches(_ c: HotKeyCombo) -> Bool {
            c.keyCode == code && c.carbonModifiers == carbon
        }
        guard let content = noteContentView() else { return false }
        if matches(HotKeyCombo.loadFind()) {
            content.openFind()
            return true
        }
        if matches(HotKeyCombo.loadExportPDF()) {
            content.exportPDF()
            return true
        }
        // LaTeX 公式切換：WKWebView 持有焦點時 performKeyEquivalent 仍先於
        // web 內容收到事件 → 渲染態再按同一快捷鍵必能切回源碼
        if matches(HotKeyCombo.loadToggleLatex()) {
            content.toggleLatexRender()
            return true
        }
        if matches(HotKeyCombo.loadExportMD()) {
            content.exportMarkdown()
            return true
        }
        if flags == [.command, .shift] && code == kVK_ANSI_P, let tools {
            tools.togglePrivacy()
            return true
        }
        if flags == .command && code == kVK_ANSI_T { content.addTab(); return true }
        if flags == [.command, .shift] && code == kVK_ANSI_T { content.reopenTab(); return true }
        if code == kVK_Tab && (flags == .control || flags == [.control, .shift]) {
            content.stepTab(flags.contains(.shift) ? -1 : 1)
            return true
        }
        return false
    }

    // 響應鏈兜底：firstResponder 停在本面板（拖曳標題列/分隔線後）時，
    // 主選單 target=nil 的查找/匯出/LaTeX 動作由此轉發給內容視圖
    @objc func openFind() { noteContentView()?.openFind() }
    @objc func exportPDF() { noteContentView()?.exportPDF() }
    @objc func exportMarkdown() { noteContentView()?.exportMarkdown() }
    @objc func toggleLatexRender() { noteContentView()?.toggleLatexRender() }

    /// 在 contentView 樹中定位 NoteContentView（contentView 是 EdgeResizeContainerView）
    private func noteContentView() -> NoteContentView? {
        func find(_ v: NSView?) -> NoteContentView? {
            if let n = v as? NoteContentView { return n }
            for s in v?.subviews ?? [] { if let r = find(s) { return r } }
            return nil
        }
        return find(contentView)
    }

    /// 目前第一響應者是否位於查找條或任何 NSTextField 的行內編輯器（含工作區重命名）
    private func focusIsInActiveFieldEditor() -> Bool {
        if let editor = firstResponder as? NSTextView, editor.isFieldEditor {
            return true
        }
        var cur = firstResponder as? NSView
        while let c = cur {
            if c is FindBarView { return true }
            cur = c.superview
        }
        return false
    }

    /// 縮放/重設後確保標題列不頂出螢幕、主體仍在有效區域內
    private func clampToScreen(_ f: NSRect) -> NSRect {
        guard let vf = (screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return f }
        var r = f
        r.size.width = min(r.width, vf.width)
        r.size.height = min(r.height, vf.height)
        r.origin.x = min(max(r.minX, vf.minX), vf.maxX - r.width)
        r.origin.y = min(max(r.minY, vf.minY), vf.maxY - r.height)
        return r
    }

    private func scalePanel(by factor: CGFloat) {
        resizeCentered(NSSize(width: max(frame.width * factor, minSize.width),
                              height: max(frame.height * factor, minSize.height)))
    }

    private func resetPanelSize() { resizeCentered(Self.initialSize) }

    private func resizeCentered(_ size: NSSize) {
        let origin = NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2)
        setFrame(clampToScreen(NSRect(origin: origin, size: size)), display: true)
    }

    func toggleFill() {
        guard let target = (screen ?? NSScreen.main)?.visibleFrame else { return }
        if frame.equalTo(target) {
            if let previous = frameBeforeFill {
                setFrame(clampToScreen(previous), display: true)
            } else {
                resetPanelSize()
            }
            frameBeforeFill = nil
        } else {
            frameBeforeFill = frame
            setFrame(target, display: true)
        }
        onEdgeResizeEnded?()
    }
}

// MARK: - 八方向縮放

/// 邊/角方向組合：兩個方向同時成立即為邊角
struct ResizeEdges: OptionSet {
    let rawValue: Int
    static let top    = ResizeEdges(rawValue: 1 << 0)
    static let bottom = ResizeEdges(rawValue: 1 << 1)
    static let left   = ResizeEdges(rawValue: 1 << 2)
    static let right  = ResizeEdges(rawValue: 1 << 3)
}

/// 包住 NoteContentView 的縮放容器：
/// ・NSTrackingArea（activeAlways + mouseMoved + cursorUpdate + inVisibleRect）
///   覆蓋全視圖 → 視窗未聚焦時懸停邊角也能即時換游標
/// ・mouseDown 命中邊/角熱區即攔截（acceptsFirstMouse = true，第一下就縮放）
/// ・拖曳全程螢幕全域座標，對角邊緣固定錨點 + clamp → 撞最小尺寸不漂移
final class EdgeResizeContainerView: NSView {

    private static let edgeWidth: CGFloat = 8
    static let cornerSize: CGFloat = 24
    static let controlInset = cornerSize + 2
    private var hoverArea: NSTrackingArea?

    private var activeEdges: ResizeEdges = []
    private var resizing = false
    private var startMouseLocation: NSPoint = .zero
    private var startFrame: NSRect = .zero

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    /// 邊/角熱區內的點擊一律由容器自己接管（否則會先落到內層子視圖，
    /// 例如編輯器或列表，導致邊緣無法縮放）
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if !edges(at: local).isEmpty {
            return self
        }
        return super.hitTest(point)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard hoverArea == nil else { return }
        // inVisibleRect follows live resize. Replacing the tracking area on every
        // frame can lose its enter event on a non-activating panel.
        let area = NSTrackingArea(rect: .zero,
                                  options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited,
                                            .cursorUpdate, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    var pointerChanged: ((Bool) -> Void)?
    override func mouseEntered(with event: NSEvent) {
        pointerChanged?(true)
        updateResizeCursor(event)
    }

    /// 從縮放邊直接移出視窗：復位邊緣狀態與游標（縮放拖曳中不干預）
    override func mouseExited(with event: NSEvent) {
        pointerChanged?(false)
        if !resizing && wasOnEdge {
            wasOnEdge = false
            NSCursor.arrow.set()
        }
        super.mouseExited(with: event)
    }

    // Use the same inclusive geometry for hover, mouse down and hit testing.
    // NSRect.contains omits the top and right boundary in an unflipped view.
    func edges(at point: NSPoint) -> ResizeEdges {
        let x = point.x - bounds.minX, y = point.y - bounds.minY
        let right = bounds.width - x, top = bounds.height - y
        let dx = min(x, right), dy = min(y, top)
        guard dx >= 0, dy >= 0 else { return [] }
        let horizontal: ResizeEdges = x < right ? .left : .right
        let vertical: ResizeEdges = y < top ? .bottom : .top
        if max(dx, dy) <= Self.cornerSize { return [horizontal, vertical] }
        if dx <= Self.edgeWidth { return horizontal }
        if dy <= Self.edgeWidth { return vertical }
        return []
    }

    private var wasOnEdge = false

    @discardableResult
    private func updateResizeCursor(_ event: NSEvent) -> Bool {
        let edges = resizing ? activeEdges : edges(at: convert(event.locationInWindow, from: nil))
        guard !edges.isEmpty else {
            if wasOnEdge { NSCursor.arrow.set() }
            wasOnEdge = false
            return false
        }
        cursor(for: edges).set()
        wasOnEdge = true
        return true
    }

    override func mouseMoved(with event: NSEvent) {
        if !updateResizeCursor(event) { super.mouseMoved(with: event) }
    }

    override func cursorUpdate(with event: NSEvent) {
        if !updateResizeCursor(event) { super.cursorUpdate(with: event) }
    }

    private func cursor(for e: ResizeEdges) -> NSCursor {
        switch e {
        case [.left], [.right]:
            return .resizeLeftRight
        case [.top], [.bottom]:
            return .resizeUpDown
        case [.top, .left], [.bottom, .right]:
            return Self.diagonalCursor(topLeftToBottomRight: true)
        case [.top, .right], [.bottom, .left]:
            return Self.diagonalCursor(topLeftToBottomRight: false)
        default:
            return .arrow
        }
    }

    /// 對角線游標：macOS 15+ 用系統原生；13–14 自繪清晰雙向箭頭
    private static func diagonalCursor(topLeftToBottomRight: Bool) -> NSCursor {
        if #available(macOS 15.0, *) {
            return NSCursor.frameResize(position: topLeftToBottomRight ? .topLeft : .topRight,
                                        directions: .all)
        }
        return cachedDiagonalCursor(topLeftToBottomRight: topLeftToBottomRight)
    }

    private static var cursorCache: [Bool: NSCursor] = [:]

    private static func cachedDiagonalCursor(topLeftToBottomRight: Bool) -> NSCursor {
        if let c = cursorCache[topLeftToBottomRight] { return c }
        let size: CGFloat = 20
        // drawingHandler 版本自動適配 Retina 2x（lockFocus 已废弃且低解析度）
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
        NSColor.white.setStroke()
        NSColor.black.setFill()

        // 對角主軸（影像座標 Y 向上）：
        // 左上↔右下 = (低X,高Y)↔(高X,低Y)；右上↔左下 = (高X,高Y)↔(低X,低Y)
        let a = topLeftToBottomRight ? NSPoint(x: 4, y: 16) : NSPoint(x: 16, y: 16)
        let b = topLeftToBottomRight ? NSPoint(x: 16, y: 4) : NSPoint(x: 4, y: 4)

        // 黑色描邊底 + 白色主線（任何背景都清晰）
        for (color, width) in [(NSColor.black, CGFloat(4.5)), (NSColor.white, CGFloat(2.2))] {
            color.setStroke()
            let line = NSBezierPath()
            line.lineWidth = width
            line.lineCapStyle = .round
            line.move(to: a); line.line(to: b)
            line.stroke()
            // 兩端箭頭（V 形）
            for (tip, dir) in [(b, CGFloat(1)), (a, CGFloat(-1))] {
                let angle: CGFloat = topLeftToBottomRight ? -.pi / 4 : .pi / 4
                let dx = cos(angle) * dir, dy = sin(angle) * dir
                let arrow = NSBezierPath()
                arrow.lineWidth = width
                arrow.lineCapStyle = .round
                arrow.lineJoinStyle = .round
                let wing: CGFloat = 5
                let p1 = NSPoint(x: tip.x - dx * wing - dy * wing * 0.55,
                                 y: tip.y - dy * wing + dx * wing * 0.55)
                let p2 = NSPoint(x: tip.x - dx * wing + dy * wing * 0.55,
                                 y: tip.y - dy * wing - dx * wing * 0.55)
                arrow.move(to: p1); arrow.line(to: tip); arrow.line(to: p2)
                arrow.stroke()
            }
        }
        return true
        }
        let cursor = NSCursor(image: img, hotSpot: NSPoint(x: size / 2, y: size / 2))
        cursorCache[topLeftToBottomRight] = cursor
        return cursor
    }

    // MARK: 拖曳縮放（全域座標 + 對角錨點 + clamp）

    override func mouseDown(with event: NSEvent) {
        let e = edges(at: convert(event.locationInWindow, from: nil))
        guard !e.isEmpty, let panel = window as? FloatingPanel else {
            super.mouseDown(with: event)
            return
        }
        activeEdges = e
        // Use the event timestamp's position, including a fast first drag.
        startMouseLocation = panel.convertPoint(toScreen: event.locationInWindow)
        startFrame = panel.frame
        resizing = true
        panel.makeKey()
        updateResizeCursor(event)
        // 完整攔截：不進標題列拖曳、不進子視圖
    }

    override func mouseDragged(with event: NSEvent) {
        guard resizing, let panel = window as? FloatingPanel else {
            super.mouseDragged(with: event)
            return
        }
        let current = panel.convertPoint(toScreen: event.locationInWindow)
        let dx = current.x - startMouseLocation.x
        let dy = current.y - startMouseLocation.y

        // 夾緊後再計算起點，保持對側邊緣不動。
        let limit = panel.screen?.visibleFrame.size ?? panel.maxSize
        var newFrame = startFrame
        let left = activeEdges.contains(.left)
        let bottom = activeEdges.contains(.bottom)
        if left || activeEdges.contains(.right) {
            let width = startFrame.width + (left ? -dx : dx)
            newFrame.size.width = min(max(width, panel.minSize.width), max(limit.width, startFrame.width))
            if left { newFrame.origin.x = startFrame.maxX - newFrame.width }
        }
        if bottom || activeEdges.contains(.top) {
            let height = startFrame.height + (bottom ? -dy : dy)
            newFrame.size.height = min(max(height, panel.minSize.height), max(limit.height, startFrame.height))
            if bottom { newFrame.origin.y = startFrame.maxY - newFrame.height }
        }

        panel.setFrame(newFrame, display: true, animate: false)
        // windowDidResize → 控制器觸發 layoutDidChange（分割高度即時夾緊）
    }

    override func mouseUp(with event: NSEvent) {
        guard resizing, let panel = window as? FloatingPanel else {
            super.mouseUp(with: event)
            return
        }
        resizing = false
        activeEdges = []
        updateResizeCursor(event)
        panel.onEdgeResizeEnded?()   // 立即持久化 QuickNote.panelFrame
    }
}

// MARK: - 標題列空白處：原生視窗拖曳（無任何手寫座標）

final class TitleBarDragView: NSView {

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        if event.clickCount == 2, let panel = window as? FloatingPanel {
            panel.toggleFill()
            return
        }
        // WindowServer 原生拖曳：全螢幕任意 2D、跨螢幕、系統級跟手
        (window as? FloatingPanel)?.tools?.beginTitleDrag()
        window?.performDrag(with: event)
    }
}

// MARK: - 筆記區 ↔ 工作區：可上下拖曳分隔線
//
//  1pt 細線 + 中央握把，8pt 熱區；全程全域座標（滑鼠不動視窗，無回饋震盪）。
//  最小高度保護由內容視圖的夾緊函式統一負責。

final class SplitDividerView: NSView {

    var onToggle: (() -> Void)?
    var onHeightChanged: ((CGFloat) -> Void)?
    var onDragEnded: ((CGFloat) -> Void)?
    var currentHeight: (() -> CGFloat)?
    var maxHeight: (() -> CGFloat)?

    private let line = NSBox()
    private let grip = NSView()

    private var dragging = false
    private var startMouseY: CGFloat = 0
    private var startHeight: CGFloat = 0

    static let hotZoneHeight: CGFloat = 8
    static let minShelfHeight: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true

        line.boxType = .separator
        addSubview(line)

        grip.wantsLayer = true
        grip.layer?.cornerRadius = 1.5
        addSubview(grip)
        refreshGripColor(hovered: false)
    }

    /// 語義色：深淺色模式都清晰；cgColor 須在當前外觀下解析
    private var isGripHovered = false

    private func refreshGripColor(hovered: Bool) {
        isGripHovered = hovered
        effectiveAppearance.performAsCurrentDrawingAppearance {
            self.grip.layer?.backgroundColor = NSColor.labelColor
                .withAlphaComponent(hovered ? 0.55 : 0.25).cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshGripColor(hovered: isGripHovered)   // 保留懸停狀態刷新
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { refreshGripColor(hovered: false) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        line.frame = NSRect(x: 4, y: (bounds.height - 1) / 2,
                            width: bounds.width - 8, height: 1)
        grip.frame = NSRect(x: (bounds.width - 36) / 2,
                            y: (bounds.height - 3) / 2,
                            width: 36, height: 3)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    // 線條和握把只負責繪製，整個熱區都由分隔線接收拖曳。
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeUpDown)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited,
                                                 .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        refreshGripColor(hovered: true)
    }

    override func mouseExited(with event: NSEvent) {
        refreshGripColor(hovered: false)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onToggle?(); return }
        guard let h = currentHeight?() else { return }
        startMouseY = NSEvent.mouseLocation.y
        startHeight = h
        dragging = true
        window?.makeKey()
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragging else { return }
        // 螢幕 Y 向上為正：分隔線往上拖 → 工作區變大
        let deltaY = NSEvent.mouseLocation.y - startMouseY
        let proposed = startHeight + deltaY
        let upper = maxHeight?() ?? 400
        onHeightChanged?(min(max(proposed, Self.minShelfHeight), upper))
    }

    override func mouseUp(with event: NSEvent) {
        guard dragging else { return }
        dragging = false
        if let h = currentHeight?() { onDragEnded?(h) }
    }
}
