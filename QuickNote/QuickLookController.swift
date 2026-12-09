//
//  QuickLookController.swift
//  QuickNote
//
//  空白鍵快速預覽（Finder 式 Quick Look）：
//  ・工作區列表選中檔案後按 Space 開啟 / 再按關閉系統原生 QLPreviewPanel
//  ・多選時可在預覽面板左右切換；列表換選時預覽即時跟隨（雙向同步）
//  ・預覽面板層級拉到 FloatingPanel 之上，且預覽期間主面板不自動收起
//  ・焦點防衝突：Space 只掛在列表子類的 keyDown，編輯器打字不受影響
//
//  掛接方式：QLPreviewPanel 透過 key window 響應鏈尋找實作
//  acceptsPreviewPanelControl / beginPreviewPanelControl 的響應者
//  （由 ShelfTableView 實作並轉接給本控制器）。
//

import AppKit
import Carbon.HIToolbox   // kVK_Space / kVK_LeftArrow 等按鍵常數
import Quartz   // QLPreviewPanel / QLPreviewItem

final class QuickLookController: NSObject {

    static let shared = QuickLookController()

    /// 預覽中的檔案（有序，對應列表多選順序）
    private(set) var items: [URL] = []
    private var currentIndex = 0

    /// 提供「目前列表選中檔案」的閉包（由 FileShelfView 設定）
    var selectedURLsProvider: (() -> [URL])?
    /// 單選展開全列表時的起始檔案
    var startURLProvider: (() -> URL?)?
    /// 預覽面板左右切換項目 → 通知列表同步選中
    var onNavigate: ((URL) -> Void)?
    /// 預覽關閉 → 通知外部（還原主面板焦點）
    var onClosed: (() -> Void)?

    private var indexObserver: NSKeyValueObservation?
    private var closeObserver: NSObjectProtocol?

    var isPreviewVisible: Bool {
        // 先查存在性：避免每次列表刷新都隱式懶加載整個 QuickLook 子系統
        QLPreviewPanel.sharedPreviewPanelExists()
            && (QLPreviewPanel.shared()?.isVisible ?? false)
    }

    /// 主面板隱藏前 / 空格關閉時呼叫：關預覽。
    /// restoreFocus = false 用於「正要隱藏主面板」的場景，避免反向拉起主窗。
    func closePreviewIfOpen(restoreFocus: Bool = true) {
        guard isPreviewVisible, let panel = QLPreviewPanel.shared() else { return }
        panel.orderOut(nil)
        teardownObservers()
        if restoreFocus { onClosed?() }   // 主面板 makeKey ＋ 焦點還給列表
    }

    // MARK: - 開關（列表按 Space 呼叫）

    /// 開 ↔ 關。回傳 true 表示事件已處理。
    @discardableResult
    func togglePreview() -> Bool {
        guard let panel = QLPreviewPanel.shared() else { return false }
        if panel.isVisible {
            closePreviewIfOpen()
            return true
        }
        guard let urls = selectedURLsProvider?(), !urls.isEmpty else { return false }
        items = urls
        // 單選展開全列表時，從選中檔案開始（由列表端提供起始 URL）
        if let start = startURLProvider?(),
           let i = items.firstIndex(of: start) {
            currentIndex = i
        } else {
            currentIndex = 0
        }
        // 關鍵：App 是 .accessory 且主面板 .nonactivatingPanel，
        // 不先激活 App，QLPreviewPanel 拿不到鍵盤焦點 → 第二次空格會失效
        NSApp.activate(ignoringOtherApps: true)
        // 面板會經響應鏈回呼 beginPreviewPanelControl 完成掛接
        panel.makeKeyAndOrderFront(nil)
        panel.makeKey()
        return true
    }

    // MARK: - 響應鏈掛接（由 ShelfTableView 轉呼叫）

    func beginControl(of panel: QLPreviewPanel) {
        teardownObservers()   // 重複進入先清舊觀察者，防泄漏
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = currentIndex
        // 主面板是 .floating，預覽面板必須更高才不會被蓋住
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)

        // 預覽面板左右切換 → 列表選中跟隨
        indexObserver = panel.observe(\.currentPreviewItemIndex, options: [.new]) { [weak self] _, change in
            guard let self, let idx = change.newValue, idx >= 0 else { return }
            self.currentIndex = idx
            if self.items.indices.contains(idx) {
                DispatchQueue.main.async { self.onNavigate?(self.items[idx]) }
            }
        }
        // 關閉（Esc / 關閉鈕 / 再按 Space）→ 清理並還原焦點
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: panel, queue: .main
        ) { [weak self] _ in
            self?.teardownObservers()
            self?.onClosed?()
        }
    }

    func endControl(of panel: QLPreviewPanel) {
        teardownObservers()
        panel.dataSource = nil
        panel.delegate = nil
    }

    private func teardownObservers() {
        indexObserver?.invalidate(); indexObserver = nil
        if let o = closeObserver {
            NotificationCenter.default.removeObserver(o)
            closeObserver = nil
        }
    }

    // MARK: - 列表換選 → 預覽跟隨

    func syncSelectionIfPreviewing(urls: [URL]) {
        guard isPreviewVisible, let panel = QLPreviewPanel.shared() else { return }
        guard !urls.isEmpty else {
            closePreviewIfOpen(restoreFocus: false)   // 取消選中 → 預覽不殘留舊檔
            return
        }
        items = urls
        if currentIndex >= items.count { currentIndex = 0 }
        panel.reloadData()
        panel.currentPreviewItemIndex = currentIndex
    }
}

// MARK: - QLPreviewPanelDataSource

extension QuickLookController: QLPreviewPanelDataSource {

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        items.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        guard items.indices.contains(index) else { return nil }
        return items[index] as NSURL
    }
}

// MARK: - QLPreviewPanelDelegate

extension QuickLookController: QLPreviewPanelDelegate {

    /// 預覽面板持有焦點時的按鍵：
    /// Space / Esc → 關閉；上下＋左右方向鍵 → 切換項目（KVO 會同步列表選中）
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        switch Int(event.keyCode) {
        case kVK_Space, kVK_Escape:
            closePreviewIfOpen()
            return true
        case kVK_DownArrow, kVK_RightArrow:
            if currentIndex < items.count - 1 {
                panel.currentPreviewItemIndex = currentIndex + 1
            }
            return true
        case kVK_UpArrow, kVK_LeftArrow:
            if currentIndex > 0 {
                panel.currentPreviewItemIndex = currentIndex - 1
            }
            return true
        default:
            return false
        }
    }
}
