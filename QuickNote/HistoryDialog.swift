import AppKit
import Carbon.HIToolbox

/// The table and reader share one resizable window. Space never restores a note.
final class HistoryDialog: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private let entries: [NoteStore.Version]
    private let store: NoteStore
    private let panel = HistoryPanel(contentRect: NSRect(x: 0, y: 0, width: 490, height: 450),
                                     styleMask: [.titled, .closable, .resizable],
                                     backing: .buffered, defer: false)
    private let table = NSTableView()
    private let list = NSScrollView()
    private let reader = NSTextView.scrollableTextView()
    private var text: NSTextView { reader.documentView as! NSTextView }
    private let hint = NSTextField(labelWithString: L10n.previewVersion)
    private let restoreButton = NSButton()
    private let clearButton = NSButton()
    private let time = DateFormatter()
    private var request = 0
    private var read: DispatchWorkItem?
    private var restoring = false
    var onRestore: ((String) -> Void)?
    var onClose: (() -> Void)?

    init(entries: [NoteStore.Version], store: NoteStore) {
        self.entries = entries
        self.store = store
        super.init()
        time.dateStyle = .medium
        time.timeStyle = .medium
        panel.title = L10n.noteHistory
        panel.contentMinSize = NSSize(width: 390, height: 240)
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.delegate = self
        panel.handleKey = { [weak self] code in self?.handleKey(code) ?? false }
        setupList()
        setupReader()
        setupLayout()
    }

    private func setupList() {
        let column = NSTableColumn(identifier: .init("version"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.rowHeight = 46
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.allowsEmptySelection = false
        table.allowsMultipleSelection = false
        table.backgroundColor = .clear
        table.delegate = self
        table.dataSource = self
        table.focusRingType = .none
        list.hasVerticalScroller = true
        list.drawsBackground = false
        list.documentView = table
    }

    private func setupReader() {
        reader.isHidden = true
        reader.hasVerticalScroller = true
        reader.hasHorizontalScroller = false
        reader.drawsBackground = false
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = false
        text.isHorizontallyResizable = false
        text.textContainer?.widthTracksTextView = true
        text.layoutManager?.allowsNonContiguousLayout = true
        text.textContainerInset = NSSize(width: 10, height: 12)
        text.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        text.textColor = .labelColor
        text.drawsBackground = false
    }

    private func setupLayout() {
        guard let content = panel.contentView else { return }
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor
        hint.lineBreakMode = .byTruncatingTail
        hint.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        clearButton.title = L10n.clearButton + "…"
        clearButton.action = #selector(clear)
        restoreButton.title = L10n.restoreNote
        restoreButton.action = #selector(restore)
        for button in [clearButton, restoreButton] {
            button.target = self
            button.bezelStyle = .rounded
        }
        let separator = NSBox()
        separator.boxType = .separator
        for v in [list, reader, hint, clearButton, restoreButton, separator] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        for scroll in [list, reader] {
            NSLayoutConstraint.activate([
                scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
                scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
                scroll.topAnchor.constraint(equalTo: content.topAnchor, constant: 9),
                scroll.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -8),
            ])
        }
        NSLayoutConstraint.activate([
            separator.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -52),
            clearButton.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            clearButton.centerYAnchor.constraint(equalTo: restoreButton.centerYAnchor),
            hint.leadingAnchor.constraint(equalTo: clearButton.trailingAnchor, constant: 14),
            hint.centerYAnchor.constraint(equalTo: restoreButton.centerYAnchor),
            hint.trailingAnchor.constraint(lessThanOrEqualTo: restoreButton.leadingAnchor, constant: -8),
            restoreButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            restoreButton.centerYAnchor.constraint(equalTo: content.bottomAnchor, constant: -26)
        ])
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        if !panel.isVisible {
            panel.center()
            panel.contentView?.layoutSubtreeIfNeeded()
            table.reloadData()
            table.sizeLastColumnToFit()
            table.selectRowIndexes([0], byExtendingSelection: false)
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(reader.isHidden ? table : text)
    }

    func close() { panel.close() }

    func windowWillClose(_ notification: Notification) {
        cancelRead()
        onClose?()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        HistoryRow()
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: HistoryCell.id, owner: self) as? HistoryCell ?? HistoryCell()
        let entry = entries[row]
        cell.name.stringValue = entry.title.isEmpty ? L10n.noteName : entry.title
        cell.date.stringValue = time.string(from: entry.date)
        cell.size.stringValue = ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if restoring { cancelRead() }
    }

    private func handleKey(_ code: Int) -> Bool {
        let previewing = !reader.isHidden
        switch code {
        case kVK_Escape:
            if previewing { showList() } else { close() }
        case kVK_Space:
            if previewing { showList() } else { readSelection(restore: false) }
        case kVK_UpArrow, kVK_DownArrow:
            let next = table.selectedRow + (code == kVK_UpArrow ? -1 : 1)
            guard entries.indices.contains(next) else { return true }
            table.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
            table.scrollRowToVisible(next)
            if previewing { readSelection(restore: false) }
        default: return false
        }
        return true
    }

    private func showList() {
        cancelRead()
        reader.isHidden = true
        text.string = ""
        list.isHidden = false
        hint.stringValue = L10n.previewVersion
        panel.title = L10n.noteHistory
        panel.makeFirstResponder(table)
        table.scrollRowToVisible(table.selectedRow)
    }

    private func cancelRead() {
        request += 1
        read?.cancel()
        read = nil
        restoring = false
        restoreButton.isEnabled = true
        clearButton.isEnabled = true
    }

    @objc private func restore() { readSelection(restore: true) }

    private func readSelection(restore: Bool) {
        let row = table.selectedRow
        guard entries.indices.contains(row) else { return }
        cancelRead()
        restoring = restore
        let token = request
        let entry = entries[row]
        restoreButton.isEnabled = false
        clearButton.isEnabled = false
        if !restore {
            list.isHidden = true
            reader.isHidden = false
            text.string = ""
            hint.stringValue = L10n.backToVersions
            panel.title = time.string(from: entry.date) + "   ·   \(row + 1) / \(entries.count)"
            panel.makeFirstResponder(text)
        }
        let work = DispatchWorkItem { [weak self] in
            let value = try? String(contentsOf: entry.url, encoding: .utf8)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.request == token, self.table.selectedRow == row else { return }
                self.cancelRead()
                guard let value else {
                    self.showList()
                    Self.message(L10n.versionUnavailable)
                    return
                }
                if restore {
                    self.close()
                    self.onRestore?(value)
                } else {
                    self.text.string = value
                    self.text.setSelectedRange(NSRange(location: 0, length: 0))
                    self.text.scrollToBeginningOfDocument(nil)
                }
            }
        }
        read = work
        DispatchQueue.global(qos: .userInitiated).async(execute: work)
    }

    @objc private func clear() {
        let confirm = NSAlert()
        confirm.messageText = L10n.clearVersions
        confirm.addButton(withTitle: L10n.cancelButton)
        confirm.addButton(withTitle: L10n.clearButton)
        confirm.beginSheetModal(for: panel) { [weak self] result in
            guard let self, result == .alertSecondButtonReturn else { return }
            self.store.clearHistory { if !$0 { Self.message(L10n.saveError) } }
            self.close()
        }
    }

    static func message(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.window.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

private final class HistoryPanel: NSPanel {
    var handleKey: ((Int) -> Bool)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, attachedSheet == nil,
           event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
            let code = Int(event.keyCode)
            if event.isARepeat && (code == kVK_Space || code == kVK_Escape) { return }
            if handleKey?(code) == true { return }
        }
        super.sendEvent(event)
    }
}

private final class HistoryRow: NSTableRowView {
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.1).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 0), xRadius: 7, yRadius: 7).fill()
    }
}

private final class HistoryCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("HistoryCell")
    let name = NSTextField(labelWithString: "")
    let date = NSTextField(labelWithString: "")
    let size = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.id
        name.font = .systemFont(ofSize: 13, weight: .medium)
        date.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        size.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        date.textColor = .secondaryLabelColor
        size.textColor = .secondaryLabelColor
        for label in [name, date, size] {
            label.lineBreakMode = .byTruncatingTail
            label.maximumNumberOfLines = 1
            addSubview(label)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        let width = max(0, bounds.width - 112)
        name.frame = NSRect(x: 12, y: isFlipped ? 5 : 24, width: width, height: 17)
        date.frame = NSRect(x: 12, y: isFlipped ? 25 : 6, width: width, height: 15)
        size.alignment = .right
        size.frame = NSRect(x: bounds.width - 98, y: bounds.midY - 8, width: 86, height: 16)
    }
}
