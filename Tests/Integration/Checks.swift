import PDFKit
extension NoteContentView {
    var editor: NSTextView { textView }
    func checkFind() {
        precondition(findMatches.count == 2)
        stepFind(1)
        stepFind(-1)
        updateFind(keyword: "不存在", jump: true)
        precondition(findMatches.isEmpty)
        closeFind()
    }
    func dense() {
        let start = Date()
        updateFind(keyword:"x",jump:false)
        check(findMatches.count == 100000, "100k matches")
        for _ in 0..<10 { stepFind(1) }
        print("10 steps total",Date().timeIntervalSince(start))
    }
    func checkShelf() {
        layoutSubtreeIfNeeded()
        let d = divider!
        for h:CGFloat in [120,0,1,80,0,120] {
            d.onHeightChanged?(h)
            layoutSubtreeIfNeeded()
            check(d.hitTest(NSPoint(x:d.frame.midX,y:d.frame.midY)) === d,"grip")
            check(shelfView.frame.height == h && shelfView.isHidden == (h == 0),"shelf")
            d.onDragEnded?(h)
            if h == 0 {
                let v = NoteContentView(library:library)
                check(v.shelfView.isHidden && v.divider?.currentHeight?() == 0,"restore collapsed")
            }
        }
    }
}

extension NoteContentView {
    func testDrop(_ board: NSPasteboard, source: URL) {
        divider!.onHeightChanged?(0)
        layoutSubtreeIfNeeded()
        let body = convert(NSPoint(x: 90, y: scrollView.frame.midY), to: nil)
        hoverFiles(at: body)
        check(shelfView.isHidden, "drag in editor preserves collapsed shelf")
        let original = editor.string
        check(textView.registeredDraggedTypes.contains(.fileURL), "file destination")
        check(textView.insertPaths(from: board, at: .zero), "path insert")
        check(textView.string.contains(source.path) && FileShelfStore.shared.items.isEmpty, "path only")
        editor.undoManager?.undo()
        check(editor.string == original, "undo path")
        hoverFiles(at: convert(NSPoint(x: 90, y: 12), to: nil))
        check(!shelfView.isHidden && transientShelf, "automatic shelf")
        leaveShelf()
        spin { self.shelfView.isHidden }
        check(shelfView.isHidden, "cancel drag")
        keepShelfOpen()
        let files = FileShelfStore.readFileURLs(from: board)
        _ = FileShelfStore.shared.add(urls: files)
        FileShelfStore.shared.waitForPendingIO()
        check(FileShelfStore.shared.items.count == 1 && editor.string == original, "shelf only")
        shelfView.onDragOut?()
        check(shelfView.isHidden && FileManager.default.fileExists(atPath: source.path), "drag out keeps original")
        divider!.onToggle?()
        endTransientShelf()
        check(!shelfView.isHidden, "manual shelf stays open")
    }

    func testClear() {
        let before = editor.string
        clearText()
        check(editor.string == "", "clear")
        let store = library.current
        var versions: [URL]?
        store.versions { versions = $0 }
        spin { versions != nil }
        let saved = versions?.first.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        check(saved == before, "checkpoint before clear")
        restore(saved ?? "")
        check(editor.string == before, "version restore")
        editor.undoManager?.undo()
        check(editor.string.isEmpty, "undo version restore")
        editor.undoManager?.redo()
        check(editor.string == before, "redo version restore")
    }

    func testTabs() {
        let note = library.active
        let initial = editor.string
        key(HotKeyCombo(keyCode: 17, carbonModifiers: 256))
        let second = library.active
        check(second != note && editor.string.isEmpty && !tabs.isHidden, "new tab")
        editor.insertText("two", replacementRange: NSRange(location: 0, length: 0))
        stepTab(-1)
        check(editor.string == initial, "switch while save pending")
        stepTab(1)
        editor.undoManager?.undo()
        check(editor.string.isEmpty, "independent undo")
        editor.undoManager?.redo()
        check(editor.string == "two", "independent redo")
        check(NSApp.sendAction(Selector(("undo:")), to: nil, from: nil) && editor.string.isEmpty, "undo responder chain")
        if editor.string.isEmpty { _ = NSApp.sendAction(Selector(("redo:")), to: nil, from: nil) }
        check(editor.string == "two", "redo responder chain")
        check(textView.frame.width > 100, "editor layout")
        check(scrollView.frame.maxY <= tabs.frame.minY, "no overlap")
        stepTab(-1)
        appendCapture("OCR", to: second)
        check(editor.string == initial, "late OCR does not edit wrong tab")
        stepTab(1)
        check(editor.string == "two\nOCR", "delayed append")
        appendCapture("中文🙂", to: second)
        check(editor.string == "two\nOCR\n中文🙂", "capture")
        testClear()
        flushSave()
        library.flush()
        let loaded = NoteLibrary(primary: NoteStore(fileURL: NoteStore.shared.fileURL), defaults: preferences)
        check(loaded.active == second && loaded.current.text == editor.string, "relaunch active")
        loaded.select(note)
        check(loaded.current.text == initial, "classic note preserved")
        let file = library.current.fileURL
        let beforeClose = editor.string
        closeTab()
        library.flush()
        check(tabs.isHidden && editor.string == initial, "close")
        check((try? String(contentsOf: file, encoding: .utf8)) == beforeClose, "close keeps note on disk")
        let shortcut = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift, .command],
            timestamp: 0, windowNumber: window!.windowNumber, context: nil, characters: "T",
            charactersIgnoringModifiers: "T", isARepeat: false, keyCode: 17)!
        check(!window!.performKeyEquivalent(with: shortcut) && library.open == [note], "former shortcut is inactive")
        let menu = notesMenu()
        check(menu.items[2].isSeparatorItem && menu.items[3].title == L10n.noteHistory + "…", "simplified menu keeps history")
        selectTab(second)
        check(library.open == [note] && library.active == note, "stale selection ignored")
        let start = Date()
        for i in 0..<50 {
            addTab()
            editor.insertText("tab-\(i)", replacementRange: NSRange(location: 0, length: 0))
        }
        let ids = Array(library.open.suffix(50))
        for i in 0..<500 {
            selectTab(ids[i % 50])
            precondition(editor.string == "tab-\(i % 50)")
        }
        print("PASS 50 tabs and 500 switches", Date().timeIntervalSince(start))
        library.flush()
        selectTab(note)
        check(editor.string == initial, "stress isolation")
        selectTab(ids[0])
        closeTab()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        let restored = NoteLibrary(primary: NoteStore(fileURL: NoteStore.shared.fileURL), defaults: preferences)
        check(restored.open == library.open && !restored.open.contains(ids[0]), "closed tab stays closed after restart")
        selectTab(note)
        restored.select(note)
        restored.close()
        let withoutPrimary = NoteLibrary(primary: NoteStore(fileURL: NoteStore.shared.fileURL), defaults: preferences)
        check(withoutPrimary.open == restored.open && !withoutPrimary.open.contains(note), "restart with primary tab closed")
    }
}

