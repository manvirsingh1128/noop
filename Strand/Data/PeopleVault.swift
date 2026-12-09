import Foundation
import CryptoKit

/// Personal fork: the private "Persone" notes — people and what you think of them over time.
///
/// Everything is stored ENCRYPTED with a key derived from the user's code (AES-GCM, HKDF-SHA256 with a
/// random salt). The code itself is never stored: a wrong code simply fails to decrypt. The encrypted
/// file is copied into the backup folder by every daily backup, so it can be restored after reinstalling
/// when that folder is outside the app (iCloud Drive or another Files location).
struct PeopleEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    /// 1 (male) … 5 (benissimo).
    var feeling: Int
    var text: String
}

struct PeoplePerson: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var relation: String
    /// When you met / since when you know them.
    var since: Date?
    /// How you met, free text.
    var howMet: String = ""
    /// What you think of them overall, kept up to date by hand.
    var summary: String = ""
    var entries: [PeopleEntry] = []

    var lastEntry: PeopleEntry? { entries.max { $0.date < $1.date } }
    var averageFeeling: Double? {
        guard !entries.isEmpty else { return nil }
        return Double(entries.map(\.feeling).reduce(0, +)) / Double(entries.count)
    }
}

enum PeopleVault {
    static let backupFileName = "noop-persone.vault"
    static let relations = ["Amico", "Famiglia", "Partner", "Lavoro", "Scuola", "Conoscente", "Altro"]
    static let feelings: [(emoji: String, label: String)] = [
        ("😡", "Male"), ("😕", "Così così"), ("😐", "Neutro"), ("🙂", "Bene"), ("😍", "Benissimo"),
    ]

    private static let magic = Data("NPV1".utf8)

    enum VaultError: Error { case wrongCode, corrupt }

    static func encryptedFileURL() -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(backupFileName)
    }

    static var exists: Bool {
        guard let url = encryptedFileURL() else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    // MARK: Crypto

    private static func key(code: String, salt: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(code.utf8)),
                               salt: salt, info: Data("noop.people.v1".utf8), outputByteCount: 32)
    }

    static func encrypt(_ people: [PeoplePerson], code: String) throws -> Data {
        var salt = Data(count: 16)
        for i in 0..<16 { salt[i] = UInt8.random(in: 0...255) }
        let plain = try JSONEncoder().encode(people)
        let box = try AES.GCM.seal(plain, using: key(code: code, salt: salt))
        guard let combined = box.combined else { throw VaultError.corrupt }
        return magic + salt + combined
    }

    static func decrypt(_ data: Data, code: String) throws -> [PeoplePerson] {
        guard data.count > 4 + 16, data.prefix(4) == magic else { throw VaultError.corrupt }
        let salt = data.subdata(in: 4..<20)
        let combined = data.subdata(in: 20..<data.count)
        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            let plain = try AES.GCM.open(box, using: key(code: code, salt: salt))
            return try JSONDecoder().decode([PeoplePerson].self, from: plain)
        } catch {
            throw VaultError.wrongCode
        }
    }

    // MARK: Disk

    static func load(code: String) throws -> [PeoplePerson] {
        guard let url = encryptedFileURL() else { throw VaultError.corrupt }
        return try decrypt(Data(contentsOf: url), code: code)
    }

    static func save(_ people: [PeoplePerson], code: String) throws {
        guard let url = encryptedFileURL() else { throw VaultError.corrupt }
        let data = try encrypt(people, code: code)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }

    /// Restore the encrypted file from the backup folder. Returns true when a copy was found and written;
    /// the code is checked afterwards, when the user unlocks.
    static func restoreFromBackupFolder() -> Bool {
        guard let data = FolderBackup.readFromBackupFolder(named: backupFileName),
              data.prefix(4) == magic, let url = encryptedFileURL() else { return false }
        do {
            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            #else
            try data.write(to: url, options: .atomic)
            #endif
            return true
        } catch {
            return false
        }
    }
}
