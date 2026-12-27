//
//  LatexPreviewView.swift
//  QuickNote
//
//  LaTeX 公式渲染預覽（純 AppKit + 系統 WebKit，無第三方 Swift 依賴）：
//  ・完整文件可直接預覽本機排版的 PDF，其他內容使用 LatexRenderEngine。
//  ・透明 WKWebView 疊毛玻璃：drawsBackground=false + CSS transparent；
//    深淺色跟隨系統（viewDidChangeEffectiveAppearance → JS 換主題類）。
//  ・載入策略：輕量占位「正在載入排版引擎…」，嚴格等 marked（非完整 LaTeX 時）、
//    KaTeX JS、KaTeX CSS、document.fonts.ready 全部就緒後一次性正式渲染；
//    每 CDN 節點 8000ms 超時、三 CDN 依次兜底；僅全部失敗（真離線）才啟用
//    Unicode 降級並於頂部顯示半透明小字「離線模式」。
//  ・資源等待期間多次切換/修改 → 只保留最新 pending Base64，就緒後渲染最新一份。
//  ・單一數據源：只讀 textView.string，絕不回頭改 textStorage / note.md。
//  ・安全：外鏈交 NSWorkspace；拒絕檔案拖放導航；弱引用橋防循環引用。
//

import AppKit
import WebKit
import PDFKit

final class LatexPreviewView: NSView, WKNavigationDelegate, WKScriptMessageHandler {

    private static let bridgeName = "latexBridge"

    private var webView: WKWebView?
    private var webTop: NSLayoutConstraint?
    private var pdfView: PDFView?
    private var job: Progress?
    private let status = NSTextField(labelWithString: "")
    private var pendingFocus = false
    private var previousWidth: CGFloat = 0
    private var retriedWeb = false
    private let formulaImage = FormulaImage()
    private var pageLoaded = false
    private var pendingBase64: String?
    private var lastRenderedBase64: String?
    private var languageObserver: NSObjectProtocol?

