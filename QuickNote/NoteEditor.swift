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
