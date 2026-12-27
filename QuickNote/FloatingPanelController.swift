//
//  FloatingPanelController.swift
//  QuickNote
//
//  自由懸浮面板控制器（精簡版）：
//  ・全域快捷鍵、選單列及可選的貼邊顯示
//  ・完整 frame 持久化（單一鍵 QuickNote.panelFrame，NSStringFromRect）
//  ・啟動恢復與螢幕參數變更時做安全校正，防視窗消失在螢幕外；
//    拖曳過程不鎖單螢幕，允許跨螢幕自由移動
//

import AppKit

final class FloatingPanelController: NSObject, NoteContentViewDelegate {

    private enum DefaultsKey {
        static let panelFrame = "QuickNote.panelFrame"
        // 舊版三鍵（僅用於一次性遷移）
        static let legacyWidth = "QuickNote.panelWidth"
        static let legacyHeight = "QuickNote.panelHeight"
        static let legacyTop = "QuickNote.panelTop"
    }


    private let panel: FloatingPanel
    private(set) lazy var windowTools = WindowTools(panel, contentView)
    let contentView: NoteContentView

    private var saveFrameWorkItem: DispatchWorkItem?
    private var screenObserver: NSObjectProtocol?

    var isPanelVisible: Bool { panel.isVisible }

    // MARK: - 初始化

