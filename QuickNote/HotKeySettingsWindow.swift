//
//  HotKeySettingsWindow.swift
//  QuickNote
//
//  快捷鍵設定視窗：四目標錄製狀態機（顯示/隱藏全局鍵、查找、匯出 PDF、LaTeX 公式切換）。
//  點「變更…」後直接按下新組合鍵即完成錄製；Esc 取消。
//  全局鍵試註冊成功才寫入；四組快捷鍵互斥並防系統保留鍵衝突。
//

import AppKit
import Carbon.HIToolbox

final class HotKeySettingsWindowController: NSObject, NSWindowDelegate {

    static let shared = HotKeySettingsWindowController()

    /// 錄製成功後回呼（AppDelegate 據此刷新選單 key equivalent）
    var onHotKeysChanged: (() -> Void)?
    /// 錄製期間暫停/恢復全局熱鍵，避免按下原全局鍵直接隱藏面板
    var onSuspendGlobalHotKey: (() -> Void)?
    var onResumeGlobalHotKey: (() -> Void)?
    /// 全局鍵試註冊（成功才保存；失敗保留舊鍵，由本窗提示）
    var onTryUpdateToggleHotKey: ((HotKeyCombo) -> Bool)?

    private enum RecordingTarget: Hashable {
        case toggle
        case find
        case exportPDF
        case exportMD
        case toggleLatex

        var key: String {
            switch self {
            case .toggle: return "toggle"
            case .find: return "find"
            case .exportPDF: return "exportPDF"
            case .exportMD: return "exportMD"
            case .toggleLatex: return "toggleLatex"
            }
        }

        var displayName: String { L10n.hotKeyTarget(key) }

        var rowTitle: String {
            switch self {
            case .toggle: return L10n.hotKeyRowToggle
            case .find: return L10n.hotKeyRowFind
            case .exportPDF: return L10n.hotKeyRowExportPDF
            case .exportMD: return L10n.hotKeyRowExportMD
            case .toggleLatex: return L10n.hotKeyRowToggleLatex
            }
        }
    }

    private var window: NSWindow?
    private var toggleValueLabel: NSTextField!
    private var toggleChangeButton: NSButton!
    private var findValueLabel: NSTextField!
    private var findChangeButton: NSButton!
    private var exportPDFValueLabel: NSTextField!
    private var exportPDFChangeButton: NSButton!
    private var exportMDValueLabel: NSTextField!
    private var exportMDChangeButton: NSButton!
    private var toggleLatexValueLabel: NSTextField!
    private var toggleLatexChangeButton: NSButton!
    private var statusLabel: NSTextField!
    private var hintLabel: NSTextField!
    private var resetButton: NSButton!
    private var rowLabels: [RecordingTarget: NSTextField] = [:]
    private var languageObserver: NSObjectProtocol?

    private var recordingTarget: RecordingTarget?
    private var keyMonitor: Any?

    // MARK: - 顯示視窗

    func show() {
        if window == nil { buildWindow() }
        refreshLabels()
        applyLocalization()
        statusLabel.textColor = .secondaryLabelColor
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    deinit {
        if let languageObserver {
            NotificationCenter.default.removeObserver(languageObserver)
        }
    }

    func windowWillClose(_ notification: Notification) {
        stopRecording()
    }

    /// 語言切換時只改文案；視窗已存在才需要即時刷新。
    private func applyLocalization() {
        guard window != nil else { return }
        window?.title = L10n.hotKeyWindowTitle
        for (target, label) in rowLabels { label.stringValue = target.rowTitle }
        hintLabel.stringValue = L10n.hotKeyHint
        resetButton.title = L10n.hotKeyResetButton
        if recordingTarget == nil {
            toggleChangeButton?.title = L10n.hotKeyChange
            findChangeButton?.title = L10n.hotKeyChange
            exportPDFChangeButton?.title = L10n.hotKeyChange
            exportMDChangeButton?.title = L10n.hotKeyChange
            toggleLatexChangeButton?.title = L10n.hotKeyChange
            statusLabel.stringValue = L10n.hotKeyStatusDefault
            statusLabel.textColor = .secondaryLabelColor
        }
    }

    // MARK: - 建構 UI

    private func buildWindow() {
        // 日/韓文案較長：加寬視窗、標籤列與提示列，避免截斷。
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 510, height: 400),
                         styleMask: [.titled, .closable],
                         backing: .buffered, defer: false)
        w.title = L10n.hotKeyWindowTitle
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.level = .floating

