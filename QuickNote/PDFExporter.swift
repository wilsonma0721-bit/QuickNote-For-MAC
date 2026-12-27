//
//  PDFExporter.swift
//  QuickNote
//
//  ・Base64 傳遞原始筆記至 JS：徹底杜絕 </script>、反斜線或特殊符號截斷 HTML。
//  ・雙模自動分流編譯器：
//    - 偵測到 \documentclass 或 \begin{document} 時進入完整 LaTeX 文件編譯管線
//      （verbatim 保護、去註釋、\newcommand/\DeclareMathOperator 宏提取、
//       公式自動編號與 \label/\ref/\eqref/\cite 交叉引用、章節/定理/三線表/列表/腳註/文獻）。
//    - 否則走增強版 Markdown + LaTeX 混合管線（同步支援宏提取與 verbatim 保護）。
//  ・NSPrintOperation 原生 A4 分頁向量 PDF 匯出（配合 CSS @page 與防截斷規則）。
//

import AppKit
import WebKit

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

final class PDFExporter: NSObject, WKNavigationDelegate, WKScriptMessageHandler {

    enum ExportError: Error {
        case renderFailed(String)
        case timeout
    }

    private static var activeExporters: Set<PDFExporter> = []
    private static let bridgeName = "pdfBridge"
    private static let pageWidth: CGFloat = 680
    private static let a4 = NSSize(width: 595.28, height: 841.89)

    private var hostWindow: NSWindow?
    private var webView: WKWebView?
    private var destinationURL: URL!
    private var completion: ((Result<URL, Error>) -> Void)?
    private var timeoutWork: DispatchWorkItem?
    private var isFinished = false

