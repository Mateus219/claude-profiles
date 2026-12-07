import AppKit

@MainActor
final class ProfileStore: ObservableObject {
    @Published private(set) var profiles: [Profile] = []
    @Published private(set) var running: [String: pid_t] = [:]
    @Published var claudeInstalled = ClaudeDesktop.isInstalled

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
                    isEmpty: contents.filter { !$0.hasPrefix(".") }.isEmpty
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
            ?? Profile(name: name, dataDir: dataDir, launcherURL: launcher, isEmpty: true)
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

    /// Moves the profile's data and its launcher to the Trash (recoverable).
    func remove(_ profile: Profile) throws {
        let fm = FileManager.default
        if let launcher = profile.launcherURL {
            try fm.trashItem(at: launcher, resultingItemURL: nil)
        }
        if fm.fileExists(atPath: profile.dataDir.path) {
            try fm.trashItem(at: profile.dataDir, resultingItemURL: nil)
        }
        reload()
    }

    func revealInFinder(_ profile: Profile) {
        let url = profile.launcherURL ?? profile.dataDir
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
