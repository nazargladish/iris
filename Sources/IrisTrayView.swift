import Cocoa

/// Slim dock along the bottom of the window holding one pill per collapsed terminal.
final class IrisTrayView: NSView {
    private let stack = NSStackView()
    private var pills: [ObjectIdentifier: IrisTrayPill] = [:]
    private let topBorder = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.97, alpha: 1).cgColor
        topBorder.backgroundColor = NSColor(white: 0.88, alpha: 1).cgColor
        layer?.addSublayer(topBorder)

        stack.orientation = .horizontal
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    override func layout() {
        super.layout()
        topBorder.frame = CGRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1)
    }

    func add(_ terminal: IrisTerminalView, title: String,
             onRestore: @escaping () -> Void,
             onClose: @escaping () -> Void) {
        let pill = IrisTrayPill(terminal: terminal, title: title,
                                onRestore: onRestore, onClose: onClose)
        pills[ObjectIdentifier(terminal)] = pill
        stack.addArrangedSubview(pill)
    }

    func remove(_ terminal: IrisTerminalView) {
        let id = ObjectIdentifier(terminal)
        if let pill = pills.removeValue(forKey: id) {
            stack.removeArrangedSubview(pill)
            pill.removeFromSuperview()
        }
    }

    func setActivity(_ active: Bool, for terminal: IrisTerminalView) {
        pills[ObjectIdentifier(terminal)]?.setActive(active)
    }

    /// Refresh the snippet on every pill from its terminal.
    func refreshSnippets() {
        for (_, pill) in pills {
            pill.refreshSnippet()
        }
    }
}

/// A single collapsed-terminal pill: [dot] [title — snippet] [×]
final class IrisTrayPill: NSView {
    private weak var terminal: IrisTerminalView?
    private let onRestore: () -> Void
    private let onClose: () -> Void

    private let dot = NSView()
    private let label = NSTextField(labelWithString: "")
    private let closeButton = NSButton(title: "✕", target: nil, action: nil)
    private var backgroundLayer: CALayer { self.layer! }

    private var isHovering = false
    private var trackingArea: NSTrackingArea?
    private let title: String

    init(terminal: IrisTerminalView, title: String,
         onRestore: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.terminal = terminal
        self.title = title
        self.onRestore = onRestore
        self.onClose = onClose
        super.init(frame: .zero)
        setup()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.backgroundColor = NSColor(white: 1.0, alpha: 1.0).cgColor
        layer?.borderColor = NSColor(white: 0.85, alpha: 1.0).cgColor
        layer?.borderWidth = 1

        dot.wantsLayer = true
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.layer?.cornerRadius = 4
        dot.layer?.backgroundColor = NSColor(white: 0.75, alpha: 1.0).cgColor
        addSubview(dot)

        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        label.textColor = NSColor(white: 0.15, alpha: 1.0)
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.stringValue = title
        addSubview(label)

        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.isBordered = false
        closeButton.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        closeButton.contentTintColor = NSColor(white: 0.55, alpha: 1.0)
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.setButtonType(.momentaryChange)
        addSubview(closeButton)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 24),
            widthAnchor.constraint(lessThanOrEqualToConstant: 260),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 96),

            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),
            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),

            label.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -6),

            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 16),
            closeButton.heightAnchor.constraint(equalToConstant: 16),
        ])
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let ta = NSTrackingArea(rect: bounds,
                                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                owner: self, userInfo: nil)
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
        backgroundLayer.backgroundColor = NSColor(white: 0.94, alpha: 1.0).cgColor
    }
    override func mouseExited(with event: NSEvent) {
        isHovering = false
        backgroundLayer.backgroundColor = NSColor(white: 1.0, alpha: 1.0).cgColor
    }

    override func mouseDown(with event: NSEvent) {
        // Any click outside the × button restores the pane.
        let pt = convert(event.locationInWindow, from: nil)
        if closeButton.frame.contains(pt) { return }
        onRestore()
    }

    @objc private func closeClicked() { onClose() }

    func setActive(_ active: Bool) {
        dot.layer?.backgroundColor = (active
            ? IrisTerminalView.focusedBorderColor
            : NSColor(white: 0.75, alpha: 1.0)).cgColor
    }

    /// Refresh the label with "Pane N — <last non-empty line>".
    func refreshSnippet() {
        guard let terminal = terminal else { return }
        let snip = terminal.statusSnippet(maxLen: 42)
        if snip.isEmpty {
            label.stringValue = title
        } else {
            label.stringValue = "\(title)  ·  \(snip)"
        }
        if terminal.hasUnseenActivity { setActive(true) } else { setActive(false) }
    }
}
