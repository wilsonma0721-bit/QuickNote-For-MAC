//
//  AppDelegate.swift
//  QuickNote
//
//  負責：Menu Bar 常駐圖示（NSStatusItem）、全局快捷鍵註冊、
//  視窗顯示/隱藏/重設位置、離開時確保內容落地。
//

import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {

    private var statusItem: NSStatusItem!
    private var panelController: FloatingPanelController!
    private var hotKeyManager: HotKeyManager!

    /// 選單中的「顯示 / 隱藏」項目（隨面板狀態更新標題）
    private weak var toggleMenuItem: NSMenuItem?
    /// 主選單「查找…」項目（key equivalent 隨使用者設定更新）
    private weak var findMenuItem: NSMenuItem?
    /// 主選單「匯出 PDF 到下載資料夾」項目（key equivalent 隨使用者設定更新）
    private weak var exportPDFMenuItem: NSMenuItem?
    /// 主選單「切換 LaTeX 公式顯示」項目（key equivalent 隨使用者設定更新）
    private weak var toggleLatexMenuItem: NSMenuItem?
    /// 主選單「匯出 Markdown 到下載資料夾」項目（key equivalent 隨使用者設定更新）
    private weak var exportMDMenuItem: NSMenuItem?

    // MARK: - 生命週期

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 單實例保護：同 Bundle ID 已有其他實例 → 直接退出，避免競爭筆記/熱鍵
        if let bid = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bid)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty {
                others.first?.activate()
                NSApp.terminate(nil)
                return
            }
        }
        panelController = FloatingPanelController()
        setupMainMenu()      // 讓 Cmd+A/C/V/X/Z 等編輯快捷鍵經主選單路由到編輯器
        setupStatusItem()

        // 全局快捷鍵：從 UserDefaults 載入（預設 ⌥Space 顯示/隱藏、⌥⇧P 釘選）
        HotKeySettingsWindowController.shared.onHotKeysChanged = { [weak self] in
            guard let self else { return }
            self.refreshToggleMenuTitle()
            if let item = self.findMenuItem {
                self.applyKeyEquivalent(HotKeyCombo.loadFind(), to: item)
            }
            if let item = self.exportPDFMenuItem {
                self.applyKeyEquivalent(HotKeyCombo.loadExportPDF(), to: item)
            }
            if let item = self.toggleLatexMenuItem {
                self.applyKeyEquivalent(HotKeyCombo.loadToggleLatex(), to: item)
            }
            if let item = self.exportMDMenuItem {
                self.applyKeyEquivalent(HotKeyCombo.loadExportMD(), to: item)
            }
            // 工具列按鈕 tooltip 含目前快捷鍵 → 一併刷新
            self.panelController.refreshPanelTooltips()
        }
        HotKeySettingsWindowController.shared.onTryUpdateToggleHotKey = { [weak self] combo in
            self?.tryUpdateToggleHotKey(combo) ?? false
        }
        HotKeySettingsWindowController.shared.onSuspendGlobalHotKey = { [weak self] in
            self?.suspendGlobalHotKey()
        }
        HotKeySettingsWindowController.shared.onResumeGlobalHotKey = { [weak self] in
            self?.resumeGlobalHotKey()
        }
        registerHotKeys()
        AppUpdater.shared.checkAtLaunch()   // GitHub Releases 靜默檢查（未配置倉庫自動跳過）
    }

    func applicationWillTerminate(_ notification: Notification) {
        panelController.flushPendingSave()   // 確保防抖儲存中的最後一次輸入落地
        NoteStore.shared.flush()             // 等背景寫盤完成
        FileShelfStore.shared.waitForPendingIO()   // 等背景拷貝完成，防孤兒半截檔
        panelController.shutdown()           // 移除全域監聽、停計時器
        hotKeyManager?.unregister()
    }

    /// 無 Dock 常駐：Spotlight/Finder 再點圖標 → 直接顯示面板
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panelController.showIfHidden()
        return true
    }

    // MARK: - 快捷鍵註冊 / 重新註冊

    /// 設定頁專用：嘗試註冊新全局鍵；成功才保存，失敗重註冊舊鍵（不彈窗、不改預設）
    func tryUpdateToggleHotKey(_ combo: HotKeyCombo) -> Bool {
        let old = HotKeyCombo.load()
        hotKeyManager?.unregister()
        let candidate = HotKeyManager(keyCode: combo.keyCode, modifiers: combo.carbonModifiers)
        candidate.onPressed = { [weak self] in self?.panelController.toggleFromHotKey() }
        if candidate.register() {
            hotKeyManager = candidate
            combo.save()
            refreshToggleMenuTitle()
            return true
        }
        // 失敗：还原舊鍵（舊鍵也失敗才落預設，仍不彈窗——設定頁自行提示）
        let restore = HotKeyManager(keyCode: old.keyCode, modifiers: old.carbonModifiers)
        restore.onPressed = { [weak self] in self?.panelController.toggleFromHotKey() }
        if restore.register() {
            hotKeyManager = restore
        } else {
            HotKeyCombo.defaultCombo.save()
            hotKeyManager = HotKeyManager(keyCode: HotKeyCombo.defaultCombo.keyCode,
                                          modifiers: HotKeyCombo.defaultCombo.carbonModifiers)
            hotKeyManager.onPressed = { [weak self] in self?.panelController.toggleFromHotKey() }
            hotKeyManager.register()
        }
        refreshToggleMenuTitle()
        return false
    }

    /// 錄製期間暫停/恢復全局熱鍵（避免錄製按下原全局鍵直接隱藏面板）
    func suspendGlobalHotKey() { hotKeyManager?.unregister() }
    func resumeGlobalHotKey() {
        let c = HotKeyCombo.load()
        hotKeyManager = HotKeyManager(keyCode: c.keyCode, modifiers: c.carbonModifiers)
        hotKeyManager.onPressed = { [weak self] in self?.panelController.toggleFromHotKey() }
        hotKeyManager.register()
    }

    private func registerHotKeys() {
        // 先解除舊註冊，避免重疊
        hotKeyManager?.unregister()

        let toggleCombo = HotKeyCombo.load()
        hotKeyManager = HotKeyManager(keyCode: toggleCombo.keyCode,
                                      modifiers: toggleCombo.carbonModifiers)
        hotKeyManager.onPressed = { [weak self] in
            self?.panelController.toggleFromHotKey()
        }
        if !hotKeyManager.register() {
            // 註冊失敗（被佔用）：非預設組合才還原預設重試；本身就是預設則只提示
            let failed = toggleCombo.displayString
            var restoredOK = false
            if toggleCombo != .defaultCombo {
                HotKeyCombo.defaultCombo.save()
                hotKeyManager = HotKeyManager(keyCode: HotKeyCombo.defaultCombo.keyCode,
                                              modifiers: HotKeyCombo.defaultCombo.carbonModifiers)
                hotKeyManager.onPressed = { [weak self] in
                    self?.panelController.toggleFromHotKey()
                }
                restoredOK = hotKeyManager.register()
            }
            showHotKeyConflictAlert(failed: failed,
                                    fallback: HotKeyCombo.defaultCombo.displayString,
                                    fallbackOK: restoredOK,
                                    purpose: "顯示 / 隱藏面板")
        }

    }

    /// 快捷鍵被其他 App 佔用時的系統提示（避免使用者以為程式壞掉）
    private func showHotKeyConflictAlert(failed: String, fallback: String,
                                         fallbackOK: Bool, purpose: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "快捷鍵 \(failed) 已被其他 App 佔用"
            alert.informativeText = fallbackOK
                ? "「\(purpose)」已改用 \(fallback)。可到選單列「快捷鍵設定…」換一組。"
                : "「\(purpose)」的預設 \(fallback) 也被佔用，請到選單列「快捷鍵設定…」手動指定一組。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "打開快捷鍵設定")
            alert.addButton(withTitle: "知道了")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn {
                HotKeySettingsWindowController.shared.show()
            }
        }
    }

    // MARK: - Menu Bar 常駐

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "note.text",
                                   accessibilityDescription: "QuickNote")
            button.toolTip = "QuickNote — 懸浮文字筆記"
        }

        let menu = NSMenu()
        menu.delegate = self

        let toggle = NSMenuItem(title: "顯示 / 隱藏",
                                action: #selector(togglePanel), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)
        toggleMenuItem = toggle
        refreshToggleMenuTitle()

        let reset = NSMenuItem(title: "重設位置",
                               action: #selector(resetPosition), keyEquivalent: "")
        reset.target = self
        menu.addItem(reset)

        let hotKeys = NSMenuItem(title: "快捷鍵設定…",
                                 action: #selector(openHotKeySettings), keyEquivalent: "")
        hotKeys.target = self
        menu.addItem(hotKeys)

        let update = NSMenuItem(title: "檢查更新…",
                                action: #selector(checkForUpdates), keyEquivalent: "")
        update.target = self
        menu.addItem(update)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "結束 QuickNote",
                              action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
    }

    /// 每次打開選單時，依面板實際可見狀態更新標題
    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshToggleMenuTitle()
    }

    private func refreshToggleMenuTitle() {
        let visible = panelController?.isPanelVisible ?? false
        let combo = HotKeyCombo.load().displayString
        toggleMenuItem?.title = visible ? "隱藏面板（\(combo)）" : "顯示面板（\(combo)）"
    }

    // MARK: - 選單動作

    @objc private func togglePanel() {
        panelController.toggleFromHotKey()
    }

    @objc private func openHotKeySettings() {
        HotKeySettingsWindowController.shared.show()
    }

    @objc private func checkForUpdates() {
        AppUpdater.shared.checkForUpdates(manual: true)
    }

    @objc private func resetPosition() {
        panelController.resetPosition()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - 主選單（編輯快捷鍵）
    //
    // LSUIElement App 沒有預設主選單；NSTextView 的 Cmd+C/V/X/A 與
    // Undo/Redo 依赖 responder chain 經主選單的 key equivalent 派發，
    // 因此必須建立標準 Edit 選單（selector 傳 nil 即走 responder chain）。

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")

        editMenu.addItem(withTitle: "Undo",
                         action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo",
                                    action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut",
                         action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy",
                         action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste",
                         action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All",
                         action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        // 匯出 Markdown（預設 ⌘↩，可在快捷鍵設定自訂）；經 responder chain 派發
        let exportItem = editMenu.addItem(withTitle: "匯出 Markdown 到下載資料夾",
                                          action: #selector(NoteContentView.exportMarkdown),
                                          keyEquivalent: "")
        applyKeyEquivalent(HotKeyCombo.loadExportMD(), to: exportItem)
        exportMDMenuItem = exportItem
        // 匯出 PDF（預設 ⌘⇧E，可在快捷鍵設定自訂）；經 responder chain 派發
        let exportPDFItem = editMenu.addItem(withTitle: "匯出 PDF 到下載資料夾",
                                             action: #selector(NoteContentView.exportPDF),
                                             keyEquivalent: "")
        applyKeyEquivalent(HotKeyCombo.loadExportPDF(), to: exportPDFItem)
        exportPDFMenuItem = exportPDFItem

        // 查找（預設 ⌘F，可在快捷鍵設定自訂）；面板內生效，經 responder chain 派發
        let findItem = editMenu.addItem(withTitle: "查找…",
                                        action: #selector(NoteContentView.openFind),
                                        keyEquivalent: "")
        applyKeyEquivalent(HotKeyCombo.loadFind(), to: findItem)
        findMenuItem = findItem

        // LaTeX 公式切換（預設 ⌘⇧L，可在快捷鍵設定自訂）；經 responder chain 派發
        let latexItem = editMenu.addItem(withTitle: "切換 LaTeX 公式顯示",
                                         action: #selector(NoteContentView.toggleLatexRender),
                                         keyEquivalent: "")
        applyKeyEquivalent(HotKeyCombo.loadToggleLatex(), to: latexItem)
        toggleLatexMenuItem = latexItem

        editItem.submenu = editMenu
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }

    /// 把 HotKeyCombo 套用至主選單 NSMenuItem（映射統一在 HotKeyCombo）
    private func applyKeyEquivalent(_ combo: HotKeyCombo, to item: NSMenuItem) {
        item.keyEquivalent = combo.menuKeyEquivalent
        item.keyEquivalentModifierMask = combo.cocoaModifiers
    }

}