    static func export(markdown: String,
                       to destinationURL: URL,
                       completion: @escaping (Result<URL, Error>) -> Void) {
        // An empty WebKit document may paginate to zero pages. Emit exactly one
        // empty A4 page without loading the renderer or inserting placeholder text.
        if markdown.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) == nil {
            let data = NSMutableData()
            var box = CGRect(origin: .zero, size: a4)
            guard let sink = CGDataConsumer(data: data),
                  let context = CGContext(consumer: sink, mediaBox: &box, nil) else {
                completion(.failure(ExportError.renderFailed("PDF context unavailable")))
                return
            }
            context.beginPDFPage(nil)
            context.endPDFPage()
            context.closePDF()
            completion(Result {
                try (data as Data).write(to: destinationURL, options: .withoutOverwriting)
                return destinationURL
            })
            return
        }
        if XeLaTeX.enabled(for: markdown) {
            XeLaTeX.render(markdown) { pdf in
                guard let pdf else {
                    exportWeb(markdown, to: destinationURL, completion: completion)
                    return
                }
                completion(Result {
                    try pdf.write(to: destinationURL, options: .withoutOverwriting)
                    return destinationURL
                })
            }
            return
        }
        exportWeb(markdown, to: destinationURL, completion: completion)
    }

    private static func exportWeb(_ markdown: String, to destinationURL: URL,
                                  completion: @escaping (Result<URL, Error>) -> Void) {
        let exporter = PDFExporter()
        activeExporters.insert(exporter)
        exporter.start(markdown: markdown, to: destinationURL, completion: completion)
    }

    private func start(markdown: String,
                       to destinationURL: URL,
                       completion: @escaping (Result<URL, Error>) -> Void) {
        self.destinationURL = destinationURL
        self.completion = completion

        let base64Markdown = Data(markdown.utf8).base64EncodedString()

        let contentController = WKUserContentController()
        contentController.add(WeakScriptMessageHandler(self), name: Self.bridgeName)

        let config = WKWebViewConfiguration()
        config.userContentController = contentController

        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: Self.pageWidth, height: 900),
                           configuration: config)
        wv.navigationDelegate = self
        self.webView = wv

        let host = NSWindow(contentRect: NSRect(x: -20000, y: -20000,
                                                width: Self.pageWidth, height: 900),
                            styleMask: [.borderless],
                            backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.alphaValue = 0
        host.ignoresMouseEvents = true
        host.contentView = wv
        host.orderFrontRegardless()
        self.hostWindow = host

        let timeout = DispatchWorkItem { [weak self] in
            self?.finish(with: .failure(ExportError.timeout))
        }
        timeoutWork = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 20.0, execute: timeout)

        wv.loadHTMLString(Self.makeHTMLTemplate(base64Markdown: base64Markdown),
                          baseURL: URL(string: "https://cdn.jsdelivr.net"))
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == Self.bridgeName, !isFinished else { return }

        if let dict = message.body as? [String: Any],
           let status = dict["status"] as? String {
            if status == "ready" {
                generatePaginatedPDF()
            } else {
                let reason = (dict["message"] as? String) ?? "Unknown JS error"
                finish(with: .failure(ExportError.renderFailed(reason)))
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(with: .failure(error))
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        finish(with: .failure(error))
    }

    private func generatePaginatedPDF() {
        guard let wv = webView, let host = hostWindow, !isFinished else { return }

        // 配置標準 A4 紙張 (595.28 x 841.89 pt)，邊距交由 CSS @page 精確控制
        let printInfo = NSPrintInfo()
        printInfo.paperSize = Self.a4
        printInfo.topMargin = 36
        printInfo.bottomMargin = 36
        printInfo.leftMargin = 36
        printInfo.rightMargin = 36
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        printInfo.isHorizontallyCentered = false
        printInfo.isVerticallyCentered = false
        printInfo.jobDisposition = .save
        printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = destinationURL

        let printOp = wv.printOperation(with: printInfo)
        printOp.showsPrintPanel = false
        printOp.showsProgressPanel = false

        // 異步運行無介面列印會話落盤 A4 多頁向量 PDF
        printOp.runModal(for: host,
                         delegate: self,
                         didRun: #selector(printOperationDidRun(_:success:contextInfo:)),
                         contextInfo: nil)
    }

    @objc private func printOperationDidRun(_ op: NSPrintOperation,
                                            success: Bool,
                                            contextInfo: UnsafeMutableRawPointer?) {
        let ok = success && FileManager.default.fileExists(atPath: destinationURL.path)
        let url = destinationURL!
        // 延後至下一個 RunLoop 回合釋放視窗與 WKWebView，避免在 NSPrintOperation 卸載工作表期間同步 orderOut 觸發 SIGTRAP
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if ok {
                self.finish(with: .success(url))
            } else {
                self.finish(with: .failure(ExportError.renderFailed("NSPrintOperation failed to save A4 PDF")))
            }
        }
    }

    private func finish(with result: Result<URL, Error>) {
        guard !isFinished else { return }
        isFinished = true

        timeoutWork?.cancel()
        timeoutWork = nil

        webView?.configuration.userContentController.removeScriptMessageHandler(forName: Self.bridgeName)
        webView?.navigationDelegate = nil
        webView = nil
        hostWindow?.orderOut(nil)
        hostWindow = nil

        let cb = completion
        completion = nil
        Self.activeExporters.remove(self)
        cb?(result)
    }

    private static func makeHTMLTemplate(base64Markdown: String) -> String {
        // 外殼：A4 印刷 CSS（宿主差異僅此處）；解析編譯器一律來自共用引擎
        let head = ##"""
                <!DOCTYPE html>
                <html lang="__LANG__">
                <head>
                <meta charset="utf-8">
                <style>
                  @page { size: A4; margin: 18mm 16mm; }
                  * { box-sizing: border-box; }
                  html, body {
                    margin: 0; padding: 0;
                    background: #ffffff; color: #1f2328;
                    font-family: "Latin Modern Roman", "Times New Roman", "PingFang SC", "PingFang TC", -apple-system, serif;
                    font-size: 11pt; line-height: 1.68;
                    -webkit-print-color-adjust: exact;
                  }
                  #content { padding: 8px 12px; word-wrap: break-word; overflow-wrap: break-word; }
                  /* 學術文件排版樣式 */
                  .doc-title-block { text-align: center; margin: 0 0 1.8em; }
                  .doc-title { font-size: 1.65em; font-weight: 700; line-height: 1.35; margin-bottom: 0.4em; }
                  .doc-author { font-size: 1.05em; color: #333; margin-bottom: 0.2em; }
                  .doc-date { font-size: 0.95em; color: #555; }
                  .doc-abstract { margin: 1.2em 2.2em 1.8em; font-size: 0.95em; }
                  .doc-abstract-title { text-align: center; font-weight: 700; margin-bottom: 0.4em; }
                  h1, h2, h3, h4 { font-family: -apple-system, "PingFang SC", "PingFang TC", sans-serif; font-weight: 700; line-height: 1.3; }
                  h1 { font-size: 1.65em; border-bottom: 1px solid #d8dee4; padding-bottom: 0.28em; margin: 1.2em 0 0.55em; }
                  h2 { font-size: 1.35em; border-bottom: 1px solid #eaeef2; padding-bottom: 0.22em; margin: 1.2em 0 0.55em; }
                  h2.ltx-sec { font-size: 1.35em; margin: 1.4em 0 0.6em; border: none; padding-bottom: 0; }
                  h3.ltx-subsec { font-size: 1.12em; margin: 1.1em 0 0.45em; }
                  p { margin: 0 0 0.85em; text-align: justify; }
                  ul, ol { margin: 0.4em 0 0.9em 1.6em; padding: 0; }
                  li { margin-bottom: 0.3em; }
                  blockquote { border-left: 3.5px solid #d0d7de; padding: 0 1em; color: #57606a; margin: 0 0 1em; }
                  table:not(.booktabs) { border-collapse: collapse; width: 100%; margin: 0 0 1em; }
                  table:not(.booktabs) th, table:not(.booktabs) td { border: 1px solid #d0d7de; padding: 6px 12px; text-align: left; }
                  table:not(.booktabs) th { background: #f6f8fa; }
                  /* 定理與證明環境 */
                  .ltx-theorem { margin: 1em 0; padding: 0.65em 0.9em; background: #f8f9fb; border-left: 3px solid #3b82f6; break-inside: avoid; }
                  .ltx-thm-head { font-weight: 700; margin-right: 0.4em; }
                  .ltx-proof { margin: 0.8em 0 1.1em; }
                  .ltx-proof-head { font-style: italic; font-weight: 600; margin-right: 0.4em; }
                  .ltx-qed { float: right; font-size: 1em; }
                  /* 三線表 (booktabs) 與常規表格 */
                  figure.ltx-table { margin: 1.2em 0; text-align: center; break-inside: avoid; }
                  .ltx-caption { font-size: 0.95em; margin-bottom: 0.5em; font-weight: 600; }
                  table.booktabs { border-collapse: collapse; margin: 0 auto; min-width: 65%; border-top: 2px solid #1f2328; border-bottom: 2px solid #1f2328; }
                  table.booktabs th, table.booktabs td { border: none; padding: 6px 14px; }
                  table.booktabs tr.midrule td, table.booktabs tr.midrule th { border-bottom: 1px solid #1f2328; }
                  /* 程式碼與原樣區塊防分頁截斷 */
                  pre, .katex-display, blockquote { break-inside: avoid; }
                  pre { background: #f6f8fa; padding: 10px 14px; border-radius: 5px; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 0.9em; overflow-x: auto; }
                  code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 0.9em; }
                  pre code { background: none; padding: 0; }
                  /* 公式編號防重疊：與預覽共用 max-content + :has(> .tag) 策略 */
                  .ltx-eq-wrap { display: block; width: 100%; break-inside: avoid; }
                  .katex-display { margin: 1.1em 0; overflow-x: auto; overflow-y: hidden; }
                  .katex-display > .katex { display: block; min-width: 100%; width: max-content; }
                  .katex-display > .katex > .katex-html { display: block; position: relative; min-width: 100%; width: max-content; }
                  .katex-display > .katex > .katex-html:has(> .tag) { padding-left: 3.4em; padding-right: 3.4em; }
                  .katex-display > .katex > .katex-html > .tag { padding-right: 4px; white-space: nowrap; }
                  .ltx-footnotes { margin-top: 2.2em; padding-top: 0.6em; border-top: 1px solid #cbd5e1; font-size: 0.86em; color: #475569; }
                  .ltx-bib { margin-top: 1.6em; }
                  .ltx-bibitem { margin-bottom: 0.4em; padding-left: 2.2em; text-indent: -2.2em; }
                  a.ltx-ref { color: #0969da; text-decoration: none; }
          /* 目錄 / 清單標題 / 算法塊（白底學術樣式，與預覽結構一致） */
          .ltx-toc { margin: 1em 0 1.6em; padding: 0.7em 1em; background: #f8f9fb; border: 1px solid #e2e6ea; border-radius: 4px; break-inside: avoid; }
          .ltx-toc-title { font-weight: 700; margin-bottom: 0.45em; }
          .ltx-toc-item { line-height: 1.75; }
          .ltx-toc-l2 { padding-left: 1.8em; font-size: 0.95em; }
          .ltx-listing-caption { font-size: 0.92em; font-weight: 600; color: #444; margin: 0.8em 0 0.3em; }
          .ltx-algorithm { margin: 1.2em 0; padding: 0.7em 1em; border-top: 2px solid #1f2328; border-bottom: 2px solid #1f2328; break-inside: avoid; }
          .ltx-algorithmic { font-size: 0.96em; }
          .ltx-alg-line { line-height: 1.75; }
          .ltx-alg-no { display: inline-block; min-width: 2em; color: #888; font-size: 0.85em; }
                </style>
                </head>
                <body>
                <div id="content"></div>
                <script>
        """##
        let host = ##"""
                const bridge = window.webkit.messageHandlers.pdfBridge;
        const LANG = "__LANG__";
        const RAW_MD = decodeUTF8Base64("__B64_MD__");

        let measured = false;
                function finishMeasure() {
                  if (measured) return;
                  measured = true;
                  const h = Math.max(document.body.scrollHeight, document.documentElement.scrollHeight);
                  bridge.postMessage({ status: "ready", height: h });
                }

                  async function reportReady() {
                    if (document.fonts && document.fonts.ready) {
                      await Promise.race([
                        document.fonts.ready,
                        new Promise((r) => setTimeout(r, 3000))
                      ]);
                    }
                    setTimeout(finishMeasure, 80);
                  }

                  // 與預覽一致：超長自訂 \tag{...} 按實際像素撐開右側安全區。
                  function fitEquationTags() {
                    document.querySelectorAll(".katex-display > .katex > .katex-html > .tag").forEach(tagEl => {
                      const htmlEl = tagEl.parentElement;
                      const tagW = Math.ceil(tagEl.getBoundingClientRect().width);
                      if (htmlEl && tagW > 40) {
                        htmlEl.style.paddingRight = (tagW + 16) + "px";
                      }
                    });
                  }

        (async function() {
                  try {
                    const isFullLatex = isFullLatexDocument(RAW_MD);
                    const [markedOK, katexOK, cssOK] = await Promise.all([
                      isFullLatex
                        ? Promise.resolve(true)
                        : loadScript([
                            "https://cdn.jsdelivr.net/npm/marked@12.0.2/marked.min.js",
                            "https://unpkg.com/marked@12.0.2/marked.min.js",
                            "https://cdnjs.cloudflare.com/ajax/libs/marked/12.0.2/marked.min.js"
                          ], 4000),
                      loadScript([
                        "https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js",
                        "https://unpkg.com/katex@0.16.11/dist/katex.min.js",
                        "https://cdnjs.cloudflare.com/ajax/libs/KaTeX/0.16.11/katex.min.js"
                      ], 4000),
                      loadCSS([
                        "https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css",
                        "https://unpkg.com/katex@0.16.11/dist/katex.min.css",
                        "https://cdnjs.cloudflare.com/ajax/libs/KaTeX/0.16.11/katex.min.css"
                      ], 4000)
                    ]);
                    if (!isFullLatex && (!markedOK || typeof marked === "undefined")) {
                      // 離線降級：純文字排版，保證任何網路環境都能匯出
                      document.getElementById("content").innerHTML =
                        '<pre style="white-space:pre-wrap;background:none;padding:0;font-family:inherit;font-size:14px;">'
                        + escapeHTML(RAW_MD) + "</pre>";
                      await reportReady();
                      return;
                    }
                    // 嚴格 await 樣式表就緒：CSS 未載入成功則不渲染 KaTeX
                    //（避免無樣式 KaTeX HTML 的 MathML 重影與公式跑版）
                    const hasKatex = katexOK && cssOK && typeof katex !== "undefined";
                    document.getElementById("content").innerHTML =
                      renderMarkdownAndLatex(RAW_MD, hasKatex, null, LANG);
                    fitEquationTags();
                    await reportReady();
                  } catch (err) {
                    // 渲染異常也降級純文字，不讓使用者拿到嗶聲
                    document.getElementById("content").innerHTML =
                      '<pre style="white-space:pre-wrap;background:none;padding:0;font-family:inherit;font-size:14px;">'
                      + escapeHTML(RAW_MD) + "</pre>";
                    await reportReady();
                  }
                })();
        """##
        let lang = L10n.shared.current
        let html = head + "\n" + LatexRenderEngine.compilerJS(lang: lang) + "\n"
                 + host + "\n</script>\n</body>\n</html>"
        return html.replacingOccurrences(of: "__B64_MD__", with: base64Markdown)
                   .replacingOccurrences(of: "__LANG__", with: lang.rawValue)
    }
}
