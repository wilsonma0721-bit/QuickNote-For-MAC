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

    private enum RecordingTarget: Equatable {
        case toggle
        case find
        case exportPDF
        case exportMD
        case toggleLatex

        var displayName: String {
            switch self {
            case .toggle: return "顯示/隱藏"
            case .find: return "查找"
            case .exportPDF: return "匯出 PDF"
            case .exportMD: return "匯出 Markdown"
            case .toggleLatex: return "LaTeX 公式切換"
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

    private var recordingTarget: RecordingTarget?
    private var keyMonitor: Any?

    // MARK: - 顯示視窗

    func show() {
        if window == nil { buildWindow() }
        refreshLabels()
        statusLabel.stringValue = "點「變更…」後按下新組合鍵（需含 ⌘ ⌥ ⌃ 至少一個；F1–F12 可單獨使用）"
        statusLabel.textColor = .secondaryLabelColor
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        stopRecording()
    }

    // MARK: - 建構 UI

    private func buildWindow() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 400),
                         styleMask: [.titled, .closable],
                         backing: .buffered, defer: false)
        w.title = "快捷鍵設定"
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.level = .floating

        let content = NSView(frame: w.contentView!.bounds)

        toggleValueLabel = makeValueLabel()
        toggleChangeButton = makeChangeButton(action: #selector(startToggleRecording))
        let toggleRow = makeRow(title: "顯示 / 隱藏面板",
                                value: toggleValueLabel, button: toggleChangeButton)

        findValueLabel = makeValueLabel()
        findChangeButton = makeChangeButton(action: #selector(startFindRecording))
        let findRow = makeRow(title: "查找",
                              value: findValueLabel, button: findChangeButton)

        exportPDFValueLabel = makeValueLabel()
        exportPDFChangeButton = makeChangeButton(action: #selector(startExportPDFRecording))
        let exportPDFRow = makeRow(title: "匯出 PDF",
                                   value: exportPDFValueLabel, button: exportPDFChangeButton)

        exportMDValueLabel = makeValueLabel()
        exportMDChangeButton = makeChangeButton(action: #selector(startExportMDRecording))
        let exportMDRow = makeRow(title: "匯出 Markdown",
                                  value: exportMDValueLabel, button: exportMDChangeButton)

        toggleLatexValueLabel = makeValueLabel()
        toggleLatexChangeButton = makeChangeButton(action: #selector(startToggleLatexRecording))
        let toggleLatexRow = makeRow(title: "LaTeX 公式切換",
                                     value: toggleLatexValueLabel, button: toggleLatexChangeButton)

        let hint = NSTextField(wrappingLabelWithString: "按快捷鍵顯示懸浮面板並聚焦輸入框，再按一次隱藏。查找、匯出 Markdown / PDF 與 LaTeX 公式切換快捷鍵於面板內生效。注意：全局鍵若用單 ⌘+字母（如 ⌘N）會覆蓋其他 App 的同名快捷鍵，建議搭配 ⌥ 或 ⌃。")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .tertiaryLabelColor
        hint.translatesAutoresizingMaskIntoConstraints = false

        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 3   // 5 組快捷鍵「回復預設」提示較長，3 行防截斷
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let resetButton = NSButton(title: "回復預設", target: self,
                                   action: #selector(resetDefaults))
        resetButton.bezelStyle = .rounded
        resetButton.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [toggleRow, findRow, exportMDRow, exportPDFRow, toggleLatexRow,
                                        hint, statusLabel, resetButton])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            statusLabel.widthAnchor.constraint(equalToConstant: 380),
            hint.widthAnchor.constraint(equalToConstant: 380),
        ])

        w.contentView = content
        window = w
    }

    private func makeValueLabel() -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.font = .monospacedSystemFont(ofSize: 14, weight: .medium)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 120).isActive = true
        return label
    }

    private func makeChangeButton(action: Selector) -> NSButton {
        let b = NSButton(title: "變更…", target: self, action: action)
        b.bezelStyle = .rounded
        b.translatesAutoresizingMaskIntoConstraints = false
        return b
    }

    private func makeRow(title: String, value: NSTextField, button: NSButton) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 130).isActive = true
        let row = NSStackView(views: [label, value, button])
        row.orientation = .horizontal
        row.spacing = 10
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

        button.title = "按新組合鍵…"
        label.stringValue = "…"
        statusLabel.stringValue = "請直接按下新的快捷鍵組合；Esc 取消"
        statusLabel.textColor = .secondaryLabelColor

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let activeTarget = self.recordingTarget else { return event }

            if event.keyCode == UInt16(kVK_Escape) {
                self.stopRecording()
                self.refreshLabels()
                self.statusLabel.stringValue = "已取消"
                return nil
            }

            let mods = HotKeyCombo.carbonModifiers(from: event.modifierFlags)
            let combo = HotKeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: mods)

            // F1–F12 可單獨或搭配任意修飾鍵；一般鍵必須含 ⌘⌥⌃ 之一（防純 ⇧ 吞字）
            let hasStrongMod = mods & UInt32(cmdKey | optionKey | controlKey) != 0
            guard hasStrongMod || combo.isFunctionKey else {
                self.statusLabel.stringValue = "需搭配 ⌘ / ⌥ / ⌃ 至少一個（F1–F12 可單獨使用）"
                self.statusLabel.textColor = .systemOrange
                return nil
            }

            // 死鍵守衛：選單映射不到的鍵保存後會靜默失效
            guard !combo.menuKeyEquivalent.isEmpty else {
                self.statusLabel.stringValue = "此按鍵不支持作為快捷鍵，請換一組"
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
                self.statusLabel.stringValue = "與「\(conflict.0.displayName)」快捷鍵重複，請換一組"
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
                    self.statusLabel.stringValue = "\(combo.displayString) 已被系統編輯/面板內建功能佔用，請換一組"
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
        toggleChangeButton?.title = "變更…"
        findChangeButton?.title = "變更…"
        exportPDFChangeButton?.title = "變更…"
        exportMDChangeButton?.title = "變更…"
        toggleLatexChangeButton?.title = "變更…"
        if wasRecording { onResumeGlobalHotKey?() }
    }

    private func apply(_ combo: HotKeyCombo, target: RecordingTarget) {
        switch target {
        case .find:
            combo.save(prefix: HotKeyCombo.findPrefix)
            onHotKeysChanged?()
            stopRecording(); refreshLabels()
            statusLabel.stringValue = "已生效：\(combo.displayString)（查找）"
            statusLabel.textColor = .systemGreen

        case .exportPDF:
            combo.save(prefix: HotKeyCombo.exportPDFPrefix)
            onHotKeysChanged?()
            stopRecording(); refreshLabels()
            statusLabel.stringValue = "已生效：\(combo.displayString)（匯出 PDF）"
            statusLabel.textColor = .systemGreen

        case .exportMD:
            combo.save(prefix: HotKeyCombo.exportMDPrefix)
            onHotKeysChanged?()
            stopRecording(); refreshLabels()
            statusLabel.stringValue = "已生效：\(combo.displayString)（匯出 Markdown）"
            statusLabel.textColor = .systemGreen

        case .toggleLatex:
            combo.save(prefix: HotKeyCombo.toggleLatexPrefix)
            onHotKeysChanged?()
            stopRecording(); refreshLabels()
            statusLabel.stringValue = "已生效：\(combo.displayString)（LaTeX 公式切換）"
            statusLabel.textColor = .systemGreen

        case .toggle:
            let old = HotKeyCombo.load()
            let ok = onTryUpdateToggleHotKey?(combo) ?? false
            stopRecording(); refreshLabels()
            if ok {
                statusLabel.stringValue = "已生效：\(combo.displayString)"
                statusLabel.textColor = .systemGreen
            } else {
                let now = HotKeyCombo.load()
                statusLabel.stringValue = "「\(combo.displayString)」註冊失敗（可能被其他 App 佔用），已保留 \(now == old ? old.displayString : now.displayString)"
                statusLabel.textColor = .systemRed
            }
        }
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
            ? "已回復預設：\(HotKeyCombo.defaultCombo.displayString)（顯示/隱藏）、\(HotKeyCombo.defaultFindCombo.displayString)（查找）、\(HotKeyCombo.defaultExportMDCombo.displayString)（匯出 MD）、\(HotKeyCombo.defaultExportPDFCombo.displayString)（匯出 PDF）、\(HotKeyCombo.defaultToggleLatexCombo.displayString)（LaTeX）"
            : "面板快捷鍵已回復預設；顯示/隱藏預設鍵被佔用，保留原鍵"
        statusLabel.textColor = ok ? .secondaryLabelColor : .systemOrange
    }
}
