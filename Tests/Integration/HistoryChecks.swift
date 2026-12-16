
extension HistoryDialog {
    private func press(_ code: Int) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                     timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                     characters: "", charactersIgnoringModifiers: "", isARepeat: false,
                                     keyCode: UInt16(code))!
        panel.sendEvent(event)
    }

    func testReader(longNote: String, other: String) {
        check(table.numberOfRows >= 2 && table.numberOfColumns == 1, "one history list")
        check(reader.isHidden && text.string.isEmpty, "history opens without preview")
        screenshot(panel.contentView!, "history")
        press(kVK_DownArrow)
        check(table.selectedRow == 1 && text.string.isEmpty, "selection alone never reads full preview")
        press(kVK_Space)
        spin { self.read == nil }
        check(text.string == other, "space reads selected version")
        press(kVK_UpArrow)
        press(kVK_DownArrow)
        press(kVK_UpArrow)
        spin { self.read == nil }
        check(text.string == longNote && !text.isEditable, "latest preview wins, full length")
        panel.setContentSize(NSSize(width: 410, height: 280))
        panel.contentView?.layoutSubtreeIfNeeded()
        text.scrollRangeToVisible(NSRange(location: (longNote as NSString).length - 1, length: 1))
        check(reader.contentView.bounds.origin.y > 0 && text.string.hasSuffix("END-终点"), "scroll to final line")
        screenshot(panel.contentView!, "preview")
        press(kVK_Space)
        check(reader.isHidden && table.selectedRow == 0 && text.string.isEmpty, "space returns to selection")
        press(kVK_DownArrow)
        press(kVK_Space)
        press(kVK_Escape)
        check(reader.isHidden && table.selectedRow == 1, "Esc cancels pending read")
        restoreButton.performClick(nil)
    }
}
