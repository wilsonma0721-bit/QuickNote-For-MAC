//
//  FileShelfStore.swift
//  QuickNote
//
//  臨時工作區的檔案架：拖入的圖片 / PDF / 任意檔案會複製進
//  App 私有的 Application Support 暫存目錄（原檔不動），
//  清單持久化到 UserDefaults，下次打開保留。
//
//  檔名策略：磁碟實際檔名與介面顯示名完全一致；同名以 -2 / -3 遞增避重名。
//

import AppKit

final class FileShelfStore {

    static var shared: FileShelfStore { Workspaces.shared.current }

    struct Item: Codable, Equatable, Hashable {
        let fileName: String    // 暫存目錄內的唯一檔名（= displayName）
        let displayName: String // 介面顯示名（= fileName）
        let addedAt: Date
    }

    private(set) var items: [Item] = []

    /// 任何增刪後回呼（UI 刷新）
    var onChange: (() -> Void)?

    private let listKey: String

    let directory: URL
    private let defaults: UserDefaults
    static let defaultURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("QuickNote/Shelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir,
                                                 withIntermediateDirectories: true)
        return dir
    }()

    init(directory: URL = FileShelfStore.defaultURL, defaults: UserDefaults = .standard, listKey: String = "QuickNote.shelfItems") {
        self.listKey = listKey
        self.directory = directory
        self.defaults = defaults
        if let data = defaults.data(forKey: listKey),
           let saved = try? JSONDecoder().decode([Item].self, from: data) {
            // 過濾已不存在的檔案
            items = saved.filter {
                FileManager.default.fileExists(atPath: url(for: $0).path)
            }
        }
        pendingLock.lock()
        knownNames = Set(items.map { $0.fileName.lowercased() })
        pendingLock.unlock()
        migrateLegacyItemsIfNeeded()
    }

    func url(for item: Item) -> URL {
        directory.appendingPathComponent(item.fileName)
    }

    /// 後台串行 IO 隊列：大檔案/資料夾拷貝不凍結主執行緒
    private let ioQueue = DispatchQueue(label: "QuickNote.shelfIO", qos: .userInitiated)

    /// 保護 pendingAdded / reservedNames / knownNames 的鎖
    private let pendingLock = NSLock()
    private var pendingAdded: [Item] = []
    /// 正在拷貝但尚未合入 items 的檔名（小寫）
    private var reservedNames: Set<String> = []
    /// 已存在條目的檔名（小寫），供背景執行緒無資料競爭地判重
    private var knownNames: Set<String> = []

    /// 將背景拷貝完成的條目合併進 items 並持久化（必須在主執行緒呼叫）
    private func drainPendingAdded(notifyUI: Bool = true) {
        pendingLock.lock()
        let batch = pendingAdded
        pendingAdded.removeAll()
        for item in batch {
            reservedNames.remove(item.fileName.lowercased())
            knownNames.insert(item.fileName.lowercased())
        }
        pendingLock.unlock()
        guard !batch.isEmpty else { return }
        items.append(contentsOf: batch)
        persist()
        if notifyUI { onChange?() }
    }

    // MARK: - 檔名與 URL 工具

    /// Finder Cmd+C 常給 File Reference URL（file:///.file/id=...），
    /// standardizedFileURL 不會還原真實路徑 → 必須先轉 filePathURL。
    private static func resolveFileURL(_ url: URL) -> URL {
        let ns = url as NSURL
        if ns.isFileReferenceURL(), let real = ns.filePathURL { return real.standardizedFileURL }
        return url.standardizedFileURL
    }

    /// 讀取剪貼板檔案 URL，含 NSFilenamesPboardType 兜底與去重。
    static func readFileURLs(from pb: NSPasteboard) -> [URL] {
        var urls: [URL] = []
        if let objects = pb.readObjects(forClasses: [NSURL.self],
                                        options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            // Preserve the original spelling for editor drops. add(urls:) separately
            // standardizes file paths for shelf comparisons.
            urls = objects.map { url in
                let ns = url as NSURL
                return ns.isFileReferenceURL() ? (ns.filePathURL ?? url) : url
            }
        }
        if urls.isEmpty,
           let paths = pb.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String] {
            urls = paths.map { URL(fileURLWithPath: $0) }
        }
        var seen: Set<String> = []
        return urls.filter { seen.insert($0.path).inserted }
    }

    private static func sanitizeFileName(_ raw: String, fallback: String = "Untitled") -> String {
        var s = raw
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        s = String(s.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0)
        })
        s = s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return s.isEmpty ? fallback : s
    }

    /// 執行緒安全的唯一檔名分配；分配後立即 reservation，避免背景拷貝與主執行緒寫入撞名。
    private func reserveUniqueFileName(desiredRawName: String,
                                       excludingPath: String? = nil) -> String {
        let cleaned = Self.sanitizeFileName(desiredRawName)
        let ns = cleaned as NSString
        let ext = ns.pathExtension.utf8.count <= 128 ? ns.pathExtension : ""
        let rawStem = ns.deletingPathExtension
        let stem = ext.isEmpty || rawStem.isEmpty ? cleaned : rawStem

        pendingLock.lock()
        defer { pendingLock.unlock() }

        let excluded = excludingPath?.lowercased()
        func isTaken(_ candidate: String) -> Bool {
            let lower = candidate.lowercased()
            if reservedNames.contains(lower) { return true }
            if knownNames.contains(lower) {
                guard let excluded else { return true }
                let path = directory.appendingPathComponent(candidate).standardizedFileURL.path.lowercased()
                if path != excluded { return true }
            }
            let url = directory.appendingPathComponent(candidate)
            if FileManager.default.fileExists(atPath: url.path) {
                if url.standardizedFileURL.path.lowercased() != excluded { return true }
            }
            return false
        }

        var candidate = FileNameLimit.fit(stem, ext: ext)
        var counter = 2
        while isTaken(candidate) {
            candidate = FileNameLimit.fit(stem, suffix: "-\(counter)", ext: ext)
            counter += 1
        }
        reservedNames.insert(candidate.lowercased())
        return candidate
    }

    private func releaseReservedName(_ name: String) {
        pendingLock.lock()
        reservedNames.remove(name.lowercased())
        pendingLock.unlock()
    }

    // MARK: - 舊資料遷移

    private func commitRename(at index: Int, to name: String) throws {
        let item = items[index]
        let source = url(for: item)
        let target = directory.appendingPathComponent(name)
        let fm = FileManager.default
        if source.path != target.path {
            if source.path.lowercased() == target.path.lowercased() {
                // APFS 大小寫更名需中轉，第二步失敗時先還原原檔。
                let temp = directory.appendingPathComponent(".rename_" + UUID().uuidString)
                try fm.moveItem(at: source, to: temp)
                do { try fm.moveItem(at: temp, to: target) }
                catch {
                    try fm.moveItem(at: temp, to: source)
                    throw error
                }
            } else {
                try fm.moveItem(at: source, to: target)
            }
        }
        items[index] = Item(fileName: name, displayName: name, addedAt: item.addedAt)
        pendingLock.lock()
        reservedNames.remove(name.lowercased())
        knownNames.remove(item.fileName.lowercased())
        knownNames.insert(name.lowercased())
        pendingLock.unlock()
    }

    /// 把歷史遺留的 UUID 前綴檔名一次性搬成與顯示名一致；失敗條目保留不丟資料。
    private func migrateLegacyItemsIfNeeded() {
        var changed = false
        for (idx, item) in items.enumerated() where item.fileName != item.displayName {
            let oldURL = url(for: item)
            guard FileManager.default.fileExists(atPath: oldURL.path) else { continue }
            let finalName = reserveUniqueFileName(desiredRawName: item.displayName,
                                                  excludingPath: oldURL.path)
            let newURL = directory.appendingPathComponent(finalName)
            if oldURL.standardizedFileURL.path == newURL.standardizedFileURL.path {
                releaseReservedName(finalName)
                continue
            }
            do {
                try commitRename(at: idx, to: finalName)
                changed = true
            } catch {
                releaseReservedName(finalName)
                NSLog("QuickNote: 舊檔名遷移失敗 \(item.fileName)：\(error.localizedDescription)")
            }
        }
        if changed { persist() }
    }

    // MARK: - 收納

    /// 收納拖入 / 貼上的檔案；allowFromSelf = true 時容許在工作區內自我複製出 -2 副本。
    /// 回傳值 = 「已受理的來源數」（拷貝非同步完成；呼叫端僅用作布林判斷）。
    @discardableResult
    func add(urls: [URL], allowFromSelf: Bool = false) -> [Item] {
        let dirPath = directory.standardizedFileURL.path
        let sources = urls.map { Self.resolveFileURL($0) }.filter {
            let p = $0.standardizedFileURL.path
            guard p != "/", p != dirPath, !dirPath.hasPrefix(p + "/"),
                  FileManager.default.fileExists(atPath: p) else { return false }
            if allowFromSelf { return true }
            return !p.hasPrefix(dirPath + "/")
        }
        guard !sources.isEmpty else { return [] }
        let dir = directory
        ioQueue.async { [weak self] in
            guard let self else { return }
            var added: [Item] = []
            for src in sources {
                let original = src.lastPathComponent
                let destName = self.reserveUniqueFileName(desiredRawName: original)
                do {
                    try FileManager.default.copyItem(at: src, to: dir.appendingPathComponent(destName))
                    added.append(Item(fileName: destName, displayName: destName, addedAt: Date()))
                } catch {
                    self.releaseReservedName(destName)
                    NSLog("QuickNote: 收納檔案失敗 \(original)：\(error.localizedDescription)")
                }
            }
            guard !added.isEmpty else { return }
            self.pendingLock.lock()
            self.pendingAdded.append(contentsOf: added)
            self.pendingLock.unlock()
            DispatchQueue.main.async { [weak self] in
                self?.drainPendingAdded(notifyUI: true)
            }
        }
        return sources.map { Item(fileName: "", displayName: Self.sanitizeFileName($0.lastPathComponent),
                                  addedAt: Date()) }
    }

    /// 直接收納一段資料（剪貼板上的 PDF / 圖片 / 純文字），存成新檔案。
    @discardableResult
    func addData(_ data: Data, fileExtension ext: String, displayName: String) -> Item? {
        var name = Self.sanitizeFileName(displayName)
        if !ext.isEmpty, (name as NSString).pathExtension.lowercased() != ext.lowercased() {
            name += ".\(ext)"
        }
        let destName = reserveUniqueFileName(desiredRawName: name)
        let dest = directory.appendingPathComponent(destName)
        do {
            try data.write(to: dest, options: .atomic)
            let item = Item(fileName: destName, displayName: destName, addedAt: Date())
            pendingLock.lock()
            reservedNames.remove(destName.lowercased())
            knownNames.insert(destName.lowercased())
            pendingLock.unlock()
            items.append(item)
            persist(); onChange?()
            return item
        } catch {
            releaseReservedName(destName)
            NSLog("QuickNote: 寫入剪貼板資料失敗：\(error.localizedDescription)")
            return nil
        }
    }

    static let dropTypes: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .string, .png, .tiff, .pdf]

    func afterCopies(_ completion: @escaping ([URL]) -> Void) {
        ioQueue.async {
            DispatchQueue.main.async {
                self.drainPendingAdded()
                completion(self.items.map(self.url))
            }
        }
    }

    /// 從剪貼板收納：檔案 URL 優先；其次 PDF / PNG / TIFF / 任意 NSImage；最後純文字。
    /// ignoringText = false 時，若剪貼板同時有純文字則不搶（讓文字照常貼進編輯器）。
    func addFromPasteboard(_ pb: NSPasteboard = .general, ignoringText: Bool = false) -> Bool {
        // 1. Finder / 其他 App 複製的檔案（含 File Reference URL 與 NSFilenamesPboardType）
        let urls = Self.readFileURLs(from: pb)
        if !urls.isEmpty {
            return !add(urls: urls, allowFromSelf: ignoringText).isEmpty
        }
        // 2. 純文字共存時尊重文字貼上（除非明確要求收納）
        if !ignoringText && pb.string(forType: .string) != nil { return false }

        if ignoringText,
           let raw = (pb.string(forType: .URL) ?? pb.string(forType: .string))?.trimmingCharacters(in: .whitespacesAndNewlines),
           raw.utf8.count < 8192, raw.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
           let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
           let host = url.host, !host.isEmpty,
           let data = try? PropertyListSerialization.data(fromPropertyList: ["URL": url.absoluteString], format: .xml, options: 0) {
            return addData(data, fileExtension: "webloc", displayName: host + ".webloc") != nil
        }

        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd_HHmmss"
        let stamp = fmt.string(from: Date())
        let prefix = L10n.clipboardPrefix

        // 3. PDF 資料（如 Preview 複製頁面）
        if let pdf = pb.data(forType: .pdf) {
            return addData(pdf, fileExtension: "pdf",
                           displayName: "\(prefix)\(stamp).pdf") != nil
        }
        // 4. 圖片資料：PNG → TIFF → NSImage（JPEG / WebP / HEIC 等）
        if let png = pb.data(forType: .png) {
            return addData(png, fileExtension: "png",
                           displayName: "\(prefix)\(stamp).png") != nil
        }
        if let tiff = pb.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            return addData(png, fileExtension: "png",
                           displayName: "\(prefix)\(stamp).png") != nil
        }
        if let image = NSImage(pasteboard: pb),
           let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            return addData(png, fileExtension: "png",
                           displayName: "\(prefix)\(stamp).png") != nil
        }
        // 5. 純文字（僅列表焦點明確要求收納時）：落盤成 .txt
        if ignoringText, let text = pb.string(forType: .string), !text.isEmpty,
           let data = text.data(using: .utf8) {
            return addData(data, fileExtension: "txt",
                           displayName: "\(prefix)\(stamp).txt") != nil
        }
        return false
    }

    // MARK: - 移出與重命名

    private func trashIfExists(at u: URL) -> Bool {
        if !FileManager.default.fileExists(atPath: u.path) { return true }
        do {
            try FileManager.default.trashItem(at: u, resultingItemURL: nil)
            return true
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return true
        } catch {
            NSLog("QuickNote: 移入廢紙簍失敗 \(u.lastPathComponent)：\(error.localizedDescription)")
            return false
        }
    }

    func remove(_ item: Item) { remove([item]) }

    func remove(_ targets: [Item]) {
        var removed: Set<Item> = []
        for item in targets where trashIfExists(at: url(for: item)) {
            removed.insert(item)
        }
        guard !removed.isEmpty else { return }
        items.removeAll { removed.contains($0) }
        pendingLock.lock()
        for item in removed { knownNames.remove(item.fileName.lowercased()) }
        pendingLock.unlock()
        persist(); onChange?()
    }

    @discardableResult
    func clearToTrash() -> Bool {
        remove(items)
        return items.isEmpty
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: listKey)
        }
    }

    /// Finder 式原地重命名：清洗檔名、自動遞增避重名、重命名磁碟實體檔並更新持久化清單。
    @discardableResult
    func rename(_ item: Item, to rawNewName: String) -> Item? {
        drainPendingAdded(notifyUI: false)
        guard let idx = items.firstIndex(of: item) else { return nil }
        let cleaned = Self.sanitizeFileName(rawNewName)
        guard !cleaned.isEmpty else { return nil }
        if cleaned == item.displayName { return item }

        let oldURL = url(for: item)
        let finalName = reserveUniqueFileName(desiredRawName: cleaned,
                                              excludingPath: oldURL.path)
        do {
            try commitRename(at: idx, to: finalName)
            let updated = items[idx]
            persist()
            onChange?()
            return updated
        } catch {
            releaseReservedName(finalName)
            NSLog("QuickNote: 重命名檔案失敗 \(item.displayName) -> \(finalName)：\(error.localizedDescription)")
            return nil
        }
    }

    /// App 終止前呼叫：等待背景拷貝完成並立即排空暫存佇列落地，徹底防止孤兒檔
    func waitForPendingIO() {
        ioQueue.sync {}
        if Thread.isMainThread {
            drainPendingAdded(notifyUI: false)
        } else {
            DispatchQueue.main.sync { drainPendingAdded(notifyUI: false) }
        }
    }
}
