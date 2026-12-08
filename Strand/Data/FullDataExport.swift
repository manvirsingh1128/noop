import Foundation
import ZIPFoundation
import WhoopStore

/// Personal fork: "Esporta tutti i dati". Every table NOOP stores becomes its own CSV (heart rate,
/// R-R intervals, sleep, temperature, motion, workouts, daily scores …), each row kept exactly as
/// stored, with time columns also written as local date-time to the second. Zipped and handed to the
/// share sheet (iOS) / save panel (macOS).
enum FullDataExport {
    enum Result {
        case exported(tables: Int, rows: Int)
        case failure(String)
    }

    @MainActor
    static func run(repo: Repository) async -> Result {
        guard let store = await repo.storeHandle() else { return .failure("Impossibile aprire il database.") }
        _ = await repo.checkpointForBackup()
        let stamp = FileExport.timestamp()
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("noop-dati-\(stamp)", isDirectory: true)
        let zipURL = FileManager.default.temporaryDirectory.appendingPathComponent("noop-tutti-i-dati-\(stamp).zip")
        do {
            try? FileManager.default.removeItem(at: base)
            try? FileManager.default.removeItem(at: zipURL)
            let summary = try await Task.detached(priority: .userInitiated) { () throws -> WhoopStore.CsvDumpSummary in
                let s = try store.dumpAllTablesAsCsv(into: base)
                let readme = """
                NOOP – esportazione completa (\(stamp))

                Un file CSV per ogni tabella del database di NOOP, con tutte le righe salvate.
                Le colonne con l'ora hanno accanto una colonna "_local" con data e ora locale al secondo.

                Righe per tabella:
                \(s.rowsPerTable.sorted { $0.key < $1.key }.map { "  \($0.key): \($0.value)" }.joined(separator: "\n"))
                """
                try readme.write(to: base.appendingPathComponent("LEGGIMI.txt"), atomically: true, encoding: .utf8)
                try FileManager.default.zipItem(at: base, to: zipURL, shouldKeepParent: true)
                try? FileManager.default.removeItem(at: base)
                return s
            }.value
            FileExport.exportFile(at: zipURL)
            return .exported(tables: summary.files.count, rows: summary.rowsPerTable.values.reduce(0, +))
        } catch {
            return .failure("Esportazione non riuscita: \(error.localizedDescription)")
        }
    }
}
