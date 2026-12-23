import Foundation
import NimbraCore

/// A key or certificate file, read for importing or made for saving: in memory alone, never
/// printed (`description`), logged or written anywhere but where the person picks.
nonisolated struct KeyFile: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var name: String
    var bytes: Data

    var description: String { "KeyFile" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: []) }

    /// The largest key or certificate file read: a key with every signature on it is far smaller.
    static let limit = 1024 * 1024

    /// Reads a picked file; nil when it is too large (never read to its end) or cannot be read.
    /// What the file picker lent is given back at once, and a copy iOS made of the file in
    /// the app's own folders is deleted. Disk.
    static func read(_ url: URL) -> KeyFile? {
        let lent = url.startAccessingSecurityScopedResource()
        defer {
            if lent { url.stopAccessingSecurityScopedResource() }
            removeCopy(url)
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var bytes = Data()
        while bytes.count <= limit {
            let more: Data?
            do { more = try handle.read(upToCount: limit + 1 - bytes.count) } catch { return nil }
            // Nil at the end of the file, which is no failure.
            guard let more, !more.isEmpty else { break }
            bytes.append(more)
        }
        return bytes.count <= limit ? KeyFile(name: url.lastPathComponent, bytes: bytes) : nil
    }

    /// Deletes `url` when it is a copy inside the app's own container (iOS's Inbox and
    /// temporary folders), never the person's own file.
    static func removeCopy(_ url: URL, home: URL = URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory), temporary: URL = FileManager.default.temporaryDirectory) {
        func path(_ url: URL) -> String { url.resolvingSymlinksInPath().standardizedFileURL.path(percentEncoded: false) }
        let file = path(url)
        let copies = [temporary, home.appending(path: "tmp"), home.appending(path: "Documents/Inbox")]
        guard copies.contains(where: { folder in
            let folder = path(folder)
            return file.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
        }) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// A key as text, as copied from somewhere: nothing else of the clipboard is taken.
    static func armored(_ text: String) -> KeyFile? {
        guard text.utf8.count <= limit, text.contains("-----BEGIN PGP ") else { return nil }
        return KeyFile(name: "", bytes: Data(text.utf8))
    }

    /// What a key's file is called: "OpenPGP_0x<the fingerprint's last 16>.asc", and
    /// "…_secret.asc" for a backup of the secret key.
    static func name(_ fingerprint: String, backup: Bool) -> String {
        let id = fingerprint.filter { !$0.isWhitespace }.suffix(16)
        return backup ? "OpenPGP_0x\(id)_secret.asc" : "OpenPGP_0x\(id).asc"
    }

    /// Whether a file is shaped like a `.p12`: the outer SEQUENCE of its DER as long as the
    /// file (or of no stated length), holding version 3 and then the contents' SEQUENCE
    /// (RFC 7292). The engine answers "wrong password" for a file that is no `.p12` at all,
    /// so that is told apart here, before any password is blamed. It reads nothing else.
    static func isPKCS12(_ data: Data) -> Bool {
        let bytes = [UInt8](data.prefix(16))
        guard bytes.count >= 8, bytes[0] == 0x30 else { return false }
        var start = 2
        if bytes[1] & 0x80 != 0 {
            let count = Int(bytes[1] & 0x7F)
            guard count <= 4 else { return false }
            start += count
            if count > 0 {
                let length = bytes[2..<start].reduce(0) { $0 << 8 | Int($1) }
                guard start + length <= data.count else { return false }
            }
        } else {
            guard start + Int(bytes[1]) <= data.count else { return false }
        }
        guard bytes.count >= start + 4 else { return false }
        return Array(bytes[start..<(start + 4)]) == [0x02, 0x01, 0x03, 0x30]
    }
}

nonisolated extension OpenPgpKey {
    /// Its first and last groups, for a row: "8F2A … 94A7".
    var shortFingerprint: String {
        let groups = Self.groups(fingerprint)
        guard groups.count > 2 else { return fingerprint }
        return "\(groups[0]) … \(groups[groups.count - 1])"
    }

    /// A fingerprint's groups of four, as people read them to each other; one already in
    /// groups (or a certificate's, in pairs) as it is.
    static func groups(_ fingerprint: String) -> [String] {
        let parts = fingerprint.split(whereSeparator: \.isWhitespace).map(String.init)
        guard parts.count == 1, let whole = parts.first, !whole.contains(":") else { return parts }
        let letters = Array(whole)
        return stride(from: 0, to: letters.count, by: 4).map { String(letters[$0..<min($0 + 4, letters.count)]) }
    }

    /// Who it is for: the name in its first user id, else its address.
    var ownerName: String {
        let id = userIds.first ?? ""
        let name = id.split(separator: "<", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? (addresses.first ?? id) : trimmed
    }
}
