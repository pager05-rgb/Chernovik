import Darwin
import Foundation
import SQLite3

struct CheckFailure: Error {
    let message: String
}

func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    if try !condition() { throw CheckFailure(message: message) }
}

@main struct StorageChecks {
    static func main() throws {
        umask(0o077)
        let path = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        if CommandLine.arguments.count == 3 {
            let archive = try Archive(directory: path)
            try archive.add("После сбоя")
            try archive.saveDraft("Черновик после сбоя")
            // Deliberately leave a committed WAL without running destructors.
            _exit(0)
        }
        try checkStorage(at: path)
        print("OK: SQLite, поиск, транзакции, копии, восстановление, экспорт, аварийный выход")
    }

    static func checkStorage(at path: URL) throws {
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let directory = path.appendingPathComponent("Данные")
        let date = Date(timeIntervalSince1970: 1_750_000_000)
        let original = "Демозаметка, +1 202-555-0148\nДело А00-1234/2026"
        let edited = original + "\nСумма «10 000 ₽»"
        let backup = path.appendingPathComponent("резерв.sqlite3")
        let export = path.appendingPathComponent("записи.txt")
        let invalid = path.appendingPathComponent("не копия.sqlite3")
        do {
            let archive = try Archive(directory: directory)
            try check(archive.entries().isEmpty, "новый архив пуст")
            try archive.saveDraft("Черновая строка\nвторая")
            try check(!archive.add(" \t\n "), "пустая запись отклонена")
            try check(archive.draft() == "Черновая строка\nвторая", "пустой ввод не очищает черновик")

            try archive.add("Более ранняя запись", at: date.addingTimeInterval(-86_400))
            try archive.add(original, at: date)
            try check(archive.draft().isEmpty, "добавление атомарно очищает черновик")
            let entry = try archive.entries()[0]
            try check(archive.entries().map(\.text) == [original, "Более ранняя запись"], "порядок сверху вниз")
            for fragment in ["МОЗАМ", "555-01", "а00-1234", "1234/2026", "+1 202"] {
                try check(archive.entries(matching: fragment) == [entry], "фрагмент находится")
            }
            try check(archive.entries(matching: "ОТСУТСТВУЕТ").isEmpty, "нет ложных совпадений")
            try check(archive.entries(matching: " ").count == 2, "пробел участвует в поиске")
            try check(archive.entries(matching: "Демозаметка ").isEmpty, "пробел в конце фрагмента учитывается")
            try check(archive.entries(matching: "").count == 2, "очистка поиска")
            try archive.edit(id: entry.id, text: edited)
            try check(archive.entries()[0].created == date, "редактирование сохраняет время")
            try archive.remove(id: entry.id)
            try check(archive.entries().count == 1 && archive.canUndoDelete(), "удаление и доступность отмены")
            try check(archive.undoDelete(), "отмена удаления")
            try check(archive.entries()[0] == Entry(id: entry.id, text: edited, created: date), "отмена сохраняет ID и время")
            try check(!archive.undoDelete(), "повторная отмена без эффекта")

            try archive.saveDraft("Незаконченный 📝")
            try archive.backupManually(to: backup)
            let daily = try archive.backupIfNeeded(on: date)
            try check(daily != nil && archive.backupIfNeeded(on: date) == nil, "одна автоматическая копия за день")
            try archive.exportText(to: export)
            let exportText = try String(contentsOf: export, encoding: .utf8)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "ru_RU")
            formatter.dateFormat = "dd.MM.yyyy  HH:mm:ss  XXXXX"
            try check(exportText.contains(edited) && exportText.contains(formatter.string(from: date)), "экспорт UTF-8 и дата")
            try check(exportText.hasSuffix(edited + "\n"), "экспорт по времени от старых к новым")
            try check(!exportText.contains("Незаконченный"), "черновик не экспортируется")
            try check(!FileManager.default.fileExists(atPath: backup.path + "-wal"), "копия автономна")

            do {
                try archive.backupManually(to: archive.databaseURL)
                throw CheckFailure(message: "защита от перезаписи активной базы")
            } catch DatabaseError.protectedLocation {}
            do {
                _ = try Archive(directory: directory)
                throw CheckFailure(message: "защита от второго экземпляра")
            } catch DatabaseError.alreadyOpen {}
        }

        do {
            let archive = try Archive(directory: directory)
            try check(archive.entries()[0].text == edited, "повторное открытие сохраняет записи")
            try check(archive.draft() == "Незаконченный 📝", "повторное открытие сохраняет черновик")
            try archive.add("После резервной копии")
            try Data("ломаный файл".utf8).write(to: invalid)
            do {
                try archive.restore(from: invalid)
                throw CheckFailure(message: "чужой файл принят за резервную копию")
            } catch is DatabaseError {}
            try check(archive.entries().count == 3, "неудачное восстановление сохраняет архив")
            let safety = try archive.restore(from: backup)
            try check(archive.entries().count == 2 && archive.entries()[0].text == edited, "восстановление копии")
            try check(archive.draft() == "Незаконченный 📝", "черновик восстанавливается вместе с архивом")
            try archive.restore(from: safety)
            try check(archive.entries()[0].text == "После резервной копии", "восстановление из защитной копии")
        }

        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        child.arguments = [directory.path, "abrupt"]
        try child.run()
        child.waitUntilExit()
        try check(child.terminationStatus == 0, "дочерний процесс записал данные")
        let archive = try Archive(directory: directory)
        try check(archive.entries()[0].text == "После сбоя", "запись переживает резкое завершение")
        try check(archive.draft() == "Черновик после сбоя", "сохранённый черновик переживает резкое завершение")
    }
}
