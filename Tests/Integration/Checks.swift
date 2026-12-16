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
        closeTab()
        check(tabs.isHidden && editor.string == initial, "close")
        reopenTab()
        check(editor.string == "two\nOCR" && library.active == second, "reopen")
        appendCapture("中文🙂", to: second)
        check(editor.string == "two\nOCR\n中文🙂", "capture")
        testClear()
        flushSave()
        library.flush()
        let loaded = NoteLibrary(primary: NoteStore(fileURL: NoteStore.shared.fileURL), defaults: preferences)
        check(loaded.active == second && loaded.current.text == editor.string, "relaunch active")
        loaded.select(note)
        check(loaded.current.text == initial, "classic note preserved")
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
        reopenTab()
        check(editor.string == "tab-0", "reopen after buffer release")
        selectTab(note)
    }
}
