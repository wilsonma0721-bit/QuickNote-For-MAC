//
//  AppUpdater.swift
//  QuickNote
//
//  GitHub Releases 版本管理與自動更新（零第三方依賴，僅 Foundation / AppKit）：
//  ・GET /repos/<OWNER>/<REPO>/releases/latest → tag_name（去 v 前綴）、body、
//    assets 中 .zip 的 browser_download_url
//  ・SemVer 比對 CFBundleShortVersionString；啟動、喚醒與定期檢查（同一版本每天最多自動彈窗一次、
//    支持跳過此版本）；checkForUpdates(manual:) 供選單「檢查更新…」手動觸發
//  ・替換前檢查只讀目錄 / App Translocation → 提示移至「應用程式」＋打開發布頁降級
//  ・URLSession 非模態下載進度視窗（大小 / 速度 / 停滯 watchdog）→ 背景 ditto 解壓
//    → 校驗 HTTP、檔案大小、BundleIdentifier 與版本號 → 原子替換
//    → /bin/sh 等待舊 PID 完全退出後 open -n 重啟新版
//

import AppKit
import CryptoKit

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
        let version: String
        let notes: String
        let zipURL: URL
        var zipSize: Int64? = nil
        var zipHash: String? = nil
    }

    /// 純數據狀態，與視窗分離，方便隔離測試未知大小、速度及停滯情況。
    struct DownloadProgressState {
        var bytesWritten: Int64 = 0
        var expectedBytes: Int64 = 0
        var startedAt: TimeInterval = 0
        var lastDataAt: TimeInterval = 0

        var fraction: Double? {
            guard expectedBytes > 0 else { return nil }
            return min(1, max(0, Double(bytesWritten) / Double(expectedBytes)))
        }

        mutating func record(total: Int64, expected: Int64, now: TimeInterval) {
            if total > bytesWritten { lastDataAt = now }
            bytesWritten = max(bytesWritten, total)
            if expected > 0 { expectedBytes = expected }
        }

        func speed(at now: TimeInterval) -> Double {
            Double(bytesWritten) / max(1, now - startedAt)
        }

        func idleSeconds(at now: TimeInterval) -> TimeInterval {
            max(0, now - lastDataAt)
        }
    }

    private var isChecking = false
    private var downloadTask: URLSessionDownloadTask?
    private var downloadSession: URLSession?
    private var progressAlert: NSAlert?
    private var progressView: NSProgressIndicator?
    private var progressLabel: NSTextField?
    private var progressTimer: Timer?
    private var progressState = DownloadProgressState()
    private var isInstalling = false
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

    // MARK: - Availability

    private var checkTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var wantsManualResult = false
    private var presenting = false
    private var lastCheck: Date?
    static let checkInterval: TimeInterval = 120

    func checkAtLaunch() {
        guard Config.isConfigured, checkTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            self?.checkForUpdates(manual: false)
        }
        timer.tolerance = 10
        checkTimer = timer
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.scheduleCheck() }
        scheduleCheck()
    }

    private func scheduleCheck() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.checkForUpdates(manual: false)
        }
    }

    deinit {
        checkTimer?.invalidate()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }

    // Both the small release asset and the GitHub API use the same fields.
    static func parseRelease(_ data: Data) -> ReleaseInfo? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String:Any],
              json["draft"] as? Bool != true, json["prerelease"] as? Bool != true,
              let tag = json["tag_name"] as? String,
              tag.range(of: #"^v[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil,
              let assets = json["assets"] as? [[String:Any]] else { return nil }
        let name = "QuickNote-\(tag).zip"
        let path = "https://github.com/\(Config.owner)/\(Config.repo)/releases/download/\(tag)/\(name)"
        guard let asset = assets.first(where: { $0["name"] as? String == name }),
              asset["browser_download_url"] as? String == path, let url = URL(string: path),
              let size = (asset["size"] as? NSNumber)?.int64Value, size > 0,
              let digest = asset["digest"] as? String,
              digest.range(of: #"^sha256:[a-f0-9]{64}$"#, options: .regularExpression) != nil else { return nil }
        return ReleaseInfo(version: String(tag.dropFirst()), notes: json["body"] as? String ?? "",
                           zipURL: url, zipSize: size, zipHash: String(digest.dropFirst(7)))
    }

    static func fetch(_ urls: ArraySlice<URL>, session: URLSession = .shared,
                      completion: @escaping (Result<ReleaseInfo, Error>) -> Void) {
        guard let url = urls.first else { completion(.failure(URLError(.badURL))); return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("QuickNote/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        session.dataTask(with: request) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode
            if status == 200, let data, let release = parseRelease(data) {
                completion(.success(release))
            } else if urls.count > 1 {
                fetch(urls.dropFirst(), session: session, completion: completion)
            } else {
                completion(.failure(error ?? URLError(status == 200 ? .cannotParseResponse : .badServerResponse)))
            }
        }.resume()
    }

    func checkForUpdates(manual: Bool) {
        guard !presenting, pendingRelease == nil else { return }
        if isChecking {
            wantsManualResult = wantsManualResult || manual
            return
        }
        if !manual, let lastCheck, abs(lastCheck.timeIntervalSinceNow) < 20 { return }
        guard let api = Config.apiURL,
              let manifest = Config.releasesPageURL?.appendingPathComponent("download/latest.json") else { return }
        isChecking = true
        lastCheck = Date()
        wantsManualResult = manual
        let sources = manual ? [api, manifest] : [manifest, api]
        Self.fetch(sources[...]) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isChecking = false
                let notify = self.wantsManualResult
                self.wantsManualResult = false
                self.presenting = true
                defer { self.presenting = false }
                switch result {
                case .failure(let error):
                    if notify {
                        self.showAlert(title: L10n.updaterCheckFailedTitle, message: error.localizedDescription,
                                       style: .warning, extraButton: L10n.updaterOpenReleasePage,
                                       onExtra: { self.openReleasesPage() })
                    }
                case .success(let release):
                    guard Self.isNewer(release.version, than: Self.currentVersion) else {
                        if notify {
                            self.showAlert(title: L10n.updaterAlreadyLatestTitle,
                                           message: L10n.updaterAlreadyLatestMessage(current: Self.currentVersion,
                                                                                   remote: release.version),
                                           style: .informational)
                        }
                        return
                    }
                    if !notify {
                        guard NSApp.modalWindow == nil, !TextCapture.busy,
                              Self.shouldPrompt(release.version, defaults: .standard, now: Date()) else { return }
                    }
                    self.promptUpdate(release, manual: notify)
                }
            }
        }
    }

    static func shouldPrompt(_ version: String, defaults: UserDefaults, now: Date) -> Bool {
        guard defaults.string(forKey: DefaultsKey.skippedVersion) != version else { return false }
        let stamp = version + "/" + String(Int(Calendar.current.startOfDay(for: now).timeIntervalSince1970))
        guard defaults.string(forKey: DefaultsKey.lastAutoPromptDay) != stamp else { return false }
        defaults.set(stamp, forKey: DefaultsKey.lastAutoPromptDay)
        return true
    }

    private func openReleasesPage() {
        if let url = Config.releasesPageURL { NSWorkspace.shared.open(url) }
    }

    // MARK: - 更新提示

    private func promptUpdate(_ release: ReleaseInfo, manual: Bool) {
        let alert = NSAlert()
        alert.messageText = L10n.updaterNewVersionTitle(release.version)
        var info = L10n.updaterCurrentVersion(Self.currentVersion)
        let trimmedNotes = release.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotes.isEmpty {
            info += L10n.updaterReleaseNotes + String(trimmedNotes.prefix(1200))
        }
        alert.informativeText = info
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.updaterUpdateNow)
        alert.addButton(withTitle: L10n.updaterLater)
        if !manual { alert.addButton(withTitle: L10n.updaterSkipVersion) }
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

    // internal 供隔離回歸測試啟動下載；不啟動 AppDelegate 或讀寫筆記。
    func beginUpdate(_ release: ReleaseInfo) {
        guard installationIsWritable() else {
            showAlert(title: L10n.updaterCannotUpdateTitle,
                      message: L10n.updaterCannotUpdateMessage,
                      style: .warning,
                      extraButton: L10n.updaterOpenReleasePage,
                      onExtra: { self.openReleasesPage() })
            return
        }
        guard pendingRelease == nil else { return }
        pendingRelease = release
        isInstalling = false
        let now = ProcessInfo.processInfo.systemUptime
        progressState = DownloadProgressState(expectedBytes: max(0, release.zipSize ?? 0),
                                              startedAt: now, lastDataAt: now)

        // 非模態視窗：runModal + main delegateQueue 可能餓死下載回呼。
        let alert = NSAlert()
        alert.messageText = L10n.updaterDownloadingTitle(release.version)
        alert.informativeText = L10n.updaterDownloadingMessage
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 76))
        let bar = NSProgressIndicator(frame: NSRect(x: 0, y: 56, width: 340, height: 16))
        bar.isIndeterminate = true
        bar.minValue = 0; bar.maxValue = 1; bar.doubleValue = 0
        bar.startAnimation(nil)
        let label = NSTextField(wrappingLabelWithString: L10n.updaterConnecting)
        label.frame = NSRect(x: 0, y: 0, width: 340, height: 48)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        container.addSubview(bar)
        container.addSubview(label)
        alert.accessoryView = container
        let cancel = alert.addButton(withTitle: L10n.cancelButton)
        cancel.target = self
        cancel.action = #selector(cancelDownload(_:))
        progressAlert = alert
        progressView = bar
        progressLabel = label
        alert.window.delegate = self
        NSApp.activate(ignoringOtherApps: true)
        alert.window.makeKeyAndOrderFront(nil)

        let configuration = Self.downloadConfiguration()
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
        downloadSession = session
        var request = URLRequest(url: release.zipURL)
        request.setValue("QuickNote/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: request)
        downloadTask = task
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.refreshProgress()
        }
        progressTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        task.resume()
    }

    static func downloadConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 180
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return configuration // 尊重系統代理；不改動全局 VPN / 網絡設定。
    }

    @objc private func cancelDownload(_ sender: Any?) {
        guard !isInstalling else { return }
        cleanupDownload()
    }

    private func refreshProgress() {
        guard pendingRelease != nil, !isInstalling else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let idle = progressState.idleSeconds(at: now)
        // 獨立 UI watchdog：DNS / 代理建立連線也不會永久停在 0%。
        if idle >= 30 || now - progressState.startedAt >= 180 {
            failDownload(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut,
                                 userInfo: [NSLocalizedDescriptionKey: L10n.updaterTimeout]))
            return
        }
        if progressState.bytesWritten == 0 {
            progressView?.isIndeterminate = true
            progressView?.startAnimation(nil)
            progressLabel?.stringValue = L10n.updaterConnecting
        } else {
            if let fraction = progressState.fraction {
                progressView?.stopAnimation(nil)
                progressView?.isIndeterminate = false
                progressView?.doubleValue = fraction
            } else {
                progressView?.isIndeterminate = true
                progressView?.startAnimation(nil)
            }
            let written = ByteCountFormatter.string(fromByteCount: progressState.bytesWritten, countStyle: .file)
            let speed = ByteCountFormatter.string(fromByteCount: Int64(progressState.speed(at: now)), countStyle: .file)
            if let fraction = progressState.fraction {
                let expected = ByteCountFormatter.string(fromByteCount: progressState.expectedBytes, countStyle: .file)
                progressLabel?.stringValue = L10n.updaterProgressKnown(written: written, total: expected,
                                                                      percent: Int(fraction * 100), speed: speed)
            } else {
                progressLabel?.stringValue = L10n.updaterProgressUnknown(written: written, speed: speed)
            }
        }
        if idle >= 10 {
            progressLabel?.stringValue += "\n" + L10n.updaterStalled
        }
    }

    private func cleanupDownload() {
        progressTimer?.invalidate()
        progressTimer = nil
        progressView?.stopAnimation(nil)
        progressAlert?.window.delegate = nil
        progressAlert?.window.orderOut(nil)
        let session = downloadSession
        // 清空身份後再取消，避免舊下載的取消/完成回呼關掉下一個視窗。
        downloadSession = nil
        downloadTask = nil
        progressAlert = nil
        progressView = nil
        progressLabel = nil
        pendingRelease = nil
        isInstalling = false
        session?.invalidateAndCancel()
    }

    private func failDownload(_ error: Error) {
        cleanupDownload()
        showAlert(title: L10n.updaterDownloadFailedTitle, message: error.localizedDescription,
                  style: .warning, extraButton: L10n.updaterOpenReleasePage,
                  onExtra: { self.openReleasesPage() })
    }

    private func finishDownload(tempURL: URL) {
        guard let release = pendingRelease, !isInstalling else { return }
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickNoteUpdate-\(UUID().uuidString)")
        let zip = work.appendingPathComponent("update.zip")
        do {
            // URLSession 回呼返回前必須保存臨時檔案。
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: tempURL, to: zip)
            if let expected = release.zipSize, expected > 0 {
                let actual = (try FileManager.default.attributesOfItem(atPath: zip.path)[.size] as? NSNumber)?.int64Value
                guard actual == expected else {
                    throw NSError(domain: "QuickNote.Updater", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: L10n.updaterValidationFailed])
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: work)
            failDownload(error)
            return
        }

        isInstalling = true
        progressTimer?.invalidate()
        progressTimer = nil
        progressAlert?.buttons.first?.isEnabled = false
        progressAlert?.messageText = L10n.updaterVerifyingTitle
        progressLabel?.stringValue = L10n.updaterVerifyingMessage
        progressView?.isIndeterminate = true
        progressView?.startAnimation(nil)
        let target = Bundle.main.bundleURL
        let identifier = Bundle.main.bundleIdentifier ?? ""
        // 解壓 / 驗證 / 替換放到工作佇列，AppKit 動畫及事件仍正常運作。
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Result<URL, Error> = Result {
                guard let hash = release.zipHash, try Self.matchesDigest(zip, hash) else {
                    throw NSError(domain: "QuickNote.Updater", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: L10n.updaterValidationFailed])
                }
                let newApp = try Self.extractAndValidate(zip: zip, work: work,
                                                        version: release.version, bundleID: identifier)
                return try Self.install(newApp, at: target)
            }
            try? FileManager.default.removeItem(at: work)
            DispatchQueue.main.async {
                self.cleanupDownload()
                switch result {
                case .success(let finalURL):
                    do {
                        // 等舊 PID 退出再啟動，避免單實例保護拒絕新版；路徑以參數傳入，無 shell 注入。
                        let relaunch = Process()
                        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
                        relaunch.arguments = ["-c",
                            "i=0; while /bin/kill -0 \"$1\" 2>/dev/null; do i=$((i+1)); [ \"$i\" -ge 1200 ] && exit 1; /bin/sleep 0.1; done; exec /usr/bin/open -n \"$2\"",
                            "quicknote-relaunch", String(ProcessInfo.processInfo.processIdentifier), finalURL.path]
                        try relaunch.run()
                        NSApp.terminate(nil)
                    } catch {
                        self.showInstallationFailure(error)
                    }
                case .failure(let error):
                    self.showInstallationFailure(error)
                }
            }
        }
    }

    static func matchesDigest(_ zip: URL, _ digest: String) throws -> Bool {
        let file = try FileHandle(forReadingFrom: zip)
        defer { try? file.close() }
        var sha = SHA256()
        while let chunk = try file.read(upToCount: 256 * 1024), !chunk.isEmpty { sha.update(data: chunk) }
        return sha.finalize().map { String(format: "%02x", $0) }.joined() == digest
    }

    static func install(_ app: URL, at target: URL) throws -> URL {
        let fm = FileManager.default
        // Stage beside the installation, including when the system temp folder
        // is on a different volume. Swap the complete bundles in one operation.
        let folder = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                appropriateFor: target, create: true)
        defer { try? fm.removeItem(at: folder) }
        let staged = folder.appendingPathComponent(target.lastPathComponent)
        try fm.copyItem(at: app, to: staged)
        let verify = Process()
        verify.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        verify.arguments = ["--verify", "--strict", staged.path]
        try verify.run()
        verify.waitUntilExit()
        guard verify.terminationStatus == 0 else {
            throw NSError(domain: "QuickNote.Updater", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: L10n.updaterValidationFailed])
        }
        guard renamex_np(staged.path, target.path, UInt32(RENAME_SWAP)) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return target
    }

    /// 只解壓到私有 work 目錄並驗證，隔離測試不會替換真正的應用程式。
    static func extractAndValidate(zip: URL, work: URL, version: String, bundleID: String) throws -> URL {
        let extract = work.appendingPathComponent("extracted")
        try FileManager.default.createDirectory(at: extract, withIntermediateDirectories: true)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, extract.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else {
            throw NSError(domain: "QuickNote.Updater", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: L10n.updaterUnzipFailed(code: ditto.terminationStatus)])
        }
        let apps = try FileManager.default.contentsOfDirectory(at: extract, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "app" }
        guard apps.count == 1, let newApp = apps.first,
              let bundle = Bundle(url: newApp),
              bundle.bundleIdentifier == bundleID,
              bundle.infoDictionary?["CFBundleShortVersionString"] as? String == version,
              let executable = bundle.executableURL,
              FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw NSError(domain: "QuickNote.Updater", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: L10n.updaterValidationFailed])
        }
        return newApp
    }

    private func showInstallationFailure(_ error: Error) {
        showAlert(title: L10n.updaterUpdateFailedTitle, message: error.localizedDescription,
                  style: .warning, extraButton: L10n.updaterOpenReleasePage,
                  onExtra: { self.openReleasesPage() })
    }

    // MARK: - 通用彈窗

    private func showAlert(title: String, message: String, style: NSAlert.Style,
                           extraButton: String? = nil, onExtra: (() -> Void)? = nil) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = style
        alert.addButton(withTitle: L10n.ok)
        if let extraButton { alert.addButton(withTitle: extraButton) }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn { onExtra?() }
    }
}

// MARK: - 非模態下載回呼（delegateQueue = .main；拒絕已取消的舊 session/task）

extension AppUpdater: URLSessionDownloadDelegate, NSWindowDelegate {

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === progressAlert?.window else { return true }
        if !isInstalling { cancelDownload(nil) }
        return false
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard session === downloadSession, downloadTask === self.downloadTask, !isInstalling else { return }
        progressState.record(total: totalBytesWritten, expected: totalBytesExpectedToWrite,
                             now: ProcessInfo.processInfo.systemUptime)
        refreshProgress()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard session === downloadSession, downloadTask === self.downloadTask else { return }
        guard let http = downloadTask.response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
            failDownload(NSError(domain: "QuickNote.Updater.HTTP", code: code,
                                 userInfo: [NSLocalizedDescriptionKey: L10n.updaterHTTPError(code)]))
            return
        }
        finishDownload(tempURL: location)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        guard session === downloadSession, task === downloadTask else { return }
        if let error {
            if (error as NSError).code == NSURLErrorCancelled {
                cleanupDownload()
            } else {
                failDownload(error)
            }
        }
    }
}