        let content = NSView(frame: w.contentView!.bounds)

        toggleValueLabel = makeValueLabel()
        toggleChangeButton = makeChangeButton(action: #selector(startToggleRecording))
        let toggleRow = makeRow(target: .toggle,
                                value: toggleValueLabel, button: toggleChangeButton)

        findValueLabel = makeValueLabel()
        findChangeButton = makeChangeButton(action: #selector(startFindRecording))
        let findRow = makeRow(target: .find,
                              value: findValueLabel, button: findChangeButton)

        exportPDFValueLabel = makeValueLabel()
        exportPDFChangeButton = makeChangeButton(action: #selector(startExportPDFRecording))
        let exportPDFRow = makeRow(target: .exportPDF,
                                   value: exportPDFValueLabel, button: exportPDFChangeButton)

        exportMDValueLabel = makeValueLabel()
        exportMDChangeButton = makeChangeButton(action: #selector(startExportMDRecording))
        let exportMDRow = makeRow(target: .exportMD,
                                  value: exportMDValueLabel, button: exportMDChangeButton)

        toggleLatexValueLabel = makeValueLabel()
        toggleLatexChangeButton = makeChangeButton(action: #selector(startToggleLatexRecording))
        let toggleLatexRow = makeRow(target: .toggleLatex,
                                     value: toggleLatexValueLabel, button: toggleLatexChangeButton)

        hintLabel = NSTextField(wrappingLabelWithString: L10n.hotKeyHint)
        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = .tertiaryLabelColor
        hintLabel.translatesAutoresizingMaskIntoConstraints = false

        statusLabel = NSTextField(labelWithString: L10n.hotKeyStatusDefault)
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 3   // 5 組快捷鍵「回復預設」提示較長，3 行防截斷
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        resetButton = NSButton(title: L10n.hotKeyResetButton, target: self,
                               action: #selector(resetDefaults))
        resetButton.bezelStyle = .rounded
        resetButton.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [toggleRow, findRow, exportMDRow, exportPDFRow, toggleLatexRow,
                                        hintLabel, statusLabel, resetButton])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            statusLabel.widthAnchor.constraint(equalToConstant: 470),
            hintLabel.widthAnchor.constraint(equalToConstant: 470),
        ])

        w.contentView = content
        window = w

        languageObserver = NotificationCenter.default.addObserver(
            forName: .quickNoteLanguageDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            self?.applyLocalization()
        }
    }

    private func makeValueLabel() -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.font = .monospacedSystemFont(ofSize: 14, weight: .medium)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 100).isActive = true
        return label
    }

    private func makeChangeButton(action: Selector) -> NSButton {
        let b = NSButton(title: L10n.hotKeyChange, target: self, action: action)
        b.bezelStyle = .rounded
        b.translatesAutoresizingMaskIntoConstraints = false
        return b
    }

