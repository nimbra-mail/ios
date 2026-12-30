import Foundation

/// A short list Search keeps on this device: the recent searches, the mail read last. They say
/// who and what someone looks for, so not in the app's defaults: one file each, readable by
/// this app only (0600), encrypted while the iPhone is locked (complete file protection) and
/// out of every backup.
nonisolated struct KeptList<Item: Codable & Sendable>: Sendable {
    /// Nil keeps nothing (the sample mail, previews).
    var file: URL?

    static var nowhere: KeptList { KeptList(file: nil) }

    static func app(_ name: String) -> KeptList {
        KeptList(file: URL.applicationSupportDirectory.appending(path: "\(name).json", directoryHint: .notDirectory))
    }

    /// What was kept, newest first; none when it cannot be read. Disk.
    func load() -> [Item] {
        guard let file, let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([Item].self, from: data)) ?? []
    }

    /// Writes `items` over what was kept; none removes the file. Disk.
    func save(_ items: [Item]) {
        guard var file else { return }
        guard !items.isEmpty else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? data.write(to: file, options: [.atomic, .completeFileProtection])) != nil else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? file.setResourceValues(values)
    }
}
