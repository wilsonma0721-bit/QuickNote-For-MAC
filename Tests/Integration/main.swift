import AppKit
import PDFKit
import WebKit
let home = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"]!
for directory in [FileManager.SearchPathDirectory.applicationSupportDirectory, .downloadsDirectory] {
    let folder = FileManager.default.urls(for: directory, in: .userDomainMask)[0]
    precondition(folder.path.hasPrefix(home + "/"))
}
func screenshot(_ view: NSView, _ name: String) {
    guard let path = ProcessInfo.processInfo.environment["QUICKNOTE_TEST_SNAPSHOTS"] else { return }
    view.layoutSubtreeIfNeeded()
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
    view.cacheDisplay(in: view.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
var failures = 0
func check(_ ok: Bool, _ label: String) {
    if !ok { print("FAIL", label); failures += 1; return }
    print("PASS", label)
    fflush(stdout)
}
func spin(_ until: ()->Bool) {
    let end = Date().addingTimeInterval(40)
    while !until() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
}
if CommandLine.arguments.count > 1 {
    let zip = URL(fileURLWithPath: CommandLine.arguments[1])
    let expected = ProcessInfo.processInfo.environment["QUICKNOTE_TEST_VERSION"]!
    try checkUpdater(zip: zip, version: expected)
    for v in [expected, "0.0.0"] {
        let result = try? AppUpdater.extractAndValidate(zip: zip, work: root.appendingPathComponent(UUID().uuidString), version: v, bundleID: "local.quicknote.QuickNote")
        check((result != nil) == (v == expected),"package "+v)
    }

}
check(AppUpdater.isNewer("1.4.0",than:"1.3.2") && !AppUpdater.isNewer("1.4.0",than:"1.4.10") && !AppUpdater.isNewer("1.3",than:"1.3.0"),"versions")
let panel = FloatingPanel(contentRect: NSRect(x:100,y:100,width:510,height:520))
let sample = "# .QA-Test\n中文🙂 Hello hello $x^2$"
let domain = UUID().uuidString
let preferences = UserDefaults(suiteName: domain)!
defer { preferences.removePersistentDomain(forName: domain) }
let library = NoteLibrary(primary: .shared, defaults: preferences)
library.current.text = sample
let view = NoteContentView(library: library)
panel.contentView = view
panel.makeKeyAndOrderFront(nil)
panel.makeFirstResponder(view.editor)
func key(_ combo:HotKeyCombo) {
    let e = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:combo.cocoaModifiers,timestamp:0,windowNumber:panel.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:UInt16(combo.keyCode))!
    check(panel.performKeyEquivalent(with:e),"key "+String(combo.keyCode))
}
view.editor.insertText("!",replacementRange:NSRange(location:0,length:0))
view.editor.undoManager?.undo()
check(view.editor.string == sample,"undo")
view.editor.undoManager?.redo()
check(view.editor.string == "!"+sample,"redo")
view.editor.undoManager?.undo()
view.editor.setSelectedRange((sample as NSString).range(of:"Hello"))
key(.loadFind())
view.checkFind()
key(.loadExportMD())
key(.loadExportMD())
for f in ["QA-Test.md","QA-Test-2.md"] {check((try? String(contentsOfFile:f,encoding:.utf8)) == sample,f)}
key(.loadToggleLatex())
func web(_ v:NSView)->WKWebView? { if let w = v as? WKWebView { return w }; return v.subviews.compactMap(web).first }
var ready = false
spin {
    web(view)?.evaluateJavaScript("document.body.innerText.includes('Hello')") { value,_ in ready = value as? Bool == true }
    return ready
}
check(ready,"preview")
key(.loadToggleLatex())
check(view.editor.string == sample && !view.editor.isHiddenOrHasHiddenAncestor,"source")
key(.loadExportPDF())
spin { FileManager.default.fileExists(atPath:"QA-Test.pdf") }
let pdf = PDFDocument(url:root.appendingPathComponent("QA-Test.pdf"))
check(pdf?.string?.contains("Hello") == true,"PDF")
var finished = false
PDFExporter.export(markdown:"\\documentclass{article}\n\\begin{document}\n\\section{Testing}\n"+String(repeating:"Test $x^2$\n\n",count:100)+"\\end{document}",to:root.appendingPathComponent("long.pdf")) { result in
    if case .success(let url) = result { check((PDFDocument(url:url)?.pageCount ?? 0)>1,"multipage latex") } else { check(false, "multipage latex") }
    finished = true
}
spin { finished }
check(finished,"completion")
panel.orderOut(nil)
let board = NSPasteboard.withUniqueName()
let path = root.appendingPathComponent("测试 file.txt")
try Data([1]).write(to: path)
board.writeObjects([path as NSURL])
view.testDrop(board, source: path)
board.releaseGlobally()
panel.makeKeyAndOrderFront(nil)
view.testEmptyExports()
view.testOpacity()
view.testHistoryUI()
panel.makeKeyAndOrderFront(nil)
view.testTabs()
view.checkTools()
view.checkLongDocuments()
let large = NoteStore(fileURL: root.appendingPathComponent("big.md"))
large.text = String(repeating:"x 🙂 中文\n",count:100000)
let big = NoteContentView(library: NoteLibrary(primary:large, defaults:UserDefaults(suiteName: UUID().uuidString)!))
panel.contentView = big
big.dense()
panel.contentView = view
panel.makeKeyAndOrderFront(nil)
let old = panel.frame
panel.toggleFill()
print(panel.frame, panel.screen!.visibleFrame)
check(panel.frame == panel.screen!.visibleFrame,"fill")

view.checkShelf()
panel.toggleFill()
check(panel.frame == old,"restore size")
panel.setFrame(NSRect(x:0,y:0,width:280,height:320),display:true)
view.checkShelf()
panel.orderOut(nil)

// OCR only examines this synthetic image, never the screen.
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 170,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
NSColor.white.setFill()
NSRect(x: 0, y: 0, width: 900, height: 170).fill()
("QuickNote 2026 中文测试" as NSString).draw(at: NSPoint(x: 40, y: 50),
    withAttributes: [.font: NSFont.systemFont(ofSize: 56), .foregroundColor: NSColor.black])
NSGraphicsContext.restoreGraphicsState()
check(TextCapture.Outcome.missingImage(access: true, error: false) == .cancelled, "picker cancelled")
check(TextCapture.Outcome.missingImage(access: true, error: true) == .invalidImage, "capture failure distinct from permission")
check(TextCapture.Outcome.missingImage(access: false, error: true) == .access, "access guidance")
let plain = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 400,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: plain)
NSColor.white.setFill()
NSRect(x: 0, y: 0, width: 900, height: 400).fill()
NSGraphicsContext.restoreGraphicsState()
check(TextCapture.Outcome.captured(plain.cgImage!, language: .zhHans) == .noText, "blank image never claims missing permission")
let output = try TextCapture.recognize(bitmap.cgImage!, language: .zhHans)
print("Vision", output)
check(output.contains("2026") && output.contains("中文"), "OCR")
let store = NoteStore(fileURL: root.appendingPathComponent("stress.md"))
let data = String(repeating: "中文🙂abcdefghij", count: 524288)
store.text = data
store.flush()
let bytes = try Data(contentsOf: store.fileURL)
check(bytes == Data(data.utf8), "10 MiB")
for i in 0..<2000 { store.text = "编辑🙂 \(i)" }
store.flush()
let final = try String(contentsOf: store.fileURL, encoding: .utf8)
check(final == "编辑🙂 1999", "2000 writes")
for i in 0..<45 { store.save("checkpoint-\(i)", checkpoint: true) }
var files: [URL]?
store.versions { files = $0 }
spin { files != nil }
check(files?.count == 30, "history limit")
var cleared = false
store.clearHistory { cleared = $0 }
spin { cleared }
check(cleared && store.text == "checkpoint-44", "purge only history")
let shelf = FileShelfStore.shared
for _ in 0..<1000 {
    precondition(shelf.addData(Data([1]), fileExtension: "txt", displayName: "batch") != nil)
}
check(Set(shelf.items.map(\.fileName)).count == 1001, "1000 duplicate names")
testCorners()
checkClip()
checkWindowTools()
AppDelegate().testService()
if ProcessInfo.processInfo.environment["QUICKNOTE_TEST_HOTKEYS"] == "1" {
    for combo in [HotKeyCombo.collect, HotKeyCombo.ocr] {
        let manager = HotKeyManager(keyCode: combo.keyCode, modifiers: combo.carbonModifiers)
        check(manager.register(), "register " + combo.displayString)
        manager.unregister()
    }
}
if failures > 0 { exit(1) }
print("ALL PASS")
