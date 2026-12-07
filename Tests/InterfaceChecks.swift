import AppKit
import Darwin

struct CheckFailure: Error {
    let message: String
}

func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    if try !condition() { throw CheckFailure(message: message) }
}

@main @MainActor struct InterfaceChecks {
    static func main() {
        do {
            try run()
        } catch {
            FileHandle.standardError.write(Data(("Сбой проверки окна: \(error)\n").utf8))
            exit(1)
        }
    }

    static func run() throws {
        umask(0o077)
        NSApplication.shared.setActivationPolicy(.accessory)
        let path = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let russian = CommandLine.arguments.contains("russian")
        let reload = CommandLine.arguments.contains("reopen")
        let suite = "org.chernovik.mac.tests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let pasteboard = NSPasteboard.withUniqueName()
        let archive = try Archive(directory: path)
        let controller = try MainWindow(archive: archive, prefs: defaults, rememberFrame: false, pasteboard: pasteboard)
        let window = controller.window!
        controller.reopen()
        window.contentView?.layoutSubtreeIfNeeded()
        defer {
            window.close()
            pasteboard.releaseGlobally()
            defaults.removePersistentDomain(forName: suite)
        }

        try check(window.firstResponder === controller.composer.editor, "фокус при открытии")
        let names = russian ? ["Черновик", "Новая запись…", "Поиск по записям"] :
            ["Chernovik", "New note…", "Search notes"]
        try check([window.title, controller.composer.editor.placeholder, controller.search.placeholderString ?? ""] == names,
                  "System language loads the correct window strings")
        if russian {
            print("OK: macOS language preference loaded Russian resources")
            return
        }
        if reload {
            try check(controller.composer.editor.string == "Остался после выхода", "черновик в новом процессе")
            try check(controller.history.visibleEntries.map(\.text) == ["Две строки\nпосле правки"], "лента в новом процессе")
            print("OK: новый процесс открыл сохранённую историю и черновик")
            return
        }

        let input = controller.composer.editor
        input.insertText("Демозаметка, +1 202-555-0148", replacementRange: input.selectedRange())
        input.keyDown(with: enter(in: window))
        try check(input.string.isEmpty && window.firstResponder === input, "Enter сохраняет и оставляет фокус")
        try check(controller.history.visibleEntries.count == 1, "первая запись отображается")

        input.insertText("Две строки", replacementRange: input.selectedRange())
        input.keyDown(with: enter(in: window, shift: true))
        let secondLine = "Дело А00-1234/2026 " + String(repeating: "длинная строка ", count: 20)
        input.insertText(secondLine, replacementRange: input.selectedRange())
        input.keyDown(with: enter(in: window))
        let body = "Две строки\n" + secondLine
        try check(controller.history.visibleEntries.first?.text == body, "Shift+Enter переносит строку, новая запись сверху")
        try check(!controller.isPinned, "закрепление выключено по умолчанию")
        controller.togglePin()
        try check(window.level == .floating, "закрепление")
        controller.togglePin()
        try check(window.level == .normal, "снятие закрепления")

        for (query, result) in [("ДЕМОЗАМ", "Демозаметка, +1 202-555-0148"),
                                ("555-0148", "Демозаметка, +1 202-555-0148"), ("1234/2026", body)] {
            search(query, in: controller)
            try check(controller.history.visibleEntries.map(\.text) == [result], "живой поиск")
        }
        search("НЕ СОВПАЛО", in: controller)
        try check(controller.history.visibleEntries.isEmpty, "нет совпадений")
        search("", in: controller)
        try check(controller.history.visibleEntries.count == 2, "возврат к ленте")

        window.contentView?.layoutSubtreeIfNeeded()
        let table = controller.history.documentView as! NSTableView
        table.layoutSubtreeIfNeeded()
        try check(table.numberOfRows == 3, "заголовок даты и две строки истории")
        let row = table.view(atColumn: 0, row: 1, makeIfNecessary: true)!
        var selectable = row.subviews.compactMap { $0 as? NSTextView }.first!
        row.layoutSubtreeIfNeeded()
        try check(selectable.string == body && selectable.isSelectable && !selectable.isEditable, "выделяемый многострочный текст")
        try check(table.rect(ofRow: 1).height > 60, "длинная запись занимает несколько строк")
        window.setContentSize(NSSize(width: 390, height: 460))
        window.contentView?.layoutSubtreeIfNeeded()
        try check(table.rect(ofRow: 1).height > 100, "перенос строк после изменения ширины")

        let resizedRow = table.view(atColumn: 0, row: 1, makeIfNecessary: true)!
        selectable = resizedRow.subviews.compactMap { $0 as? NSTextView }.first!
        window.makeFirstResponder(selectable)
        selectable.setSelectedRange(NSRange(location: 0, length: 3))
        let textFormats = selectable.writablePasteboardTypes.filter {
            $0 == .string || $0.rawValue == "NSStringPboardType"
        }
        pasteboard.declareTypes(textFormats, owner: nil)
        try check(selectable.writeSelection(to: pasteboard, types: textFormats), "копирование выделения средствами AppKit")
        let selection = textFormats.compactMap { pasteboard.string(forType: $0) }.first
        try check(selection == "Две", "скопирован выделенный фрагмент")
        let event = mouse(in: window, .rightMouseDown, count: 1)
        let menu = selectable.menu(for: event)!
        try check(menu.items.filter { !$0.isSeparatorItem }.map(\.title) == ["Copy", "Edit", "Delete"], "контекстное меню")
        use("Copy", menu: menu)
        try check(pasteboard.string(forType: .string) == body, "копирование записи целиком")

        selectable.mouseDown(with: mouse(in: window, .leftMouseDown, count: 2))
        let sheet = controller.editorSheet!
        let originalDate = controller.history.visibleEntries[0].created
        sheet.input.editor.string = "Две строки\nпосле правки"
        sheet.apply()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
        try check(controller.history.visibleEntries[0].text == "Две строки\nпосле правки", "двойной щелчок и правка")
        try check(controller.history.visibleEntries[0].created == originalDate, "исходное время после правки")

        search("ДЕМОЗАМ", in: controller)
        let deletionRow = table.view(atColumn: 0, row: 1, makeIfNecessary: true)!
        use("Delete", menu: deletionRow.menu(for: event)!)
        try check(controller.history.visibleEntries.isEmpty && controller.canUndoDelete, "удаление из меню")
        controller.undoDeletion()
        try check(controller.history.visibleEntries.count == 1, "отмена удаления")
        let returnedRow = table.view(atColumn: 0, row: 1, makeIfNecessary: true)!
        use("Delete", menu: returnedRow.menu(for: event)!)
        search("", in: controller)

        controller.focusComposer()
        input.insertText("Автосохранение", replacementRange: input.selectedRange())
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
        try check(archive.draft() == "Автосохранение", "автосохранение во время ввода")
        input.setSelectedRange(NSRange(location: 0, length: (input.string as NSString).length))
        input.insertText("Остался после выхода", replacementRange: input.selectedRange())
        window.performClose(nil)
        try check(!window.isVisible && archive.draft() == "Остался после выхода", "закрытие немедленно сохраняет черновик")
        controller.reopen()
        try check(window.isVisible && window.firstResponder === input, "повторное открытие возвращает фокус")
        print("OK: AppKit, Enter и Shift+Enter, лента, поиск, закрепление, выделение, меню, правка, удаление и черновик")
    }

    static func search(_ query: String, in controller: MainWindow) {
        controller.search.stringValue = query
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    }

    static func use(_ title: String, menu: NSMenu) {
        menu.performActionForItem(at: menu.items.firstIndex { $0.title == title }!)
    }

    static func enter(in window: NSWindow, shift: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? .shift : [],
                         timestamp: 0, windowNumber: window.windowNumber, context: nil,
                         characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
    }

    static func mouse(in window: NSWindow, _ type: NSEvent.EventType, count: Int) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                           clickCount: count, pressure: 1)!
    }
}