    private func makeRow(target: RecordingTarget, value: NSTextField, button: NSButton) -> NSStackView {
        let label = NSTextField(labelWithString: target.rowTitle)
        rowLabels[target] = label
        label.font = .systemFont(ofSize: 13)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 175).isActive = true
        let row = NSStackView(views: [label, value, button])
        row.orientation = .horizontal
        row.spacing = 8
        return row
    }

    private func refreshLabels() {
        toggleValueLabel.stringValue = HotKeyCombo.load().displayString
        findValueLabel.stringValue = HotKeyCombo.loadFind().displayString
        exportPDFValueLabel.stringValue = HotKeyCombo.loadExportPDF().displayString
        exportMDValueLabel.stringValue = HotKeyCombo.loadExportMD().displayString
        toggleLatexValueLabel.stringValue = HotKeyCombo.loadToggleLatex().displayString
    }

    // MARK: - 錄製

    @objc private func startToggleRecording() { startRecording(target: .toggle) }
    @objc private func startFindRecording() { startRecording(target: .find) }
    @objc private func startExportPDFRecording() { startRecording(target: .exportPDF) }
    @objc private func startExportMDRecording() { startRecording(target: .exportMD) }
    @objc private func startToggleLatexRecording() { startRecording(target: .toggleLatex) }

    private func startRecording(target: RecordingTarget) {
        stopRecording()
        recordingTarget = target
        onSuspendGlobalHotKey?()

        let (button, label): (NSButton, NSTextField) = {
            switch target {
            case .toggle:      return (toggleChangeButton, toggleValueLabel)
            case .find:        return (findChangeButton, findValueLabel)
            case .exportPDF:   return (exportPDFChangeButton, exportPDFValueLabel)
            case .exportMD:    return (exportMDChangeButton, exportMDValueLabel)
            case .toggleLatex: return (toggleLatexChangeButton, toggleLatexValueLabel)
            }
        }()

        button.title = L10n.hotKeyRecordingButton
        label.stringValue = "…"
        statusLabel.stringValue = L10n.hotKeyRecordingPrompt
        statusLabel.textColor = .secondaryLabelColor

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let activeTarget = self.recordingTarget else { return event }

            if event.keyCode == UInt16(kVK_Escape) {
                self.stopRecording()
                self.refreshLabels()
                self.statusLabel.stringValue = L10n.hotKeyCancelled
                return nil
            }

            let mods = HotKeyCombo.carbonModifiers(from: event.modifierFlags)
            let combo = HotKeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: mods)

            // F1–F12 可單獨或搭配任意修飾鍵；一般鍵必須含 ⌘⌥⌃ 之一（防純 ⇧ 吞字）
            let hasStrongMod = mods & UInt32(cmdKey | optionKey | controlKey) != 0
            guard hasStrongMod || combo.isFunctionKey else {
                self.statusLabel.stringValue = L10n.hotKeyNeedModifier
                self.statusLabel.textColor = .systemOrange
                return nil
            }

            // 死鍵守衛：選單映射不到的鍵保存後會靜默失效
            guard !combo.menuKeyEquivalent.isEmpty else {
                self.statusLabel.stringValue = L10n.hotKeyUnsupportedKey
                self.statusLabel.textColor = .systemOrange
                return nil
            }

            // 五組快捷鍵彼此不可重複
            let existing: [(RecordingTarget, HotKeyCombo)] = [
                (.toggle, HotKeyCombo.load()),
                (.find, HotKeyCombo.loadFind()),
                (.exportPDF, HotKeyCombo.loadExportPDF()),
                (.exportMD, HotKeyCombo.loadExportMD()),
                (.toggleLatex, HotKeyCombo.loadToggleLatex()),
            ]
            if let conflict = existing.first(where: { $0.0 != activeTarget && $0.1 == combo }) {
                self.statusLabel.stringValue = L10n.hotKeyConflict(with: conflict.0.displayName)
                self.statusLabel.textColor = .systemOrange
                return nil
            }

            // 系統編輯鍵 / 面板縮放 / 匯出 Markdown (⌘↩) / 結束 (⌘Q) 防衝突
            if mods == UInt32(cmdKey) || mods == UInt32(cmdKey | shiftKey) {
                let alwaysReserved: Set<UInt32> = [UInt32(kVK_ANSI_Q), UInt32(kVK_Return)]
                var panelReserved: Set<UInt32> = [
                    UInt32(kVK_ANSI_C), UInt32(kVK_ANSI_V), UInt32(kVK_ANSI_X),
                    UInt32(kVK_ANSI_A), UInt32(kVK_ANSI_Z), UInt32(kVK_Return),
                    UInt32(kVK_ANSI_Equal), UInt32(kVK_ANSI_Minus), UInt32(kVK_ANSI_0),
                    UInt32(kVK_ANSI_Q),
                ]
                // 匯出 Markdown 的預設就是 ⌘↩：對該目標放行 Return
                if activeTarget == .exportMD { panelReserved.remove(UInt32(kVK_Return)) }
                let checkSet = (activeTarget == .toggle) ? alwaysReserved : panelReserved
                if checkSet.contains(combo.keyCode) {
                    self.statusLabel.stringValue = L10n.hotKeyReserved(combo: combo.displayString)
                    self.statusLabel.textColor = .systemOrange
                    return nil
                }
            }

            self.apply(combo, target: activeTarget)
            return nil
        }
    }

    private func stopRecording() {
        let wasRecording = (recordingTarget != nil)
        recordingTarget = nil
        if let m = keyMonitor {
            NSEvent.removeMonitor(m)
            keyMonitor = nil
        }
        toggleChangeButton?.title = L10n.hotKeyChange
        findChangeButton?.title = L10n.hotKeyChange
        exportPDFChangeButton?.title = L10n.hotKeyChange
        exportMDChangeButton?.title = L10n.hotKeyChange
        toggleLatexChangeButton?.title = L10n.hotKeyChange
        if wasRecording { onResumeGlobalHotKey?() }
    }

    private func apply(_ combo: HotKeyCombo, target: RecordingTarget) {
        switch target {
        case .find:
            combo.save(prefix: HotKeyCombo.findPrefix)
        case .exportPDF:
            combo.save(prefix: HotKeyCombo.exportPDFPrefix)
        case .exportMD:
            combo.save(prefix: HotKeyCombo.exportMDPrefix)
        case .toggleLatex:
            combo.save(prefix: HotKeyCombo.toggleLatexPrefix)
        case .toggle:
            let old = HotKeyCombo.load()
            let ok = onTryUpdateToggleHotKey?(combo) ?? false
            stopRecording(); refreshLabels()
            if ok {
                statusLabel.stringValue = L10n.hotKeyToggleApplied(combo: combo.displayString)
                statusLabel.textColor = .systemGreen
            } else {
                let now = HotKeyCombo.load()
                let kept = now == old ? old.displayString : now.displayString
                statusLabel.stringValue = L10n.hotKeyToggleFailed(requested: combo.displayString,
                                                                  kept: kept)
                statusLabel.textColor = .systemRed
            }
            return
        }
        onHotKeysChanged?()
        stopRecording(); refreshLabels()
        statusLabel.stringValue = L10n.hotKeyApplied(combo: combo.displayString,
                                                     target: target.displayName)
        statusLabel.textColor = .systemGreen
    }

    @objc private func resetDefaults() {
        stopRecording()
        HotKeyCombo.defaultFindCombo.save(prefix: HotKeyCombo.findPrefix)
        HotKeyCombo.defaultExportPDFCombo.save(prefix: HotKeyCombo.exportPDFPrefix)
        HotKeyCombo.defaultExportMDCombo.save(prefix: HotKeyCombo.exportMDPrefix)
        HotKeyCombo.defaultToggleLatexCombo.save(prefix: HotKeyCombo.toggleLatexPrefix)
        let ok = onTryUpdateToggleHotKey?(HotKeyCombo.defaultCombo) ?? false
        onHotKeysChanged?()
        refreshLabels()
        statusLabel.stringValue = ok
            ? L10n.hotKeyResetSuccess(
                toggle: HotKeyCombo.defaultCombo.displayString,
                find: HotKeyCombo.defaultFindCombo.displayString,
                md: HotKeyCombo.defaultExportMDCombo.displayString,
                pdf: HotKeyCombo.defaultExportPDFCombo.displayString,
                latex: HotKeyCombo.defaultToggleLatexCombo.displayString)
            : L10n.hotKeyResetFallback
        statusLabel.textColor = ok ? .secondaryLabelColor : .systemOrange
    }
}
