import AppKit
import UniformTypeIdentifiers

final class MainWindow: NSWindowController, NSWindowDelegate, NSTextViewDelegate, NSSearchFieldDelegate {
    let archive: Archive
    let composer = EditorView(placeholder: L10n.text("field.newPlaceholder"), label: L10n.text("action.new"))
    let search = NSSearchField()
    let history = HistoryView()
    private(set) var editorSheet: EditSheet?
    private(set) var canUndoDelete = false

    private let prefs: UserDefaults
    private let pasteboard: NSPasteboard
    private var savedDraft: String
    private var shownDay = Calendar.autoupdatingCurrent.startOfDay(for: Date())
    private var draftTimer: Timer?
    private var backupTimer: Timer?
    private var lastQuery = ""
    private var backupWarning = false
    private let status = NSTextField(labelWithString: "")
    private let empty = NSTextField(labelWithString: "")
    private lazy var writeButton = actionButton(L10n.text("action.add"), target: self, action: #selector(submit))
    private lazy var undoButton = actionButton(L10n.text("action.undo"), target: self, action: #selector(undoDeletion))
    private lazy var pinButton = NSButton(
        image: pinImage(false), target: self, action: #selector(togglePin)
    )

    var isPinned: Bool { window?.level == .floating }

    init(archive: Archive, prefs: UserDefaults = .standard, rememberFrame: Bool = true,
         pasteboard: NSPasteboard = .general) throws {
        self.archive = archive
        self.prefs = prefs
        self.pasteboard = pasteboard
        self.savedDraft = try archive.draft()

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 610),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        window.title = L10n.text("app.name")
        window.minSize = NSSize(width: 380, height: 370)
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        super.init(window: window)

        window.delegate = self
        buildContent(in: window)
        applyPin(prefs.bool(forKey: "KeepWindowOnTop"))
        composer.editor.string = savedDraft
        writeButton.isEnabled = hasText(savedDraft)
        window.initialFirstResponder = composer.editor
        window.center()
        if rememberFrame {
            window.setFrameUsingName("Chernovik.MainWindow")
            window.setFrameAutosaveName("Chernovik.MainWindow")
        }
        try loadHistory(fromTop: true)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func buildContent(in window: NSWindow) {
        let root = NSView()
        let card = card()
        guard let inset = card.contentView else { return }
        window.contentView = root

        writeButton.bezelColor = .controlAccentColor
        writeButton.controlSize = .regular
        writeButton.setContentHuggingPriority(.required, for: .horizontal)
        pinButton.bezelStyle = .rounded
        pinButton.imagePosition = .imageOnly
        pinButton.setContentHuggingPriority(.required, for: .horizontal)

        let hint = NSTextField(labelWithString: L10n.text("field.lineBreak"))
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        let actions = NSStackView(views: [pinButton, writeButton])
        actions.spacing = 7
        composer.editor.delegate = self
        composer.editor.onSubmit = { [weak self] in self?.submit() }
        inset.addSubview(composer)
        inset.addSubview(hint)
        inset.addSubview(actions)

        search.placeholderString = L10n.text("field.search")
        search.setAccessibilityLabel(L10n.text("field.search"))
        search.sendsSearchStringImmediately = true
        search.target = self
        search.action = #selector(searchChanged)
        search.delegate = self

        for label in [empty, status] {
            label.font = .systemFont(ofSize: 12)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingTail
        }
        empty.alignment = .center
        undoButton.isHidden = true
        undoButton.controlSize = .small
        let bar = NSStackView(views: [status, undoButton])
        bar.spacing = 5
        bar.alignment = .centerY

        for view in [card, search, history, empty, bar] { root.addSubview(view) }
        for view in [hint, actions, search, empty, bar] { view.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            card.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            card.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            composer.leadingAnchor.constraint(equalTo: inset.leadingAnchor, constant: 12),
            composer.trailingAnchor.constraint(equalTo: inset.trailingAnchor, constant: -12),
            composer.topAnchor.constraint(equalTo: inset.topAnchor, constant: 6),
            composer.heightAnchor.constraint(equalToConstant: 71),

            actions.topAnchor.constraint(equalTo: composer.bottomAnchor, constant: 4),
            actions.trailingAnchor.constraint(equalTo: inset.trailingAnchor, constant: -9),
            actions.bottomAnchor.constraint(equalTo: inset.bottomAnchor, constant: -9),
            hint.leadingAnchor.constraint(equalTo: composer.leadingAnchor),
            hint.centerYAnchor.constraint(equalTo: actions.centerYAnchor),

            search.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            search.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            search.topAnchor.constraint(equalTo: card.bottomAnchor, constant: 14),
            history.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            history.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            history.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 6),
            history.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -3),
            empty.centerXAnchor.constraint(equalTo: history.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: history.centerYAnchor, constant: -24),
            empty.widthAnchor.constraint(lessThanOrEqualTo: history.widthAnchor, constant: -14),
            bar.leadingAnchor.constraint(equalTo: history.leadingAnchor, constant: 5),
            bar.trailingAnchor.constraint(lessThanOrEqualTo: history.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -6),
            bar.heightAnchor.constraint(equalToConstant: 24)
        ])
        history.onEdit = { [weak self] in self?.openEditor(for: $0) }
        history.onAction = { [weak self] entry, action in self?.useHistory(entry, action: action) }
    }

    func reopen() {
        guard let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        if window.attachedSheet == nil { focusComposer() }
    }

    @objc func focusComposer() {
        guard let window, window.attachedSheet == nil else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        if !window.isVisible { window.makeKeyAndOrderFront(nil) }
        window.makeFirstResponder(composer.editor)
    }

    @objc func focusSearch() {
        guard let window, window.attachedSheet == nil else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        if !window.isVisible { window.makeKeyAndOrderFront(nil) }
        window.makeFirstResponder(search)
    }

    @objc func submit() {
        let text = composer.editor.string
        guard hasText(text), window?.attachedSheet == nil else { return }
        do {
            if try archive.add(text) {
                draftTimer?.invalidate()
                savedDraft = ""
                composer.editor.string = ""
                composer.editor.undoManager?.removeAllActions()
                writeButton.isEnabled = false
                // Keep a new entry visible even when it would be filtered out.
                search.stringValue = ""
                try loadHistory(fromTop: true)
                setStatus("")
                focusComposer()
                scheduleBackup()
            }
        } catch {
            recordFailure(L10n.text("error.add"), error)
        }
    }

    func textDidChange(_ notification: Notification) {
        writeButton.isEnabled = hasText(composer.editor.string)
        draftTimer?.invalidate()
        let timer = Timer(timeInterval: 0.25, target: self, selector: #selector(autosaveDraft), userInfo: nil, repeats: false)
        RunLoop.main.add(timer, forMode: .common)
        draftTimer = timer
    }

    func flushDraft() throws {
        draftTimer?.invalidate()
        draftTimer = nil
        let contents = composer.editor.string
        guard contents != savedDraft else { return }
        try archive.saveDraft(contents)
        savedDraft = contents
        scheduleBackup()
    }

    @objc private func autosaveDraft() {
        do {
            try flushDraft()
            if status.stringValue == L10n.text("error.draftStatus") { setStatus("") }
        } catch {
            setStatus(L10n.text("error.draftStatus"))
        }
    }

    func applicationLeftForeground() { autosaveDraft() }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        do {
            try flushDraft()
            return true
        } catch {
            recordFailure(L10n.text("error.draft"), error)
            return false
        }
    }

    func windowDidMiniaturize(_ notification: Notification) { autosaveDraft() }

    func checkDay() {
        let day = Calendar.autoupdatingCurrent.startOfDay(for: Date())
        guard day != shownDay else { return }
        do { try loadHistory(fromTop: false) }
        catch { setStatus(L10n.text("error.refresh")) }
    }

    func controlTextDidChange(_ obj: Notification) { searchChanged() }

    @objc private func searchChanged() {
        guard search.stringValue != lastQuery else { return }
        do { try loadHistory(fromTop: true) }
        catch { recordFailure(L10n.text("error.search"), error) }
    }

    private func loadHistory(fromTop: Bool) throws {
        let query = search.stringValue
        let entries = try archive.entries(matching: query)
        canUndoDelete = try archive.canUndoDelete()
        shownDay = Calendar.autoupdatingCurrent.startOfDay(for: Date())
        lastQuery = query
        history.show(entries, fromTop: fromTop)
        empty.stringValue = query.isEmpty ? L10n.text("status.empty") : L10n.text("status.noMatches")
        empty.isHidden = !entries.isEmpty
    }

    private func openEditor(for entry: Entry) {
        guard let window, window.attachedSheet == nil else { return }
        let sheet = EditSheet(entry: entry) { [weak self] text in
            guard let self else { return }
            try self.archive.edit(id: entry.id, text: text)
            try self.loadHistory(fromTop: false)
            self.scheduleBackup()
        } completion: { [weak self] in
            self?.editorSheet = nil
        }
        editorSheet = sheet
        sheet.show(in: window)
    }

    private func useHistory(_ entry: Entry, action: HistoryView.HistoryAction) {
        switch action {
        case .copy:
            pasteboard.clearContents()
            pasteboard.setString(entry.text, forType: .string)
        case .edit:
            openEditor(for: entry)
        case .remove:
            do {
                try archive.remove(id: entry.id)
                try loadHistory(fromTop: false)
                setStatus(L10n.text("status.noteDeleted"), offerUndo: true)
                scheduleBackup()
            } catch {
                recordFailure(L10n.text("error.delete"), error)
            }
        }
    }

    @objc func undoDeletion() {
        guard window?.attachedSheet == nil else { return }
        do {
            if try archive.undoDelete() {
                try loadHistory(fromTop: false)
                setStatus(L10n.text("status.noteRecovered"))
                scheduleBackup()
            }
        } catch {
            recordFailure(L10n.text("error.undoDelete"), error)
        }
    }

    @objc func togglePin() { applyPin(!isPinned) }

    private func applyPin(_ setting: Bool) {
        window?.level = setting ? .floating : .normal
        pinButton.image = pinImage(setting)
        pinButton.contentTintColor = setting ? .controlAccentColor : .secondaryLabelColor
        let label = setting ? L10n.text("action.unpin") : L10n.text("action.pin")
        pinButton.toolTip = label
        pinButton.setAccessibilityLabel(label)
        prefs.set(setting, forKey: "KeepWindowOnTop")
    }

    private func pinImage(_ setting: Bool) -> NSImage {
        NSImage(systemSymbolName: setting ? "pin.fill" : "pin", accessibilityDescription: nil) ?? NSImage()
    }

    private func setStatus(_ message: String, offerUndo: Bool = false) {
        status.stringValue = message.isEmpty && backupWarning ? L10n.text("error.autoBackup") : message
        undoButton.isHidden = !offerUndo
    }

    private func scheduleBackup() {
        guard backupTimer == nil else { return }
        let timer = Timer(timeInterval: 60, target: self, selector: #selector(backupNow), userInfo: nil, repeats: false)
        RunLoop.main.add(timer, forMode: .common)
        backupTimer = timer
    }

    @objc func backupNow() {
        backupTimer?.invalidate()
        backupTimer = nil
        do {
            try archive.backupIfNeeded()
            backupWarning = false
            if status.stringValue == L10n.text("error.autoBackup") { setStatus("") }
        } catch {
            backupWarning = true
            if status.stringValue.isEmpty { setStatus("") }
        }
    }

    @objc func manualBackup() {
        guard let window, window.attachedSheet == nil else { return }
        let panel = NSSavePanel()
        panel.title = L10n.text("title.backup")
        panel.prompt = L10n.text("action.saveBackup")
        panel.nameFieldLabel = L10n.text("field.filename")
        panel.nameFieldStringValue = "Chernovik.sqlite3"
        panel.canCreateDirectories = true
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                try self.flushDraft()
                try self.archive.backupManually(to: url)
                self.setStatus(L10n.text("status.backupSaved"))
            } catch {
                self.recordFailure(L10n.text("error.backup"), error)
            }
        }
    }

    @objc func export() {
        guard let window, window.attachedSheet == nil else { return }
        let panel = NSSavePanel()
        panel.title = L10n.text("title.export")
        panel.prompt = L10n.text("action.exportFile")
        panel.nameFieldLabel = L10n.text("field.filename")
        panel.nameFieldStringValue = "Chernovik.txt"
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                try self.archive.exportText(to: url)
                self.setStatus(L10n.text("status.notesExported"))
            } catch {
                self.recordFailure(L10n.text("error.export"), error)
            }
        }
    }

    @objc func restore() {
        guard let window, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.title = L10n.text("title.chooseBackup")
        panel.prompt = L10n.text("action.choose")
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.confirmRestore(url)
        }
    }

    private func confirmRestore(_ url: URL) {
        guard let window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.text("title.restoreConfirm")
        alert.informativeText = L10n.text("restore.detail")
        alert.addButton(withTitle: L10n.text("action.restore"))
        alert.addButton(withTitle: L10n.text("action.cancel"))
        alert.buttons[0].hasDestructiveAction = true
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            do {
                try self.restoreArchive(from: url)
            } catch {
                self.recordFailure(L10n.text("error.restore"), error)
            }
        }
    }

    func restoreArchive(from url: URL) throws {
        try flushDraft()
        try archive.restore(from: url)
        savedDraft = try archive.draft()
        composer.editor.string = savedDraft
        composer.editor.undoManager?.removeAllActions()
        writeButton.isEnabled = hasText(savedDraft)
        search.stringValue = ""
        try loadHistory(fromTop: true)
        setStatus(L10n.text("status.notesRestored"))
        focusComposer()
    }

    func recordFailure(_ title: String, _ error: Error) {
        guard let window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = (error as? DatabaseError)?.errorDescription ?? L10n.text("error.fileAccess")
        alert.addButton(withTitle: L10n.text("action.ok"))
        if window.attachedSheet == nil {
            alert.beginSheetModal(for: window)
        } else {
            setStatus(title)
        }
    }
}
