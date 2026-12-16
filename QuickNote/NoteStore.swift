//
//  NoteStore.swift
//  QuickNote
//
//  筆記內容持久化：改存本機檔案
//  ~/Library/Application Support/QuickNote/note.md
//  （UserDefaults 只留小型設定值；首次啟動自動搬移舊資料）
//

import Foundation

final class NoteStore {

    static let shared = NoteStore()

    /// 舊版 UserDefaults 鍵（用於一次性搬移）
    private let legacyKey = "QuickNote.noteText"

    let fileURL: URL
    private static let defaultURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("QuickNote", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir,
                                                 withIntermediateDirectories: true)
        return dir.appendingPathComponent("note.md")
    }()

    private var cached: String
    private var generation = 0
    private var needsRetry = false
    private var writeFailed = false // IO queue only
    /// 背景串行寫盤：大文本不卡主執行緒；退出時 flush() 同步落地
    private let ioQueue = DispatchQueue(label: "QuickNote.noteIO", qos: .utility)

    init(fileURL: URL = NoteStore.defaultURL, defaults: UserDefaults = .standard) {
        self.fileURL = fileURL
        // 讀本機檔案；不存在時嘗試搬移舊版 UserDefaults 內容
        if let text = try? String(contentsOf: fileURL, encoding: .utf8) {
            cached = text
        } else if fileURL.lastPathComponent == "note.md", !FileManager.default.fileExists(atPath: fileURL.path),
                  let legacy = defaults.string(forKey: legacyKey) {
            cached = legacy
            // 只有搬移寫入成功才移除舊鍵；失敗保留舊資料，下次啟動再試
            do {
                try legacy.write(to: fileURL, atomically: true, encoding: .utf8)
                defaults.removeObject(forKey: legacyKey)
            } catch {
                NSLog("QuickNote: 舊筆記搬移失敗（保留舊資料）：\(error.localizedDescription)")
            }
        } else {
            cached = ""
        }
    }

    private var historyDirectory: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("History", isDirectory: true)
            .appendingPathComponent(fileURL.deletingPathExtension().lastPathComponent, isDirectory: true)
    }

    // Snapshot and document writes share a serial queue for this tab.
    private var lastSnapshot = Date.distantPast
    private var sequence = 0
    private var historyFiles: [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: historyDirectory, includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles])) ?? []
        return urls.filter { $0.pathExtension == "md" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    private func snapshot(_ value: String, force: Bool) {
        guard !value.isEmpty, force || Date().timeIntervalSince(lastSnapshot) >= 30 else { return }
        do {
            try FileManager.default.createDirectory(at: historyDirectory, withIntermediateDirectories: true)
            sequence += 1
            let name = String(format: "%.6f-%08d", Date().timeIntervalSince1970, sequence)
            try value.write(to: historyDirectory.appendingPathComponent(name + ".md"),
                            atomically: true, encoding: .utf8)
            lastSnapshot = Date()
            var bytes = 0
            for (index, url) in historyFiles.enumerated() {
                bytes += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if index >= 30 || (index > 0 && bytes > 64 * 1024 * 1024) {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        } catch {
            NSLog("QuickNote history: %@", error.localizedDescription)
        }
    }

    struct Version {
        let url: URL
        let date: Date
        let size: Int64
        let title: String

        init(url: URL) {
            self.url = url
            let info = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            size = Int64(info?.fileSize ?? 0)
            if let timestamp = Double(url.lastPathComponent.split(separator: "-").first ?? "") {
                date = Date(timeIntervalSince1970: timestamp)
            } else {
                date = info?.contentModificationDate ?? .distantPast
            }
            // A bounded title for the list. The reader opens the full file on demand.
            if let handle = try? FileHandle(forReadingFrom: url) {
                defer { try? handle.close() }
                let data = (try? handle.read(upToCount: 512)) ?? Data()
                let snippet = String(decoding: data, as: UTF8.self)
                title = String(snippet.drop(while: { $0.isWhitespace }).prefix(80).prefix { !$0.isNewline })
            } else {
                title = ""
            }
        }
    }

    func history(_ completion: @escaping ([Version]) -> Void) {
        ioQueue.async {
            let entries = self.historyFiles.map(Version.init)
            DispatchQueue.main.async { completion(entries) }
        }
    }

    func versions(_ completion: @escaping ([URL]) -> Void) {
        ioQueue.async {
            let files = self.historyFiles
            DispatchQueue.main.async { completion(files) }
        }
    }

    func clearHistory(_ completion: @escaping (Bool) -> Void) {
        ioQueue.async {
            for url in self.historyFiles { try? FileManager.default.removeItem(at: url) }
            self.lastSnapshot = .distantPast
            let empty = self.historyFiles.isEmpty
            DispatchQueue.main.async { completion(empty) }
        }
    }

    var text: String {
        get { cached }
        set { save(newValue) }
    }

    func save(_ value: String, checkpoint: Bool = false) {
        guard needsRetry || !value.utf8.elementsEqual(cached.utf8) else { return }
        needsRetry = false
        generation += 1
        let revision = generation
        let old = cached
        cached = value
        ioQueue.async {
            self.snapshot(old, force: checkpoint || value.isEmpty || value.utf8.count < old.utf8.count / 2)
            do {
                try value.write(to: self.fileURL, atomically: true, encoding: .utf8)
                self.writeFailed = false
            } catch {
                NSLog("QuickNote: 筆記寫入失敗：\(error.localizedDescription)")
                let firstFailure = !self.writeFailed
                self.writeFailed = true
                DispatchQueue.main.async {
                    if self.generation == revision { self.needsRetry = true }
                    if firstFailure { NotificationCenter.default.post(name: .noteWriteFailed, object: self) }
                }
            }
        }
    }

    /// Do not evict a closed tab until the latest revision is safely on disk.
    func whenSaved(_ block: @escaping () -> Void) {
        let revision = generation
        ioQueue.async {
            guard !self.writeFailed else { return }
            DispatchQueue.main.async { if self.generation == revision { block() } }
        }
    }

    func flush() { ioQueue.sync {} }
}

extension Notification.Name {
    static let noteWriteFailed = Notification.Name("QuickNote.noteWriteFailed")
}
