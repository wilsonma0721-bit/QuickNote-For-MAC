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
    private let defaults: UserDefaults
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
    /// 背景串行寫盤：大文本不卡主執行緒；退出時 flush() 同步落地
    private let ioQueue = DispatchQueue(label: "QuickNote.noteIO", qos: .utility)

    init(fileURL: URL = NoteStore.defaultURL, defaults: UserDefaults = .standard) {
        self.fileURL = fileURL
        self.defaults = defaults
        // 讀本機檔案；不存在時嘗試搬移舊版 UserDefaults 內容
        if let text = try? String(contentsOf: fileURL, encoding: .utf8) {
            cached = text
        } else if let legacy = defaults.string(forKey: legacyKey) {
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

    var text: String {
        get { cached }
        set {
            guard !newValue.utf8.elementsEqual(cached.utf8) else { return }
            cached = newValue
            let u = fileURL
            let v = newValue
            ioQueue.async {
                do {
                    // 原子寫入：先寫暫存檔再替換，斷電也不會得到半截檔案
                    try v.write(to: u, atomically: true, encoding: .utf8)
                } catch {
                    NSLog("QuickNote: 筆記寫入失敗：\(error.localizedDescription)")
                }
            }
        }
    }

    /// App 終止前呼叫：等待所有排程寫盤完成，退出不丟最後一次輸入
    func flush() {
        ioQueue.sync {}
    }
}
