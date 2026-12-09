//
//  AppUpdater.swift
//  QuickNote
//
//  GitHub Releases 版本管理與自動更新（零第三方依賴，僅 Foundation / AppKit）：
//  ・GET /repos/<OWNER>/<REPO>/releases/latest → tag_name（去 v 前綴）、body、
//    assets 中 .zip 的 browser_download_url
//  ・SemVer 比對 CFBundleShortVersionString；啟動靜默檢查（每天最多自動彈窗一次、
//    支持跳過此版本）；checkForUpdates(manual:) 供選單「檢查更新…」手動觸發
//  ・替換前檢查只讀目錄 / App Translocation → 提示移至「應用程式」＋打開發布頁降級
//  ・URLSession 下載 .zip 到臨時目錄（NSAlert 內嵌進度條）→ /usr/bin/ditto -x -k 解壓
//    → 校驗 BundleIdentifier 與版本號 → FileManager.replaceItemAt 原子替換
//    → /bin/sh 延遲 0.5s open -n 重啟新版 → NSApp.terminate 退出舊進程
//

import AppKit

final class AppUpdater: NSObject {

    static let shared = AppUpdater()

    // ── 發版倉庫配置 ──
    enum Config {
        static let owner = "wilsonma0721-bit"
        static let repo  = "QuickNote-For-MAC"
        static var apiURL: URL? {
            URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest")
        }
        static var releasesPageURL: URL? {
            URL(string: "https://github.com/\(owner)/\(repo)/releases/latest")
        }
        static var isConfigured: Bool {
            !owner.hasPrefix("<") && !repo.hasPrefix("<")
        }
    }

    private enum DefaultsKey {
        static let skippedVersion = "QuickNote.updateSkippedVersion"
        static let lastAutoPromptDay = "QuickNote.updateLastAutoPromptDay"
    }

    struct ReleaseInfo {
        let version: String       // tag 去 v 前綴
        let notes: String         // body 更新日誌
        let zipURL: URL           // .zip asset 下載地址
    }

    private var isChecking = false
    private var downloadTask: URLSessionDownloadTask?
    private var progressAlert: NSAlert?
    private var progressView: NSProgressIndicator?
    private var pendingRelease: ReleaseInfo?

    // MARK: - 版本工具

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    /// SemVer 比對：逐段數值比較（缺段補 0；忽略 -beta 等預發布後綴的建號部分）
    static func isNewer(_ remote: String, than local: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.trimmingCharacters(in: .whitespaces)
                .split(separator: "-").first.map(String.init)?
                .split(separator: ".").map { Int($0) ?? 0 } ?? []
        }
        let r = parts(remote), l = parts(local)
        for i in 0..<max(r.count, l.count) {
            let a = i < r.count ? r[i] : 0
            let b = i < l.count ? l[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    // MARK: - 對外入口

    /// 啟動靜默檢查：未配置倉庫則跳過；每天最多自動彈窗一次；跳過的版本不再打擾
    func checkAtLaunch() {
        guard Config.isConfigured else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.checkForUpdates(manual: false)
        }
    }

    /// manual = true：選單「檢查更新…」；已是最新 / 出錯都彈窗告知
    func checkForUpdates(manual: Bool) {
        guard !isChecking else { return }
        guard Config.isConfigured, let api = Config.apiURL else {
            if manual {
                showAlert(title: "尚未設定更新來源",
                          message: "AppUpdater.Config 中的 OWNER / REPO 仍是佔位符，請先填入 GitHub 倉庫。",
                          style: .informational)
            }
            return
        }
        isChecking = true

        var req = URLRequest(url: api, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isChecking = false
                if let error {
                    if manual {
                        self.showAlert(title: "檢查更新失敗",
                                       message: error.localizedDescription, style: .warning)
                    }
                    return
                }
                guard let data,
                      let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let tag = json["tag_name"] as? String else {
                    if manual {
                        self.showAlert(title: "檢查更新失敗",
                                       message: "GitHub 回應格式無法解析（倉庫可能尚無 Release）。",
                                       style: .warning)
                    }
                    return
                }
                let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                let notes = (json["body"] as? String) ?? ""
                let assets = (json["assets"] as? [[String: Any]]) ?? []
                let zipURL = assets.compactMap { a -> URL? in
                    guard let name = a["name"] as? String, name.hasSuffix(".zip"),
                          let s = a["browser_download_url"] as? String else { return nil }
                    return URL(string: s)
                }.first

                guard Self.isNewer(version, than: Self.currentVersion) else {
                    if manual {
                        self.showAlert(title: "已是最新版本",
                                       message: "目前版本 \(Self.currentVersion)，GitHub 最新為 \(version)。",
                                       style: .informational)
                    }
                    return
                }
                // 靜默模式：跳過版本 / 每日一次限制
                if !manual {
                    let skipped = UserDefaults.standard.string(forKey: DefaultsKey.skippedVersion)
                    if skipped == version { return }
                    let today = Self.dayStamp()
                    let last = UserDefaults.standard.string(forKey: DefaultsKey.lastAutoPromptDay)
                    if last == today { return }
                    UserDefaults.standard.set(today, forKey: DefaultsKey.lastAutoPromptDay)
                }
                guard let zipURL else {
                    if manual {
                        self.showAlert(title: "發現新版本 \(version)",
                                       message: "該 Release 沒有 .zip 附件，請到發布頁下載。",
                                       style: .informational,
                                       extraButton: "打開發布頁",
                                       onExtra: { self.openReleasesPage() })
                    }
                    return
                }
                self.promptUpdate(ReleaseInfo(version: version, notes: notes, zipURL: zipURL),
                                  manual: manual)
            }
        }.resume()
    }

