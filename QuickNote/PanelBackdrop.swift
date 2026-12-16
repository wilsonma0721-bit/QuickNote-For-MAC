import AppKit

/// A Space transition may temporarily leave the window without a live backdrop.
/// Keep the user's opacity on the container, independently of the chosen surface.
final class PanelBackdrop: NSView {
    private let material = NSVisualEffectView()
    private var pendingRestore: DispatchWorkItem?
    private var observer: NSObjectProtocol?
    private let workspace = NSWorkspace.shared
    var stable = false {
        didSet {
            pendingRestore?.cancel()
            pendingRestore = nil
            setFlat(stable)
        }
    }
    var isFlat: Bool { material.isHidden }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        material.frame = bounds
        material.autoresizingMask = [.width, .height]
        addSubview(material)
        observer = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.spaceChanged() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        pendingRestore?.cancel()
        if let observer { workspace.notificationCenter.removeObserver(observer) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if isFlat { setFlat(true) }
    }

    private func setFlat(_ flat: Bool) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let tint = NSColor(white: dark ? 0.16 : 0.86, alpha: 0.9)
        // Change both surfaces in the same transaction. Never set window opacity
        // or change the foreground, focus, or visibility of the panel itself.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.backgroundColor = flat ? tint.cgColor : nil
        material.isHidden = flat
        CATransaction.commit()
    }

    private func spaceChanged() {
        guard !stable, window?.isVisible == true else { return }
        pendingRestore?.cancel()
        setFlat(true)
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.stable else { return }
            self.setFlat(false)
            self.pendingRestore = nil
        }
        pendingRestore = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }
}
