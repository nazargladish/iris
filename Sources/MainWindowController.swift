import Cocoa

final class IrisSplitView: NSSplitView {
    override var dividerColor: NSColor { NSColor(white: 0.88, alpha: 1) }
    override var dividerThickness: CGFloat { 1 }
    override func drawDivider(in rect: NSRect) {
        NSColor(white: 0.88, alpha: 1).setFill()
        rect.fill()
    }
}

/// NSWindow subclass that notifies observers whenever the first responder changes.
final class IrisWindow: NSWindow {
    static let firstResponderChanged = Notification.Name("IrisFirstResponderChanged")

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let result = super.makeFirstResponder(responder)
        NotificationCenter.default.post(name: IrisWindow.firstResponderChanged, object: self)
        return result
    }
}

class MainWindowController: NSWindowController, NSSplitViewDelegate {
    private var rootContainer: NSView!
    private var splitArea: NSView!        // where the split hierarchy lives
    private var tray: IrisTrayView!       // bottom dock for collapsed terminals
    private var trayHeight: NSLayoutConstraint!
    private var hiddenHolder: NSView!     // off-screen parent for collapsed terminals (keeps them alive)

    private var terminals: [IrisTerminalView] = []
    private var collapsed: [IrisTerminalView] = []
    private var zoomedTerminal: IrisTerminalView?
    private var zoomHiddenSet: [IrisTerminalView] = []

    // Persistent per-terminal label ("Pane 1", "Pane 2", …), never reused.
    private var terminalLabels: [ObjectIdentifier: String] = [:]
    private var nextPaneNumber: Int = 1

    private static let trayHeightVisible: CGFloat = 34
    private var trayRefreshTimer: Timer?

    convenience init() {
        let window = IrisWindow(
            contentRect: NSRect(x: 120, y: 120, width: 1120, height: 720),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false)
        window.title = "Iris"
        window.backgroundColor = .white
        window.appearance = NSAppearance(named: .aqua)
        window.minSize = NSSize(width: 400, height: 240)
        self.init(window: window)
        setupUI()
        setupFocusTracking()
    }

    deinit {
        trayRefreshTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    private var homeCwd: String { FileManager.default.homeDirectoryForCurrentUser.path }

    private func setupUI() {
        let content = NSView()
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.white.cgColor
        window!.contentView = content
        rootContainer = content

        splitArea = NSView()
        splitArea.translatesAutoresizingMaskIntoConstraints = false
        rootContainer.addSubview(splitArea)

        tray = IrisTrayView()
        tray.translatesAutoresizingMaskIntoConstraints = false
        rootContainer.addSubview(tray)

        hiddenHolder = NSView()
        hiddenHolder.translatesAutoresizingMaskIntoConstraints = false
        hiddenHolder.isHidden = true
        rootContainer.addSubview(hiddenHolder)

        trayHeight = tray.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            splitArea.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor),
            splitArea.trailingAnchor.constraint(equalTo: rootContainer.trailingAnchor),
            splitArea.topAnchor.constraint(equalTo: rootContainer.topAnchor),
            splitArea.bottomAnchor.constraint(equalTo: tray.topAnchor),

            tray.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor),
            tray.trailingAnchor.constraint(equalTo: rootContainer.trailingAnchor),
            tray.bottomAnchor.constraint(equalTo: rootContainer.bottomAnchor),
            trayHeight,

