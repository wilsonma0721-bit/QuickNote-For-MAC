import WebKit

extension NoteContentView {
    func checkTools() {
        addTab()
        let saved = Editing.size
        changeFont(999)
        check(editor.font?.pointSize == 40, "text size upper bound")
        changeFont(0.1)
        check(editor.font?.pointSize == 9, "text size lower bound")
        changeFont(saved)
        check(Editing.stats("中文 Hello world\n🙂") == [2, 2, 16, 2], "bilingual stats")
        check(Editing.stats("") == [0,0,0,0], "blank stats")
        func replace(_ value: String) {
            textView.insertText(value, replacementRange: NSRange(location: 0, length: textView.textStorage!.length))
        }
        for (s, expected) in [("128*36=", "4608"), ("(12.5+7.5)×-2=", "-40"), ("1÷0=", nil),
                              ("2+3*4=", "14"), ("1 2+3=", nil), ("a=2+3=", nil),
                              ("1+()=", nil), ("0.1+0.2=", "0.3"), (String(repeating: "-", count: 5000)+"2*3=", nil)] {
            check(Suggestion.at(s as NSString, cursor: s.utf16.count)?.replacement == expected, "math " + String(s.prefix(20)))
        }
        replace("128*36=")
        window?.makeFirstResponder(textView)
        let tabKey = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window!.windowNumber, context: nil, characters: "\t", charactersIgnoringModifiers: "\t",
            isARepeat: false, keyCode: 48)!
        textView.keyDown(with: tabKey)
        check(editor.string == "128*36=4608", "accept calculation")
        replace("🙂 /frac")
        textView.insertTab(nil)
        check(editor.string == "🙂 $\\frac{}{}$" && editor.selectedRange().location == 10, "template + caret")
        replace("$/sqrt")
        textView.insertTab(nil)
        check(editor.string == "$\\sqrt{}", "template inside math")
        for code in ["let n = 1 // swift", "def run():\n    return 1", "const x = 'JS';", "中文\n~~~swift\nlet x = 1\n~~~"] {
            replace(code)
            refreshEditing()
            check(textView.hasSyntax && editor.string == code, "syntax " + String(code.prefix(6)))
        }
        replace(String(repeating: "let v = 3 // test\n", count: 9000))
        let began = Date()
        Syntax.paint(textView)
        print("Highlight 9k lines", Date().timeIntervalSince(began))
        check(textView.hasSyntax, "large code highlight")
        replace(String(repeating: "\n", count: 180000))
        refreshEditing()
        check(!textView.hasSyntax, "180k blank lines")
        replace("# Live\n\n|A|B|\n|---|---|\n|1|2|\n\n- [x] done\n\n$x^2$")
        toggleSplit()
        layoutSubtreeIfNeeded()
        check(!scrollView.isHidden && !latexPreviewView.isHidden && scrollView.frame.maxX < latexPreviewView.frame.minX, "split layout")
        var html: String?
        spin {
            web(self)?.evaluateJavaScript("""
            (() => {
                let el = document.querySelector('.katex,.math-fallback');
                if (el && document.querySelector('h1')?.textContent === 'Live') {
                    return window.formulaDocument(el)
                }
                return null
            })()
            """) { value,_ in html = value as? String }
            return html != nil
        }
        check(html != nil, "split formula markup")
        if let html {
            var tested = false
            web(self)?.evaluateJavaScript("document.querySelector('table') !== null && document.querySelector('input[type=checkbox]') !== null") { value,_ in
                check(value as? Bool == true, "GFM table and task")
                tested = true
            }
            spin { tested }
            let renderer = FormulaImage()
            var png: Data?
            var done = false
            renderer.make(html: html) { png = $0; done = true }
            spin { done }
            let bitmap = png.flatMap { NSBitmapImageRep(data: $0) }
            var darkest: CGFloat = 0
            if let bitmap {
                for x in 0..<bitmap.pixelsWide {
                    for y in 0..<bitmap.pixelsHigh {
                        darkest = max(darkest, bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0)
                    }
                }
            }
            print("formula dimensions", bitmap?.pixelsWide ?? 0, bitmap?.pixelsHigh ?? 0, darkest)
            check((bitmap?.colorAt(x: 0, y: 0)?.alphaComponent ?? 1) < 0.01 && darkest > 0.8, "transparent PNG with visible glyphs")
            if let path = ProcessInfo.processInfo.environment["QUICKNOTE_TEST_SNAPSHOTS"] {
                try? png?.write(to: URL(fileURLWithPath: path).appendingPathComponent("formula.png"))
            }
        }
        replace("# Updated")
        var ok = false
        spin {
            web(self)?.evaluateJavaScript("document.body.innerText.includes('Updated')") { v,_ in ok = v as? Bool == true }
            return ok
        }
        check(ok, "debounced live render")
        toggleSplit()
        layoutSubtreeIfNeeded()
        check(!scrollView.isHidden && latexPreviewView.isHidden && editor.string == "# Updated", "return to source")
        let menu = workspaceMenu()
        for _ in 0..<3 { menu.performActionForItem(at: 0) }
        spin { self.pendingArchives.isEmpty }
        check(["Updated.zip", "Updated-2.zip", "Updated-3.zip"].allSatisfy { FileManager.default.fileExists(atPath:$0) }, "repeated archive menu action")
        let listing = Process()
        listing.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        listing.arguments = ["-Z1","Updated.zip"]
        let out = Pipe()
        listing.standardOutput = out
        try! listing.run()
        listing.waitUntilExit()
        let names = String(decoding:out.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
        check(names.contains("Note.md") && !names.contains(".txt"), "ZIP omits unselected items")
        closeTab()
    }
}

