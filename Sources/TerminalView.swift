import Cocoa
import SwiftTerm

/// LocalProcessTerminalView subclass that fires a callback on every visual change
/// (routed via SwiftTerm's `notifyUpdateChanges` / `rangeChanged` delegate hook).
final class IrisLocalProcessTerminalView: LocalProcessTerminalView {
    var onVisualChange: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        notifyUpdateChanges = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func rangeChanged(source: SwiftTerm.TerminalView, startY: Int, endY: Int) {
        super.rangeChanged(source: source, startY: startY, endY: endY)
        onVisualChange?()
    }
}

final class IrisTerminalView: NSView, LocalProcessTerminalViewDelegate {
    let term: IrisLocalProcessTerminalView
    private let cwd: String
    private let borderInset: CGFloat = 2

    static let focusedBorderColor = NSColor(calibratedRed: 0.20, green: 0.52, blue: 0.95, alpha: 1.0)

    // Collapse & activity state (owned here, read by the controller/tray).
    var isCollapsed: Bool = false
    var parkedConstraints: [NSLayoutConstraint] = []
    private(set) var hasUnseenActivity: Bool = false
    /// Called (main thread) whenever the terminal emits any visual change while collapsed.
    var onActivityWhileCollapsed: (() -> Void)?

    init(cwd: String) {
        self.cwd = cwd
        self.term = IrisLocalProcessTerminalView(frame: .zero)
        super.init(frame: .zero)
        setup()
        startShell()
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool {
        return window?.makeFirstResponder(term) ?? false
    }

    private func setup() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor
        layer?.borderWidth = borderInset
        layer?.borderColor = NSColor.clear.cgColor
        layer?.cornerRadius = 4

        term.translatesAutoresizingMaskIntoConstraints = false
        term.processDelegate = self
        term.onVisualChange = { [weak self] in
            guard let self = self, self.isCollapsed else { return }
            if !self.hasUnseenActivity {
                self.hasUnseenActivity = true
                self.onActivityWhileCollapsed?()
            }
        }

        term.nativeBackgroundColor = .white
        term.nativeForegroundColor = .black
        term.caretColor = .black
        term.selectedTextBackgroundColor = NSColor(white: 0.85, alpha: 1.0)
        term.font = NSFont(name: "JetBrainsMonoNerdFontMono-Regular", size: 12)
            ?? NSFont(name: "JetBrainsMono Nerd Font Mono", size: 12)
            ?? NSFont(name: "JetBrainsMono Nerd Font", size: 12)
            ?? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

        addSubview(term)
        NSLayoutConstraint.activate([
            term.leadingAnchor.constraint(equalTo: leadingAnchor, constant: borderInset),
            term.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -borderInset),
            term.topAnchor.constraint(equalTo: topAnchor, constant: borderInset),
            term.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -borderInset),
        ])
    }

    func setFocused(_ focused: Bool) {
        layer?.borderColor = focused ? IrisTerminalView.focusedBorderColor.cgColor : NSColor.clear.cgColor
    }

    func clearActivity() { hasUnseenActivity = false }

    /// Last non-empty visible row — used as the "what's happening" hint on a collapsed pill.
    func statusSnippet(maxLen: Int = 60) -> String {
        let t = term.terminal
        guard let t = t else { return "" }
        let scan = min(t.rows, 6)
        for delta in 0..<scan {
            let row = t.rows - 1 - delta
            if row < 0 { break }
            if let line = t.getLine(row: row) {
                let text = line.translateToString(trimRight: true)
                if !text.isEmpty {
                    if text.count > maxLen {
                        let tail = text.suffix(maxLen - 1)
                        return "…" + tail
                    }
                    return text
                }
            }
        }
        return ""
    }

    private func startShell() {
        let shellPath = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        var env = Terminal.getEnvironmentVariables(termName: "xterm-256color", trueColor: true)
        if let userPath = ProcessInfo.processInfo.environment["PATH"] {
            env = env.filter { !$0.hasPrefix("PATH=") } + ["PATH=\(userPath)"]
        } else {
            env = env.filter { !$0.hasPrefix("PATH=") } + ["PATH=/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"]
        }
        if let home = ProcessInfo.processInfo.environment["HOME"] {
            env += ["HOME=\(home)"]
        }
        env += ["LANG=en_US.UTF-8", "LC_ALL=en_US.UTF-8"]

        let shellName = URL(fileURLWithPath: shellPath).lastPathComponent
        term.startProcess(
            executable: shellPath,
            args: ["-il"],
            environment: env,
            execName: "-" + shellName)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self = self else { return }
            self.term.send(txt: "cd \"\(self.cwd)\"\nclear\n")
        }
    }

    // MARK: - LocalProcessTerminalViewDelegate
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: SwiftTerm.TerminalView, directory: String?) {}
    func processTerminated(source: SwiftTerm.TerminalView, exitCode: Int32?) {}
}
