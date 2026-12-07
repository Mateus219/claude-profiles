import AppKit

/// Everything that talks to the installed Claude Desktop app.
enum ClaudeDesktop {
    static let bundleIdentifier = "com.anthropic.claudefordesktop"

    /// Location of Claude.app, resolved by Launch Services.
    static var appURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }

    static var isInstalled: Bool { appURL != nil }

    static var runningInstances: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
    }

    /// Claude's own icon, read from the local install (never bundled with this project).
    static let icon: NSImage? = {
        guard let url = appURL else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }()

    /// The .icns file inside the installed Claude.app, used for generated launchers.
    static var iconFileURL: URL? {
        guard let app = appURL else { return nil }
        let resources = app.appendingPathComponent("Contents/Resources", isDirectory: true)
        if let bundle = Bundle(url: app),
           let name = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String {
            let file = name.hasSuffix(".icns") ? name : name + ".icns"
            let url = resources.appendingPathComponent(file)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)) ?? []
        return files.first { $0.pathExtension == "icns" }
    }

    /// Starts a new, independent Claude instance that keeps its data in `userDataDir`.
    static func launch(userDataDir: URL) async throws {
        guard let app = appURL else { throw ProfileError.claudeNotInstalled }
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.activates = true
        config.arguments = ["--user-data-dir=\(userDataDir.path)"]
        _ = try await NSWorkspace.shared.openApplication(at: app, configuration: config)
    }

    /// Asks every running Claude instance to quit and waits until they are gone.
    @discardableResult
    static func quitAll(timeout: TimeInterval = 15) async -> Bool {
        for app in runningInstances { app.terminate() }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if runningInstances.isEmpty { return true }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        return runningInstances.isEmpty
    }

    /// Asks one Claude instance to quit and waits until it's gone.
    static func quit(pid: pid_t, timeout: TimeInterval = 15) async -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return true }
        app.terminate()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if app.isTerminated { return true }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        return app.isTerminated
    }

    /// Running Claude profiles: data folder path -> pid of that instance's main process
    /// (read from the `--user-data-dir=` argument of the Claude processes).
    static func runningProfiles() -> [String: pid_t] {
        guard let appPath = appURL?.path else { return [:] }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-axww", "-o", "pid=,args="]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return [:] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard let output = String(data: data, encoding: .utf8) else { return [:] }

        let flag = "--user-data-dir="
        var result: [String: pid_t] = [:]
        for rawLine in output.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard let space = line.firstIndex(of: " "), let pid = pid_t(line[..<space]) else { continue }
            let args = line[line.index(after: space)...].trimmingCharacters(in: .whitespaces)
            // Only the main process: Electron helpers carry "--type=" and live in Frameworks.
            guard args.hasPrefix(appPath + "/Contents/MacOS/"),
                  !args.contains("--type="),
                  let range = args.range(of: flag) else { continue }
            var value = args[range.upperBound...]
            // The path may contain spaces, so it ends at the next " --" option, if any.
            if let next = value.range(of: " --") { value = value[..<next.lowerBound] }
            let path = String(value).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            result[URL(fileURLWithPath: path).standardizedFileURL.path] = pid
        }
        return result
    }
}
