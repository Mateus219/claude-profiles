import Foundation

/// A copy of a profile's data, saved right before an import replaced it.
struct ImportBackup: Hashable {
    /// .../Claude-Profiles/.backups/<profile>/<yyyyMMdd-HHmmss>
    let url: URL
    let date: Date

    /// The profile's data folder as it was before the import.
    var dataURL: URL { url.appendingPathComponent("data", isDirectory: true) }
}

/// Copies the regular Claude app's data into a profile, and puts it back on undo.
///
/// The regular Claude app keeps its data in ~/Library/Application Support/Claude.
/// Importing copies that folder (an APFS clone, so it's fast and takes almost no
/// extra space) into the profile's folder. The profile's previous folder is moved to
/// .backups first, so an import can always be undone.
///
/// These functions do file work only. Callers must make sure Claude isn't running.
enum ImportManager {
    private static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()

    static var hasRegularClaudeData: Bool {
        FileManager.default.fileExists(atPath: Paths.regularClaudeData.path)
    }

    /// Backups of one profile, oldest first.
    static func backups(for name: String) -> [ImportBackup] {
        let dir = Paths.backupsRoot.appendingPathComponent(name, isDirectory: true)
        let items = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )) ?? []
        return items
            .compactMap { url -> ImportBackup? in
                guard let date = stampFormatter.date(from: url.lastPathComponent) else { return nil }
                return ImportBackup(url: url, date: date)
            }
            .sorted { $0.date < $1.date }
    }

    static func latestBackup(for name: String) -> ImportBackup? {
        backups(for: name).last
    }

    @discardableResult
    static func importRegularClaude(into name: String, dataDir: URL) throws -> ImportBackup {
        let fm = FileManager.default
        let source = Paths.regularClaudeData
        guard fm.fileExists(atPath: source.path) else { throw ProfileError.noRegularClaudeData }

        let now = Date()
        let backup = ImportBackup(
            url: Paths.backupsRoot
                .appendingPathComponent(name, isDirectory: true)
                .appendingPathComponent(stampFormatter.string(from: now), isDirectory: true),
            date: now
        )
        try fm.createDirectory(at: backup.url, withIntermediateDirectories: true)

        // 1. Keep what the profile has now
        if fm.fileExists(atPath: dataDir.path) {
            try fm.moveItem(at: dataDir, to: backup.dataURL)
        } else {
            try fm.createDirectory(at: backup.dataURL, withIntermediateDirectories: true)
        }

        // 2. Copy the regular Claude data in; put everything back if that fails
        do {
            try fm.copyItem(at: source, to: dataDir)
        } catch {
            try? fm.removeItem(at: dataDir)
            try? fm.moveItem(at: backup.dataURL, to: dataDir)
            try? fm.removeItem(at: backup.url)
            throw error
        }

        // 3. Lock files belong to the regular Claude instance, not to the copy
        let items = (try? fm.contentsOfDirectory(atPath: dataDir.path)) ?? []
        for item in items where item.hasPrefix("Singleton") || item == "lockfile" {
            try? fm.removeItem(at: dataDir.appendingPathComponent(item))
        }
        return backup
    }

    /// Restores the backup. The data the profile has now goes to the Trash.
    static func undo(name: String, dataDir: URL, backup: ImportBackup) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: backup.dataURL.path) else { throw ProfileError.noBackup }

        if fm.fileExists(atPath: dataDir.path) {
            try fm.trashItem(at: dataDir, resultingItemURL: nil)
        }
        try fm.moveItem(at: backup.dataURL, to: dataDir)
        try? fm.removeItem(at: backup.url)

        let parent = backup.url.deletingLastPathComponent()
        if (try? fm.contentsOfDirectory(atPath: parent.path))?.isEmpty == true {
            try? fm.removeItem(at: parent)
        }
    }

    /// Moves all backups of a profile to the Trash (used when the profile is removed).
    static func trashBackups(for name: String) {
        let dir = Paths.backupsRoot.appendingPathComponent(name, isDirectory: true)
        if FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.trashItem(at: dir, resultingItemURL: nil)
        }
    }
}
