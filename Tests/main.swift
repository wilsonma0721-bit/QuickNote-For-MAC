// swiftc QuickNote/{NoteStore,FileShelfStore,L10n,ExportName}.swift Tests/main.swift -o /tmp/qn-tests && /tmp/qn-tests
import Foundation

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
print("Regression tests passed")
