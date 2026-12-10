//
//  FindBarView.swift
//  QuickNote
//
//  緊湊查找條（純原生 AppKit，零依賴）：
//  輸入框 + 匹配計數（1/5）+ ↑↓ 循環跳轉 + × 關閉。
//  半透明毛玻璃底（NSVisualEffectView），懸浮於標題列右側。
//  Enter / ↓ = 下一個；Shift+Enter / ↑ = 上一個；Esc = 關閉。
//

import AppKit
import Carbon.HIToolbox

final class FindBarView: NSVisualEffectView, NSTextFieldDelegate {

    let field = NSTextField()
    private let countLabel = NSTextField(labelWithString: "")
    private var upButton: FindBarButton!
    private var downButton: FindBarButton!
    private var closeButton: FindBarButton!
    private var languageObserver: NSObjectProtocol?
    var onChange: ((String) -> Void)?
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onClose: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        material = .hudWindow
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.separatorColor.cgColor

        field.font = .systemFont(ofSize: 12)
        field.delegate = self
        field.focusRingType = .none
        field.isBordered = false
        field.drawsBackground = false
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.translatesAutoresizingMaskIntoConstraints = false
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        countLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        countLabel.textColor = .secondaryLabelColor
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        upButton = makeButton(symbol: "chevron.up", tip: L10n.findPreviousTip,
                              action: #selector(prevPressed))
        downButton = makeButton(symbol: "chevron.down", tip: L10n.findNextTip,
                                action: #selector(nextPressed))
        closeButton = makeButton(symbol: "xmark", tip: L10n.findCloseTip,
                                 action: #selector(closePressed))

        let stack = NSStackView(views: [field, countLabel, upButton, downButton, closeButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4
        // 24pt 查找條：上下各 1pt、左 8pt、右 4pt，按鈕固定 20×22 仍完整可點。
        stack.edgeInsets = NSEdgeInsets(top: 1, left: 8, bottom: 1, right: 4)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            ])
        // 窄視窗時允許輸入框被壓短（可破約束），避免整條查找列約束衝突
        let minField = field.widthAnchor.constraint(greaterThanOrEqualToConstant: 56)
        minField.priority = NSLayoutConstraint.Priority(999)
        minField.isActive = true

        applyLocalization()
        languageObserver = NotificationCenter.default.addObserver(
            forName: .quickNoteLanguageDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            self?.applyLocalization()
        }
    }

    deinit {
        if let languageObserver {
            NotificationCenter.default.removeObserver(languageObserver)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 只更新文案，不改動 v1.2.8 的任何 Auto Layout / 熱區設定。
    private func applyLocalization() {
        field.placeholderString = L10n.findPlaceholder
        setButtonTip(upButton, L10n.findPreviousTip)
        setButtonTip(downButton, L10n.findNextTip)
        setButtonTip(closeButton, L10n.findCloseTip)
    }

    private func setButtonTip(_ button: FindBarButton?, _ tip: String) {
        guard let button else { return }
        button.toolTip = tip
        button.image = NSImage(systemSymbolName: button.symbolName,
                               accessibilityDescription: tip)
    }

    /// 非激活懸浮面板中首擊也先命中查找條本身，不被窗口激活流程吞掉
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 掛載進視窗取得正確 effectiveAppearance 時立即重解析邊框色（防深色下首開偏亮）
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            self.layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }

    /// 深淺色切換時刷新邊框色（cgColor 不會自動跟隨動態 NSColor）
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            self.layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }

    private func makeButton(symbol: String, tip: String, action: Selector) -> FindBarButton {
        let b = FindBarButton(title: "", target: self, action: action)
        b.symbolName = symbol
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
        b.imagePosition = .imageOnly
        b.isBordered = false
        b.contentTintColor = .secondaryLabelColor
        b.toolTip = tip
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 20).isActive = true
        b.heightAnchor.constraint(equalToConstant: 22).isActive = true
        return b
    }

    func setCount(current: Int, total: Int) {
        if total == 0 {
            countLabel.stringValue = field.stringValue.isEmpty ? "" : "0/0"
            countLabel.textColor = field.stringValue.isEmpty
                ? .secondaryLabelColor : .systemRed
        } else {
            countLabel.stringValue = "\(current)/\(total)"
            countLabel.textColor = .secondaryLabelColor
        }
    }

    func focusField() {
        window?.makeFirstResponder(field)
        // 全選填入的文字，方便直接改詞
        field.currentEditor()?.selectAll(nil)
    }

    // MARK: 輸入即時回调
    func controlTextDidChange(_ obj: Notification) {
        onChange?(field.stringValue)
    }

    // MARK: 鍵盤：Enter / Shift+Enter / Esc / ↑↓
    func control(_ control: NSControl, textView: NSTextView,
                 doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            if NSEvent.modifierFlags.contains(.shift) { onPrevious?() } else { onNext?() }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            onClose?()
            return true
        case #selector(NSResponder.moveUp(_:)):
            onPrevious?()
            return true
        case #selector(NSResponder.moveDown(_:)):
            onNext?()
            return true
        default:
            return false
        }
    }

    @objc private func prevPressed() { onPrevious?() }
    @objc private func nextPressed() { onNext?() }
    @objc private func closePressed() { onClose?() }
}

/// 無邊框 SF Symbol 按鈕：nonactivatingPanel 未聚焦時首擊即響應，
/// 22pt 固定高度保證圖示外的上下邊緣仍可點擊。
private final class FindBarButton: NSButton {
    var symbolName: String = ""
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
