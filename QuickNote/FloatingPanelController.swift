//
//  FloatingPanelController.swift
//  QuickNote
//
//  自由懸浮面板控制器（精簡版）：
//  ・顯示/隱藏只由全域快捷鍵與選單列觸發（無輪詢、無邊緣喚出、無競態）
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

    private let defaultSize = NSSize(width: 360, height: 480)

    private let panel: FloatingPanel
    private let contentView: NoteContentView
    private let store = NoteStore.shared

    private var saveFrameWorkItem: DispatchWorkItem?
    private var screenObserver: NSObjectProtocol?

    var isPanelVisible: Bool { panel.isVisible }

    // MARK: - 初始化

    override init() {
        let frame = Self.restoredFrame(defaultSize: defaultSize)
        panel = FloatingPanel(contentRect: frame)
        contentView = NoteContentView(initialText: store.text)
        super.init()

        contentView.delegate = self

        // 八方向縮放容器包住內容視圖（邊 8pt / 角 14×14 熱區）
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
        // 內容尺寸上下限與 panel.minSize/maxSize 一致（邊框less下兩者等價，顯式對齊防歧義）
        panel.contentMinSize = NSSize(width: 280, height: 320)
        panel.contentMaxSize = NSSize(width: 1200, height: 1600)

        // 邊角縮放結束 → 立即持久化完整 frame
        panel.onEdgeResizeEnded = { [weak self] in
            self?.persistFrame()
        }

        panel.delegate = self

        // 外接螢幕插拔 / 解析度變更 → 安全校正（防視窗丢失）
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.clampFrameToScreens()
        }
    }

    deinit {
        if let o = screenObserver { NotificationCenter.default.removeObserver(o) }
        saveFrameWorkItem?.cancel()
    }

    // MARK: - 顯示 / 隱藏（唯一生命週期入口）

    /// 快捷鍵 / 選單列：顯示 ↔ 隱藏
    func toggleFromHotKey() {
        if panel.isVisible {
            hidePanel()
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        clampFrameToScreens()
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

    /// 重設位置：主螢幕右上區域、預設尺寸
    func resetPosition() {
        let vf = Self.fallbackVisibleFrame()
        let frame = NSRect(x: vf.maxX - defaultSize.width - 24,
                           y: vf.maxY - defaultSize.height - 60,
                           width: defaultSize.width,
                           height: defaultSize.height)
        panel.setFrame(frame, display: panel.isVisible, animate: false)
        persistFrame()
    }

    func flushPendingSave() {
        contentView.flushSave()
        persistFrame()
    }

    /// App 結束清理（無監聽器/計時器殘留）
    func shutdown() {
        saveFrameWorkItem?.cancel()
        saveFrameWorkItem = nil
        if let o = screenObserver {
            NotificationCenter.default.removeObserver(o)
            screenObserver = nil
        }
    }

    // MARK: - NoteContentViewDelegate

    func noteDidChange(_ text: String) {
        store.text = text
    }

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
    private static func restoredFrame(defaultSize: NSSize) -> NSRect {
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
            let vf = fallbackVisibleFrame()
            frame = NSRect(x: vf.maxX - defaultSize.width - 24,
                           y: vf.maxY - defaultSize.height - 60,
                           width: defaultSize.width, height: defaultSize.height)
        }
        return safeFrame(frame, defaultSize: defaultSize)
    }

    /// 安全校正：與任一螢幕 visibleFrame 至少保留標題列可拖区域重疊；
    /// 完全出界 → 夾回主螢幕。只在恢復/螢幕變更時呼叫，不干預使用者拖曳。
    private func clampFrameToScreens() {
        guard !NSScreen.screens.isEmpty else { return }   // 螢幕瞬時為空：不動視窗
        let safe = Self.safeFrame(panel.frame, defaultSize: defaultSize)
        if safe != panel.frame {
            panel.setFrame(safe, display: panel.isVisible, animate: false)
            persistFrame()
        }
    }

    private static func safeFrame(_ frame: NSRect, defaultSize: NSSize) -> NSRect {
        var f = frame
        // 座標非有限值（存檔損壞）→ 直接回預設位置
        if !f.origin.x.isFinite || !f.origin.y.isFinite
            || !f.size.width.isFinite || !f.size.height.isFinite {
            let vf = fallbackVisibleFrame()
            return NSRect(x: vf.maxX - defaultSize.width - 24,
                          y: vf.maxY - defaultSize.height - 60,
                          width: defaultSize.width, height: defaultSize.height)
        }
        // 夾緊最小與最大尺寸（與 FloatingPanel.minSize/maxSize 一致）
        f.size.width = min(max(f.width, 280), 1200)
        f.size.height = min(max(f.height, 320), 1600)

        // 標題列須保留 ≥60×20 可拖拽交集（只露 1px 不算可見）
        let titleBar = NSRect(x: f.minX, y: f.maxY - 40, width: f.width, height: 40)
        let overlaps = NSScreen.screens.contains {
            let inter = $0.visibleFrame.intersection(titleBar)
            return inter.width >= 60 && inter.height >= 20
        }
        if overlaps { return f }

        // 出界：夾回主螢幕右上預設區
        let vf = fallbackVisibleFrame()
        f.size.width = min(f.width, vf.width)
        f.size.height = min(f.height, vf.height)
        f.origin.x = min(max(f.minX, vf.minX), vf.maxX - f.width)
        f.origin.y = min(max(f.minY, vf.minY), vf.maxY - f.height)
        if !vf.intersects(f) {
            f.origin = NSPoint(x: vf.maxX - f.width - 24, y: vf.maxY - f.height - 60)
        }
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
