import AppKit

/// Each tab owns its text system, selection and undo stack. File drops are paths,
/// while text drags, editing and the insertion caret keep AppKit's normal behavior.
final class NoteEditor: NSTextView {
    private let undoStack = UndoManager()
    override var undoManager: UndoManager? { undoStack }
    // The main Edit menu normally sends these to NSWindow's shared undo manager.
    @objc func undo(_ sender: Any?) { if undoStack.canUndo { undoStack.undo() } }
    @objc func redo(_ sender: Any?) { if undoStack.canRedo { undoStack.redo() } }
    var savedOrigin = NSPoint.zero
    var onFileHover: ((NSPoint) -> Void)?
    var onFileExit: (() -> Void)?

    var hasSyntax = false
    private let hint = NSTextField(labelWithString: "")

    func updateHint() {
        hint.isHidden = true
        let caret = selectedRange()
        guard caret.length == 0, !hasMarkedText(),
              let suggestion = Suggestion.at(string as NSString, cursor: caret.location),
              let layout = layoutManager, let container = textContainer else { return }
        let glyph = layout.glyphIndexForCharacter(at: caret.location - 1)
        let rect = layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        if hint.superview == nil {
            hint.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
            hint.textColor = .secondaryLabelColor
            hint.drawsBackground = true
            hint.backgroundColor = .controlBackgroundColor
            addSubview(hint)
        }
        hint.stringValue = " " + suggestion.replacement + "  ⇥ "
        hint.sizeToFit()
        let x = rect.maxX + textContainerOrigin.x + 4
        let y = rect.minY + textContainerOrigin.y
        let fits = x + hint.frame.width <= bounds.width && caret.location == (string as NSString).length
        hint.setFrameOrigin(NSPoint(x: fits ? x : max(0, bounds.width - hint.frame.width - 6),
                                    y: fits ? y : (y > hint.frame.height ? y - hint.frame.height : y + rect.height)))
        hint.isHidden = false
    }

    override func insertTab(_ sender: Any?) {
        let range = selectedRange()
        guard range.length == 0, !hasMarkedText(), selectedRanges.count == 1,
              let item = Suggestion.at(string as NSString, cursor: range.location) else {
            super.insertTab(sender)
            return
        }
        let location = range.location - item.length
        breakUndoCoalescing()
        insertText(item.replacement, replacementRange: NSRange(location: location, length: item.length))
        setSelectedRange(NSRange(location: location + item.offset, length: 0))
        breakUndoCoalescing()
    }

    private func isFile(_ info: NSDraggingInfo) -> Bool {
        info.draggingPasteboard.availableType(from: [.fileURL]) != nil
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard isFile(sender) else { return super.draggingEntered(sender) }
        onFileHover?(sender.draggingLocation)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard isFile(sender) else { return super.draggingUpdated(sender) }
        onFileHover?(sender.draggingLocation)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onFileExit?()
        super.draggingExited(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isFile(sender) || super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard isFile(sender) else { return super.performDragOperation(sender) }
        onFileExit?()
        return insertPaths(from: sender.draggingPasteboard, at: convert(sender.draggingLocation, from: nil))
    }

    func insertPaths(from board: NSPasteboard, at point: NSPoint) -> Bool {
        let paths = FileShelfStore.readFileURLs(from: board).map(\.path)
        guard isEditable, !paths.isEmpty else { return false }
        let offset = min(characterIndexForInsertion(at: point), (string as NSString).length)
        window?.makeFirstResponder(self)
        insertText(paths.joined(separator: "\n"), replacementRange: NSRange(location: offset, length: 0))
        return true
    }
}

final class NoteScrollView: NSScrollView {
    var onPinch: ((CGFloat) -> Void)?
    override func magnify(with event: NSEvent) { onPinch?(event.magnification) }
    var onSwipe: ((Int) -> Void)?
    private var distance: CGFloat = 0
    private var handled = false
    override func scrollWheel(with event: NSEvent) {
        if event.phase.contains(.began) { distance = 0; handled = false }
        let dx = event.scrollingDeltaX
        if event.hasPreciseScrollingDeltas, !event.phase.isEmpty, abs(dx) > 2 * abs(event.scrollingDeltaY) {
            distance += dx
            if !handled && abs(distance) > 65 {
                handled = true
                onSwipe?(distance < 0 ? 1 : -1)
            }
            return
        }
        super.scrollWheel(with: event)
    }
}
