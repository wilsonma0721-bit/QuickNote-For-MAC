import AppKit

/// Show only a short preview. Read a complete version only when restoring it.
final class HistoryDialog: NSObject {
    private let files: [URL]
    private let picker = NSPopUpButton()
    private let preview = NSTextField(wrappingLabelWithString: "")
    private let alert = NSAlert()

    init(_ files: [URL]) {
        self.files = files
        super.init()
        let format = DateFormatter()
        format.dateStyle = .medium
        format.timeStyle = .medium
        for (index, file) in files.enumerated() {
            let seconds = Double(file.lastPathComponent.split(separator: "-").first ?? "") ?? 0
            picker.addItem(withTitle: "\(index + 1) · " + format.string(from: Date(timeIntervalSince1970: seconds)))
        }
        picker.target = self
        picker.action = #selector(updatePreview)
        preview.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        preview.lineBreakMode = .byTruncatingTail
        preview.maximumNumberOfLines = 8
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 166))
        picker.frame = NSRect(x: 0, y: 138, width: 320, height: 26)
        preview.frame = NSRect(x: 2, y: 0, width: 316, height: 128)
        container.addSubview(picker)
        container.addSubview(preview)
        alert.accessoryView = container
        alert.messageText = L10n.noteHistory
        alert.addButton(withTitle: L10n.restoreNote)
        alert.addButton(withTitle: L10n.cancelButton)
        alert.addButton(withTitle: L10n.clearButton + "…")
    }

    @objc private func updatePreview() {
        guard files.indices.contains(picker.indexOfSelectedItem),
              let handle = try? FileHandle(forReadingFrom: files[picker.indexOfSelectedItem]) else {
            preview.stringValue = "—"
            return
        }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: 2048)) ?? Data()
        preview.stringValue = String(decoding: data, as: UTF8.self)
    }

    func show(store: NoteStore, restore: @escaping (String) -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        if files.isEmpty { Self.message(L10n.noHistory); return }
        updatePreview()
        alert.window.level = .floating
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            guard files.indices.contains(picker.indexOfSelectedItem) else { return }
            let url = files[picker.indexOfSelectedItem]
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let text = try String(contentsOf: url, encoding: .utf8)
                    DispatchQueue.main.async { restore(text) }
                } catch {
                    DispatchQueue.main.async { Self.message(error.localizedDescription) }
                }
            }
        case .alertThirdButtonReturn:
            let confirm = NSAlert()
            confirm.messageText = L10n.clearVersions
            confirm.addButton(withTitle: L10n.cancelButton)
            confirm.addButton(withTitle: L10n.clearButton)
            confirm.window.level = .floating
            if confirm.runModal() == .alertSecondButtonReturn {
                store.clearHistory { if !$0 { Self.message(L10n.saveError) } }
            }
        default: break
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
