import AppKit
import ApplicationServices
import Vision

/// No input monitor, clipboard polling or simulated keystrokes. Only explicit actions
/// read the focused selection or launch the system region picker.
enum TextCapture {
    static func selection(_ completion: @escaping (String?) -> Void) {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else { return }
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        DispatchQueue.global(qos: .userInitiated).async {
            let result = pid.flatMap { selectedText(in: $0) }
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func selectedText(in pid: pid_t) -> String? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.6)
        func read(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
            return value
        }
        guard let value = read(app, kAXFocusedUIElementAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let focus = value as! AXUIElement
        AXUIElementSetMessagingTimeout(focus, 0.6)
        guard read(focus, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
              let text = read(focus, kAXSelectedTextAttribute) as? String, !text.isEmpty else { return nil }
        return text
    }

    static func recognize(_ image: CGImage, language: ResolvedLanguage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let preferred: [String]
        switch language {
        case .zhHant: preferred = ["zh-Hant", "zh-Hans", "en-US"]
        case .ja: preferred = ["ja-JP", "en-US", "zh-Hans"]
        case .ko: preferred = ["ko-KR", "en-US", "zh-Hans"]
        default: preferred = ["zh-Hans", "zh-Hant", "en-US"]
        }
        let available = try request.supportedRecognitionLanguages()
        let supported = preferred.filter { available.contains($0) }
        if !supported.isEmpty { request.recognitionLanguages = supported }
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    private static var busy = false
    static func region(_ completion: @escaping (String) -> Void) {
        guard !busy else { return }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            HistoryDialog.message(L10n.ocrMissing)
            return
        }
        busy = true
        let language = L10n.shared.current
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let url = directory.appendingPathComponent("region.png")
            var result: String?
            defer {
                try? fm.removeItem(at: directory)
                let text = result
                DispatchQueue.main.async {
                    busy = false
                    if let text { completion(text) }
                }
            }
            do {
                try fm.createDirectory(at: directory, withIntermediateDirectories: false,
                                       attributes: [.posixPermissions: 0o700])
                let task = Process()
                task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                task.arguments = ["-i", "-s", "-x", "-t", "png", url.path]
                try task.run()
                task.waitUntilExit()
                // Esc produces no image. Leave the note untouched.
                guard fm.fileExists(atPath: url.path) else { return }
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                    result = ""
                    return
                }
                try? fm.removeItem(at: url)
                result = try recognize(image, language: language)
            } catch { result = "" }
        }
    }
}
