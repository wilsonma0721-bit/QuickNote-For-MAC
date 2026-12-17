import WebKit

/// Snapshot just the typeset expression in a transparent offscreen view. This
/// also handles a formula that is much wider than its scrollable preview.
final class FormulaImage: NSObject, WKNavigationDelegate {
    private var page: WKWebView?
    private var done: ((Data?) -> Void)?

    func make(html: String, completion: @escaping (Data?) -> Void) {
        finish(nil)
        done = completion
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 400), configuration: config)
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = self
        page = web
        web.loadHTMLString(html, baseURL: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self, weak web] in
            if let self, let web, web === self.page { self.finish(nil) }
        }
    }

    func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
        web.callAsyncJavaScript("""
            const el = document.getElementById("expression");
            el.getBoundingClientRect();
            await document.fonts.ready;
            const r = el.getBoundingClientRect();
            return [Math.ceil(r.width), Math.ceil(r.height)];
            """, arguments: [:], in: nil, in: .page) { [weak self] result in
            guard let self, self.page === web else { return }
            guard let size = try? result.get() as? [CGFloat], size.count == 2,
                  (1...6000).contains(size[0]), (1...3000).contains(size[1]),
                  size[0] * size[1] < 4_000_000 else { self.finish(nil); return }
            web.setFrameSize(NSSize(width: size[0], height: size[1]))
            let config = WKSnapshotConfiguration()
            config.rect = web.bounds
            config.snapshotWidth = NSNumber(value: Double(size[0] * 2 / (NSScreen.main?.backingScaleFactor ?? 1)))
            web.takeSnapshot(with: config) { [weak self] image, _ in
                guard let self, self.page === web else { return }
                let bitmap = image?.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }
                self.finish(bitmap?.representation(using: .png, properties: [:]))
            }
        }
    }

    private func finish(_ data: Data?) {
        page?.stopLoading()
        page = nil
        let completion = done
        done = nil
        completion?(data)
    }
}
