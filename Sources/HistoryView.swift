import AppKit

private enum HistoryRow {
    case day(Date)
    case entry(Entry)
}

final class HistoryView: NSScrollView, NSTableViewDataSource, NSTableViewDelegate {
    private let table = NSTableView()
    private let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Notes"))
    private var rows: [HistoryRow] = []
    private var measured: [Int: CGFloat] = [:]
    private let clock = DateFormatter()
    private let dateLabel = DateFormatter()
    private var layoutWidth: CGFloat = 0

    var onEdit: ((Entry) -> Void)?
    var onAction: ((Entry, HistoryAction) -> Void)?

    enum HistoryAction: CaseIterable {
        case copy, edit, remove

        var title: String {
            switch self {
            case .copy: return L10n.text("action.copy")
            case .edit: return L10n.text("action.edit")
            case .remove: return L10n.text("action.delete")
            }
        }
    }

    var visibleEntries: [Entry] {
        rows.compactMap {
            guard case .entry(let entry) = $0 else { return nil }
            return entry
        }
    }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        table.backgroundColor = .clear
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.headerView = nil
        table.selectionHighlightStyle = .none
        table.style = .plain
        table.focusRingType = .none
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.rowSizeStyle = .custom
        table.addTableColumn(column)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(editClickedRow)
        table.setAccessibilityLabel(L10n.text("field.history"))
        documentView = table

        clock.locale = L10n.locale
        clock.dateFormat = "HH:mm"
        dateLabel.locale = L10n.locale
        dateLabel.setLocalizedDateFormatFromTemplate("d MMMM yyyy")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let width = floor(contentView.bounds.width)
        guard width > 0, width != layoutWidth else { return }
        layoutWidth = width
        column.width = width
        table.setFrameSize(NSSize(width: width, height: table.frame.height))
        measured.removeAll(keepingCapacity: true)
        table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: rows.indices))
    }

    func show(_ entries: [Entry], fromTop: Bool) {
        let calendar = Calendar.autoupdatingCurrent
        rows.removeAll(keepingCapacity: true)
        measured.removeAll(keepingCapacity: true)
        var lastDay: Date?
        for entry in entries {
            let day = calendar.startOfDay(for: entry.created)
            if day != lastDay {
                rows.append(.day(day))
                lastDay = day
            }
            rows.append(.entry(entry))
        }
        table.reloadData()
        if fromTop {
            contentView.scroll(to: .zero)
            reflectScrolledClipView(contentView)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }
    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        if case .day = rows[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch rows[row] {
        case .day:
            return 32
        case .entry(let entry):
            if let height = measured[row] { return height }
            let textWidth = max(100, layoutWidth - EntryRow.textIndent - EntryRow.trailing)
            let height = max(38, EntryRow.height(for: entry.text, width: textWidth) + 20)
            measured[row] = height
            return height
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .day(let day):
            let calendar = Calendar.autoupdatingCurrent
            let title: String
            if calendar.isDateInToday(day) {
                title = L10n.text("day.today")
            } else if calendar.isDateInYesterday(day) {
                title = L10n.text("day.yesterday")
            } else {
                title = dateLabel.string(from: day)
            }
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 12, weight: .semibold)
            label.textColor = .secondaryLabelColor
            label.translatesAutoresizingMaskIntoConstraints = false
            let view = NSView()
            view.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
                label.centerYAnchor.constraint(equalTo: view.centerYAnchor)
            ])
            return view
        case .entry(let entry):
            let id = NSUserInterfaceItemIdentifier("Note")
            let cell = tableView.makeView(withIdentifier: id, owner: nil) as? EntryRow ?? EntryRow()
            cell.identifier = id
            cell.show(entry, time: clock.string(from: entry.created))
            cell.onAction = { [weak self] action in self?.onAction?(entry, action) }
            cell.onDoubleClick = { [weak self] in self?.onEdit?(entry) }
            return cell
        }
    }

    @objc private func editClickedRow() {
        let row = table.clickedRow
        guard rows.indices.contains(row), case .entry(let entry) = rows[row] else { return }
        onEdit?(entry)
    }
}

private final class EntryRow: NSView {
    static let textIndent: CGFloat = 62
    static let trailing: CGFloat = 9
    private static let font = NSFont.systemFont(ofSize: 14)
    private let time = NSTextField(labelWithString: "")
    private let body = SelectableEntryText()
    var onAction: ((HistoryView.HistoryAction) -> Void)?
    var onDoubleClick: (() -> Void)?

    init() {
        super.init(frame: .zero)
        time.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        time.textColor = .secondaryLabelColor
        time.translatesAutoresizingMaskIntoConstraints = false
        body.translatesAutoresizingMaskIntoConstraints = false
        body.isEditable = false
        body.isSelectable = true
        body.isRichText = false
        body.drawsBackground = false
        body.textContainerInset = .zero
        body.textContainer?.lineFragmentPadding = 0
        body.textContainer?.widthTracksTextView = true
        body.textContainer?.heightTracksTextView = true
        body.onDoubleClick = { [weak self] in self?.onDoubleClick?() }
        body.makeMenu = { [weak self] in self?.entryMenu() }
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false

        addSubview(time)
        addSubview(body)
        addSubview(line)
        NSLayoutConstraint.activate([
            time.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            time.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            body.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.textIndent),
            body.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.trailing),
            body.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            body.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.trailing),
            line.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ entry: Entry, time: String) {
        self.time.stringValue = time
        self.time.setAccessibilityLabel(L10n.format("format.createdAt", time))
        body.string = entry.text
        body.font = Self.font
        body.textColor = .labelColor
        body.setSelectedRange(NSRange(location: 0, length: 0))
    }

    static func height(for text: String, width: CGFloat) -> CGFloat {
        let storage = NSTextStorage(string: text, attributes: [.font: font])
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        layout.ensureLayout(for: container)
        return ceil(max(layout.usedRect(for: container).maxY, layout.extraLineFragmentUsedRect.maxY))
    }

    override func menu(for event: NSEvent) -> NSMenu? { entryMenu() }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onDoubleClick?() } else { super.mouseDown(with: event) }
    }

    private func entryMenu() -> NSMenu {
        let menu = NSMenu()
        for action in HistoryView.HistoryAction.allCases {
            if action == .remove { menu.addItem(.separator()) }
            let item = NSMenuItem(title: action.title, action: #selector(useMenu(_:)), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    @objc private func useMenu(_ item: NSMenuItem) {
        guard let action = HistoryView.HistoryAction.allCases.first(where: { $0.title == item.title }) else { return }
        onAction?(action)
    }
}

private final class SelectableEntryText: NSTextView {
    var onDoubleClick: (() -> Void)?
    var makeMenu: (() -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? { makeMenu?() }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onDoubleClick?() } else { super.mouseDown(with: event) }
    }
}
