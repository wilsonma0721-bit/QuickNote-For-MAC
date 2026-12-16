import Foundation

/// Only IDs are stored in preferences. The original note stays at note.md.
final class NoteLibrary {
    private struct Index: Codable {
        var open = ["note"]
        var active = "note"
        var closed: [String] = []
    }
    private let key = "QuickNote.tabs.v1"
    private let defaults: UserDefaults
    private let directory: URL
    private var index: Index
    private var stores: [String: NoteStore]
    private var titles: [String: String] = [:]

    init(primary: NoteStore, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        directory = primary.fileURL.deletingLastPathComponent().appendingPathComponent("Notes", isDirectory: true)
        stores = ["note": primary]
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode(Index.self, from: data),
           saved.open.contains(saved.active), (saved.open + saved.closed).contains("note"),
           (saved.open + saved.closed).allSatisfy({ $0 == "note" || UUID(uuidString: $0) != nil }),
           Set(saved.open + saved.closed).count == saved.open.count + saved.closed.count {
            index = saved
        } else { index = Index() }
    }

    var active: String { index.active }
    var open: [String] { index.open }
    var closed: [String] { index.closed }
    var current: NoteStore { store(for: active) }

    private func url(_ id: String) -> URL { directory.appendingPathComponent(id + ".md") }

    func store(for id: String) -> NoteStore {
        if let existing = stores[id] { return existing }
        precondition(UUID(uuidString: id) != nil)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = NoteStore(fileURL: url(id), defaults: defaults)
        stores[id] = store
        return store
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(index) { defaults.set(data, forKey: key) }
    }

    func create() {
        let id = UUID().uuidString
        index.open.append(id)
        index.active = id
        persist()
    }

    func select(_ id: String) {
        if let i = index.closed.firstIndex(of: id) {
            index.closed.remove(at: i)
            index.open.append(id)
        }
        guard index.open.contains(id) else { return }
        index.active = id
        persist()
    }

    func close() {
        guard open.count > 1, let position = open.firstIndex(of: active) else { return }
        let id = index.open.remove(at: position)
        index.closed.insert(id, at: 0)
        if id != "note", let store = stores[id] {
            store.whenSaved { [weak self, weak store] in
                guard let self, let store, self.stores[id] === store, self.closed.contains(id) else { return }
                self.titles[id] = Self.firstLine(store.text)
                self.stores[id] = nil
            }
        }
        index.active = open[min(position, open.count - 1)]
        persist()
    }

    func title(_ id: String) -> String {
        if let store = stores[id] { return Self.firstLine(store.text) }
        if let title = titles[id] { return title }
        // Read just the first bytes of unopened tabs. Never load every document on launch.
        guard let handle = try? FileHandle(forReadingFrom: url(id)) else { return "" }
        defer { try? handle.close() }
        let title = Self.firstLine(String(decoding: (try? handle.read(upToCount: 256)) ?? Data(), as: UTF8.self))
        titles[id] = title
        return title
    }

    static func firstLine(_ text: String) -> String {
        String(text.prefix(36).prefix { !$0.isNewline }).trimmingCharacters(in: .whitespaces)
    }

    func flush() { for store in stores.values { store.flush() } }
}
