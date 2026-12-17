import AppKit

func checkUpdater(zip: URL, version: String) throws {
    let hash = String(repeating: "a", count: 64)
    let url = "https://github.com/wilsonma0721-bit/QuickNote-For-MAC/releases/download/v1.5.2/QuickNote-v1.5.2.zip"
    let json = """
    {"tag_name":"v1.5.2","assets":[{"name":"latest.json"},{"name":"QuickNote-v1.5.2.zip",
     "browser_download_url":"\(url)","size":42,"digest":"sha256:\(hash)"}]}
    """
    let valid = AppUpdater.parseRelease(Data(json.utf8))
    check(valid?.zipURL.absoluteString == url && valid?.version == "1.5.2" && valid?.zipHash == hash, "release parser")
    for bad in [json.replacingOccurrences(of: "github.com", with: "other.invalid"),
                json.replacingOccurrences(of: hash, with: "1234"),
                json.replacingOccurrences(of: "tag_name", with: "draft\":true,\"tag_name"),
                json.replacingOccurrences(of: "v1.5.2", with: "v1.5.2-beta")] {
        check(AppUpdater.parseRelease(Data(bad.utf8)) == nil, "invalid update ignored")
    }
    let domain = UUID().uuidString
    let preferences = UserDefaults(suiteName: domain)!
    defer { preferences.removePersistentDomain(forName: domain) }
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [MockFeed.self]
    let session = URLSession(configuration: config)
    let feeds = [URL(string:"https://test.invalid/failed")!, URL(string:"https://test.invalid/valid")!]
    MockFeed.fixture = Data(json.utf8)
    var fetched: String?
    AppUpdater.fetch(feeds[...], session:session) { result in
        DispatchQueue.main.async { fetched = (try? result.get().version) ?? "" }
    }
    spin { fetched != nil }
    check(fetched == "1.5.2", "fallback feed after failed request")
    session.invalidateAndCancel()
    let now = Date()
    check(AppUpdater.shouldPrompt("1.5.1", defaults: preferences, now: now), "first notice")
    check(!AppUpdater.shouldPrompt("1.5.1", defaults: preferences, now: now), "suppress duplicate")
    check(AppUpdater.shouldPrompt("1.5.2", defaults: preferences, now: now), "new version on same day")
    preferences.set("1.5.2", forKey: "QuickNote.updateSkippedVersion")
    check(!AppUpdater.shouldPrompt("1.5.2", defaults: preferences, now: now.addingTimeInterval(172800)), "skipped version")
    let fm = FileManager.default
    let manifest = zip.deletingLastPathComponent().appendingPathComponent("latest.json")
    if fm.fileExists(atPath: manifest.path) {
        let data = try Data(contentsOf: manifest)
        let parsed = AppUpdater.parseRelease(data)
        check(parsed?.version == version && parsed?.zipURL.lastPathComponent == zip.lastPathComponent, "published manifest")
        let digest = parsed?.zipHash ?? ""
        check(try AppUpdater.matchesDigest(zip, digest), "ZIP SHA-256")
        let damaged = root.appendingPathComponent("corrupt.zip")
        try Data([0, 1]).write(to: damaged)
        check(try !AppUpdater.matchesDigest(damaged, digest), "reject corrupt ZIP")
    }
    let work = root.appendingPathComponent(UUID().uuidString)
    let app = try AppUpdater.extractAndValidate(zip: zip, work: work, version: version, bundleID: "local.quicknote.QuickNote")
    let target = root.appendingPathComponent("QuickNote 便签 666.app")
    try fm.createDirectory(at: target, withIntermediateDirectories: true)
    let preserved = target.appendingPathComponent("old")
    try Data("test".utf8).write(to: preserved)
    let invalid = root.appendingPathComponent("invalid.app")
    try fm.createDirectory(at: invalid, withIntermediateDirectories: true)
    do {
        _ = try AppUpdater.install(invalid, at:target)
        check(false, "reject unsigned app")
    } catch { check(fm.fileExists(atPath: preserved.path), "failed install preserves old bundle") }
    let installed = try AppUpdater.install(app, at: target)
    let info = installed.appendingPathComponent("Contents/Info.plist")
    check(installed.path == target.path && fm.fileExists(atPath: info.path) && !fm.fileExists(atPath:preserved.path), "update keeps custom installation path")
    check(Bundle(url: installed)?.infoDictionary?["CFBundleShortVersionString"] as? String == version, "installed version")
}

private final class MockFeed: URLProtocol {
    static var fixture = Data()
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "test.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let code = url.lastPathComponent == "valid" ? 200 : 503
        let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.fixture)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