    private static func dayStamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private func openReleasesPage() {
        if let url = Config.releasesPageURL { NSWorkspace.shared.open(url) }
    }

    // MARK: - 更新提示

    private func promptUpdate(_ release: ReleaseInfo, manual: Bool) {
        let alert = NSAlert()
        alert.messageText = "發現新版本 \(release.version)"
        var info = "目前版本：\(Self.currentVersion)\n"
        let trimmedNotes = release.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotes.isEmpty {
            info += "\n更新內容：\n" + String(trimmedNotes.prefix(1200))
        }
        alert.informativeText = info
        alert.alertStyle = .informational
        alert.addButton(withTitle: "立即更新")
        alert.addButton(withTitle: "稍後")
        if !manual { alert.addButton(withTitle: "跳過此版本") }
        NSApp.activate(ignoringOtherApps: true)
        let resp = alert.runModal()
        switch resp {
        case .alertFirstButtonReturn:
            beginUpdate(release)
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(release.version, forKey: DefaultsKey.skippedVersion)
        default:
            break
        }
    }

    // MARK: - 安裝環境安全檢查

    /// 只讀目錄 / App Translocation → 不可自動替換，提示移至 Applications
    private func installationIsWritable() -> Bool {
        let path = Bundle.main.bundleURL.path
        if path.contains("/AppTranslocation/") { return false }
        return FileManager.default.isWritableFile(atPath: path)
            && FileManager.default.isWritableFile(
                atPath: Bundle.main.bundleURL.deletingLastPathComponent().path)
    }

    // MARK: - 下載與替換

    private func beginUpdate(_ release: ReleaseInfo) {
        guard installationIsWritable() else {
            showAlert(title: "無法自動更新",
                      message: "App 目前位於唯讀位置或 macOS 隔離暫存路徑（App Translocation）。\n請先把 QuickNote 拖到「應用程式（Applications）」資料夾後再試。",
                      style: .warning,
                      extraButton: "打開發布頁",
                      onExtra: { self.openReleasesPage() })
            return
        }
        pendingRelease = release

        // 下載進度：NSAlert 內嵌不確定進度條（輕量、無額外視窗管理）
        let alert = NSAlert()
        alert.messageText = "正在下載更新 \(release.version)…"
        alert.informativeText = "下載完成後將自動校驗並替換，App 會短暫重啟。"
        let bar = NSProgressIndicator(frame: NSRect(x: 0, y: 0, width: 260, height: 16))
        bar.isIndeterminate = false
        bar.minValue = 0; bar.maxValue = 1; bar.doubleValue = 0
        alert.accessoryView = bar
        alert.addButton(withTitle: "取消")
        progressAlert = alert
        progressView = bar

        let session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        let task = session.downloadTask(with: release.zipURL)
        downloadTask = task
        task.resume()

        if alert.runModal() == .alertFirstButtonReturn {
            task.cancel()
            cleanupDownload()
        }
    }

