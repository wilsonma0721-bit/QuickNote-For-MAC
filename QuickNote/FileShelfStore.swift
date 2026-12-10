//
//  FileShelfStore.swift
//  QuickNote
//
//  臨時工作區的檔案架：拖入的圖片 / PDF / 任意檔案會複製進
//  App 私有的 Application Support 暫存目錄（原檔不動），
//  清單持久化到 UserDefaults，下次打開保留。
//

import AppKit

final class FileShelfStore {

    static let shared = FileShelfStore()

    struct Item: Codable, Equatable, Hashable {
        let fileName: String    // 暫存目錄內的唯一檔名
        let displayName: String // 原始檔名（顯示用）
        let addedAt: Date
    }

    private(set) var items: [Item] = []

    /// 任何增刪後回呼（UI 刷新）
    var onChange: (() -> Void)?

    private let listKey = "QuickNote.shelfItems"

    let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("QuickNote/Shelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir,
                                                 withIntermediateDirectories: true)
        return dir
    }()

    private init() {
        if let data = UserDefaults.standard.data(forKey: listKey),
           let saved = try? JSONDecoder().decode([Item].self, from: data) {
            // 過濾已不存在的檔案
            items = saved.filter {
                FileManager.default.fileExists(atPath: url(for: $0).path)
            }
        }
    }

    func url(for item: Item) -> URL {
        directory.appendingPathComponent(item.fileName)
    }

    /// 後台串行 IO 隊列：大檔案/資料夾拷貝不凍結主執行緒
    private let ioQueue = DispatchQueue(label: "QuickNote.shelfIO", qos: .userInitiated)

    /// 保護背景拷貝完成但尚未合併回主執行緒 items 的暫存佇列（防退出時遺失成孤兒檔）
    private let pendingLock = NSLock()
    private var pendingAdded: [Item] = []

    /// 將背景拷貝完成的條目合併進 items 並持久化（必須在主執行緒呼叫）
    private func drainPendingAdded(notifyUI: Bool = true) {
        pendingLock.lock()
        let batch = pendingAdded
        pendingAdded.removeAll()
        pendingLock.unlock()
        guard !batch.isEmpty else { return }
        items.append(contentsOf: batch)
        persist()
        if notifyUI { onChange?() }
    }

    /// 收納拖入的檔案：背景複製進暫存目錄（同名自動加序號），完成後回主執行緒更新清單。
    /// 回傳值 = 「已受理的來源數」（拷貝非同步完成；呼叫端僅用作布林判斷）。
    @discardableResult
    func add(urls: [URL]) -> [Item] {
        let dirPath = directory.standardizedFileURL.path
        // 過濾：不存在 / 已位於暫存目錄內（補路徑分隔符，防 ShelfBackup 這類同名前綴誤殺）
        let sources = urls.filter {
            let p = $0.standardizedFileURL.path
            return FileManager.default.fileExists(atPath: p)
                && p != dirPath && !p.hasPrefix(dirPath + "/")
        }
        guard !sources.isEmpty else { return [] }
        let dir = directory
        ioQueue.async { [weak self] in
            var added: [Item] = []
            for src in sources {
                let original = src.lastPathComponent
                var destName = "\(UUID().uuidString.prefix(8))_\(original)"
                while FileManager.default.fileExists(atPath: dir.appendingPathComponent(destName).path) {
                    destName = "\(UUID().uuidString.prefix(8))_\(original)"
                }
                do {
                    try FileManager.default.copyItem(at: src, to: dir.appendingPathComponent(destName))
                    added.append(Item(fileName: destName, displayName: original, addedAt: Date()))
                } catch {
                    NSLog("QuickNote: 收納檔案失敗 \(original)：\(error.localizedDescription)")
                }
            }
            guard !added.isEmpty, let self else { return }
            self.pendingLock.lock()
            self.pendingAdded.append(contentsOf: added)
            self.pendingLock.unlock()
            DispatchQueue.main.async { [weak self] in
                self?.drainPendingAdded(notifyUI: true)
            }
        }
        // 受理即回傳佔位（呼叫端只檢查 isEmpty；真正條目於拷貝完成後上屏）
        return sources.map { Item(fileName: "", displayName: $0.lastPathComponent, addedAt: Date()) }
    }

    /// 直接收納一段資料（剪貼板上的 PDF / 圖片），存成新檔案
    @discardableResult
    func addData(_ data: Data, fileExtension ext: String, displayName: String) -> Item? {
        // 清洗顯示名（/ 與 : 會破壞路徑；控制字符一并去除）；確保副檔名存在
        var name = displayName
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .filter { !$0.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) }
        if !ext.isEmpty, (name as NSString).pathExtension.lowercased() != ext.lowercased() {
            name += ".\(ext)"
        }
        var destName = "\(UUID().uuidString.prefix(8))_\(name)"
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(destName).path) {
            destName = "\(UUID().uuidString.prefix(8))_\(name)"
        }
        let dest = directory.appendingPathComponent(destName)
        do {
            try data.write(to: dest, options: .atomic)
            let item = Item(fileName: destName, displayName: name, addedAt: Date())
            items.append(item)
            persist(); onChange?()
            return item
        } catch {
            NSLog("QuickNote: 寫入剪貼板資料失敗：\(error.localizedDescription)")
            return nil
        }
    }

    /// 從剪貼板收納：檔案 URL 優先；其次 PDF / PNG / TIFF 圖片資料。
    /// ignoringText = false 時，若剪貼板同時有純文字則不搶（讓文字照常貼進編輯器）。
    func addFromPasteboard(_ pb: NSPasteboard = .general, ignoringText: Bool = false) -> Bool {
        // 1. Finder 複製的檔案
        if let urls = pb.readObjects(forClasses: [NSURL.self],
                                     options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            return !add(urls: urls).isEmpty   // 全部被過濾（失效路徑/自目錄）→ 放行按鍵
        }
        // 2. 純文字共存時尊重文字貼上（除非明確要求收納）
        if !ignoringText && pb.string(forType: .string) != nil { return false }

        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd_HHmmss"
        let stamp = fmt.string(from: Date())
        let prefix = L10n.clipboardPrefix

        // 3. PDF 資料（如 Preview 複製頁面）
        if let pdf = pb.data(forType: .pdf) {
            return addData(pdf, fileExtension: "pdf",
                           displayName: "\(prefix)\(stamp).pdf") != nil
        }
        // 4. 圖片資料（截圖、瀏覽器複製圖片）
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
        // 5. 純文字（僅列表焦點明確要求收納時）：落盤成 .txt
        if ignoringText, let text = pb.string(forType: .string), !text.isEmpty,
           let data = text.data(using: .utf8) {
            return addData(data, fileExtension: "txt",
                           displayName: "\(prefix)\(stamp).txt") != nil
        }
        return false
    }

    /// 移入廢紙簍；檔案已不存在（被使用者在 Finder 手動刪除）視為清理成功，
    /// 避免條目永遠殘留成「幽靈檔案」。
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

    /// 移出工作區（暫存副本送入廢紙簍，不影響使用者原始檔案）
    func remove(_ item: Item) {
        remove([item])
    }

    /// 批量移除：逐項嘗試，成功（或已不存在）的條目一併移除；
    /// 全程只執行 1 次 persist + onChange（多選刪除不再 N 次 reload）。
    func remove(_ targets: [Item]) {
        var removed: Set<Item> = []
        for item in targets where trashIfExists(at: url(for: item)) {
            removed.insert(item)
        }
        guard !removed.isEmpty else { return }
        items.removeAll { removed.contains($0) }
        persist(); onChange?()
    }

    /// 一鍵清空工作區：暫存副本移入系統廢紙簍（可救回）。
    /// 成功的條目立即移除；真正失敗（如被佔用）的保留在清單，回傳是否全數成功。
    @discardableResult
    func clearToTrash() -> Bool {
        remove(items)
        return items.isEmpty
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: listKey)
        }
    }

    /// Finder 式原地重命名：清洗檔名、自動遞增避重名、重命名磁碟實體檔並更新持久化清單。
    /// 回傳更新後的 Item；輸入清洗後為空或搬移失敗回傳 nil（呼叫端據此還原舊名）。
    @discardableResult
    func rename(_ item: Item, to rawNewName: String) -> Item? {
        drainPendingAdded(notifyUI: false)
        guard let idx = items.firstIndex(of: item) else { return nil }

        var cleaned = rawNewName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .filter { !$0.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) }
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // 防止建立隱藏檔（.開頭）或無效結尾句點
        while cleaned.first == "." { cleaned.removeFirst() }
        while cleaned.last == "." { cleaned.removeLast() }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        if cleaned == item.displayName { return item }   // 名稱未變更：零磁碟 IO

        let nsCleaned = cleaned as NSString
        let ext = nsCleaned.pathExtension
        let rawStem = nsCleaned.deletingPathExtension
        let stem = rawStem.isEmpty ? cleaned : rawStem

        let oldURL = url(for: item)
        let oldStdPath = oldURL.standardizedFileURL.path.lowercased()

        func hasCollision(_ candidate: String) -> Bool {
            let itemConflict = items.enumerated().contains { offset, existing in
                offset != idx && existing.displayName.caseInsensitiveCompare(candidate) == .orderedSame
            }
            if itemConflict { return true }
            let candidateURL = directory.appendingPathComponent(candidate)
            if candidateURL.standardizedFileURL.path.lowercased() == oldStdPath {
                return false   // 自身檔案（純大小寫調整）不算外部衝突
            }
            return FileManager.default.fileExists(atPath: candidateURL.path)
        }

        var finalName = cleaned
        var counter = 2
        while hasCollision(finalName) {
            finalName = ext.isEmpty ? "\(stem)-\(counter)" : "\(stem)-\(counter).\(ext)"
            counter += 1
        }

        let newURL = directory.appendingPathComponent(finalName)
        do {
            if oldURL.standardizedFileURL.path != newURL.standardizedFileURL.path {
                if oldStdPath == newURL.standardizedFileURL.path.lowercased() {
                    // APFS 不分大小寫卷宗的純大小寫改名：兩階段暫存搬移保證成功
                    let tempURL = directory.appendingPathComponent(".rename_\(UUID().uuidString)")
                    try FileManager.default.moveItem(at: oldURL, to: tempURL)
                    try FileManager.default.moveItem(at: tempURL, to: newURL)
                } else {
                    try FileManager.default.moveItem(at: oldURL, to: newURL)
                }
            }
            let updated = Item(fileName: finalName, displayName: finalName, addedAt: item.addedAt)
            items[idx] = updated
            persist()
            onChange?()
            return updated
        } catch {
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
