import AppKit

/// Each workspace has an independent store, so a slow copy can finish after switching.
final class Workspaces {
    static let shared = Workspaces(root: FileShelfStore.defaultURL, defaults: .standard)
    private let defaults: UserDefaults
    private let root: URL
    private let namesKey = "QuickNote.workspaceNames"
    private let currentKey = "QuickNote.currentWorkspace"
    private(set) var names: [String: String]
    private(set) var active: String
    private var stores: [String: FileShelfStore] = [:]
    var title: String { names[active] ?? L10n.shelfHeader }

    init(root: URL, defaults: UserDefaults) {
        self.root = root
        self.defaults = defaults
        names = (defaults.dictionary(forKey: namesKey) as? [String:String] ?? [:]).filter { UUID(uuidString: $0.key) != nil }
        let id = defaults.string(forKey: currentKey) ?? ""
        active = names[id] == nil ? "" : id
    }

    var current: FileShelfStore {
        if let store = stores[active] { return store }
        let folder = active.isEmpty ? root : root.deletingLastPathComponent()
            .appendingPathComponent("Workspaces", isDirectory: true).appendingPathComponent(active, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = FileShelfStore(directory: folder, defaults: defaults,
                                   listKey: active.isEmpty ? "QuickNote.shelfItems" : "QuickNote.items." + active)
        stores[active] = store
        return store
    }

    func select(_ id: String) {
        guard id.isEmpty || names[id] != nil else { return }
        active = id
        defaults.set(id, forKey: currentKey)
    }

    func create(_ name: String, copying urls: [URL]) throws {
        let id = UUID().uuidString
        let folder = root.deletingLastPathComponent().appendingPathComponent("Workspaces").appendingPathComponent(id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var unique = name
        var i = 2
        while names.values.contains(unique) || unique == L10n.shelfHeader {
            unique = name + " (\(i))"
            i += 1
        }
        names[id] = unique
        defaults.set(names, forKey: namesKey)
        select(id)
        if !urls.isEmpty { current.add(urls: urls) }
    }

    func flush() { for store in stores.values { store.waitForPendingIO() } }
}

enum NoteArchive {
    static let jobs = DispatchGroup()
    static let queue = DispatchQueue(label: "QuickNote.archive", qos: .userInitiated)

    static func write(note: String, files: [URL], to destination: URL) throws {
        let fm = FileManager.default
        let stage = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = stage.appendingPathComponent("QuickNote", isDirectory: true)
        let attachments = folder.appendingPathComponent("Files", isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: stage) }
        try fm.createDirectory(at: attachments, withIntermediateDirectories: true)
        try note.write(to: folder.appendingPathComponent("Note.md"), atomically: true, encoding: .utf8)
        for file in files {
            try fm.copyItem(at: file, to: attachments.appendingPathComponent(file.lastPathComponent))
        }
        let zip = stage.appendingPathComponent("bundle.zip")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        task.arguments = ["-c", "-k", "--norsrc", "--keepParent", folder.path, zip.path]
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        try fm.moveItem(at: zip, to: destination)
    }
}