    private func cleanupDownload() {
        downloadTask = nil
        progressAlert = nil
        progressView = nil
        pendingRelease = nil
    }

    private func finishDownload(tempURL: URL) {
        guard let release = pendingRelease else { return }
        // 移到可控臨時目錄（URLSession 的 temp 在回呼返回後即刪除）
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickNoteUpdate-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let zip = work.appendingPathComponent("update.zip")
            try FileManager.default.moveItem(at: tempURL, to: zip)

            progressAlert?.messageText = "正在校驗與安裝…"
            progressView?.isIndeterminate = true
            progressView?.startAnimation(nil)

            // /usr/bin/ditto -x -k 解壓（保留 bundle 結構與符號連結）
            let extract = work.appendingPathComponent("extracted")
            try FileManager.default.createDirectory(at: extract, withIntermediateDirectories: true)
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-x", "-k", zip.path, extract.path]
            try ditto.run()
            ditto.waitUntilExit()
            guard ditto.terminationStatus == 0 else {
                throw NSError(domain: "QuickNote.Updater", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "解壓縮失敗（ditto 退出碼 \(ditto.terminationStatus)）"])
            }

            // 定位解壓出的 .app 並校驗身份與版本
            let apps = try FileManager.default.contentsOfDirectory(
                at: extract, includingPropertiesForKeys: nil
            ).filter { $0.pathExtension == "app" }
            guard let newApp = apps.first,
                  let bundle = Bundle(url: newApp),
                  let bid = bundle.infoDictionary?["CFBundleIdentifier"] as? String,
                  bid == Bundle.main.bundleIdentifier,
                  let newVer = bundle.infoDictionary?["CFBundleShortVersionString"] as? String,
                  newVer == release.version else {
                throw NSError(domain: "QuickNote.Updater", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "更新包校驗失敗：Bundle ID 或版本號與預期不符，已中止安裝。"])
            }

            // 原子替換當前 bundle（Swift 簽名回傳替換後的最終 URL）
            let finalURL = try FileManager.default.replaceItemAt(
                Bundle.main.bundleURL, withItemAt: newApp,
                backupItemName: nil, options: [.usingNewMetadataOnly])
                ?? Bundle.main.bundleURL

            // 先退出 beginUpdate 的 runModal 阻塞循環，再關窗；否則模態循環永不返回
            NSApp.abortModal()
            progressAlert?.window.orderOut(nil)
            cleanupDownload()
            try? FileManager.default.removeItem(at: work)

            // 延遲 0.5s 重啟新版（等舊進程完全退出），再終止舊進程
            let relaunch = Process()
            relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
            relaunch.arguments = ["-c", "sleep 0.5; /usr/bin/open -n \"\(finalURL.path)\""]
            try relaunch.run()
            NSApp.terminate(nil)
        } catch {
            // 失敗同樣先 abortModal 退出外層 runModal，否則失敗彈窗關閉後 App 永久卡死
            NSApp.abortModal()
            progressAlert?.window.orderOut(nil)
            cleanupDownload()
            try? FileManager.default.removeItem(at: work)
            showAlert(title: "更新失敗", message: error.localizedDescription,
                      style: .warning,
                      extraButton: "打開發布頁",
                      onExtra: { self.openReleasesPage() })
        }
    }

    // MARK: - 通用彈窗

    private func showAlert(title: String, message: String, style: NSAlert.Style,
                           extraButton: String? = nil, onExtra: (() -> Void)? = nil) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = style
        alert.addButton(withTitle: "好")
        if let extraButton { alert.addButton(withTitle: extraButton) }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn { onExtra?() }
    }
}

// MARK: - 下載進度與完成回呼（delegateQueue = .main，直接操作 UI 安全）

extension AppUpdater: URLSessionDownloadDelegate {

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        progressView?.doubleValue = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        finishDownload(tempURL: location)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        if let error, (error as NSError).code != NSURLErrorCancelled {
            // 先退出進度視窗的 runModal 阻塞循環，再關窗與提示
            NSApp.abortModal()
            progressAlert?.window.orderOut(nil)
            cleanupDownload()
            showAlert(title: "下載更新失敗", message: error.localizedDescription,
                      style: .warning,
                      extraButton: "打開發布頁",
                      onExtra: { self.openReleasesPage() })
        }
    }
}
