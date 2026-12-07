import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private(set) var main: MainWindow?
    private var maintenanceTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let archive = try Archive(directory: Archive.userDirectory())
            let controller = try MainWindow(archive: archive)
            main = controller
            installMenus()
            controller.reopen()
            NSApp.activate()
            DispatchQueue.main.async { [weak self] in self?.maintain() }
            maintenanceTimer = Timer.scheduledTimer(
                timeInterval: 300, target: self, selector: #selector(maintain), userInfo: nil, repeats: true
            )
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = L10n.text("error.startup")
            alert.informativeText = (error as? DatabaseError)?.errorDescription ?? L10n.text("error.dataAccess")
            alert.addButton(withTitle: L10n.text("action.close"))
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        main?.reopen()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) { main?.checkDay() }

    func applicationDidResignActive(_ notification: Notification) { main?.applicationLeftForeground() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let main else { return .terminateNow }
        do {
            try main.flushDraft()
            main.backupNow()
            return .terminateNow
        } catch {
            main.reopen()
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L10n.text("error.draft")
            alert.informativeText = L10n.text("error.draftQuit")
            alert.addButton(withTitle: L10n.text("action.cancel"))
            alert.addButton(withTitle: L10n.text("action.quitSimple"))
            return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
        }
    }

    @objc private func maintain() {
        main?.checkDay()
        main?.backupNow()
    }

    @objc private func about() {
        guard let window = main?.window, window.attachedSheet == nil else { return }
        main?.reopen()
        let alert = NSAlert()
        alert.icon = NSApp.applicationIconImage
        alert.messageText = L10n.text("app.name")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        alert.informativeText = L10n.format("format.version", version)
        alert.addButton(withTitle: L10n.text("action.ok"))
        alert.beginSheetModal(for: window)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(togglePin) {
            menuItem.state = main?.isPinned == true ? .on : .off
        }
        if menuItem.action == #selector(undoDelete) {
            return main?.canUndoDelete == true && main?.window?.attachedSheet == nil
        }
        return true
    }

    @objc private func togglePin() { main?.togglePin() }
    @objc private func undoDelete() { main?.undoDeletion() }

    private func installMenus() {
        guard let main else { return }
        let bar = NSMenu()
        let application = addMenu(L10n.text("app.name"), to: bar)
        add(L10n.text("action.about"), #selector(about), to: application, target: self)
        application.addItem(.separator())
        add(L10n.text("action.hide"), #selector(NSApplication.hide(_:)), "h", to: application, target: NSApp)
        add(L10n.text("action.quit"), #selector(NSApplication.terminate(_:)), "q", to: application, target: NSApp)

        let file = addMenu(L10n.text("menu.file"), to: bar)
        add(L10n.text("action.new"), #selector(MainWindow.focusComposer), "n", to: file, target: main)
        file.addItem(.separator())
        add(L10n.text("action.export"), #selector(MainWindow.export), to: file, target: main)
        add(L10n.text("action.backup"), #selector(MainWindow.manualBackup), to: file, target: main)
        add(L10n.text("action.restoreMenu"), #selector(MainWindow.restore), to: file, target: main)
        file.addItem(.separator())
        add(L10n.text("action.closeWindow"), #selector(NSWindow.performClose(_:)), "w", to: file)

        let edit = addMenu(L10n.text("menu.edit"), to: bar)
        add(L10n.text("action.undo"), Selector(("undo:")), "z", to: edit)
        add(L10n.text("action.redo"), Selector(("redo:")), "Z", to: edit)
        let undo = add(L10n.text("action.undoDelete"), #selector(undoDelete), "z", to: edit, target: self)
        undo.keyEquivalentModifierMask = [.command, .option]
        edit.addItem(.separator())
        add(L10n.text("action.cut"), #selector(NSText.cut(_:)), "x", to: edit)
        add(L10n.text("action.copy"), #selector(NSText.copy(_:)), "c", to: edit)
        add(L10n.text("action.paste"), #selector(NSText.paste(_:)), "v", to: edit)
        add(L10n.text("action.selectAll"), #selector(NSText.selectAll(_:)), "a", to: edit)
        edit.addItem(.separator())
        add(L10n.text("action.find"), #selector(MainWindow.focusSearch), "f", to: edit, target: main)

        let window = addMenu(L10n.text("menu.window"), to: bar)
        add(L10n.text("action.minimize"), #selector(NSWindow.performMiniaturize(_:)), "m", to: window)
        add(L10n.text("action.pin"), #selector(togglePin), to: window, target: self)
        NSApp.windowsMenu = window
        NSApp.mainMenu = bar
    }

    private func addMenu(_ title: String, to bar: NSMenu) -> NSMenu {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        bar.addItem(item)
        item.submenu = menu
        return menu
    }

    @discardableResult
    private func add(
        _ title: String, _ action: Selector, _ key: String = "",
        to menu: NSMenu, target: AnyObject? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target
        menu.addItem(item)
        return item
    }
}