func checkClip() {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let history = ClipboardHistory(board: board)
    board.setString("before", forType: .string)
    history.poll()
    check(!history.enabled && history.count == 0, "clipboard off by default")
    history.toggle()
    history.poll()
    check(history.count == 0, "no previous clipboard")
    for i in 0..<40 {
        board.clearContents()
        board.setString("item\(i)", forType: .string)
        history.poll()
    }
    check(history.count == 20, "clipboard cap")
    history.restore(19)
    check(board.string(forType: .string) == "item20", "clipboard text restore")
    board.clearContents()
    board.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
    board.setString("ignored", forType: .string)
    history.poll()
    history.restore(0)
    check(board.string(forType: .string) == "item39", "concealed ignored")
    let file = root.appendingPathComponent("测试 file.txt")
    board.clearContents()
    board.writeObjects([file as NSURL])
    history.poll()
    board.clearContents()
    board.setData(Data([1,2,3]), forType: .png)
    history.poll()
    history.restore(1)
    check(FileShelfStore.readFileURLs(from: board).first?.path == file.path, "clipboard files")
    history.restore(0)
    check(board.data(forType: .png) == Data([1,2,3]), "clipboard image")
    history.toggle()
    check(!history.enabled && history.count == 0, "clipboard cleared")
    let shelf = FileShelfStore.shared
    board.clearContents()
    board.setString("https://example.org/test?q=2", forType: .string)
    check(shelf.addFromPasteboard(board, ignoringText:true) && shelf.items.last?.fileName.hasSuffix(".webloc") == true, "link")
    board.clearContents()
    board.setString("plain text", forType: .string)
    check(shelf.addFromPasteboard(board, ignoringText:true) && shelf.items.last?.fileName.hasSuffix(".txt") == true, "plain text")
}

func checkWindowTools() {
    let controller = FloatingPanelController()
    let content = controller.contentView
    let panel = content.window as! FloatingPanel
    controller.showIfHidden()
    let tools = controller.windowTools
    panel.layoutIfNeeded()
    let before = content.editor.string
    let privacyKey = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command,.shift], timestamp: 0,
        windowNumber: panel.windowNumber, context: nil, characters: "P", charactersIgnoringModifiers: "P", isARepeat: false, keyCode: 35)!
    check(panel.performKeyEquivalent(with:privacyKey), "privacy key")
    check(tools.isPrivate && content.isHidden && ClipboardHistory.shared.paused, "privacy cover")
    screenshot(panel.contentView!, "privacy")
    let hit = panel.contentView!.hitTest(NSPoint(x: panel.frame.width/2,y: panel.frame.height/2))
    check(hit is NSButton, "privacy button clickable")
    (hit as? NSButton)?.performClick(nil)
    check(!tools.isPrivate && !content.isHidden && before == content.editor.string && !ClipboardHistory.shared.paused, "reveal")
    tools.toggleThrough()
    check(panel.ignoresMouseEvents, "click through")
    controller.toggleFromHotKey()
    check(!panel.ignoresMouseEvents && panel.isVisible, "hotkey restores control")
    let area = panel.screen!.visibleFrame
    for (x, y) in [(area.minX+10,area.midY),(area.maxX-301,area.midY),(area.midX,area.minY+1),(area.midX,area.maxY-331)] {
        let snapped = WindowTools.snapped(NSRect(x:x, y:y, width:300, height:330), in:area)
        let handle = WindowTools.handleFrame(snapped, in: area)
        check(handle != nil && area.contains(handle!), "snap and handle")
    }
    let other = NSRect(x:-810,y:120,width:810,height:650)
    check(other.contains(WindowTools.transferred(area,from:area,to:other)), "fit alternate display")
    tools.dock(at:NSRect(x:area.minX,y:area.minY,width:6,height:80))
    check(tools.isDocked && !panel.isVisible, "hide to edge")
    tools.reveal()
    check(!tools.isDocked && panel.isVisible, "reveal from edge")
    controller.toggleFromHotKey()
    controller.shutdown()
}