    /// 正式渲染完成回呼（恢復捲動比例用）
    var onRenderReady: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        status.font = .systemFont(ofSize: 12, weight: .medium)
        status.textColor = .secondaryLabelColor
        status.isHidden = true
        status.translatesAutoresizingMaskIntoConstraints = false
        addSubview(status)
        NSLayoutConstraint.activate([
            status.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            status.centerXAnchor.constraint(equalTo: centerXAnchor),
            status.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor)
        ])
        languageObserver = NotificationCenter.default.addObserver(
            forName: .quickNoteLanguageDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            self?.applyLanguageChange()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        job?.cancel()
        if let languageObserver {
            NotificationCenter.default.removeObserver(languageObserver)
        }
        webView?.configuration.userContentController
            .removeScriptMessageHandler(forName: Self.bridgeName)
        webView?.navigationDelegate = nil
    }

    /// 語言切換：只更新 JS 語言變數並用快取的原始筆記重渲染，不重建 WebView。
    private func applyLanguageChange() {
        if !status.isHidden { status.stringValue = job == nil ? Tools.simplified : Tools.compiling }
        guard let b64 = lastRenderedBase64 else { return }
        let lang = L10n.shared.current.rawValue
        webView?.evaluateJavaScript(
            "window.__qnSetLanguage && window.__qnSetLanguage('\(lang)');"
            + "window.renderLatexNote && window.renderLatexNote('\(b64)', \(isDarkAppearance), '\(lang)');",
            completionHandler: nil)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - 對外

    /// 渲染原始筆記（原始碼永遠只來自 textView.string）
    func render(text: String) {
        job?.cancel()
        job = nil
        retriedWeb = false
        status.isHidden = true
        if XeLaTeX.enabled(for: text) {
            pendingBase64 = nil
            lastRenderedBase64 = nil
            webView?.isHidden = true
            let previous = nativeFraction
            status.stringValue = Tools.compiling
            status.isHidden = false
            job = XeLaTeX.render(text) { [weak self] data in
                guard let self else { return }
                self.job = nil
                if let data, let doc = PDFDocument(data: data), doc.pageCount > 0 {
                    self.showPDF(doc, fraction: previous)
                } else {
                    self.renderWeb(text, simplified: true)
                }
            }
        } else {
            renderWeb(text, simplified: !UserDefaults.standard.bool(forKey: XeLaTeX.disabled) && XeLaTeX.isDocument(text))
        }
    }

    override func viewDidHide() {
        super.viewDidHide()
        if isHidden { clearDocument() }
    }

    func clearDocument() {
        job?.cancel()
        job = nil
        pendingFocus = false
        pendingBase64 = nil
        lastRenderedBase64 = nil
        pdfView?.document = nil
        pdfView?.isHidden = true
        status.isHidden = true
        onRenderReady = nil
    }

    private func showPDF(_ doc: PDFDocument, fraction: CGFloat) {
        let view = pdfView ?? PDFView(frame: bounds)
        if pdfView == nil {
            view.autoresizingMask = [.width, .height]
            view.displayMode = .singlePageContinuous
            view.displayDirection = .vertical
            view.backgroundColor = .clear
            view.displaysPageBreaks = true
            view.unregisterDraggedTypes()
            addSubview(view, positioned: .below, relativeTo: status)
            pdfView = view
        }
        status.isHidden = true
        view.isHidden = false
        view.document = doc
        previousWidth = 0
        fitPDF()
        view.layoutDocumentView()
        restoreScrollFraction(fraction)
        if pendingFocus { focusPreview() }
        onRenderReady?()
    }

    private func fitPDF() {
        guard let view = pdfView, !view.isHidden, bounds.width > 30, previousWidth != bounds.width,
              let page = view.document?.page(at: 0) else { return }
        previousWidth = bounds.width
        view.scaleFactor = (bounds.width - 20) / max(1, page.bounds(for: .cropBox).width)
    }

    override func layout() {
        super.layout()
        fitPDF()
    }

    private var nativeFraction: CGFloat {
        guard let view = pdfView, !view.isHidden, let doc = view.documentView,
              let clip = doc.enclosingScrollView?.contentView else { return 0 }
        let range = max(1, doc.frame.height - clip.bounds.height)
        return min(1, max(0, clip.isFlipped ? clip.bounds.minY / range : 1 - clip.bounds.minY / range))
    }

    private func renderWeb(_ text: String, simplified: Bool) {
        pdfView?.isHidden = true
        pdfView?.document = nil
        ensureWebView()
        webView?.isHidden = false
        webTop?.constant = simplified ? 24 : 0
        status.isHidden = !simplified
        status.stringValue = simplified ? Tools.simplified : ""
        if pendingFocus { focusPreview() }
        let b64 = Data(text.utf8).base64EncodedString()
        lastRenderedBase64 = b64
        let lang = L10n.shared.current.rawValue
        // 首屏競態防護：HTML 尚未載入完成時 JS 函式不存在，evaluateJavaScript 會
        // 靜默失敗 → 必須存 pending，待 didFinish 統一觸發（冷啟動首次預覽不卡占位）
        if pageLoaded {
            webView?.evaluateJavaScript(
                "window.renderLatexNote('\(b64)', \(isDarkAppearance), '\(lang)')",
                completionHandler: nil)
        } else {
            pendingBase64 = b64   // 只保留最新一份
        }
    }

    /// 目前垂直捲動比例（0.0–1.0；不可捲動時 0）
    func scrollFraction(completion: @escaping (CGFloat) -> Void) {
        if webView?.isHidden != false {
            // If the user exits while waiting, keep the editor at its original location.
            guard pdfView?.document != nil else { return }
            let fraction = nativeFraction
            DispatchQueue.main.async { completion(fraction) }
            return
        }
        if let wv = webView {
            wv.evaluateJavaScript("window.__scrollFraction ? window.__scrollFraction() : 0") { v, _ in
                completion(CGFloat((v as? Double) ?? 0))
            }
        } else {
            completion(0)
        }
    }

    /// 依比例恢復捲動位置
    func restoreScrollFraction(_ f: CGFloat) {
        if let view = pdfView, !view.isHidden, let doc = view.documentView,
           let scroll = doc.enclosingScrollView {
            let clip = scroll.contentView
            let y = max(0, doc.frame.height - clip.bounds.height) * (clip.isFlipped ? f : 1 - f)
            clip.scroll(to: NSPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(clip)
            return
        }
        webView?.evaluateJavaScript("window.__setScrollFraction && window.__setScrollFraction(\(f))",
                                    completionHandler: nil)
    }

    func focusPreview() {
        pendingFocus = job != nil
        if pendingFocus { window?.makeFirstResponder(nil) }
        else if let view = pdfView, !view.isHidden { window?.makeFirstResponder(view) }
        else { window?.makeFirstResponder(webView) }
    }

    // MARK: - 深淺色跟隨

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        guard pageLoaded else { return }
        webView?.evaluateJavaScript("window.__setTheme && window.__setTheme(\(isDarkAppearance))",
                                    completionHandler: nil)
    }

    private var isDarkAppearance: Bool {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    // MARK: - WKWebView 懶加載（常駐複用）

    private func ensureWebView() {
        guard webView == nil else { return }
        let controller = WKUserContentController()
        controller.add(WeakLatexMessageHandler(self), name: Self.bridgeName)
        let config = WKWebViewConfiguration()
        config.userContentController = controller

        let wv = WKWebView(frame: bounds, configuration: config)
        wv.navigationDelegate = self
        // 純 Auto Layout：自訂無邊框視窗高頻 setFrame 時，WebKit 視口四邊即時同步，
        // 不再混用 autoresizingMask 與父層約束造成短暫尺寸落差。
        wv.translatesAutoresizingMaskIntoConstraints = false
        wv.setValue(false, forKey: "drawsBackground")   // 透明底：露出毛玻璃
        // 註销拖放目標註冊：渲染態拖入檔案仍由 NoteContentView 收納，頁面絕不導航
        wv.unregisterDraggedTypes()
        addSubview(wv, positioned: .below, relativeTo: status)
        let top = wv.topAnchor.constraint(equalTo: topAnchor)
        webTop = top
        NSLayoutConstraint.activate([
            top,
            wv.bottomAnchor.constraint(equalTo: bottomAnchor),
            wv.leadingAnchor.constraint(equalTo: leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        webView = wv

        wv.loadHTMLString(Self.makeHTML(isDark: isDarkAppearance, lang: L10n.shared.current),
                          baseURL: URL(string: "https://cdn.jsdelivr.net"))
    }

    // MARK: - WKNavigationDelegate（連結與拖放安全）

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pageLoaded = false
        guard !retriedWeb, lastRenderedBase64 != nil else {
            webView.navigationDelegate = nil
            webView.removeFromSuperview()
            self.webView = nil
            webTop = nil
            return
        }
        retriedWeb = true
        pendingBase64 = lastRenderedBase64
        webView.loadHTMLString(Self.makeHTML(isDark: isDarkAppearance, lang: L10n.shared.current),
                               baseURL: URL(string: "https://cdn.jsdelivr.net"))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageLoaded = true
        if let b64 = pendingBase64 {
            pendingBase64 = nil
            let lang = L10n.shared.current.rawValue
            webView.evaluateJavaScript(
                "window.renderLatexNote('\(b64)', \(isDarkAppearance), '\(lang)')",
                completionHandler: nil)
        }
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.navigationType == .other,
           navigationAction.targetFrame?.isMainFrame == true,
           navigationAction.request.url?.scheme == "https" || navigationAction.request.url == nil {
            decisionHandler(.allow)
            return
        }
        if let url = navigationAction.request.url,
           url.scheme == "http" || url.scheme == "https" {
            // 頁內錨點（目錄 / 公式引用 / 腳注）：fragment 指向本頁（baseURL 同源或相對 #），
            // 放行給 WebKit 原生平滑滾動，绝不弹外部瀏覽器
            if navigationAction.navigationType == .linkActivated,
               let frag = url.fragment, !frag.isEmpty,
               url.host == nil || url.host == "cdn.jsdelivr.net" {
                decisionHandler(.allow)
                return
            }
            NSWorkspace.shared.open(url)
        }
        decisionHandler(.cancel)
    }

    // MARK: - JS 橋（正式渲染完成通知）

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == Self.bridgeName, webView?.isHidden == false, !isHidden else { return }
        if let dict = message.body as? [String: Any],
           (dict["status"] as? String) == "rendered" {
            onRenderReady?()
        } else if message.frameInfo.isMainFrame, let body = message.body as? [String:String],
                  body["status"] == "formula", let html = body["html"], html.utf8.count < 2_000_000 {
            let menu = NSMenu()
            menu.command(Tools.formulaPNG) { [weak self] in
                self?.formulaImage.make(html: html) { data in
                    guard let data else { NSSound.beep(); return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setData(data, forType: .png)
                }
            }
            let point = convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
            menu.popUp(positioning: nil, at: point, in: self)
        }
    }

    // MARK: - HTML 外殼（宿主差異僅 CSS 主題與橋接；編譯器來自共用引擎）

    private static func makeHTML(isDark: Bool, lang: ResolvedLanguage) -> String {
        let head = ##"""
                <!DOCTYPE html>
                <html lang="__LANG__">
                <head>
                <meta charset="utf-8">
                <style>
                  * { box-sizing: border-box; }
                  html, body {
                    margin: 0; padding: 0;
                    background: transparent !important;
                    font-family: -apple-system, "PingFang TC", "PingFang SC", sans-serif;
                    font-size: 13px; line-height: 1.65;
                  }
                  /* 深淺色自適應：一律 CSS 變量 / currentColor / rgba，絕不寫死白底黑字 */
                  body {
                    color-scheme: light;
                    --qn-fg: #1f2328;
                    --qn-muted: rgba(60, 60, 67, 0.62);
                    --qn-faint: rgba(60, 60, 67, 0.4);
                    --qn-border: rgba(120, 120, 128, 0.36);
                    --qn-block-bg: rgba(120, 120, 128, 0.12);
                    --qn-accent: #3b82f6;
                    --qn-link: #2f6fd6;
                    color: var(--qn-fg);
                  }
                  body.dark {
                    color-scheme: dark;
                    --qn-fg: #eceff4;
                    --qn-muted: rgba(235, 235, 245, 0.62);
                    --qn-faint: rgba(235, 235, 245, 0.4);
                    --qn-border: rgba(235, 235, 245, 0.28);
                    --qn-block-bg: rgba(235, 235, 245, 0.1);
                    --qn-accent: #6ea8ff;
                    --qn-link: #7db4ff;
                  }
                  #content { padding: 8px 10px 16px; word-wrap: break-word; overflow-wrap: break-word; }
                  .qn-placeholder { opacity: 0.5; font-size: 12px; padding: 4px 2px; }
                  .offline-badge {
                    font-size: 10px; color: var(--qn-faint);
                    margin: 0 0 6px; user-select: none; -webkit-user-select: none;
                  }
                  /* 一般 Markdown 元素 */
                  #content p { margin: 0 0 0.7em; }
                  h1, h2, h3, h4 { line-height: 1.3; margin: 1em 0 0.45em; font-weight: 700; }
                  h1 { font-size: 1.5em; border-bottom: 1px solid var(--qn-border); padding-bottom: 0.25em; }
                  h2 { font-size: 1.28em; }
                  h3 { font-size: 1.12em; }
                  ul, ol { margin: 0.3em 0 0.8em 1.5em; padding: 0; }
                  li { margin-bottom: 0.25em; }
                  blockquote { border-left: 3px solid var(--qn-border); padding-left: 0.9em; margin: 0 0 0.8em; color: var(--qn-muted); }
                  pre {
                    white-space: pre-wrap; background: var(--qn-block-bg);
                    padding: 8px 10px; border-radius: 6px;
                    font-family: ui-monospace, Menlo, monospace; font-size: 12px; overflow-x: auto;
                  }
                  code { font-family: ui-monospace, Menlo, monospace; font-size: 12px; background: var(--qn-block-bg); border-radius: 3px; padding: 0 3px; }
                  pre code { background: none; padding: 0; }
                  .plain-note { white-space: pre-wrap; font-family: ui-monospace, Menlo, monospace; font-size: 13px; }
                  table { border-collapse: collapse; margin: 0 0 0.8em; }
                  th, td { border: 1px solid var(--qn-border); padding: 4px 9px; }
                  a { color: var(--qn-link); }
                  hr { border: none; border-top: 1px solid var(--qn-border); }
                  /* ── 公式排版與窄視窗編號防重疊（根治 .tag absolute right:0 擠壓） ── */
                  .ltx-eq-wrap { display: block; width: 100%; }
                  .katex-display {
                    display: block;
                    width: 100%;
                    margin: 0.9em 0;
                    padding: 2px 0 8px; /* 底部留白防橫向滾動條遮擋矩陣底括號 */
                    overflow-x: auto;
                    overflow-y: hidden;
                  }
                  .katex { font-size: 1.06em; }
                  /* .katex-html 至少 100% 寬；內容更長時由 max-content 撐開，
                     絕對定位的 .tag 隨整段公式進入橫向捲動，不隨視口左移壓住公式。 */
                  .katex-display > .katex {
                    display: block;
                    text-align: center;
                    min-width: 100%;
                    width: max-content;
                    padding: 0 6px;
                  }
                  .katex-display > .katex > .katex-html {
                    display: block;
                    position: relative;
                    min-width: 100%;
                    width: max-content;
                  }
                  /* 含 \tag 編號的公式：右側預留 3.4em 安全區，左側對稱留白保持居中。 */
                  .katex-display > .katex > .katex-html:has(> .tag) {
                    padding-left: 3.4em;
                    padding-right: 3.4em;
                  }
                  /* 窄面板優先給公式本體寬度，收緊左側留白。 */
                  @media (max-width: 420px) {
                    .katex-display > .katex > .katex-html:has(> .tag) {
                      padding-left: 0.4em;
                      padding-right: 3.4em;
                    }
                  }
                  .katex-display > .katex > .katex-html > .tag {
                    padding-right: 4px;
                    white-space: nowrap;
                  }
                  .math-fallback { font-family: "STIX Two Math", "Cambria Math", serif; }
                  .math-block-fallback { display: block; text-align: center; margin: 0.9em 0; overflow-x: auto; white-space: nowrap; }
                  /* 完整 LaTeX 文檔結構（與 PDF 匯出同一編譯器輸出，此處補齊毛玻璃主題） */
                  .doc-title-block { text-align: center; margin: 0 0 1.4em; }
                  .doc-title { font-size: 1.5em; font-weight: 700; line-height: 1.35; margin-bottom: 0.35em; }
                  .doc-author { font-size: 1.02em; color: var(--qn-muted); margin-bottom: 0.15em; }
                  .doc-date { font-size: 0.92em; color: var(--qn-faint); }
                  .doc-abstract { margin: 1em 1.4em 1.4em; font-size: 0.95em; }
                  .doc-abstract-title { text-align: center; font-weight: 700; margin-bottom: 0.35em; }
                  h2.ltx-sec { font-size: 1.28em; margin: 1.2em 0 0.5em; border: none; padding-bottom: 0; }
                  h3.ltx-subsec { font-size: 1.1em; margin: 1em 0 0.4em; }
                  .ltx-theorem {
                    margin: 0.9em 0; padding: 0.6em 0.85em;
                    background: var(--qn-block-bg); border-left: 3px solid var(--qn-accent);
                    border-radius: 0 6px 6px 0;
                  }
                  .ltx-thm-head { font-weight: 700; margin-right: 0.4em; }
                  .ltx-proof { margin: 0.7em 0 1em; }
                  .ltx-proof-head { font-style: italic; font-weight: 600; margin-right: 0.4em; }
                  .ltx-qed { float: right; }
                  figure.ltx-table { margin: 1em 0; text-align: center; overflow-x: auto; }
                  .ltx-caption { font-size: 0.92em; margin-bottom: 0.45em; font-weight: 600; color: var(--qn-muted); }
                  table.booktabs { border-collapse: collapse; margin: 0 auto; min-width: 60%; border-top: 2px solid currentColor; border-bottom: 2px solid currentColor; }
                  table.booktabs th, table.booktabs td { border: none; padding: 5px 12px; }
                  table.booktabs tr.midrule td, table.booktabs tr.midrule th { border-bottom: 1px solid currentColor; }
                  .ltx-footnotes { margin-top: 1.8em; padding-top: 0.5em; border-top: 1px solid var(--qn-border); font-size: 0.86em; color: var(--qn-muted); }
                  .ltx-bib { margin-top: 1.4em; }
                  .ltx-bibitem { margin-bottom: 0.35em; padding-left: 2.2em; text-indent: -2.2em; }
                  a.ltx-ref { color: var(--qn-link); text-decoration: none; }
                  /* 目錄 / 清單標題 / 算法塊（毛玻璃深淺自適應） */
                  .ltx-toc { margin: 0.8em 0 1.2em; padding: 0.6em 0.9em; background: var(--qn-block-bg); border-radius: 6px; }
                  .ltx-toc-title { font-weight: 700; margin-bottom: 0.4em; }
                  .ltx-toc-item { line-height: 1.7; }
                  .ltx-toc-l2 { padding-left: 1.6em; font-size: 0.94em; }
                  .ltx-listing-caption { font-size: 0.9em; font-weight: 600; color: var(--qn-muted); margin: 0.7em 0 0.25em; }
                  .ltx-algorithm { margin: 1em 0; padding: 0.6em 0.9em; background: var(--qn-block-bg); border-radius: 6px; border-top: 2px solid currentColor; border-bottom: 2px solid currentColor; }
                  .ltx-algorithmic { font-size: 0.95em; }
                  .ltx-alg-line { line-height: 1.7; }
                  .ltx-alg-no { display: inline-block; min-width: 1.8em; color: var(--qn-faint); font-size: 0.85em; }
                  /* ── 自定義滾動條：接管 WebKit 渲染，绕开透明 WKWebView +
                     nonactivatingPanel 下原生 NSScrollerImp 叠加滾動條卡死缺陷 ── */
                  ::-webkit-scrollbar { width: 6px; height: 6px; }
                  ::-webkit-scrollbar-track { background: transparent; }
                  ::-webkit-scrollbar-corner { background: transparent; }
                  ::-webkit-scrollbar-thumb { background-color: transparent; border-radius: 999px; }
                  .sb-active::-webkit-scrollbar-thumb { background-color: rgba(0,0,0,0.28); }
                  .sb-active::-webkit-scrollbar-thumb:hover { background-color: rgba(0,0,0,0.48); }
                  body.dark .sb-active::-webkit-scrollbar-thumb { background-color: rgba(255,255,255,0.28); }
                  body.dark .sb-active::-webkit-scrollbar-thumb:hover { background-color: rgba(255,255,255,0.48); }
                  /* 根滾動區域（html/body）的 sb-active 掛在 documentElement 上 */
                  html.sb-active::-webkit-scrollbar-thumb { background-color: rgba(0,0,0,0.28); }
                  html.sb-active body.dark::-webkit-scrollbar-thumb { background-color: rgba(255,255,255,0.28); }
                  html.sb-active.dark-scroll::-webkit-scrollbar-thumb { background-color: rgba(255,255,255,0.28); }
                  /* 橫向滾動容器底部留白：滾動條不遮表格 / 程式碼 */
                  figure.ltx-table { padding-bottom: 8px; }
                  pre { padding-bottom: 8px; }
                </style>
                </head>
                <body class="__THEME__">
                <div id="content"><div class="qn-placeholder">__LOADING__</div></div>
                <script>
        """##

        let host = ##"""
                const bridge = window.webkit.messageHandlers.latexBridge;
                const content = document.getElementById("content");

                // ── 滾動條顯示狀態機：靜止全透明；滾動/按壓即時顯示；
                //    鬆手（含視窗外鬆手）700ms 後強制全隱藏，絕不深色常駐 ──
                let sbPointerDown = false;
                let sbHideTimer = null;
                function sbShow(el) {
                  const target = (el === window || el === document || el === document.documentElement || el === document.body)
                    ? document.documentElement : el;
                  if (target && target.classList) {
                    target.classList.add("sb-active");
                    if (target === document.documentElement) {
                      target.classList.toggle("dark-scroll", document.body.classList.contains("dark"));
                    }
                  }
                  // 無條件重設 800ms 自動隱藏：WebKit 原生滾動條拖拽會吞掉 mouseup/pointerup，
                  // 若按壓期間不armed，sbPointerDown 卡 true 後滾動條將深色常駐。
                  // 現在只要 800ms 內無新滾動事件必自動隱藏，與按壓狀態無關
                  sbArmHide();
                }
                function sbArmHide() {
                  if (sbHideTimer) clearTimeout(sbHideTimer);
                  sbHideTimer = setTimeout(() => {
                    document.querySelectorAll(".sb-active").forEach(e => e.classList.remove("sb-active"));
                    document.documentElement.classList.remove("sb-active", "dark-scroll");
                    sbHideTimer = null;
                  }, 800);
                }
                window.addEventListener("scroll", (e) => {
                  sbShow(e.target);
                }, { capture: true, passive: true });
                window.addEventListener("pointerdown", (e) => {
                  sbPointerDown = true;
                  // 找到指針所在的可橫向滾動祖先（含根）
                  let el = e.target;
                  while (el && el !== document.body) {
                    if (el.scrollWidth > el.clientWidth + 1 || el.scrollHeight > el.clientHeight + 1) {
                      sbShow(el); break;
                    }
                    el = el.parentElement;
                  }
                  sbShow(document.documentElement);
                }, { capture: true, passive: true });
                window.addEventListener("mousedown", () => { sbPointerDown = true; }, { capture: true, passive: true });
                function sbRelease() {
                  sbPointerDown = false;
                  sbArmHide();   // 700ms 後強制移除所有 .sb-active（滑鼠在視窗外鬆開也必隱藏）
                }
                window.addEventListener("pointerup", sbRelease, { capture: true, passive: true });
                window.addEventListener("mouseup", sbRelease, { capture: true, passive: true });
                window.addEventListener("blur", sbRelease);
                document.addEventListener("mouseleave", sbRelease);
                // 自癒：原生滾動條拖拽吞掉 up 事件後，下一次移動時 buttons===0
                // 即證明按鍵早已鬆開 → 立即復位，杜絕 sbPointerDown 永久卡 true
                function sbSelfHeal(e) {
                  if (sbPointerDown && e.buttons === 0) {
                    sbPointerDown = false;
                    sbArmHide();
                  }
                }
                window.addEventListener("mousemove", sbSelfHeal, { capture: true, passive: true });
                window.addEventListener("pointermove", sbSelfHeal, { capture: true, passive: true });

                // ── 宿主狀態：只保留最新 pending；引擎就緒前絕不出半成品 ──
                let engineReady = false;
                let katexReady = false;
                let pendingB64 = null;
                let pendingDark = document.body.classList.contains("dark");

                function emitUnicode(tex, displayMode) {
                  const u = escapeHTML(latexToUnicode(tex));
                  return displayMode
                    ? '<span class="math-fallback math-block-fallback">' + u + "</span>"
                    : '<span class="math-fallback">' + u + "</span>";
                }

                function doRender(b64, dark) {
                  window.__setTheme(dark);
                  window.__lastB64 = b64;
                  const raw = decodeUTF8Base64(b64);
                  // 真離線（全部 CDN 失敗）才走 Unicode 降級；PDF 宿主不受影響
                  const fallback = katexReady ? null : emitUnicode;
                  let html;
                  try {
                    html = renderMarkdownAndLatex(raw, katexReady, fallback, LTX_LANG);
                  } catch (e) {
                    html = '<div class="plain-note">' + escapeHTML(raw) + "</div>";
                  }
                  if (!katexReady) {
                    html = '<div class="offline-badge">' + getLtxStrings(LTX_LANG).offlineBadge + '</div>' + html;
                  }
                  content.innerHTML = html;
                  // 動態兜底：自訂 \tag{...} 可能遠寬於 3.4em，以實際像素撐開右側安全區。
                  content.querySelectorAll(".katex-display > .katex > .katex-html > .tag").forEach(tagEl => {
                    const htmlEl = tagEl.parentElement;
                    const tagW = Math.ceil(tagEl.getBoundingClientRect().width);
                    if (htmlEl && tagW > 40) {
                      htmlEl.style.paddingRight = (tagW + 16) + "px";
                    }
                  });
                  requestAnimationFrame(() => bridge.postMessage({ status: "rendered" }));
                }

                window.formulaDocument = function(el) {
                  const css = document.querySelector('link[href*="katex.min.css"]');
                  const link = css ? css.cloneNode(false).outerHTML : "";
                  return '<!doctype html><meta charset="utf-8">' + link +
                    '<style>body{margin:0;background:transparent;color:#171717;overflow:hidden}' +
                    '#expression{padding:10px;display:inline-block;width:max-content;white-space:nowrap;font-size:20px}</style>' +
                    '<div id="expression">' + el.outerHTML + '</div>';
                };
                document.addEventListener("contextmenu", event => {
                  const el = event.target.closest(".katex,.math-fallback");
                  if (!el || !event.isTrusted) return;
                  event.preventDefault();
                  bridge.postMessage({ status: "formula", html: window.formulaDocument(el) });
                });
                window.__setTheme = function(dark) {
                  document.body.classList.toggle("dark", !!dark);
                  // 根滾動區域掛在 documentElement：深淺色滾動條即時跟隨主題
                  document.documentElement.classList.toggle("dark-scroll", !!dark);
                };
                window.__scrollFraction = function() {
                  const el = document.scrollingElement || document.documentElement;
                  const max = el.scrollHeight - el.clientHeight;
                  return max > 0 ? el.scrollTop / max : 0;
                };
                window.__setScrollFraction = function(f) {
                  const el = document.scrollingElement || document.documentElement;
                  const max = el.scrollHeight - el.clientHeight;
                  el.scrollTop = Math.max(0, Math.min(1, f)) * max;
                };

                window.renderLatexNote = function(b64, dark, lang) {
                  if (lang) __qnSetLanguage(lang);
                  pendingB64 = b64;          // 多次切換只留最新一份
                  pendingDark = dark;
                  window.__setTheme(dark);
                  if (engineReady) {
                    const b = pendingB64, d = pendingDark;
                    pendingB64 = null;
                    doRender(b, d);
                  }
                  // 未就緒：保持占位提示，boot 完成後渲染最新 pending
                };

                // ── 暖啟動：嚴格等全部資源就緒再一次性正式渲染 ──
                (async function() {
                  const [markedOK, katexOK, cssOK] = await Promise.all([
                    loadScript([
                      "https://cdn.jsdelivr.net/npm/marked@12.0.2/marked.min.js",
                      "https://unpkg.com/marked@12.0.2/marked.min.js",
                      "https://cdnjs.cloudflare.com/ajax/libs/marked/12.0.2/marked.min.js"
                    ]),
                    loadScript([
                      "https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js",
                      "https://unpkg.com/katex@0.16.11/dist/katex.min.js",
                      "https://cdnjs.cloudflare.com/ajax/libs/KaTeX/0.16.11/katex.min.js"
                    ]),
                    loadCSS([
                      "https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css",
                      "https://unpkg.com/katex@0.16.11/dist/katex.min.css",
                      "https://cdnjs.cloudflare.com/ajax/libs/KaTeX/0.16.11/katex.min.css"
                    ])
                  ]);
                  if (document.fonts && document.fonts.ready) {
                    await Promise.race([document.fonts.ready, new Promise(r => setTimeout(r, 3000))]);
                  }
                  // 嚴格 CSS 就緒才啟用 KaTeX（防無樣式 MathML 重影）
                  katexReady = katexOK && cssOK && typeof katex !== "undefined";
                  engineReady = true;
                  if (pendingB64 !== null) {
                    const b = pendingB64, d = pendingDark;
                    pendingB64 = null;
                    doRender(b, d);
                  } else {
                    content.innerHTML = '<div class="qn-placeholder">' + getLtxStrings(LTX_LANG).idlePlaceholder + '</div>';
                  }
                })();
        """##

        let html = head + "\n" + LatexRenderEngine.compilerJS(lang: lang) + "\n"
                 + LatexRenderEngine.unicodeFallbackJS + "\n" + host
                 + "\n</script>\n</body>\n</html>"
        return html.replacingOccurrences(of: "__THEME__", with: isDark ? "dark" : "")
                   .replacingOccurrences(of: "__LANG__", with: lang.rawValue)
                   .replacingOccurrences(of: "__LOADING__",
                                         with: L10n.latexLoadingPlaceholder)
    }
}

// MARK: - 弱引用橋（防 WKUserContentController 循環引用）

private final class WeakLatexMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}