            hiddenHolder.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor),
            hiddenHolder.topAnchor.constraint(equalTo: rootContainer.topAnchor),
            hiddenHolder.widthAnchor.constraint(equalToConstant: 1),
            hiddenHolder.heightAnchor.constraint(equalToConstant: 1),
        ])

        let first = makeTerminal(cwd: homeCwd)
        first.translatesAutoresizingMaskIntoConstraints = false
        splitArea.addSubview(first)
        pinEdges(first, to: splitArea)

        DispatchQueue.main.async { [weak self] in
            self?.window?.makeFirstResponder(first)
        }
    }

    private func setupFocusTracking() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(firstResponderChanged),
            name: IrisWindow.firstResponderChanged, object: nil)
    }

    @objc private func firstResponderChanged() {
        let focused = focusedTerminal()
        for t in terminals { t.setFocused(t === focused) }
    }

    private func makeTerminal(cwd: String) -> IrisTerminalView {
        let t = IrisTerminalView(cwd: cwd)
        let id = ObjectIdentifier(t)
        terminalLabels[id] = "Pane \(nextPaneNumber)"
        nextPaneNumber += 1
        terminals.append(t)
        t.onActivityWhileCollapsed = { [weak self, weak t] in
            guard let self = self, let t = t else { return }
            self.tray.setActivity(true, for: t)
        }
        return t
    }

    private func label(for t: IrisTerminalView) -> String {
        return terminalLabels[ObjectIdentifier(t)] ?? "Pane"
    }

    private func pinEdges(_ v: NSView, to parent: NSView) {
        v.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            v.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            v.topAnchor.constraint(equalTo: parent.topAnchor),
            v.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
        ])
    }

    // MARK: - Focus

    private func focusedTerminal() -> IrisTerminalView? {
        if let fr = window?.firstResponder as? NSView {
            var view: NSView? = fr
            while let v = view {
                if let t = v as? IrisTerminalView, !t.isCollapsed { return t }
                view = v.superview
            }
        }
        return terminals.first(where: { !$0.isCollapsed })
    }

    // MARK: - Actions

    @objc func splitRight() { split(isVertical: true) }
    @objc func splitDown() { split(isVertical: false) }

    // isVertical=true means divider is vertical → panes are side-by-side (Cmd+T)
    private func split(isVertical: Bool) {
        if zoomedTerminal != nil { toggleZoom() }
        guard let current = focusedTerminal() else { return }

        let cwd = deriveCwd(from: current)
        let newTerm = makeTerminal(cwd: cwd)

        insertAsSibling(of: current, newTerm: newTerm, isVertical: isVertical)

        DispatchQueue.main.async { [weak self] in
            self?.window?.makeFirstResponder(newTerm)
        }
    }

    /// Insert `newTerm` next to `current`, splitting in the requested orientation.
    private func insertAsSibling(of current: IrisTerminalView, newTerm: IrisTerminalView, isVertical: Bool) {
        guard let parent = current.superview else { return }

        if let parentSplit = parent as? IrisSplitView, parentSplit.isVertical == isVertical {
            let idx = parentSplit.arrangedSubviews.firstIndex(of: current) ?? (parentSplit.arrangedSubviews.count - 1)
            parentSplit.insertArrangedSubview(newTerm, at: idx + 1)
            DispatchQueue.main.async { [weak self] in self?.redistribute(parentSplit) }
            return
        }

        let newSplit = IrisSplitView()
        newSplit.isVertical = isVertical
        newSplit.dividerStyle = .thin
        newSplit.delegate = self

        if parent === splitArea {
            current.removeFromSuperview()
            splitArea.addSubview(newSplit)
            pinEdges(newSplit, to: splitArea)
            newSplit.addArrangedSubview(current)
            newSplit.addArrangedSubview(newTerm)
        } else if let parentSplit = parent as? IrisSplitView {
            let idx = parentSplit.arrangedSubviews.firstIndex(of: current) ?? 0
            current.removeFromSuperview()
            newSplit.addArrangedSubview(current)
            newSplit.addArrangedSubview(newTerm)
            parentSplit.insertArrangedSubview(newSplit, at: idx)
            DispatchQueue.main.async { [weak self] in self?.redistribute(parentSplit) }
        }
        DispatchQueue.main.async { [weak self] in self?.redistribute(newSplit) }
    }

    @objc func closePane() {
        guard let current = focusedTerminal() else { return }
        // Keep at least one non-collapsed pane alive.
        let visibleCount = terminals.filter { !$0.isCollapsed }.count
        if visibleCount == 1 { return }

        removeTerminal(current)
    }

    /// Fully removes a terminal from the app (visible or collapsed).
    private func removeTerminalCompletely(_ t: IrisTerminalView) {
        if t.isCollapsed {
            tray.remove(t)
            collapsed.removeAll { $0 === t }
            t.removeFromSuperview()
        } else {
            removeFromSplitHierarchy(t)
        }
        terminals.removeAll { $0 === t }
        terminalLabels.removeValue(forKey: ObjectIdentifier(t))
        updateTrayVisibility()
    }

    private func removeTerminal(_ current: IrisTerminalView) {
        if zoomedTerminal === current {
            zoomedTerminal = nil
            for t in zoomHiddenSet { t.isHidden = false }
            zoomHiddenSet.removeAll()
        }
        removeFromSplitHierarchy(current)
        terminals.removeAll { $0 === current }
        terminalLabels.removeValue(forKey: ObjectIdentifier(current))

        DispatchQueue.main.async { [weak self] in
            if let next = self?.terminals.first(where: { !$0.isCollapsed }) {
                self?.window?.makeFirstResponder(next)
            }
        }
    }

    /// Removes a terminal from its split-view parent, collapsing the split if it becomes trivial.
    private func removeFromSplitHierarchy(_ current: IrisTerminalView) {
        guard let parent = current.superview else { return }
        current.removeFromSuperview()

        if let parentSplit = parent as? IrisSplitView, parentSplit.arrangedSubviews.count == 1 {
            let remaining = parentSplit.arrangedSubviews[0]
            let grand = parentSplit.superview

            if grand === splitArea {
                remaining.removeFromSuperview()
                parentSplit.removeFromSuperview()
                splitArea.addSubview(remaining)
                pinEdges(remaining, to: splitArea)
            } else if let grandSplit = grand as? IrisSplitView {
                let idx = grandSplit.arrangedSubviews.firstIndex(of: parentSplit) ?? 0
                remaining.removeFromSuperview()
                parentSplit.removeFromSuperview()
                grandSplit.insertArrangedSubview(remaining, at: idx)
                DispatchQueue.main.async { [weak self] in self?.redistribute(grandSplit) }
            }
        } else if let parentSplit = parent as? IrisSplitView {
            DispatchQueue.main.async { [weak self] in self?.redistribute(parentSplit) }
        }
    }

    @objc func toggleZoom() {
        if zoomedTerminal != nil {
            for t in zoomHiddenSet { t.isHidden = false }
            zoomHiddenSet.removeAll()
            zoomedTerminal = nil
        } else {
            guard let current = focusedTerminal() else { return }
            var toHide: [IrisTerminalView] = []
            for t in terminals where t !== current && !t.isCollapsed {
                t.isHidden = true
                toHide.append(t)
            }
            zoomHiddenSet = toHide
            zoomedTerminal = current
        }
    }

    @objc func cycleFocus() {
        let visible = terminals.filter { !$0.isCollapsed }
        guard !visible.isEmpty else { return }
        let current = focusedTerminal()
        let idx = visible.firstIndex(where: { $0 === current }) ?? -1
        let next = visible[(idx + 1) % visible.count]
        window?.makeFirstResponder(next)
    }

    @objc func equalizePanes() {
        equalizeRecursive(splitArea)
    }

    // MARK: - Collapse / Restore

    @objc func collapsePane() {
        guard let current = focusedTerminal() else { return }
        // Never collapse the last visible pane — Iris always shows something to type in.
        let visibleCount = terminals.filter { !$0.isCollapsed }.count
        if visibleCount == 1 { return }
        if zoomedTerminal === current { toggleZoom() }

        removeFromSplitHierarchy(current)

        // Keep the terminal alive in an off-screen holder so its PTY loop and buffer stay live.
        current.isCollapsed = true
        current.clearActivity()
        current.setFocused(false)
        current.translatesAutoresizingMaskIntoConstraints = false
        hiddenHolder.addSubview(current)
        let parked = [
            current.widthAnchor.constraint(equalToConstant: 800),
            current.heightAnchor.constraint(equalToConstant: 500),
            current.leadingAnchor.constraint(equalTo: hiddenHolder.leadingAnchor),
            current.topAnchor.constraint(equalTo: hiddenHolder.topAnchor),
        ]
        NSLayoutConstraint.activate(parked)
        current.parkedConstraints = parked

        collapsed.append(current)
        tray.add(current, title: label(for: current), onRestore: { [weak self] in
            self?.restore(current)
        }, onClose: { [weak self] in
            self?.removeTerminalCompletely(current)
        })
        updateTrayVisibility()

        DispatchQueue.main.async { [weak self] in
            if let next = self?.terminals.first(where: { !$0.isCollapsed }) {
                self?.window?.makeFirstResponder(next)
            }
        }
    }

    private func restore(_ t: IrisTerminalView) {
        guard t.isCollapsed else { return }
        tray.remove(t)
        collapsed.removeAll { $0 === t }
        NSLayoutConstraint.deactivate(t.parkedConstraints)
        t.parkedConstraints = []
        t.removeFromSuperview()
        t.isCollapsed = false
        t.clearActivity()

        if let anchor = focusedTerminal() {
            insertAsSibling(of: anchor, newTerm: t, isVertical: true)
        } else {
            splitArea.addSubview(t)
            pinEdges(t, to: splitArea)
        }

        updateTrayVisibility()

        DispatchQueue.main.async { [weak self] in
            self?.window?.makeFirstResponder(t)
        }
    }

    private func updateTrayVisibility() {
        let show = !collapsed.isEmpty
        trayHeight.constant = show ? Self.trayHeightVisible : 0
        tray.isHidden = !show

        if show {
            if trayRefreshTimer == nil {
                let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                    self?.tray.refreshSnippets()
                }
                RunLoop.main.add(timer, forMode: .common)
                trayRefreshTimer = timer
                tray.refreshSnippets()
            }
        } else {
            trayRefreshTimer?.invalidate()
            trayRefreshTimer = nil
        }
    }

    // MARK: - Layout helpers

    private func equalizeRecursive(_ view: NSView) {
        for sub in view.subviews {
            if let split = sub as? IrisSplitView {
                redistribute(split)
                equalizeRecursive(split)
            } else {
                equalizeRecursive(sub)
            }
        }
    }

    private func redistribute(_ split: IrisSplitView) {
        let count = split.arrangedSubviews.count
        guard count > 1 else { return }
        let total = split.isVertical ? split.bounds.width : split.bounds.height
        guard total > 0 else { return }
        let unit = (total - CGFloat(count - 1) * split.dividerThickness) / CGFloat(count)
        for i in 0..<(count - 1) {
            let pos = unit * CGFloat(i + 1) + split.dividerThickness * CGFloat(i)
            split.setPosition(pos, ofDividerAt: i)
        }
    }

    private func deriveCwd(from _: IrisTerminalView) -> String { homeCwd }

    // MARK: - NSSplitViewDelegate
    func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool { true }
}
