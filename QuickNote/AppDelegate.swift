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
    private var captureKeys: [HotKeyManager] = []
    private var captureFeedback: DispatchWorkItem?
    private var collectItem: NSMenuItem!
    private var windowItem: NSMenuItem!
    private var ocrItem: NSMenuItem!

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

    // 選單列項目（語言切換後即時刷新標題／勾選）
    private weak var resetMenuItem: NSMenuItem?
    private weak var hotKeysMenuItem: NSMenuItem?
    private weak var languageMenuItem: NSMenuItem?
    private weak var updateMenuItem: NSMenuItem?
    private weak var quitMenuItem: NSMenuItem?
    private weak var systemLanguageItem: NSMenuItem?
    private weak var zhHantLanguageItem: NSMenuItem?
    private weak var zhHansLanguageItem: NSMenuItem?
    private weak var enLanguageItem: NSMenuItem?
    private weak var jaLanguageItem: NSMenuItem?
    private weak var koLanguageItem: NSMenuItem?
    private var languageObserver: NSObjectProtocol?

    // 主選單項目（語言切換後保留 key equivalent，只刷新標題）
    private weak var editMenuItem: NSMenuItem?
    private weak var undoMenuItem: NSMenuItem?
    private weak var redoMenuItem: NSMenuItem?
    private weak var cutMenuItem: NSMenuItem?
    private weak var copyMenuItem: NSMenuItem?
    private weak var pasteMenuItem: NSMenuItem?
    private weak var selectAllMenuItem: NSMenuItem?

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
        NSApp.servicesProvider = self
        panelController.contentView.onCapture = { [weak self] in self?.captureRegion() }
        panelController.contentView.onCollect = { [weak self] in self?.collectSelection() }
        NotificationCenter.default.addObserver(self, selector: #selector(noteWriteFailed(_:)),
                                               name: .noteWriteFailed, object: nil)
        setupMainMenu()      // 讓 Cmd+A/C/V/X/Z 等編輯快捷鍵經主選單路由到編輯器
        setupStatusItem()
        applyLocalization()
        languageObserver = NotificationCenter.default.addObserver(
            forName: .quickNoteLanguageDidChange, object: nil, queue: .main
        ) { [weak self] _ in self?.applyLocalization() }

        // 全局快捷鍵：從 UserDefaults 載入（預設 ⌥Space 顯示/隱藏、⌥⇧P 釘選）
        HotKeySettingsWindowController.shared.onHotKeysChanged = { [weak self] in
            guard let self else { return }
            self.refreshToggleMenuTitle()
            self.refreshCaptureLabels()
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
        registerCaptureKeys()
        AppUpdater.shared.checkAtLaunch()   // GitHub Releases 靜默檢查（未配置倉庫自動跳過）
    }

    deinit {
        if let languageObserver { NotificationCenter.default.removeObserver(languageObserver) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard NoteArchive.jobs.wait(timeout: .now()) == .timedOut else { return .terminateNow }
        NoteArchive.jobs.notify(queue: .main) { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard let panelController else { return }
        panelController.flushPendingSave()   // 確保防抖儲存中的最後一次輸入落地
        panelController.contentView.library.flush()             // 等背景寫盤完成
        Workspaces.shared.flush()   // 等背景拷貝完成，防孤兒半截檔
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
    func suspendGlobalHotKey() {
        hotKeyManager?.unregister()
        captureKeys.removeAll()
    }
    func resumeGlobalHotKey() {
        hotKeyManager?.unregister()
        defer { registerCaptureKeys() }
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
                                    purpose: L10n.conflictPurposeToggle)
        }

    }

    /// 快捷鍵被其他 App 佔用時的系統提示（避免使用者以為程式壞掉）
    private func showHotKeyConflictAlert(failed: String, fallback: String,
                                            fallbackOK: Bool, purpose: String) {
        let localizedPurpose = purpose == L10n.conflictPurposeToggle
            ? L10n.conflictPurposeToggle : purpose
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = L10n.conflictTitle(failed: failed)
            alert.informativeText = fallbackOK
                ? L10n.conflictFallbackMessage(purpose: localizedPurpose, fallback: fallback)
                : L10n.conflictNoFallbackMessage(purpose: localizedPurpose, fallback: fallback)
            alert.alertStyle = .warning
            alert.addButton(withTitle: L10n.conflictOpenSettings)
            alert.addButton(withTitle: L10n.conflictGotIt)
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
            button.toolTip = L10n.statusTooltip
        }

        let menu = NSMenu()
        menu.delegate = self

        let toggle = NSMenuItem(title: L10n.hotKeyTarget("toggle"),
                                action: #selector(togglePanel), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)
        toggleMenuItem = toggle
        refreshToggleMenuTitle()

        collectItem = menu.addItem(withTitle: L10n.collectText, action: #selector(collectSelection), keyEquivalent: "")
        collectItem.target = self
        ocrItem = menu.addItem(withTitle: L10n.captureText, action: #selector(captureRegion), keyEquivalent: "")
        ocrItem.target = self
        windowItem = menu.addItem(withTitle: Tools.windowOptions, action: nil, keyEquivalent: "")
        windowItem.submenu = panelController.windowTools.menu()
        menu.addItem(.separator())
        let reset = NSMenuItem(title: L10n.menuResetPosition,
                                action: #selector(resetPosition), keyEquivalent: "")
        reset.target = self
        menu.addItem(reset)
        resetMenuItem = reset

        let hotKeys = NSMenuItem(title: L10n.menuHotKeySettings,
                                 action: #selector(openHotKeySettings), keyEquivalent: "")
        hotKeys.target = self
        menu.addItem(hotKeys)
        hotKeysMenuItem = hotKeys

        // 語言子選單：跟隨系統、分隔線、五種具體語言（含日本語 / 한국어）
        let language = NSMenuItem(title: L10n.menuLanguage, action: nil, keyEquivalent: "")
        let languageMenu = NSMenu()
        let system = NSMenuItem(title: L10n.menuFollowSystem,
                                action: #selector(languageSelected(_:)), keyEquivalent: "")
        system.representedObject = AppLanguage.system.rawValue
        system.target = self
        languageMenu.addItem(system)
        languageMenu.addItem(.separator())
        let hant = NSMenuItem(title: L10n.menuChineseTraditional,
                              action: #selector(languageSelected(_:)), keyEquivalent: "")
        hant.representedObject = AppLanguage.zhHant.rawValue
        hant.target = self
        languageMenu.addItem(hant)
        let hans = NSMenuItem(title: L10n.menuChineseSimplified,
                              action: #selector(languageSelected(_:)), keyEquivalent: "")
        hans.representedObject = AppLanguage.zhHans.rawValue
        hans.target = self
        languageMenu.addItem(hans)
        let english = NSMenuItem(title: L10n.menuEnglish,
                                 action: #selector(languageSelected(_:)), keyEquivalent: "")
        english.representedObject = AppLanguage.en.rawValue
        english.target = self
        languageMenu.addItem(english)
        let japanese = NSMenuItem(title: "日本語",
                                  action: #selector(languageSelected(_:)), keyEquivalent: "")
        japanese.representedObject = AppLanguage.ja.rawValue
        japanese.target = self
        languageMenu.addItem(japanese)
        let korean = NSMenuItem(title: "한국어",
                                action: #selector(languageSelected(_:)), keyEquivalent: "")
        korean.representedObject = AppLanguage.ko.rawValue
        korean.target = self
        languageMenu.addItem(korean)
        language.submenu = languageMenu
        menu.addItem(language)
        languageMenuItem = language
        systemLanguageItem = system
        zhHantLanguageItem = hant
        zhHansLanguageItem = hans
        enLanguageItem = english
        jaLanguageItem = japanese
        koLanguageItem = korean

        let update = NSMenuItem(title: L10n.menuCheckUpdates,
                                action: #selector(checkForUpdates), keyEquivalent: "")
        update.target = self
        menu.addItem(update)
        updateMenuItem = update

        menu.addItem(.separator())

        let quit = NSMenuItem(title: L10n.menuQuit,
                              action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        quitMenuItem = quit

        statusItem.menu = menu
    }

    /// 每次打開選單時，依面板實際可見狀態更新標題
    func menuNeedsUpdate(_ menu: NSMenu) {
        windowItem?.title = Tools.windowOptions
        windowItem?.submenu = panelController.windowTools.menu()
        refreshToggleMenuTitle()
    }

    private func refreshToggleMenuTitle() {
        let visible = panelController?.isPanelVisible ?? false
        let combo = HotKeyCombo.load().displayString
        toggleMenuItem?.title = L10n.menuTogglePanel(visible: visible, combo: combo)
    }

    @objc private func applyLocalization() {
        statusItem?.button?.toolTip = L10n.statusTooltip
        refreshToggleMenuTitle()
        refreshCaptureLabels()
        resetMenuItem?.title = L10n.menuResetPosition
        hotKeysMenuItem?.title = L10n.menuHotKeySettings
        languageMenuItem?.title = L10n.menuLanguage
        updateMenuItem?.title = L10n.menuCheckUpdates
        quitMenuItem?.title = L10n.menuQuit

        let selection = L10n.shared.selection
        systemLanguageItem?.title = L10n.menuFollowSystem
        zhHantLanguageItem?.title = L10n.menuChineseTraditional
        zhHansLanguageItem?.title = L10n.menuChineseSimplified
        enLanguageItem?.title = L10n.menuEnglish
        jaLanguageItem?.title = "日本語"
        koLanguageItem?.title = "한국어"
        systemLanguageItem?.state = selection == .system ? .on : .off
        zhHantLanguageItem?.state = selection == .zhHant ? .on : .off
        zhHansLanguageItem?.state = selection == .zhHans ? .on : .off
        enLanguageItem?.state = selection == .en ? .on : .off
        jaLanguageItem?.state = selection == .ja ? .on : .off
        koLanguageItem?.state = selection == .ko ? .on : .off

        editMenuItem?.title = L10n.menuEdit
        undoMenuItem?.title = L10n.menuUndo
        redoMenuItem?.title = L10n.menuRedo
        cutMenuItem?.title = L10n.menuCut
        copyMenuItem?.title = L10n.menuCopy
        pasteMenuItem?.title = L10n.menuPaste
        selectAllMenuItem?.title = L10n.menuSelectAll
        exportMDMenuItem?.title = L10n.menuExportMarkdown
        exportPDFMenuItem?.title = L10n.menuExportPDF
        findMenuItem?.title = L10n.menuFind
        toggleLatexMenuItem?.title = L10n.menuToggleLatex
    }

    @objc private func languageSelected(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let language = AppLanguage(rawValue: raw) else { return }
        L10n.shared.selection = language
        applyLocalization()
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
        let editMenu = NSMenu(title: L10n.menuEdit)

        let undoItem = editMenu.addItem(withTitle: L10n.menuUndo,
                                        action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: L10n.menuRedo,
                                    action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        let cutItem = editMenu.addItem(withTitle: L10n.menuCut,
                                       action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        let copyItem = editMenu.addItem(withTitle: L10n.menuCopy,
                                        action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        let pasteItem = editMenu.addItem(withTitle: L10n.menuPaste,
                                         action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let selectAllItem = editMenu.addItem(withTitle: L10n.menuSelectAll,
                                             action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem = editItem
        undoMenuItem = undoItem
        redoMenuItem = redo
        cutMenuItem = cutItem
        copyMenuItem = copyItem
        pasteMenuItem = pasteItem
        selectAllMenuItem = selectAllItem
        editMenu.addItem(.separator())
        // 匯出 Markdown（預設 ⌘↩，可在快捷鍵設定自訂）；經 responder chain 派發
        let exportItem = editMenu.addItem(withTitle: L10n.menuExportMarkdown,
                                          action: #selector(NoteContentView.exportMarkdown),
                                          keyEquivalent: "")
        applyKeyEquivalent(HotKeyCombo.loadExportMD(), to: exportItem)
        exportMDMenuItem = exportItem
        // 匯出 PDF（預設 ⌘⇧E，可在快捷鍵設定自訂）；經 responder chain 派發
        let exportPDFItem = editMenu.addItem(withTitle: L10n.menuExportPDF,
                                             action: #selector(NoteContentView.exportPDF),
                                             keyEquivalent: "")
        applyKeyEquivalent(HotKeyCombo.loadExportPDF(), to: exportPDFItem)
        exportPDFMenuItem = exportPDFItem

        // 查找（預設 ⌘F，可在快捷鍵設定自訂）；面板內生效，經 responder chain 派發
        let findItem = editMenu.addItem(withTitle: L10n.menuFind,
                                        action: #selector(NoteContentView.openFind),
                                        keyEquivalent: "")
        applyKeyEquivalent(HotKeyCombo.loadFind(), to: findItem)
        findMenuItem = findItem

        // LaTeX 公式切換（預設 ⌘⇧L，可在快捷鍵設定自訂）；經 responder chain 派發
        let latexItem = editMenu.addItem(withTitle: L10n.menuToggleLatex,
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

extension AppDelegate {
    private func refreshCaptureLabels() {
        collectItem.title = L10n.collectText + "   " + HotKeyCombo.collect.displayString
        ocrItem.title = L10n.captureText + "   " + HotKeyCombo.ocr.displayString
    }

    private func registerCaptureKeys() {
        captureKeys.removeAll()
        let actions: [(HotKeyCombo, String, () -> Void)] = [
            (.collect, L10n.collectText, { [weak self] in self?.collectSelection() }),
            (.ocr, L10n.captureText, { [weak self] in self?.captureRegion() })
        ]
        let panelKeys = [HotKeyCombo.loadFind(), .loadExportMD(), .loadExportPDF(), .loadToggleLatex()]
        for (combo, title, action) in actions {
            let manager = HotKeyManager(keyCode: combo.keyCode, modifiers: combo.carbonModifiers)
            manager.onPressed = action
            if !panelKeys.contains(combo) && manager.register() { captureKeys.append(manager) }
            else {
                showHotKeyConflictAlert(failed: combo.displayString, fallback: "",
                                        fallbackOK: false, purpose: title)
            }
        }
    }

    @objc private func noteWriteFailed(_ notification: Notification) { HistoryDialog.message(L10n.saveError) }

    @objc private func collectSelection() {
        let id = panelController.contentView.library.active
        TextCapture.selection { [weak self] text in
            guard let text else { HistoryDialog.message(L10n.captureMissing); return }
            self?.append(text, to: id)
        }
    }

    @objc private func captureRegion() {
        let id = panelController.contentView.library.active
        TextCapture.region { [weak self] text in
            guard !text.isEmpty else { HistoryDialog.message(L10n.ocrMissing); return }
            self?.append(text, to: id)
        }
    }

    @objc(collectQuickNote:userData:error:) func collectQuickNote(_ board: NSPasteboard, userData: String?,
                                error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = board.string(forType: .string), !text.isEmpty else {
            error.pointee = L10n.captureMissing as NSString
            return
        }
        append(text, to: panelController.contentView.library.active)
    }

    private func append(_ value: String, to id: String) {
        panelController.contentView.appendCapture(value, to: id)
        captureFeedback?.cancel()
        statusItem.button?.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "QuickNote")
        let task = DispatchWorkItem { [weak self] in
            self?.statusItem.button?.image = NSImage(systemSymbolName: "note.text", accessibilityDescription: "QuickNote")
        }
        captureFeedback = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: task)
    }
}