    override init() {
        let frame = Self.restoredFrame()
        panel = FloatingPanel(contentRect: frame)
        contentView = NoteContentView(library: NoteLibrary(primary: .shared))
        super.init()

        contentView.delegate = self

        // 八方向縮放容器包住內容視圖
        let container = EdgeResizeContainerView(frame: NSRect(origin: .zero, size: frame.size))
        // 純 Auto Layout 掛載（不再混用 autoresizingMask）：setFrame 後四邊約束
        // 跟隨容器，無任何約束把寬度拉回原值
        contentView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(contentView)
        NSLayoutConstraint.activate([
            contentView.topAnchor.constraint(equalTo: container.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            contentView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        panel.contentView = container
        panel.contentMinSize = FloatingPanel.minimumSize

        // 邊角縮放結束 → 立即持久化完整 frame
        panel.onEdgeResizeEnded = { [weak self] in
            self?.persistFrame()
        }

        panel.delegate = self
        windowTools.onHide = { [weak self] in self?.hidePanel() }
        windowTools.onReveal = { [weak self] in self?.showIfHidden() }

        // 外接螢幕插拔 / 解析度變更 → 安全校正（防視窗丢失）
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.clampFrameToScreens()
            if self?.windowTools.isDocked == true { self?.windowTools.reveal() }
        }
    }

    deinit {
        if let o = screenObserver { NotificationCenter.default.removeObserver(o) }
        saveFrameWorkItem?.cancel()
    }

    // MARK: - 顯示 / 隱藏（唯一生命週期入口）

    /// 快捷鍵 / 選單列：顯示 ↔ 隱藏
    func toggleFromHotKey() {
        if panel.isVisible && panel.ignoresMouseEvents {
            windowTools.toggleThrough()
        } else if panel.isVisible {
            hidePanel()
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        clampFrameToScreens()
        windowTools.prepareToShow()
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        contentView.focusEditor()
        // 簡短淡入（0.12s），不再滑動 X 座標
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }
    }

    private func hidePanel() {
        contentView.dismissHistory()
        contentView.endTransientShelf()
        // 先關 Quick Look 預覽（不還原焦點，避免隱藏前一瞬反向拉起主窗），再隱藏
        QuickLookController.shared.closePreviewIfOpen(restoreFocus: false)
        contentView.flushSave()
        persistFrame()
        // 快速連按：淡入動畫進行中立即隱藏 → 取消過渡並歸位，防透明殘留
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0
            panel.animator().alphaValue = 1
        }
        panel.orderOut(nil)
    }

    /// 二次啟動（Spotlight/Finder 再點圖標）：只顯示不切換
    func showIfHidden() {
        if !panel.isVisible { showPanel() }
    }

    /// 螢幕可能瞬時為空（合蓋/喚醒/外接切換）：安全兜底，絕不越界
    private static func fallbackVisibleFrame() -> NSRect {
        (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private static func defaultFrame() -> NSRect {
        let vf = fallbackVisibleFrame()
        let size = FloatingPanel.initialSize
        return NSRect(x: vf.maxX - size.width - 24, y: vf.maxY - size.height - 60,
                      width: size.width, height: size.height)
    }

    func resetPosition() {
        if windowTools.isDocked { windowTools.reveal() }
        let frame = Self.defaultFrame()
        panel.setFrame(frame, display: panel.isVisible, animate: false)
        persistFrame()
    }

    func flushPendingSave() {
        contentView.flushSave()
        persistFrame()
    }

    /// App 結束清理（無監聽器/計時器殘留）
    func shutdown() {
        windowTools.removeHandle()
        saveFrameWorkItem?.cancel()
        saveFrameWorkItem = nil
        if let o = screenObserver {
            NotificationCenter.default.removeObserver(o)
            screenObserver = nil
        }
    }

    // MARK: - NoteContentViewDelegate

    func noteViewDidRequestShowPanel() {
        showIfHidden()
    }

    /// 快捷鍵設定變更後刷新工具列按鈕 tooltip（含目前快捷鍵顯示）
    func refreshPanelTooltips() {
        contentView.refreshHotKeyTooltips()
    }

    // MARK: - frame 持久化與螢幕安全校正

    private func persistFrame() {
        UserDefaults.standard.set(NSStringFromRect(panel.frame),
                                  forKey: DefaultsKey.panelFrame)
    }

    /// 輕量防抖：拖曳/縮放連續觸發時合併寫入
    private func schedulePersistFrame() {
        saveFrameWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.persistFrame() }
        saveFrameWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    /// 恢復 frame：新鍵 → 舊三鍵一次性遷移 → 預設位置；一律經安全校正
    private static func restoredFrame() -> NSRect {
        let d = UserDefaults.standard
        var frame: NSRect

        if let s = d.string(forKey: DefaultsKey.panelFrame) {
            frame = NSRectFromString(s)
        } else if let w = d.object(forKey: DefaultsKey.legacyWidth) as? Double,
                  let h = d.object(forKey: DefaultsKey.legacyHeight) as? Double {
            // 一次性遷移：舊版右緣抽屜位置 → 自由視窗起點
            let top = d.object(forKey: DefaultsKey.legacyTop) as? Double ?? 80
            let vf = fallbackVisibleFrame()
            frame = NSRect(x: vf.maxX - CGFloat(w),
                           y: vf.maxY - CGFloat(top) - CGFloat(h),
                           width: CGFloat(w), height: CGFloat(h))
            d.set(NSStringFromRect(frame), forKey: DefaultsKey.panelFrame)
            d.removeObject(forKey: DefaultsKey.legacyWidth)
            d.removeObject(forKey: DefaultsKey.legacyHeight)
            d.removeObject(forKey: DefaultsKey.legacyTop)
        } else {
            frame = defaultFrame()
        }
        return safeFrame(frame)
    }

    /// 安全校正：標題列與可用的編輯區都必須落在螢幕內。
    /// 完全出界 → 夾回主螢幕。只在恢復/螢幕變更時呼叫，不干預使用者拖曳。
    private func clampFrameToScreens() {
        guard !NSScreen.screens.isEmpty else { return }   // 螢幕瞬時為空：不動視窗
        let safe = Self.safeFrame(panel.frame)
        if safe != panel.frame {
            panel.setFrame(safe, display: panel.isVisible, animate: false)
            persistFrame()
        }
    }

    private static func safeFrame(_ frame: NSRect) -> NSRect {
        safeFrame(frame, screens: NSScreen.screens.map(\.visibleFrame), fallback: fallbackVisibleFrame())
    }

    static func safeFrame(_ frame: NSRect, screens: [NSRect], fallback: NSRect) -> NSRect {
        var f = frame
        // 座標非有限值（存檔損壞）→ 直接回預設位置
        if !f.origin.x.isFinite || !f.origin.y.isFinite
            || !f.size.width.isFinite || !f.size.height.isFinite {
            return defaultFrame()
        }
        let minimum = FloatingPanel.minimumSize
        let limit = screens.reduce(fallback) { $0.union($1) }
        f.size.width = min(max(f.width, minimum.width), limit.width)
        f.size.height = min(max(f.height, minimum.height), limit.height)

        // A draggable strip alone can leave the entire editor below the display.
        // Keep intentional overlap between displays if a usable panel remains.
        let titleBar = NSRect(x: f.minX, y: f.maxY - 40, width: f.width, height: 40)
        var vf = fallback
        var best: CGFloat = 0
        for screen in screens {
            let title = screen.intersection(titleBar)
            let visible = screen.intersection(f)
            if title.width >= 60, title.height >= 20,
               visible.width >= min(minimum.width, screen.width),
               visible.height >= min(minimum.height, screen.height) { return f }
            let area = visible.width * visible.height
            if area > best {
                best = area
                vf = screen
            }
        }

        f.size.width = min(f.width, vf.width)
        f.size.height = min(f.height, vf.height)
        f.origin.x = min(max(f.minX, vf.minX), vf.maxX - f.width)
        f.origin.y = min(max(f.minY, vf.minY), vf.maxY - f.height)
        return f
    }
}

// MARK: - 移動 / 縮放結束 → 防抖保存完整 frame（無任何軸向限制）

extension FloatingPanelController: NSWindowDelegate {
    // 響應鏈兜底轉發：拖曳標題列/分隔線後 firstResponder 可能停在
    // FloatingPanel 本身，NoteContentView 是子視圖而非父響應者，
    // 主選單 target=nil 找不到目標 → 由視窗 delegate 補齊轉發。
    @objc func openFind() { contentView.openFind() }
    @objc func exportPDF() { contentView.exportPDF() }
    @objc func exportMarkdown() { contentView.exportMarkdown() }
    @objc func toggleLatexRender() { contentView.toggleLatexRender() }

    func windowDidMove(_ notification: Notification) {
        windowTools.moved()
        schedulePersistFrame()
    }

    func windowDidResize(_ notification: Notification) {
        contentView.layoutDidChange()   // 分隔線高度夾緊，防 Auto Layout 衝突
        schedulePersistFrame()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        persistFrame()
    }
}
