import Foundation
import GRDB

/// Personal fork: dump EVERY table of the store to its own CSV file, row for row, so nothing the app has
/// banked is left out. Integer columns that look like timestamps (epoch seconds or milliseconds in a
/// column whose name says time) get an extra `<column>_local` column with the local date and time to the
/// second (`yyyy-MM-dd HH:mm:ss`). BLOBs are written as hex. Read-only; streams rows with a cursor so a
/// large raw table never sits in memory at once.
extension WhoopStore {
    public struct CsvDumpSummary: Sendable {
        public let files: [URL]
        public let rowsPerTable: [String: Int]
    }

    public nonisolated func dumpAllTablesAsCsv(into directory: URL) throws -> CsvDumpSummary {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.timeZone = .current
        local.dateFormat = "yyyy-MM-dd HH:mm:ss"

        return try registryWriter.read { db in
            let tables = try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master
                WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'
                ORDER BY name
                """)
            var files: [URL] = []
            var counts: [String: Int] = [:]
            for table in tables {
                let quoted = "\"" + table.replacingOccurrences(of: "\"", with: "\"\"") + "\""
                let columns = try Row.fetchAll(db, sql: "PRAGMA table_info(\(quoted))")
                    .map { $0["name"] as String }
                guard !columns.isEmpty else { continue }
                let timeColumns = Set(columns.filter(Self.dumpLooksLikeTimeColumn))

                let url = directory.appendingPathComponent(table + ".csv")
                FileManager.default.createFile(atPath: url.path, contents: nil)
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }

                var header: [String] = []
                for c in columns {
                    header.append(c)
                    if timeColumns.contains(c) { header.append(c + "_local") }
                }
                handle.write((header.map(Self.dumpCsvField).joined(separator: ",") + "\n").data(using: .utf8)!)

                var n = 0
                var buffer = ""
                let cursor = try Row.fetchCursor(db, sql: "SELECT * FROM \(quoted)")
                while let row = try cursor.next() {
                    var fields: [String] = []
                    for (i, c) in columns.enumerated() {
                        let value = row[i] as DatabaseValue
                        fields.append(Self.dumpRender(value))
                        if timeColumns.contains(c) {
                            fields.append(Self.dumpLocalTime(value, formatter: local))
                        }
                    }
                    buffer += fields.map(Self.dumpCsvField).joined(separator: ",") + "\n"
                    n += 1
                    if buffer.utf8.count > 1_000_000 {
                        handle.write(buffer.data(using: .utf8)!)
                        buffer = ""
                    }
                }
                if !buffer.isEmpty { handle.write(buffer.data(using: .utf8)!) }
                files.append(url)
                counts[table] = n
            }
            return CsvDumpSummary(files: files, rowsPerTable: counts)
        }
    }

    static func dumpLooksLikeTimeColumn(_ name: String) -> Bool {
        let n = name.lowercased()
        if ["ts", "ts_ms", "time", "timestamp", "start", "end", "date"].contains(n) { return true }
        return n.hasSuffix("_ts") || n.hasSuffix("ts_ms") || n.hasSuffix("_ms") && (n.contains("ts") || n.contains("time") || n.contains("start") || n.contains("end"))
            || n.hasSuffix("_at") || n.hasSuffix("time") || n.hasSuffix("timestamp")
            || n.hasPrefix("start") || n.hasPrefix("end")
    }

    static func dumpRender(_ value: DatabaseValue) -> String {
        switch value.storage {
        case .null: return ""
        case .int64(let i): return String(i)
        case .double(let d): return String(d)
        case .string(let s): return s
        case .blob(let data): return data.map { String(format: "%02x", $0) }.joined()
        }
    }

    /// Epoch seconds (1e9…1e10) or milliseconds (1e12…1e13) → local wall time to the second.
    static func dumpLocalTime(_ value: DatabaseValue, formatter: DateFormatter) -> String {
        let raw: Double
        switch value.storage {
        case .int64(let i): raw = Double(i)
        case .double(let d): raw = d
        default: return ""
        }
        let seconds: Double
        if raw >= 1e12 && raw < 1e13 { seconds = raw / 1000 }
        else if raw >= 1e9 && raw < 1e10 { seconds = raw }
        else { return "" }
        return formatter.string(from: Date(timeIntervalSince1970: seconds))
    }

    static func dumpCsvField(_ s: String) -> String {
        guard s.contains(",") || s.contains("\"") || s.contains("\n") || s.contains("\r") else { return s }
        return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
