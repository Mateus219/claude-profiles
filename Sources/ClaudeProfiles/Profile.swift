import Foundation

struct Profile: Identifiable, Hashable {
    let name: String
    let dataDir: URL
    /// Where the "Claude <name>" launcher was found, if it exists.
    let launcherURL: URL?
    /// True when Claude has never written anything into the profile folder yet.
    let isEmpty: Bool

    var id: String { name }
    var displayName: String { "Claude \(name)" }
}

enum ProfileError: LocalizedError {
    case claudeNotInstalled
    case emptyName
    case nameTooLong
    case invalidName
    case alreadyExists(String)
    case couldNotQuitClaude

    var errorDescription: String? {
        switch self {
        case .claudeNotInstalled:
            return "Claude Desktop is not installed. Install it from claude.ai/download first."
        case .emptyName:
            return "Enter a name, for example the company or account name."
        case .nameTooLong:
            return "Use at most \(Paths.maxNameLength) characters."
        case .invalidName:
            return "Use letters, numbers, spaces, dots, dashes or underscores. Start with a letter or a number."
        case .alreadyExists(let name):
            return "A profile named \u{201C}\(name)\u{201D} already exists."
        case .couldNotQuitClaude:
            return "Claude didn't quit. Quit every Claude window with \u{2318}Q and try again."
        }
    }
}

enum Paths {
    static let maxNameLength = 40

    /// ~/Library/Application Support/Claude-Profiles/<name> holds each profile's Claude data.
    static var profilesRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude-Profiles", isDirectory: true)
    }

    static var systemApplications: URL { URL(fileURLWithPath: "/Applications", isDirectory: true) }

    static var userApplications: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
    }

    /// New launchers go to /Applications when we may write there (admin users),
    /// otherwise to ~/Applications. Both are indexed by Spotlight and Launchpad.
    static var launchersDir: URL {
        FileManager.default.isWritableFile(atPath: systemApplications.path) ? systemApplications : userApplications
    }

    static func launcherFileName(for name: String) -> String { "Claude \(name).app" }

    static func dataDir(for name: String) -> URL {
        profilesRoot.appendingPathComponent(name, isDirectory: true)
    }

    static func existingLauncher(for name: String) -> URL? {
        [systemApplications, userApplications]
            .map { $0.appendingPathComponent(launcherFileName(for: name)) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Cleans what the user typed. "Claude MOSS" and "MOSS" both become "MOSS".
    static func validatedName(_ raw: String) throws -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.lowercased().hasPrefix("claude ") {
            name = String(name.dropFirst("claude ".count)).trimmingCharacters(in: .whitespaces)
        }
        guard !name.isEmpty else { throw ProfileError.emptyName }
        guard name.count <= maxNameLength else { throw ProfileError.nameTooLong }

        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " ._-"))
        guard name.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              let first = name.unicodeScalars.first,
              CharacterSet.alphanumerics.contains(first) else {
            throw ProfileError.invalidName
        }
        return name
    }
}