extension NoteContentView {
    func checkLongDocuments() {
        let source = #"""
        % !TeX program = xelatex
        \documentclass{article}
        \usepackage{tikz}
        \begin{document}
        \newcommand{\example}{QuickNote}
        \example
        \begin{tikzpicture}\draw (0,0) -- (1,1);\end{tikzpicture}
        \newpage
        Second page
        \end{document}
        """#
        check(XeLaTeX.isDocument("\u{FEFF}" + source), "TeX header with comment and byte order mark")
        check(!XeLaTeX.isDocument("~~~latex\n" + source + "\n~~~") &&
              !XeLaTeX.isDocument(String(source.dropLast(20))), "Markdown and incomplete TeX stay lightweight")
        addTab()
        let first = library.active
        let long = String(repeating: "長筆記 QuickNote 中文🙂 $x^2$\n", count: 2700)
        textView.insertText(long, replacementRange: NSRange(location: 0, length: 0))
        restoreViewport(NSPoint(x: 0, y: 1_000_000))
        let end = scrollView.contentView.bounds.maxY
        check(end > 32_768 && end <= textView.frame.height + 1, "clamp scroll origin in tall editor")
        addTab()
        let second = library.active
        let short = String(repeating: "another note 中文\n", count: 511)
        textView.insertText(short, replacementRange: NSRange(location: 0, length: 0))
        var visible = true
        for n in 0..<24 {
            let isLong = n % 2 == 0
            selectTab(isLong ? first : second)
            let rect = textView.visibleRect
            visible = visible && !textView.isHiddenOrHasHiddenAncestor && rect.height > 50 && rect.width > 100
                && textView.string == (isLong ? long : short) && scrollView.documentView === textView
                && textView.layoutManager!.glyphRange(forBoundingRect: rect, in: textView.textContainer!).length > 0
        }
        check(visible, "24 switches between tall editors preserve visible text")
        closeTab()
        closeTab()

        guard XeLaTeX.installed else { return }
        addTab()
        textView.insertText(source, replacementRange: NSRange(location: 0, length: 0))
        toggleLatexRender()
        func native() -> PDFView? { latexPreviewView.subviews.compactMap { $0 as? PDFView }.first }
        spin { native()?.document != nil || web(self)?.isHidden == false }
        check(native()?.document?.pageCount == 2 && native()?.document?.string?.contains("QuickNote") == true
              && native()?.isHidden == false, "QuickNote previews a two-page document with a macro and TikZ")
        latexPreviewView.restoreScrollFraction(0.6)
        var position: CGFloat?
        latexPreviewView.scrollFraction { position = $0 }
        spin { position != nil }
        check(abs((position ?? 0) - 0.6) < 0.02, "PDF scroll position")
        toggleLatexRender()
        check(textView.string == source && !scrollView.isHidden, "typesetting preserves source")
        let broken = source.replacingOccurrences(of: "Second page", with: #"\InvalidQuickNoteCommand"#)
        textView.insertText(broken, replacementRange: NSRange(location: 0, length: textView.textStorage!.length))
        toggleLatexRender()
        spin { web(self)?.isHidden == false }
        check(web(self)?.isHidden == false && native()?.document == nil && textView.string == broken,
              "failed typesetting falls back without changing source")
        toggleLatexRender()
        toggleLatexRender()
        closeTab()
        check(!scrollView.isHidden && latexPreviewView.isHidden, "switching away cancels typesetting")
    }
}
