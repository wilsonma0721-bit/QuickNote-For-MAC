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
        // Tall selections may contain many lines of small text.
        request.minimumTextHeight = 0.005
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

    enum Outcome: Equatable {
        case text(String), cancelled, access, invalidImage, recognitionFailed, noText

        static func captured(_ image: CGImage, language: ResolvedLanguage) -> Outcome {
            do {
                let text = try recognize(image, language: language)
                return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .noText : .text(text)
            } catch { return .recognitionFailed }
        }

        static func missingImage(access: Bool, error: Bool) -> Outcome {
            if !access { return .access }
            return error ? .invalidImage : .cancelled
        }
    }

    private(set) static var busy = false

    static func clipboard(_ completion: @escaping (String) -> Void) {
        guard !busy else { return }
        guard let image = NSImage(pasteboard: .general)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { HistoryDialog.message(L10n.ocrNoClipboard); return }
        busy = true
        let language = L10n.shared.current
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = Outcome.captured(image, language: language)
            DispatchQueue.main.async { finish(outcome, completion) }
        }
    }

    private static func finish(_ outcome: Outcome, _ completion: @escaping (String) -> Void) {
        busy = false
        switch outcome {
        case .cancelled: break
        case .text(let text): completion(text)
        case .noText: HistoryDialog.message(L10n.ocrMissing)
        case .invalidImage: HistoryDialog.message(L10n.ocrImage)
        case .recognitionFailed: HistoryDialog.message(L10n.ocrEngine)
        case .access:
            let alert = NSAlert()
            alert.messageText = L10n.ocrAccess
            alert.informativeText = Bundle.main.bundlePath
            alert.addButton(withTitle: L10n.ocrSettings)
            alert.addButton(withTitle: L10n.ocrClipboard)
            alert.addButton(withTitle: L10n.cancelButton)
            alert.window.level = .floating
            NSApp.activate(ignoringOtherApps: true)
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
                if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                    NSWorkspace.shared.open(url)
                }
            case .alertSecondButtonReturn: clipboard(completion)
            default: break
            }
        }
    }

    static func region(_ completion: @escaping (String) -> Void) {
        guard !busy else { return }
        busy = true
        let language = L10n.shared.current
        // Control changes the system picker's destination to the clipboard.
        // Let the hotkey release before invoking the user-driven picker.
        func start(_ attempts: Int) {
            if attempts > 0 && NSEvent.modifierFlags.contains(.control) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { start(attempts - 1) }
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let result = pickRegion(language: language)
                DispatchQueue.main.async { finish(result, completion) }
            }
        }
        start(20)
    }

    private static func pickRegion(language: ResolvedLanguage) -> Outcome {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = folder.appendingPathComponent("region.png")
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            defer { try? fm.removeItem(at: folder) }
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            task.arguments = ["-i", "-s", "-x", "-t", "png", url.path]
            let errors = Pipe()
            task.standardError = errors
            try task.run()
            let diagnostics = errors.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            // The interactive system picker enforces access itself. A preflight
            // flag alone must never discard a valid image chosen by the user.
            guard fm.fileExists(atPath: url.path) else {
                if task.terminationStatus == 0 && diagnostics.isEmpty { return .cancelled }
                return .missingImage(access: CGPreflightScreenCaptureAccess(),
                                     error: !diagnostics.isEmpty && task.terminationStatus != 0)
            }
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return .invalidImage }
            return .captured(image, language: language)
        } catch { return .invalidImage }
    }
}
