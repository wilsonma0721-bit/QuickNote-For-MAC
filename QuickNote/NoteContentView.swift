//
//  NoteContentView.swift
//  QuickNote
//
//  面板內容（純 AppKit，無 SwiftUI / Combine）：
//  NSVisualEffectView 毛玻璃（透明度可調）
//  + NSStackView 工具列（快捷鍵設定 / 複製全部 / 清空）+ AlphaSlider
//  + NSTextView 純文字編輯器（Undo/Redo、Cmd+A/C/V/X）
//  + Finder 式臨時工作區（拖入/拖出/剪貼板收納/QuickLook）
//  + 可上下拖曳分隔線；視窗拉矮時高度自動夾緊，防 constraint conflict
//

import AppKit
import UniformTypeIdentifiers

protocol NoteContentViewDelegate: AnyObject {
    func noteDidChange(_ text: String)
    func noteViewDidRequestShowPanel()
}

final class NoteContentView: NSView {

    weak var delegate: NoteContentViewDelegate?

    private let textView = NSTextView()
    private let scrollView = NSScrollView()
    private var saveWorkItem: DispatchWorkItem?

    private let effectView = NSVisualEffectView()
    private let shelfView = FileShelfView()
    private let shelfHeader = NSTextField(labelWithString: "File Shelf")
    private var shelfHeightConstraint: NSLayoutConstraint!
    private var divider: SplitDividerView?
    private var alphaSlider: AlphaSlider!
    private var titleLabel: PassthroughLabel!
    private var titleResetWork: DispatchWorkItem?
    private var isExportingPDF = false
    private var flashMessage: FlashMessage?
    private var languageObserver: NSObjectProtocol?

    private var settingsButton: NSButton!
    private var copyButton: NSButton!
    private var clearButton: NSButton!
    private var pasteShelfButton: NSButton!
    private var clearShelfButton: NSButton!

    private enum FlashMessage {
        case exportedMD
        case exportingPDF
        case exportedPDF
        case pdfFailed

        var text: String {
            switch self {
            case .exportedMD: return L10n.flashExportedMD
            case .exportingPDF: return L10n.flashExportingPDF
            case .exportedPDF: return L10n.flashExportedPDF
            case .pdfFailed: return L10n.flashPDFExportFailed
            }
        }
    }

    // 查找（Chrome 式筆記高亮 + Finder 式工作區過濾）
    private var findBar: FindBarView?
    private var findMatches: [NSRange] = []
    private var findIndex = 0

    // LaTeX 渲染（單一數據源：textView.string 永遠是原始碼，渲染只改顯示層）
    private var isLatexRendered = false
    private lazy var latexPreviewView: LatexPreviewView = makeLatexPreview()

    private static let alphaKey = "QuickNote.glassAlpha"
    private static let shelfHeightKey = "QuickNote.shelfHeight"
    private static let defaultAlpha: CGFloat = 0.55
    private static let minEditorHeight: CGFloat = 120   // 編輯區最低保留高度

    private var glassAlpha: CGFloat {
        get {
            let v = UserDefaults.standard.object(forKey: Self.alphaKey) as? Double
            return CGFloat(v ?? Double(Self.defaultAlpha))
        }
        set {
            let clamped = min(max(newValue, 0.2), 1.0)
            UserDefaults.standard.set(Double(clamped), forKey: Self.alphaKey)
            effectView.alphaValue = clamped
        }
    }

    // MARK: - 初始化

    init(initialText: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.masksToBounds = true

        setupVisualEffect()
        setupTitleDrag()
        setupToolbar()
        setupEditor(initialText: initialText)
        setupShelf()
        setupFindBar()
        registerForDraggedTypes([.fileURL])
        applyLocalization()
        languageObserver = NotificationCenter.default.addObserver(
            forName: .quickNoteLanguageDidChange, object: nil, queue: .main
        ) { [weak self] _ in self?.applyLocalization() }
    }

