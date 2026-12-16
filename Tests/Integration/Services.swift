
extension AppDelegate {
    func testService() {
        // Only the temporary test home is used. No access to the general pasteboard.
        panelController = FloatingPanelController()
        setupStatusItem()
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        let text = "Collected 選取文字"
        pb.setString(text, forType: .string)
        var error: NSString?
        let note = panelController.contentView.library.current
        let previous = note.text
        collectQuickNote(pb, userData: nil, error: &error)
        check(error == nil && note.text == previous + (previous.isEmpty ? "" : "\n") + text, "Services selection")
        check(!panelController.isPanelVisible, "background collection")
        panelController.contentView.library.flush()
        panelController.shutdown()
        NSStatusBar.system.removeStatusItem(statusItem)
    }
}