extension NoteContentView {
    func testEmptyExports() {
        addTab()
        for (i, raw) in ["", " \t\r\n　", ""].enumerated() {
            textView.string = raw
            exportMarkdown()
            exportPDF()
            let file = root.appendingPathComponent(i == 0 ? "QuickNote" : "QuickNote-\(i+1)")
            let bytes = try? Data(contentsOf: file.appendingPathExtension("md"))
            let pdf = PDFDocument(url: file.appendingPathExtension("pdf"))
            let page = pdf?.page(at: 0)
            let box = page?.bounds(for: .mediaBox) ?? .zero
            check(bytes == Data(raw.utf8), "blank Markdown preserves bytes \(i)")
            check(pdf?.pageCount == 1 && (page?.string ?? "").isEmpty &&
                  abs(box.width - 595.28) < 0.1 && abs(box.height - 841.89) < 0.1, "blank A4 PDF \(i)")
        }
        closeTab()
    }

    func testHistoryUI() {
        addTab()
        let other = "备忘录 · 上一个版本\nAnother version"
        let longNote = "设计讨论与跟进事项\n" + String(repeating: "Long line 中文 test 📝\n", count: 10000) + "END-终点"
        for n in 1...7 { restore("Meeting notes \(n)\n" + String(repeating: "item ", count: 100 * n)) }
        restore(other)
        restore(longNote)
        restore("current")
        showHistory()
        spin { self.historyDialog != nil }
        guard let dialog = historyDialog else { check(false, "history appeared"); return }
        dialog.testReader(longNote: longNote, other: other)
        spin { self.historyDialog == nil }
        check(textView.string == other, "restore only the selected version")
        textView.undoManager?.undo()
        check(textView.string == "current", "undo history dialog restore")
        closeTab()
    }

    func testOpacity() {
        let original = glassAlpha
        let stable = effectView.stable
        defer { glassAlpha = original; effectView.stable = stable }
        addTab()
        restore("项目进度\n周五整理会议笔记")
        addTab()
        restore("周末安排\n周六去公园")
        stepTab(-1)
        let buttons = tabs.subviews.compactMap { $0 as? NSButton }
        check(buttons.count == 3 && buttons[1].title == "项目进度", "tab strip with current titles")
        effectView.stable = false
        for alpha in [0.2, 0.97] {
            glassAlpha = alpha
            check(effectView.alphaValue == alpha && tabs.backgroundOpacity == alpha && textView.alphaValue == 1,
                  "tab opacity tracks background without fading text")
            screenshot(self, "tabs-\(alpha)")
        }
        buttons.last?.performClick(nil)
        check(textView.string.hasPrefix("周末安排"), "tab click")
        let notify = { NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil) }
        for _ in 0..<100 { notify() }
        check(effectView.isFlat, "Space transition uses stable tint")
        spin { !self.effectView.isFlat }
        check(!effectView.isFlat && effectView.alphaValue == 0.97, "restore glass with original opacity")
        notify()
        effectView.stable = true
        notify()
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        check(effectView.isFlat, "pending callback respects stable mode")
        effectView.stable = false
        check(!effectView.isFlat, "switch glass back on")
        closeTab()
        closeTab()
    }

    func checkControlInsets(in container: EdgeResizeContainerView) {
        layoutSubtreeIfNeeded()
        let clear = clearButton.convert(clearButton.bounds, to: container)
        check(clear.maxX <= container.bounds.maxX - EdgeResizeContainerView.cornerSize, "clear outside corner")
        openFind()
        layoutSubtreeIfNeeded()
        check(findBar!.frame.maxX <= bounds.maxX - EdgeResizeContainerView.cornerSize, "find outside corner")
        closeFind()
    }
}