    deinit {
        if let languageObserver { NotificationCenter.default.removeObserver(languageObserver) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - UI 建構

    private func setupVisualEffect() {
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.alphaValue = glassAlpha
        effectView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(effectView)
        NSLayoutConstraint.activate([
            effectView.topAnchor.constraint(equalTo: topAnchor),
            effectView.bottomAnchor.constraint(equalTo: bottomAnchor),
            effectView.leadingAnchor.constraint(equalTo: leadingAnchor),
            effectView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    /// 標題列拖拽視圖（工具列疊在其上；空白/標題不攔截 → 事件直達 drag.mouseDown）
    private let titleDragView = TitleBarDragView()

    private func setupTitleDrag() {
        titleDragView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleDragView)
        NSLayoutConstraint.activate([
            titleDragView.topAnchor.constraint(equalTo: topAnchor),
            titleDragView.leadingAnchor.constraint(equalTo: leadingAnchor),
            titleDragView.trailingAnchor.constraint(equalTo: trailingAnchor),
            titleDragView.heightAnchor.constraint(equalToConstant: 40),
        ])
    }

    /// 純 AppKit 工具列：標題 + 透明度滑桿 + 三個 SF Symbol 按鈕
    private func setupToolbar() {
        let title = PassthroughLabel(labelWithString: "Quick Note")
        title.font = .systemFont(ofSize: 11, weight: .semibold)
        title.textColor = .secondaryLabelColor
        // 260 > 滑桿偏好寬度(250)：窄視窗先縮滑桿，再截斷標題，
        // 避免同優先級爭搶寬度造成 ambiguous layout；仍低於 windowSizeStayPut(500)。
        title.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(260), for: .horizontal)
        title.lineBreakMode = .byTruncatingTail
        titleLabel = title

        alphaSlider = AlphaSlider()
        alphaSlider.minValue = 0.2
        alphaSlider.maxValue = 1.0
        alphaSlider.doubleValue = Double(glassAlpha)
        alphaSlider.refreshTooltip()   // init 階段以 0.0 生成的提示同步為實際值
        alphaSlider.controlSize = .mini
        alphaSlider.isContinuous = true
        alphaSlider.target = self
        alphaSlider.action = #selector(alphaSliderChanged)
        alphaSlider.onReset = { [weak self] in self?.resetGlassAlpha() }
        alphaSlider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        alphaSlider.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        settingsButton = makeIconButton(
            symbol: "keyboard",
            tip: L10n.toolbarSettingsTooltip,
            action: #selector(openHotKeySettings))
        copyButton = makeIconButton(
            symbol: "doc.on.doc",
            tip: L10n.toolbarCopyAllTooltip,
            action: #selector(copyAll))
        clearButton = makeIconButton(
            symbol: "trash",
            tip: L10n.toolbarClearTooltip,
            action: #selector(clearText))
        // 匯出 MD / 匯出 PDF / LaTeX 預覽：頂欄圖示已移除（界面精簡），
        // 功能全數保留，快捷鍵可在「快捷鍵設定」自訂

        // 頂欄乾淨重構：無 NSStackView、無任何子視圖反指窗口寬度的比例約束。
        // 控件直接掛 titleDragView（空白點擊仍落到 TitleBarDragView.mouseDown），
        // 全部用相對 titleDragView 的直接約束 → 280–1200pt 任意橫向拉伸零阻力
        for v in [title, alphaSlider, settingsButton, copyButton, clearButton] as [NSView] {
            // 直接約束佈局的控件全部關閉 autoresizing mask，尤其標題不可漏設，
            // 否則初始 frame 轉成的約束會與 leading / centerY 衝突，造成文字漂移。
            v.translatesAutoresizingMaskIntoConstraints = false
            titleDragView.addSubview(v)
        }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: titleDragView.leadingAnchor, constant: 12),
            title.centerYAnchor.constraint(equalTo: titleDragView.centerYAnchor),

            clearButton.trailingAnchor.constraint(equalTo: titleDragView.trailingAnchor, constant: -12),
            clearButton.centerYAnchor.constraint(equalTo: titleDragView.centerYAnchor),
            copyButton.trailingAnchor.constraint(equalTo: clearButton.leadingAnchor, constant: -8),
            copyButton.centerYAnchor.constraint(equalTo: titleDragView.centerYAnchor),
            settingsButton.trailingAnchor.constraint(equalTo: copyButton.leadingAnchor, constant: -8),
            settingsButton.centerYAnchor.constraint(equalTo: titleDragView.centerYAnchor),

            alphaSlider.leadingAnchor.constraint(equalTo: title.trailingAnchor, constant: 12),
            alphaSlider.centerYAnchor.constraint(equalTo: titleDragView.centerYAnchor),
            alphaSlider.trailingAnchor.constraint(lessThanOrEqualTo: settingsButton.leadingAnchor, constant: -10),
            alphaSlider.widthAnchor.constraint(greaterThanOrEqualToConstant: 48),
            alphaSlider.widthAnchor.constraint(lessThanOrEqualToConstant: 160),
            // 120pt 僅初始偏好（250）：絕不抵抗窗口放大或縮小
            alphaSlider.widthAnchor.constraint(equalToConstant: 120).withPriority(NSLayoutConstraint.Priority(250)),
        ])
    }

    private func makeIconButton(symbol: String, tip: String, action: Selector) -> NSButton {
        let b = PanelIconButton(title: "", target: self, action: action)
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
        b.imagePosition = .imageOnly
        b.isBordered = false
        b.contentTintColor = .secondaryLabelColor
        b.toolTip = tip
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 20).isActive = true
        return b
    }

    private func setupEditor(initialText: String) {
        textView.string = initialText
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.textColor = .labelColor
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.delegate = self
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true

        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)
    }

    // MARK: - LaTeX 渲染切換（顯示層切換，原始碼零改動）

    /// 懶建立預覽視圖：與 scrollView 完全重合的區域；
    /// 只把預覽插到 scrollView 之上即可——findBar 本就在最上層，
    /// titleDragView 位於 y:0..40 不與編輯區重疊；不再重排既有兄弟視圖，避免破壞約束
    private func makeLatexPreview() -> LatexPreviewView {
        let v = LatexPreviewView(frame: .zero)
        v.translatesAutoresizingMaskIntoConstraints = false
        v.isHidden = true
        addSubview(v, positioned: .above, relativeTo: scrollView)
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: topAnchor, constant: 40),
            v.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            v.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            v.bottomAnchor.constraint(equalTo: divider?.topAnchor ?? bottomAnchor, constant: -2),
        ])
        return v
    }

    /// 快捷鍵設定變更後的提示刷新入口（頂欄已無功能圖示，保留掛點以備擴充）
    func refreshHotKeyTooltips() {}

    @objc private func applyLocalization() {
        shelfHeader.stringValue = L10n.shelfHeader
        updateButton(settingsButton, symbol: "keyboard", tip: L10n.toolbarSettingsTooltip)
        updateButton(copyButton, symbol: "doc.on.doc", tip: L10n.toolbarCopyAllTooltip)
        updateButton(clearButton, symbol: "trash", tip: L10n.toolbarClearTooltip)
        updateButton(pasteShelfButton, symbol: "doc.on.clipboard", tip: L10n.shelfPasteTooltip)
        updateButton(clearShelfButton, symbol: "xmark.bin", tip: L10n.shelfClearTooltip)
        alphaSlider.refreshTooltip()
        if let flashMessage { titleLabel.stringValue = flashMessage.text }
    }

    private func updateButton(_ button: NSButton, symbol: String, tip: String) {
        button.toolTip = tip
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
    }

    /// 無按鈕時代的輕量反饋：標題短暫變提示字，1.2s 自動還原
    private func flashTitle(_ message: FlashMessage, color: NSColor = .secondaryLabelColor) {
        titleResetWork?.cancel()
        flashMessage = message
        titleLabel.stringValue = message.text
        titleLabel.textColor = color
        let work = DispatchWorkItem { [weak self] in
            self?.flashMessage = nil
            self?.titleLabel.stringValue = "Quick Note"
            self?.titleLabel.textColor = .secondaryLabelColor
        }
        titleResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    private func editorScrollFraction() -> CGFloat {
        let clip = scrollView.contentView
        let docH = textView.frame.height
        let visibleH = clip.bounds.height
        let maxScroll = max(docH - visibleH, 0)
        return maxScroll > 0 ? clip.bounds.origin.y / maxScroll : 0
    }

    private func restoreEditorScroll(_ fraction: CGFloat) {
        let clip = scrollView.contentView
        let maxScroll = max(textView.frame.height - clip.bounds.height, 0)
        clip.scroll(to: NSPoint(x: 0, y: fraction * maxScroll))
        scrollView.reflectScrolledClipView(clip)
    }

    /// 工具列按鈕 / 面板快捷鍵 / 主選單共用入口
    @objc func toggleLatexRender() {
        if window?.isVisible != true {
            delegate?.noteViewDidRequestShowPanel()
        }
        window?.makeKey()

        if !isLatexRendered {
            // 源碼 → 渲染：記捲動比例 → 隱藏編輯器 → 渲染 → 恢復比例 → 焦点交預覽
            let fraction = editorScrollFraction()
            flushSave()   // 先落地原始碼（渲染態下 note.md 仍與編輯器一致）
            scrollView.isHidden = true
            let preview = latexPreviewView   // 懒建立時已一次性掛到正確層級
            preview.isHidden = false
            preview.onRenderReady = { [weak preview] in
                preview?.restoreScrollFraction(fraction)
            }
            preview.render(text: textView.string)
            preview.focusPreview()
            isLatexRendered = true
        } else {
            // 渲染 → 源碼：記預覽捲動（非同步快取）→ 還原編輯器與焦點
            let preview = latexPreviewView
            preview.scrollFraction { [weak self] fraction in
                // 回呼到達時已切回源碼態（isLatexRendered == false）才恢復；
                // 若期間又切回渲染態則丟棄，避免把編輯器捲到錯誤位置
                guard let self, !self.isLatexRendered else { return }
                self.restoreEditorScroll(fraction)
            }
            preview.isHidden = true
            scrollView.isHidden = false
            isLatexRendered = false
            focusEditor()   // 游標立即可繼續編輯原 LaTeX
        }
    }

    /// 查找/清空等需要編輯器的操作前：安全退出渲染態
    private func exitLatexRenderIfNeeded() {
        guard isLatexRendered else { return }
        latexPreviewView.isHidden = true
        scrollView.isHidden = false
        isLatexRendered = false
    }

    private func setupShelf() {
        shelfHeader.font = .systemFont(ofSize: 10, weight: .semibold)
        shelfHeader.textColor = .tertiaryLabelColor
        shelfHeader.translatesAutoresizingMaskIntoConstraints = false
        addSubview(shelfHeader)

        pasteShelfButton = makeIconButton(
            symbol: "doc.on.clipboard",
            tip: L10n.shelfPasteTooltip,
            action: #selector(pasteIntoShelf))
        clearShelfButton = makeIconButton(
            symbol: "xmark.bin",
            tip: L10n.shelfClearTooltip,
            action: #selector(clearShelf))
        addSubview(pasteShelfButton)
        addSubview(clearShelfButton)

        shelfView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(shelfView)

        let divider = SplitDividerView()
        divider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(divider)
        self.divider = divider

        let savedHeight = UserDefaults.standard.object(forKey: Self.shelfHeightKey) as? Double ?? 120
        shelfHeightConstraint = shelfView.heightAnchor.constraint(
            equalToConstant: max(CGFloat(savedHeight), SplitDividerView.minShelfHeight))
        // 450 < windowSizeStayPut(500)：拉高工作區後縮矮視窗，Auto Layout 讓步給
        // 視窗尺寸而非反拉視窗；下方兩條 999 下限保住工作區/編輯區最低可用高度
        shelfHeightConstraint.priority = NSLayoutConstraint.Priority(450)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor, constant: 40),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            scrollView.bottomAnchor.constraint(equalTo: divider.topAnchor, constant: -2),

            divider.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            divider.heightAnchor.constraint(equalToConstant: SplitDividerView.hotZoneHeight),
            divider.bottomAnchor.constraint(equalTo: shelfHeader.topAnchor, constant: -4),

            shelfHeader.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            shelfHeader.bottomAnchor.constraint(equalTo: shelfView.topAnchor, constant: -2),
            clearShelfButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            clearShelfButton.centerYAnchor.constraint(equalTo: shelfHeader.centerYAnchor),
            pasteShelfButton.trailingAnchor.constraint(equalTo: clearShelfButton.leadingAnchor, constant: -8),
            pasteShelfButton.centerYAnchor.constraint(equalTo: shelfHeader.centerYAnchor),

            shelfView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            shelfView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            shelfView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            shelfHeightConstraint,
            // 999 下限：極限縮矮時工作區/編輯區仍保住最低可用高度（讓步的是 450 的保存高度）
            shelfView.heightAnchor.constraint(greaterThanOrEqualToConstant: SplitDividerView.minShelfHeight).withPriority(NSLayoutConstraint.Priority(999)),
            scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 80).withPriority(NSLayoutConstraint.Priority(999)),
        ])

        divider.currentHeight = { [weak self] in
            self?.shelfHeightConstraint.constant ?? 120
        }
        divider.maxHeight = { [weak self] in self?.maxShelfHeight() ?? 400 }
        divider.onHeightChanged = { [weak self] h in
            self?.shelfHeightConstraint.constant = h
        }
        divider.onDragEnded = { [weak self] h in
            UserDefaults.standard.set(Double(h), forKey: Self.shelfHeightKey)
            self?.layoutDidChange()
        }
    }

    // MARK: - 高度夾緊（視窗拉矮時防 Auto Layout 衝突 / 編輯區被擠沒）

    /// 工作區高度上限：可用高度的 60%，且保證編輯區 ≥ 120pt
    private func maxShelfHeight() -> CGFloat {
        // 固定開銷：標題 40 + 分隔線間距 2 + 熱區 8 + 間距 4 + 標題列 16 + 間距 2 + 底 6
        let fixed: CGFloat = 40 + 2 + SplitDividerView.hotZoneHeight + 4 + 16 + 2 + 6
        let available = bounds.height - fixed
        return max(SplitDividerView.minShelfHeight,
                   min(available * 0.6, available - Self.minEditorHeight))
    }

    /// 視窗尺寸變動 / 分隔線拖曳結束時呼叫（windowDidResize / onDragEnded 已覆蓋全部入口）
    func layoutDidChange() {
        // 提前佈局（bounds 未就緒）時不夾緊，避免把使用者保存高度覆蓋成最小值
        guard bounds.height > 100 else { return }
        let upper = maxShelfHeight()
        if shelfHeightConstraint.constant > upper {
            shelfHeightConstraint.constant = upper
        }
        // 極窄視窗（< 240pt）放不下查找條 → 自動收起並還原高亮/過濾
        if bounds.width < 240, let bar = findBar, !bar.isHidden {
            closeFind()
        }
    }

    // MARK: - 工具列動作

    @objc private func alphaSliderChanged() {
        glassAlpha = CGFloat(alphaSlider.doubleValue)
        alphaSlider.refreshTooltip()
    }

    func resetGlassAlpha() {
        glassAlpha = Self.defaultAlpha
        alphaSlider.doubleValue = Double(Self.defaultAlpha)
        alphaSlider.refreshTooltip()
    }

    @objc private func openHotKeySettings() {
        HotKeySettingsWindowController.shared.show()
    }

    @objc private func copyAll() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(textView.string, forType: .string)
    }

    @objc private func clearText() {
        let range = NSRange(location: 0, length: textView.string.utf16.count)
        if textView.shouldChangeText(in: range, replacementString: "") {
            textView.textStorage?.replaceCharacters(in: range, with: "")
            textView.didChangeText()   // 留在 Undo 堆疊，可 Cmd+Z 復原
            // 渲染態下清空 → 自動回源碼可編輯狀態（Undo 仍可整段復原）
            exitLatexRenderIfNeeded()
            focusEditor()
        }
    }

    /// 共用匯出路徑產生器：首個非空行清洗為合法檔名，「下載」資料夾自動防重名遞增（-2、-3…）
    private func makeExportURL(forText text: String, fileExtension ext: String) -> URL? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        let firstLine = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty }) ?? "QuickNote"

        var title = firstLine
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .filter { !$0.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) }
            .trimmingCharacters(in: .whitespaces)
        // 去掉首尾 . 與 #：防寫出隱藏檔（.env）或無效名（. / ..）
        while let f = title.first, f == "." || f == "#" { title.removeFirst() }
        while let l = title.last, l == "." || l == "#" { title.removeLast() }
        title = title.trimmingCharacters(in: .whitespaces)
        if title.count > 40 { title = String(title.prefix(40)).trimmingCharacters(in: .whitespaces) }
        if title.isEmpty { title = "QuickNote" }

        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var url = dir.appendingPathComponent(title).appendingPathExtension(ext)
        var i = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(title)-\(i)").appendingPathExtension(ext)
            i += 1
        }
        return url
    }

    /// 匯出目前筆記為 .md 到「下載」資料夾；不彈視窗，圖示短暫變勾勾表示成功
    @objc func exportMarkdown() {
        let text = textView.string
        guard let url = makeExportURL(forText: text, fileExtension: "md") else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            flashTitle(.exportedMD, color: .systemGreen)
        } catch {
            NSSound.beep()   // 寫入失敗只出提示音，不彈視窗
        }
    }

    /// 渲染 Markdown + LaTeX 並匯出向量 PDF 至「下載」資料夾（預設 ⌘⇧E，經 responder chain 派發）
    @objc func exportPDF() {
        guard !isExportingPDF else { return }
        let text = textView.string
        guard let initialURL = makeExportURL(forText: text, fileExtension: "pdf") else { return }

        isExportingPDF = true
        flashTitle(.exportingPDF)

        PDFExporter.export(markdown: text, to: initialURL) { [weak self] result in
            guard let self else { return }
            self.isExportingPDF = false
            switch result {
            case .success:
                self.flashTitle(.exportedPDF, color: .systemGreen)
            case .failure(let error):
                NSLog("QuickNote: PDF 匯出失敗：\(error.localizedDescription)")
                self.flashTitle(.pdfFailed, color: .systemRed)
                NSSound.beep()
            }
        }
    }

    /// 供 FloatingPanel 硬體鍵碼路由：複製工作區選中檔案到剪貼板
    func copySelectedShelfFiles() { shelfView.copySelected() }

    /// 供 FloatingPanel 硬體鍵碼路由：全選工作區列表
    func selectAllShelfFiles() { shelfView.selectAllRows() }

    @objc private func pasteIntoShelf() {
        // 存儲層已內置：檔案 URL → PDF → 圖片 → 純文字落盤 .txt 的完整優先級
        _ = FileShelfStore.shared.addFromPasteboard(.general, ignoringText: true)
    }

    @objc private func clearShelf() {
        let store = FileShelfStore.shared
        // 查找過濾中：只清空目前可見（匹配）的條目，被隱藏檔案絕不動
        let targets = shelfView.visibleItems
        guard !targets.isEmpty else { return }
        let filtered = shelfView.filterKeyword?.isEmpty == false
        let alert = NSAlert()
        alert.messageText = filtered ? L10n.clearFindResultsTitle : L10n.clearShelfTitle
        alert.informativeText = filtered
            ? L10n.clearFilteredMessage(count: targets.count)
            : L10n.clearShelfMessage(count: targets.count)
        alert.addButton(withTitle: L10n.clearButton)
        alert.addButton(withTitle: L10n.cancelButton)
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            store.remove(targets)   // 批量：1 次 persist + 1 次 reload
            if !shelfView.visibleItems.isEmpty || !filtered && !store.items.isEmpty {
                NSSound.beep()   // 仍有殘留 = 有檔案被佔用送回收失敗
            }
        }
    }

    // MARK: - 查找（⌘F 呼出；Esc 關閉）
    //
    //  筆記區：NSLayoutManager 臨時屬性高亮（不觸碰 textStorage 內容，
    //  零影響編輯/選取/貼上/換行；關閉時移除屬性即完全還原）。
    //  工作區：FileShelfView.filterKeyword 實時過濾檔名。

    /// 查找條懸浮於標題列右側，平時隱藏，不新增任何工具列按鈕
    private func setupFindBar() {
        let bar = FindBarView(frame: .zero)
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.isHidden = true
        bar.onChange = { [weak self] kw in
            // IME 組合中（拼音未上屏）不觸發搜索；上屏時 controlTextDidChange 會再回調
            if (self?.findBar?.field.currentEditor() as? NSTextView)?.hasMarkedText() == true { return }
            self?.updateFind(keyword: kw, jump: true)
        }
        bar.onNext = { [weak self] in self?.stepFind(1) }
        bar.onPrevious = { [weak self] in self?.stepFind(-1) }
        bar.onClose = { [weak self] in self?.closeFind() }
        addSubview(bar)
        NSLayoutConstraint.activate([
            // 查找條置於 40pt 標題列中央（24pt 高，上下各 8pt），
            // 右緣退 14pt、上緣退 8pt，完全避開 EdgeResizeContainerView 頂邊 8pt
            // 與右上角 14×14pt 縮放攔截熱區，避免 ^ / v / × 首擊被縮放容器截走。
            bar.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            bar.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 60),
            bar.heightAnchor.constraint(equalToConstant: 24),
            bar.widthAnchor.constraint(lessThanOrEqualToConstant: 260),
        ])
        findBar = bar
    }

    /// 面板內查找快捷鍵入口（主選單 key equivalent 經 responder chain 派發）
    @objc func openFind() {
        guard let bar = findBar else { return }
        // 面板隱藏時主選單也能路由到此（視圖仍在響應鏈）→ 經委派安全喚醒
        if window?.isVisible != true {
            delegate?.noteViewDidRequestShowPanel()
        }
        window?.makeKey()
        // 渲染態下查找 → 先切回源碼（NSLayoutManager 高亮與實時編輯需要編輯器）
        exitLatexRenderIfNeeded()
        // 觸發前若編輯器有選取文字（單行）→ 自動填入搜索框
        let sel = textView.selectedRange()
        if sel.length > 0,
           let selected = (textView.string as NSString?)
            .flatMap({ $0.substring(with: sel) }),
           !selected.contains("\n"), !selected.isEmpty {
            bar.field.stringValue = selected
        }
        bar.isHidden = false
        updateFind(keyword: bar.field.stringValue, jump: true)
        bar.focusField()
    }

    private func updateFind(keyword: String, jump: Bool) {
        guard textView.layoutManager != nil else { return }
        // 高亮清除統一交給 applyFindHighlights（避免同一輪清兩次）
        findMatches = []
        let oldIndex = findIndex
        findIndex = 0

        let ns = textView.string as NSString
        let full = NSRange(location: 0, length: ns.length)
        if !keyword.isEmpty {
            var search = full
            while search.length > 0 {
                let r = ns.range(of: keyword, options: .caseInsensitive, range: search)
                if r.location == NSNotFound { break }
                findMatches.append(r)
                let next = NSMaxRange(r)
                search = NSRange(location: next, length: ns.length - next)
            }
        }

        // 工作區：Finder 式實時過濾（空詞 = 顯示全部）
        shelfView.filterKeyword = keyword.isEmpty ? nil : keyword

        if jump, !findMatches.isEmpty {
            // 跳到離原游標最近（含其後）的匹配，貼近 Chrome 體驗
            let cursor = textView.selectedRange().location
            findIndex = findMatches.firstIndex(where: { $0.location >= cursor }) ?? 0
        } else {
            // 邊搜邊改：保留原序號（鉗制在新匹配數內），不每次彈回第 1 個
            findIndex = min(oldIndex, max(0, findMatches.count - 1))
        }
        applyFindHighlights(scroll: jump)
    }

    private func stepFind(_ delta: Int) {
        guard !findMatches.isEmpty else { return }   // 零匹配：靜默忽略，無越界
        findIndex = (findIndex + delta + findMatches.count) % findMatches.count
        applyFindHighlights(scroll: true)
    }

    private func applyFindHighlights(scroll: Bool) {
        guard let lm = textView.layoutManager else { return }
        let full = NSRange(location: 0, length: textView.textStorage?.length ?? 0)
        lm.removeTemporaryAttribute(.backgroundColor, forCharacterRange: full)
        let matchColor = NSColor.systemYellow.withAlphaComponent(0.35)
        let currentColor = NSColor.systemOrange.withAlphaComponent(0.75)
        for (i, r) in findMatches.enumerated() {
            lm.addTemporaryAttribute(.backgroundColor,
                                     value: i == findIndex ? currentColor : matchColor,
                                     forCharacterRange: r)
        }
        findBar?.setCount(current: findMatches.isEmpty ? 0 : findIndex + 1,
                          total: findMatches.count)
        if scroll, findMatches.indices.contains(findIndex) {
            // 只滾動不改選取 → 不干擾原有選字狀態。
            // 用字形矩形上下外擴 24pt（字元索引 ±1 會切裂 Emoji 代理對，且行中無垂直效果）
            let r = findMatches[findIndex]
            if let lm = textView.layoutManager, let tc = textView.textContainer {
                let glyphRange = lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil)
                var rect = lm.boundingRect(forGlyphRange: glyphRange, in: tc)
                rect.origin.x += textView.textContainerOrigin.x
                rect.origin.y += textView.textContainerOrigin.y
                rect = rect.insetBy(dx: 0, dy: -24)
                textView.scrollToVisible(rect)
            } else {
                textView.scrollRangeToVisible(r)
            }
        }
    }

    private func closeFind() {
        if let lm = textView.layoutManager {
            lm.removeTemporaryAttribute(.backgroundColor,
                forCharacterRange: NSRange(location: 0, length: textView.textStorage?.length ?? 0))
        }
        findMatches = []
        findIndex = 0
        shelfView.filterKeyword = nil
        findBar?.field.stringValue = ""
        findBar?.setCount(current: 0, total: 0)
        findBar?.isHidden = true
        window?.makeFirstResponder(textView)
    }

    // MARK: - 對外

    func focusEditor() {
        // 渲染態下編輯器隱藏：焦點交預覽，防止面板重顯後按鍵盲打進看不見的源碼
        if isLatexRendered {
            latexPreviewView.focusPreview()
        } else {
            window?.makeFirstResponder(textView)
        }
    }

    func flushSave() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        delegate?.noteDidChange(textView.string)
    }

    // MARK: - 拖放收納（整個面板都是目標）

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if let sourceView = sender.draggingSource as? NSView, sourceView.window === window {
            return []   // 自己拖出的檔案不回收
        }
        return sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self],
                                                       options: [.urlReadingFileURLsOnly: true]) ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let sourceView = sender.draggingSource as? NSView, sourceView.window === window {
            return false
        }
        guard let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else {
            return false
        }
        return !FileShelfStore.shared.add(urls: urls).isEmpty
    }
}

