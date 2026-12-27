import Foundation
import CoreGraphics

/// Only standalone documents go to TeX. Notes containing examples and inline
/// math stay on the lightweight Markdown/KaTeX path.
enum XeLaTeX {
    static let disabled = "QuickNote.disableXeLaTeX"
    private static let bin = "/Library/TeX/texbin/"
    private static let sandbox = "/usr/bin/sandbox-exec"
    static var installed: Bool {
        [sandbox, bin + "xelatex", bin + "xdvipdfmx"].allSatisfy(FileManager.default.isExecutableFile(atPath:))
    }

    static func isDocument(_ text: String) -> Bool {
        guard text.utf8.count <= 4 * 1024 * 1024, text.contains("\\documentclass") else { return false }
        let prefix = text.prefix(32768).split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}"))) }
            .first { !$0.isEmpty && !$0.hasPrefix("%") }
        guard prefix?.hasPrefix("\\documentclass") == true,
              let start = text.range(of: "\\begin{document}") else { return false }
        return text[start.upperBound...].contains("\\end{document}")
    }

    static func enabled(for text: String) -> Bool {
        !UserDefaults.standard.bool(forKey: disabled) && isDocument(text) && installed
    }

    private static let worker = DispatchQueue(label: "QuickNote.typeset", qos: .userInitiated)
    // Accessed only on the worker queue. Keep a single PDF for toggling and export.
    private static var cached: (source: String, pdf: Data)?
    private static let profile = """
    (version 1)
    (deny default)
    (import "dyld-support.sb")
    (allow file-read-metadata sysctl-read)
    (allow file-read* (subpath "/System/Library") (subpath "/Library/Fonts") (subpath "/Library/TeX") (subpath "/usr/local/texlive") (subpath "/usr/lib") (subpath "/usr/share") (literal "/dev/null") (literal "/dev/urandom") (subpath "/private/var/db/timezone") (literal "/private/etc/localtime"))
    (allow file-write* (literal "/dev/null"))
    (allow process-exec (literal (param "EXE")))
    (allow file-read* file-write* (subpath (param "WORK")))
    """

    private enum Failure: Error { case failed }

    /// Cancellation also stops the running child. Never retry outside the sandbox.
    @discardableResult
    static func render(_ text: String, completion: @escaping (Data?) -> Void) -> Progress {
        let job = Progress(totalUnitCount: 1)
        worker.async {
            guard !job.isCancelled else { return }
            let pdf: Data?
            if let cached, cached.source.utf8.elementsEqual(text.utf8) {
                pdf = cached.pdf
            } else {
                pdf = try? compile(text, job: job)
                if let pdf { cached = (text, pdf) }
            }
            DispatchQueue.main.async {
                if !job.isCancelled { completion(pdf) }
            }
        }
        return job
    }

    private static func compile(_ text: String, job: Progress) throws -> Data {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: folder) }
        guard let canonical = realpath(folder.path, nil) else { throw Failure.failed }
        let pathOnDisk = String(cString: canonical)
        free(canonical)
        try Data(text.utf8).write(to: folder.appendingPathComponent("main.tex"))
        let deadline = DispatchTime.now() + 45
        func run(_ program: String, _ args: [String]) throws {
            guard !job.isCancelled else { throw Failure.failed }
            let path = bin + program
            let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            guard real.hasPrefix("/usr/local/texlive/") else { throw Failure.failed }
            let task = Process()
            task.executableURL = URL(fileURLWithPath: sandbox)
            task.arguments = ["-D", "WORK=" + pathOnDisk, "-D", "EXE=" + real, "-p", profile, path] + args
            task.currentDirectoryURL = folder
            task.environment = ["HOME": pathOnDisk, "TMPDIR": pathOnDisk, "LANG": "en_US.UTF-8",
                                "PATH": bin + ":/usr/bin:/bin", "openin_any": "p", "openout_any": "p"]
            task.standardInput = FileHandle.nullDevice
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            let done = DispatchSemaphore(value: 0)
            task.terminationHandler = { _ in done.signal() }
            try task.run()
            while done.wait(timeout: .now() + 0.12) == .timedOut {
                let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
                let bytes = files?.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) } ?? 0
                if job.isCancelled || DispatchTime.now() > deadline || bytes > 100 * 1024 * 1024 {
                    if task.isRunning { task.terminate() }
                    if done.wait(timeout: .now() + 0.5) == .timedOut && task.isRunning {
                        kill(task.processIdentifier, SIGKILL)
                    }
                    task.waitUntilExit()
                    throw Failure.failed
                }
            }
            guard task.terminationStatus == 0 else { throw Failure.failed }
        }

        // Separate passes avoid invoking a shell for the PDF driver. Re-run only
        // when references or the table of contents need another pass.
        for pass in 0..<3 {
            try run("xelatex", ["-no-pdf", "-no-shell-escape", "-no-parse-first-line",
                                "-interaction=nonstopmode", "-halt-on-error", "main.tex"])
            let log = (try? String(contentsOf: folder.appendingPathComponent("main.log"), encoding: .utf8)) ?? ""
            if !log.contains("Rerun") && !log.contains("undefined references")
                && !(pass == 0 && fm.fileExists(atPath: folder.appendingPathComponent("main.toc").path)) { break }
        }
        try run("xdvipdfmx", ["-q", "-o", "main.pdf", "main.xdv"])
        let data = try Data(contentsOf: folder.appendingPathComponent("main.pdf"))
        guard let provider = CGDataProvider(data: data as CFData),
              let pdf = CGPDFDocument(provider), pdf.numberOfPages > 0 else { throw Failure.failed }
        return data
    }
}
