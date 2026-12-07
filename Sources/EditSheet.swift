import AppKit

final class EditSheet: NSWindowController, NSTextViewDelegate {
    let input = EditorView(placeholder: "", label: L10n.text("field.text"))
    private let entry: Entry
    private let commit: (String) throws -> Void
    private let completion: () -> Void
    private lazy var save = actionButton(L10n.text("action.save"), target: self, action: #selector(apply))
    private let message = NSTextField(wrappingLabelWithString: "")

    init(entry: Entry, commit: @escaping (String) throws -> Void, completion: @escaping () -> Void) {
        self.entry = entry
        self.commit = commit
        self.completion = completion
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 490, height: 280),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.title = L10n.text("title.edit")
        super.init(window: window)

        let root = NSView()
        let title = NSTextField(labelWithString: L10n.text("title.edit"))
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        let background = card()
        background.contentView?.addSubview(input)

        let cancel = actionButton(L10n.text("action.cancel"), target: self, action: #selector(dismiss))
        cancel.keyEquivalent = "\u{1b}"
        save.keyEquivalent = "\r"
        let buttons = NSStackView(views: [cancel, save])
        buttons.spacing = 8
        message.textColor = .systemRed
        message.isHidden = true
        root.addSubview(title)
        root.addSubview(background)
        root.addSubview(message)
        root.addSubview(buttons)
        [title, message, buttons].forEach { $0.translatesAutoresizingMaskIntoConstraints = false }
        window.contentView = root

        if let inset = background.contentView {
            NSLayoutConstraint.activate([
                input.leadingAnchor.constraint(equalTo: inset.leadingAnchor, constant: 10),
                input.trailingAnchor.constraint(equalTo: inset.trailingAnchor, constant: -10),
                input.topAnchor.constraint(equalTo: inset.topAnchor, constant: 4),
                input.bottomAnchor.constraint(equalTo: inset.bottomAnchor, constant: -4)
            ])
        }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            title.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            background.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            background.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            background.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 12),
            background.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -14),
            buttons.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            buttons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            message.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            message.trailingAnchor.constraint(lessThanOrEqualTo: buttons.leadingAnchor, constant: -10),
            message.centerYAnchor.constraint(equalTo: buttons.centerYAnchor)
        ])
        input.editor.string = entry.text
        input.editor.delegate = self
        input.editor.onSubmit = { [weak self] in self?.apply() }
        window.initialFirstResponder = input.editor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(in parent: NSWindow) {
        guard let window else { return }
        parent.beginSheet(window)
        window.makeFirstResponder(input.editor)
        input.editor.setSelectedRange(NSRange(location: (entry.text as NSString).length, length: 0))
    }

    func textDidChange(_ notification: Notification) {
        save.isEnabled = hasText(input.editor.string)
        message.isHidden = true
    }

    @objc func apply() {
        let text = input.editor.string
        guard hasText(text) else { return }
        do {
            try commit(text)
            dismiss()
        } catch {
            message.stringValue = L10n.text("error.edit")
            message.isHidden = false
        }
    }

    @objc private func dismiss() {
        guard let window, let parent = window.sheetParent else { return }
        parent.endSheet(window)
        completion()
    }
}