// MARK: - 即時自動儲存（0.25s 防抖；App 終止時 flushSave 立即落地）

extension NoteContentView: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        // 查找開著時編輯文字 → 高亮與計數即時跟隨（不跳轉，避免打斷輸入）
        if let bar = findBar, !bar.isHidden {
            updateFind(keyword: bar.field.stringValue, jump: false)
        }
        saveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.delegate?.noteDidChange(self.textView.string)
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }
}

// MARK: - 鼠標穿透輔助（標題列空白點擊直達 TitleBarDragView）

/// 標題文字：視覺保留、點擊穿透
final class PassthroughLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// nonactivatingPanel 未聚焦時，工具列/工作區圖示按鈕首擊即生效
private final class PanelIconButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - 透明度滑桿（Hover 顯示百分比；雙擊恢復預設，無額外按鈕）

final class AlphaSlider: NSSlider {

    var onReset: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        toolTip = tooltipText()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func refreshTooltip() { toolTip = tooltipText() }

    private func tooltipText() -> String {
        L10n.alphaTooltip(percent: Int((doubleValue * 100).rounded()))
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onReset?()
            return
        }
        super.mouseDown(with: event)
        refreshTooltip()
    }
}

// MARK: - 約束優先級小工具

private extension NSLayoutConstraint {
    func withPriority(_ p: NSLayoutConstraint.Priority) -> NSLayoutConstraint {
        priority = p
        return self
    }
}
