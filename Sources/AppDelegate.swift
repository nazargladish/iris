import Cocoa

class AppDelegate: NSObject, NSApplicationDelegate {
    var windowController: MainWindowController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        windowController = MainWindowController()
        windowController.showWindow(nil)
        windowController.window?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func buildMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Iris", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Iris", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Iris", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let paneItem = NSMenuItem()
        let paneMenu = NSMenu(title: "Pane")
        paneMenu.addItem(withTitle: "Split Right", action: #selector(MainWindowController.splitRight), keyEquivalent: "t")
        paneMenu.addItem(withTitle: "Split Down", action: #selector(MainWindowController.splitDown), keyEquivalent: "d")
        paneMenu.addItem(.separator())
        paneMenu.addItem(withTitle: "Close Pane", action: #selector(MainWindowController.closePane), keyEquivalent: "w")
        let collapse = NSMenuItem(title: "Collapse Pane",
                                  action: #selector(MainWindowController.collapsePane),
                                  keyEquivalent: "h")
        collapse.keyEquivalentModifierMask = [.command, .shift]
        paneMenu.addItem(collapse)
        paneMenu.addItem(.separator())
        let zoom = NSMenuItem(title: "Zoom / Restore", action: #selector(MainWindowController.toggleZoom), keyEquivalent: "\r")
        zoom.keyEquivalentModifierMask = [.command]
        paneMenu.addItem(zoom)
        let cycle = NSMenuItem(title: "Next Pane", action: #selector(MainWindowController.cycleFocus), keyEquivalent: "`")
        cycle.keyEquivalentModifierMask = [.command]
        paneMenu.addItem(cycle)
        let equal = NSMenuItem(title: "Equalize Panes", action: #selector(MainWindowController.equalizePanes), keyEquivalent: "=")
        paneMenu.addItem(equal)
        paneItem.submenu = paneMenu
        main.addItem(paneItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        main.addItem(editItem)

        let winItem = NSMenuItem()
        let winMenu = NSMenu(title: "Window")
        winMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winMenu.addItem(withTitle: "Zoom Window", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        winItem.submenu = winMenu
        main.addItem(winItem)

        NSApp.mainMenu = main
    }
}
