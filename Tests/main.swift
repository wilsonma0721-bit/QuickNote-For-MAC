// swiftc QuickNote/{NoteStore,FileShelfStore,L10n,ExportName,Workspaces}.swift Tests/main.swift -o /tmp/qn-tests && /tmp/qn-tests
import AppKit

let fm = FileManager.default
let id = UUID().uuidString
let root = fm.temporaryDirectory.appendingPathComponent(id)
let shelfDir = root.appendingPathComponent("Shelf")
try fm.createDirectory(at: shelfDir, withIntermediateDirectories: true)
let defaults = UserDefaults(suiteName: id)!
defer {
    defaults.removePersistentDomain(forName: id)
    try? fm.removeItem(at: root)
}

precondition(ExportName.title("# .env") == "env")
precondition(ExportName.title("# . #") == "QuickNote")
precondition(ExportName.title("## 中文/测试:1") == "中文-测试-1")

let file = root.appendingPathComponent("note.md")
let note = NoteStore(fileURL: file, defaults: defaults)
note.text = "é"
note.text = "e\u{301}"
note.flush()
let saved = try Data(contentsOf: file)
precondition(saved == Data("e\u{301}".utf8))

let shelf = FileShelfStore(directory: shelfDir, defaults: defaults)
let source = root.appendingPathComponent("same.txt")
try Data("original".utf8).write(to: source)
for _ in 0..<20 {
    _ = shelf.add(urls: [source])
    precondition(shelf.addData(Data("paste".utf8), fileExtension: "txt", displayName: ". .same") != nil)
}
shelf.waitForPendingIO()
let restored = FileShelfStore(directory: shelfDir, defaults: defaults)
let names = Set(restored.items.map(\.fileName))
precondition(names.count == 40 && names.contains("same-40.txt"))
let contents = try restored.items.map { try String(contentsOf: restored.url(for: $0), encoding: .utf8) }
precondition(contents.filter { $0 == "original" }.count == 20)
precondition(contents.filter { $0 == "paste" }.count == 20)

let board = NSPasteboard.withUniqueName()
defer { board.releaseGlobally() }
board.setString("笔记🙂", forType: .string)
precondition(!restored.addFromPasteboard(board))
precondition(restored.addFromPasteboard(board, ignoringText: true))
let pasted = restored.items.last!
let renamed = restored.rename(pasted, to: "same.txt")!
precondition(renamed.fileName == "same-41.txt")
let upper = restored.rename(renamed, to: "SAME-41.TXT")!
let pastedText = try String(contentsOf: restored.url(for: upper), encoding: .utf8)
precondition(pastedText == "笔记🙂")
board.clearContents()
board.writeObjects([source as NSURL])
precondition(restored.addFromPasteboard(board))
restored.waitForPendingIO()
precondition(restored.items.count == 42)
precondition(restored.add(urls: [restored.url(for: upper)]).isEmpty)
board.clearContents()
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
board.setData(bitmap.tiffRepresentation!, forType: .tiff)
precondition(restored.addFromPasteboard(board))
let image = restored.url(for: restored.items.last!)
precondition(image.pathExtension == "png" && NSImage(contentsOf: image) != nil)

for name in [String(repeating: "a", count: 251),
             String(repeating: "👩‍👩‍👧‍👦", count: 40),
             String(repeating: "字", count: 500)] {
    for suffix in [".txt", "-2.txt"] {
        let item = restored.addData(Data([1]), fileExtension: "txt", displayName: name)!
        precondition(item.fileName.utf8.count <= 255 && item.fileName.hasSuffix(suffix))
    }
}

// Old versions used an opaque filename and a separate display name.
let legacy = FileShelfStore.Item(fileName: "legacy-id", displayName: "旧笔记.txt", addedAt: Date())
try Data([42]).write(to: shelfDir.appendingPathComponent(legacy.fileName))
defaults.set(try JSONEncoder().encode([legacy]), forKey: "QuickNote.shelfItems")
let migrated = FileShelfStore(directory: shelfDir, defaults: defaults)
precondition(migrated.items.first?.fileName == legacy.displayName)
let migratedBytes = try Data(contentsOf: shelfDir.appendingPathComponent(legacy.displayName))
precondition(migratedBytes == Data([42]))
print("Regression tests passed")

let spaces = Workspaces(root: shelfDir, defaults: defaults)
precondition(spaces.current.items.count == 1 && spaces.active == "")
let original = spaces.current.url(for: spaces.current.items[0])
try spaces.create("论文", copying: [original])
let firstID = spaces.active
try spaces.create("论文", copying: [])
precondition(spaces.current.items.isEmpty && spaces.title == "论文 (2)")
spaces.flush()
spaces.select(firstID)
let savedSpace = Workspaces(root: shelfDir, defaults: defaults)
precondition(savedSpace.active == firstID && savedSpace.current.items.count == 1)
let copied = savedSpace.current.url(for: savedSpace.current.items[0])
precondition(copied != original && (try? Data(contentsOf: copied)) == Data([42]))
precondition(savedSpace.current.add(urls:[root]).isEmpty)
let archive = root.appendingPathComponent("bundle.zip")
try NoteArchive.write(note: "中文 test🙂", files: [copied], to: archive)
let extracted = root.appendingPathComponent("unpacked")
let ditto = Process()
ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
ditto.arguments = ["-x", "-k", archive.path, extracted.path]
try ditto.run()
ditto.waitUntilExit()
precondition(ditto.terminationStatus == 0)
let zipContents = extracted.appendingPathComponent("QuickNote")
precondition((try? String(contentsOf: zipContents.appendingPathComponent("Note.md"), encoding: .utf8)) == "中文 test🙂")
let attachment = zipContents.appendingPathComponent("Files").appendingPathComponent(copied.lastPathComponent)
precondition((try? Data(contentsOf: attachment)) == Data([42]))
do {
    try NoteArchive.write(note: "never overwrite", files: [], to: archive)
    preconditionFailure("ZIP overwrote existing file")
} catch {}
print("Independent workspace, ZIP extraction and collision tests passed")
