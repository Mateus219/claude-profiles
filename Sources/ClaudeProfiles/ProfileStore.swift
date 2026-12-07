import AppKit

@MainActor
final class ProfileStore: ObservableObject {
    @Published private(set) var profiles: [Profile] = []
    @Published private(set) var running: [String: pid_t] = [:]
    @Published var claudeInstalled = ClaudeDesktop.isInstalled
    /// Shown as a progress overlay while a longer file operation runs.
    @Published private(set) var busyMessage: String?

    init() {
        reload()
    }

    // MARK: - Reading

    func reload() {
        claudeInstalled = ClaudeDesktop.isInstalled
        let fm = FileManager.default
        let root = Paths.profilesRoot
        let dirs = (try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        profiles = dirs
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map { dir in
                let name = dir.lastPathComponent
                let contents = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
                return Profile(
                    name: name,
                    dataDir: dir,
                    launcherURL: Paths.existingLauncher(for: name),
                    isEmpty: contents.filter { !$0.hasPrefix(".") }.isEmpty,
                    lastBackup: ImportManager.latestBackup(for: name)
                )
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        refreshRunning()
    }

    func refreshRunning() {
        Task.detached(priority: .utility) {
            let running = ClaudeDesktop.runningProfiles()
            await MainActor.run { self.running = running }
        }
    }

    func isRunning(_ profile: Profile) -> Bool {
        running[profile.dataDir.standardizedFileURL.path] != nil
    }

    var anyClaudeRunning: Bool { !ClaudeDesktop.runningInstances.isEmpty }

    var canImport: Bool { !profiles.isEmpty && ImportManager.hasRegularClaudeData }

    // MARK: - Changing

    @discardableResult
    func add(rawName: String) throws -> Profile {
        guard ClaudeDesktop.isInstalled else { throw ProfileError.claudeNotInstalled }
        let name = try Paths.validatedName(rawName)

        // APFS is usually case-insensitive, so compare names that way too.
        if profiles.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            throw ProfileError.alreadyExists(name)
        }
        if let existing = Paths.existingLauncher(for: name) {
            throw ProfileError.alreadyExists(existing.deletingPathExtension().lastPathComponent)
        }

        let dataDir = Paths.dataDir(for: name)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let launcher = Paths.launchersDir.appendingPathComponent(Paths.launcherFileName(for: name))
        do {
            try LauncherBuilder.build(name: name, dataDir: dataDir, at: launcher)
        } catch {
            try? FileManager.default.removeItem(at: dataDir)
            throw error
        }
        reload()
        return profiles.first { $0.name == name }
            ?? Profile(name: name, dataDir: dataDir, launcherURL: launcher, isEmpty: true, lastBackup: nil)
    }

    /// Brings the profile's window forward if it's running, otherwise starts it.
    func open(_ profile: Profile) async throws {
        if let pid = running[profile.dataDir.standardizedFileURL.path],
           let app = NSRunningApplication(processIdentifier: pid) {
            app.activate(options: [.activateAllWindows])
            return
        }
        try await ClaudeDesktop.launch(userDataDir: profile.dataDir)
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        reload()
    }

    /// Sign-in returns from the browser through a claude:// link, which macOS hands
    /// to one running Claude. Quitting the others first makes sure it reaches this profile.
    func signIn(_ profile: Profile) async throws {
        if anyClaudeRunning {
            guard await ClaudeDesktop.quitAll() else { throw ProfileError.couldNotQuitClaude }
        }
        try await open(profile)
    }

    func rebuildLauncher(_ profile: Profile) throws {
        let target = profile.launcherURL
            ?? Paths.launchersDir.appendingPathComponent(Paths.launcherFileName(for: profile.name))
        try LauncherBuilder.build(name: profile.name, dataDir: profile.dataDir, at: target)
        reload()
    }

    // MARK: - Import from the regular Claude app

    /// Replaces the profile's data with a copy of the regular Claude app's data
    /// (chats, Cowork sessions, settings, sign-in). The old data is kept for Undo Import.
    func importRegularClaude(into profile: Profile) async throws {
        guard ImportManager.hasRegularClaudeData else { throw ProfileError.noRegularClaudeData }
        // Both the regular Claude and the profile must be closed while files are copied.
        if anyClaudeRunning {
            busyMessage = "Closing Claude\u{2026}"
            guard await ClaudeDesktop.quitAll() else {
                busyMessage = nil
                throw ProfileError.couldNotQuitClaude
            }
        }
        busyMessage = "Copying from the regular Claude app\u{2026}"
        defer { busyMessage = nil }

        let name = profile.name
        let dataDir = profile.dataDir
        _ = try await Task.detached(priority: .userInitiated) {
            try ImportManager.importRegularClaude(into: name, dataDir: dataDir)
        }.value
        reload()
    }

    /// Puts back the profile's data from before the last import.
    func undoImport(_ profile: Profile) async throws {
        guard let backup = profile.lastBackup else { throw ProfileError.noBackup }

        let path = profile.dataDir.standardizedFileURL.path
        if let pid = ClaudeDesktop.runningProfiles()[path] {
            busyMessage = "Closing \u{201C}" + profile.displayName + "\u{201D}\u{2026}"
            guard await ClaudeDesktop.quit(pid: pid) else {
                busyMessage = nil
                throw ProfileError.couldNotQuitClaude
            }
        }
        busyMessage = "Restoring backup\u{2026}"
        defer { busyMessage = nil }

        let name = profile.name
        let dataDir = profile.dataDir
        _ = try await Task.detached(priority: .userInitiated) {
            try ImportManager.undo(name: name, dataDir: dataDir, backup: backup)
        }.value
        reload()
    }

    // MARK: - Removing

    /// Moves the profile's data and its launcher to the Trash (recoverable).
    func remove(_ profile: Profile) throws {
        let fm = FileManager.default
        if let launcher = profile.launcherURL {
            try fm.trashItem(at: launcher, resultingItemURL: nil)
        }
        if fm.fileExists(atPath: profile.dataDir.path) {
            try fm.trashItem(at: profile.dataDir, resultingItemURL: nil)
        }
        ImportManager.trashBackups(for: profile.name)
        reload()
    }

    func revealInFinder(_ profile: Profile) {
        let url = profile.launcherURL ?? profile.dataDir
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
