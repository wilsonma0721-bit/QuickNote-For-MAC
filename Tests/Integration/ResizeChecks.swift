import AppKit

func testCorners() {
    let main = NSRect(x: 0, y: 0, width: 1512, height: 950)
    let left = NSRect(x: -1200, y: 0, width: 1200, height: 900)
    let sliver = NSRect(x: -535, y: -733, width: 847, height: 769)
    let restored = FloatingPanelController.safeFrame(sliver, screens: [main], fallback: main)
    check(main.contains(restored) && restored.size == sliver.size, "recover panel with only title bar visible")
    let across = NSRect(x: -470, y: 55, width: 847, height: 769)
    let both = [main, left]
    check(FloatingPanelController.safeFrame(across, screens: both, fallback: main) == across,
          "preserve usable panel spanning displays")
    let clipped = NSRect(x: -1050, y: -700, width: 600, height: 800)
    check(left.contains(FloatingPanelController.safeFrame(clipped, screens: both, fallback: main)),
          "recover title-only panel on its own external display")
    let controller = FloatingPanelController()
    controller.showIfHidden()
    let view = controller.contentView
    let panel = view.window as! FloatingPanel
    let container = panel.contentView as! EdgeResizeContainerView
    defer {
        panel.orderOut(nil)
        controller.shutdown()
    }
    let origin = NSPoint(x: 120, y: 120)
    for size in [FloatingPanel.minimumSize, FloatingPanel.initialSize] {
        let start = NSRect(origin: origin, size: size)
        panel.setFrame(start, display: true)
        container.layoutSubtreeIfNeeded()
        view.checkControlInsets(in: container)
        for xSide in [ResizeEdges.left, .right] {
            for ySide in [ResizeEdges.top, .bottom] {
                let left = xSide == .left, bottom = ySide == .bottom
                var hits = 0
                for dx in 0..<24 {
                    for dy in 0..<24 {
                        let x = CGFloat(dx), y = CGFloat(dy)
                        let pt = NSPoint(x: left ? x : size.width - x, y: bottom ? y : size.height - y)
                        if container.hitTest(container.convert(pt, to: container.superview)) === container,
                           container.edges(at: pt) == [xSide, ySide] { hits += 1 }
                    }
                }
                check(hits == 576, "corner \(xSide.rawValue)/\(ySide.rawValue) at \(size.width)")
                let point = NSPoint(x: left ? 21 : size.width - 21, y: bottom ? 21 : size.height - 21)
                func event(_ type: NSEvent.EventType, _ delta: CGFloat) -> NSEvent {
                    let cursor = NSPoint(x: start.minX + point.x + (left ? -delta : delta),
                                         y: start.minY + point.y + (bottom ? -delta : delta))
                    return NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: cursor),
                        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: panel.windowNumber, context: nil, eventNumber: 1,
                        clickCount: 1, pressure: 1)!
                }
                container.mouseDown(with: event(.leftMouseDown, 0))
                container.mouseDragged(with: event(.leftMouseDragged, 1))
                check(panel.frame.width == size.width + 1 && panel.frame.height == size.height + 1, "first point resizes")
                container.mouseDragged(with: event(.leftMouseDragged, 40))
                container.mouseUp(with: event(.leftMouseUp, 40))
                check(panel.frame == NSRect(x: start.minX - (left ? 40 : 0), y: start.minY - (bottom ? 40 : 0),
                                            width: size.width + 40, height: size.height + 40), "diagonal drag anchor")
                panel.setFrame(start, display: true)
            }
        }
        check(container.edges(at: .init(x: 0, y: 90)) == .left &&
              container.edges(at: .init(x: size.width, y: 90)) == .right &&
              container.edges(at: .init(x: 90, y: size.height)) == .top &&
              container.edges(at: .init(x: 90, y: 0)) == .bottom &&
              container.edges(at: .init(x: -1, y: 0)).isEmpty &&
              container.edges(at: .init(x: 80, y: 80)).isEmpty, "edges and center")
    }
}
