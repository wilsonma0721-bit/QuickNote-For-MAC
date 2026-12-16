import AppKit

/// Draw only the tab decoration with the panel opacity. Text stays legible.
final class NoteTabs: NSView {
    private var buttons: [TabButton] = []
    var onSelect: ((Int) -> Void)?
    var backgroundOpacity: CGFloat = 1 {
        didSet { for button in buttons { button.needsDisplay = true } }
    }

    func display(_ names: [String], selected: Int) {
        while buttons.count < names.count {
            let button = TabButton(title: "", target: self, action: #selector(choose(_:)))
            button.tag = buttons.count
            button.isBordered = false
            button.setButtonType(.momentaryChange)
            button.setAccessibilityRole(.radioButton)
            addSubview(button)
            buttons.append(button)
        }
        for (i, button) in buttons.enumerated() {
            button.isHidden = !names.indices.contains(i)
            guard !button.isHidden else { continue }
            if button.title != names[i] {
                button.title = names[i]
                button.toolTip = names[i]
            }
            button.isCurrent = i == selected
        }
        if visibleCount != names.count {
            visibleCount = names.count
            needsLayout = true
        }
    }

    private var visibleCount = 0

    override func layout() {
        super.layout()
        guard visibleCount > 0 else { return }
        let width = bounds.width / CGFloat(visibleCount)
        for button in buttons.prefix(visibleCount) {
            let x = CGFloat(button.tag) * width
            button.frame = NSRect(x: x + 2, y: 0, width: width - 4, height: bounds.height)
        }
    }

    @objc private func choose(_ button: NSButton) { onSelect?(button.tag) }
}

private final class TabButton: NSButton {
    var isCurrent = false {
        didSet {
            guard oldValue != isCurrent else { return }
            setAccessibilityValue(isCurrent ? 1 : 0)
            needsDisplay = true
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let opacity = (superview as? NoteTabs)?.backgroundOpacity ?? 1
        let pressed = cell?.isHighlighted == true
        if isCurrent || pressed {
            NSColor.labelColor.withAlphaComponent(opacity * (pressed ? 0.16 : 0.095)).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        if isCurrent {
            let line = NSRect(x: bounds.midX - 12, y: isFlipped ? bounds.maxY - 2 : 0, width: 24, height: 2)
            NSColor.labelColor.withAlphaComponent(0.22 + 0.38 * opacity).setFill()
            NSBezierPath(roundedRect: line, xRadius: 1, yRadius: 1).fill()
        }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        let font = NSFont.systemFont(ofSize: 12, weight: isCurrent ? .semibold : .regular)
        let color = isCurrent ? NSColor.labelColor : .secondaryLabelColor
        let rect = NSRect(x: 5, y: bounds.midY - 8, width: bounds.width - 10, height: 16)
        (title as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }
}
