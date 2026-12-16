// HotKeySettingsWindow.swift — global and panel shortcut recording.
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

    private enum RecordingTarget: String, CaseIterable {
        case toggle, collect, ocr, find, exportMD, exportPDF, toggleLatex

        var current: HotKeyCombo {
            switch self {
            case .toggle: return .load()
            case .collect: return .collect
            case .ocr: return .ocr
            case .find: return .loadFind()
            case .exportPDF: return .loadExportPDF()
            case .exportMD: return .loadExportMD()
            case .toggleLatex: return .loadToggleLatex()
            }
        }

        var displayName: String {
            switch self {
            case .collect: return L10n.collectText
            case .ocr: return L10n.captureText
            default: return L10n.hotKeyTarget(rawValue)
            }
        }

        var rowTitle: String {
            switch self {
            case .toggle: return L10n.hotKeyRowToggle
            case .collect, .ocr: return displayName
            case .find: return L10n.hotKeyRowFind
            case .exportPDF: return L10n.hotKeyRowExportPDF
            case .exportMD: return L10n.hotKeyRowExportMD
            case .toggleLatex: return L10n.hotKeyRowToggleLatex
            }
        }
    }

    private var window: NSWindow?
    private var values: [RecordingTarget: NSTextField] = [:]
    private var buttons: [RecordingTarget: NSButton] = [:]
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
            for button in buttons.values { button.title = L10n.hotKeyChange }
            statusLabel.stringValue = L10n.hotKeyStatusDefault
            statusLabel.textColor = .secondaryLabelColor
        }
    }

    // MARK: - 建構 UI

    private func buildWindow() {
        // 日/韓文案較長：加寬視窗、標籤列與提示列，避免截斷。
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 510, height: 476),
                         styleMask: [.titled, .closable],
                         backing: .buffered, defer: false)
        w.title = L10n.hotKeyWindowTitle
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.level = .floating

        let content = NSView(frame: w.contentView!.bounds)

        let rows: [NSView] = RecordingTarget.allCases.enumerated().map { index, target in
            let value = makeValueLabel()
            let button = makeChangeButton(action: #selector(record(_:)))
            button.tag = index
            values[target] = value
            buttons[target] = button
            return makeRow(target: target, value: value, button: button)
        }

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

        let stack = NSStackView(views: rows + [hintLabel!, statusLabel!, resetButton!])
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
        for (target, value) in values { value.stringValue = target.current.displayString }
    }

    @objc private func record(_ sender: NSButton) {
        startRecording(target: RecordingTarget.allCases[sender.tag])
    }

    private func startRecording(target: RecordingTarget) {
        stopRecording()
        recordingTarget = target
        onSuspendGlobalHotKey?()

        refreshLabels()
        buttons[target]?.title = L10n.hotKeyRecordingButton
        values[target]?.stringValue = "…"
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

            if let conflict = RecordingTarget.allCases.first(where: { $0 != activeTarget && $0.current == combo }) {
                self.statusLabel.stringValue = L10n.hotKeyConflict(with: conflict.displayName)
                self.statusLabel.textColor = .systemOrange
                return nil
            }

            // 系統編輯鍵 / 面板縮放 / 匯出 Markdown (⌘↩) / 結束 (⌘Q) 防衝突
            if mods == UInt32(cmdKey) || mods == UInt32(cmdKey | shiftKey) {
                let alwaysReserved: Set<UInt32> = [UInt32(kVK_ANSI_Q), UInt32(kVK_Return), UInt32(kVK_ANSI_T)]
                var panelReserved: Set<UInt32> = [
                    UInt32(kVK_ANSI_C), UInt32(kVK_ANSI_V), UInt32(kVK_ANSI_X),
                    UInt32(kVK_ANSI_A), UInt32(kVK_ANSI_Z), UInt32(kVK_Return),
                    UInt32(kVK_ANSI_Equal), UInt32(kVK_ANSI_Minus), UInt32(kVK_ANSI_0),
                    UInt32(kVK_ANSI_Q), UInt32(kVK_ANSI_T),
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

            if event.keyCode == kVK_Tab && (mods == controlKey || mods == (controlKey | shiftKey)) {
                self.statusLabel.stringValue = L10n.hotKeyReserved(combo: combo.displayString)
                self.statusLabel.textColor = .systemOrange
                return nil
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
        for button in buttons.values { button.title = L10n.hotKeyChange }
        if wasRecording { onResumeGlobalHotKey?() }
    }

    private func apply(_ combo: HotKeyCombo, target: RecordingTarget) {
        switch target {
        case .collect, .ocr:
            let probe = HotKeyManager(keyCode: combo.keyCode, modifiers: combo.carbonModifiers)
            guard probe.register() else {
                statusLabel.stringValue = L10n.hotKeyReserved(combo: combo.displayString)
                statusLabel.textColor = .systemOrange
                return
            }
            probe.unregister()
            combo.save(prefix: target == .collect ? HotKeyCombo.collectPrefix : HotKeyCombo.ocrPrefix)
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
        onSuspendGlobalHotKey?()
        HotKeyCombo.defaultCollect.save(prefix: HotKeyCombo.collectPrefix)
        HotKeyCombo.defaultOCR.save(prefix: HotKeyCombo.ocrPrefix)
        HotKeyCombo.defaultFindCombo.save(prefix: HotKeyCombo.findPrefix)
        HotKeyCombo.defaultExportPDFCombo.save(prefix: HotKeyCombo.exportPDFPrefix)
        HotKeyCombo.defaultExportMDCombo.save(prefix: HotKeyCombo.exportMDPrefix)
        HotKeyCombo.defaultToggleLatexCombo.save(prefix: HotKeyCombo.toggleLatexPrefix)
        let ok = onTryUpdateToggleHotKey?(HotKeyCombo.defaultCombo) ?? false
        onResumeGlobalHotKey?()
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
