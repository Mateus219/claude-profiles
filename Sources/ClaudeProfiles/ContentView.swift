import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: ProfileStore

    @State private var showingAdd = false
    @State private var offerSignIn: Profile?      // just created → "Sign in now?"
    @State private var confirmQuit: Profile?      // Claude is running → "Quit it first?"
    @State private var signInStarted: Profile?    // window opened → "Sign in there"
    @State private var confirmRemove: Profile?
    @State private var errorMessage: String?
    @State private var showingImport = false
    @State private var importDone: Profile?       // import finished → "Open it?"
    @State private var confirmUndo: Profile?

    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    // The body is split into steps; one long modifier chain is too slow for the type checker.
    var body: some View {
        withImportDialogs
            .overlay { busyOverlay }
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            if !store.claudeInstalled { notInstalledBanner }
            if store.profiles.isEmpty { emptyState } else { profileList }
        }
    }

    private var withToolbarAndSheet: some View {
        mainContent
            .toolbar {
                ToolbarItem(placement: .primaryAction) { importButton }
                ToolbarItem(placement: .primaryAction) { newProfileButton }
            }
            .sheet(isPresented: $showingAdd) {
                AddProfileSheet(onCreated: profileCreated)
            }
            .onReceive(timer) { _ in store.refreshRunning() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                store.reload()
            }
    }

    private var withSignInAlerts: some View {
        withToolbarAndSheet
            .alert(Text("Sign in now?"), isPresented: isSet($offerSignIn), presenting: offerSignIn) { profile in
                Button("Sign In") { startSignIn(profile) }
                Button("Later", role: .cancel) {}
            } message: { profile in
                Text(Self.offerSignInMessage(profile))
            }
            .alert(Text("Quit Claude first?"), isPresented: isSet($confirmQuit), presenting: confirmQuit) { profile in
                Button("Quit Claude and Sign In") { performSignIn(profile) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text(Self.quitMessage)
            }
            .alert(Text("Sign in in the new window"), isPresented: isSet($signInStarted), presenting: signInStarted) { _ in
                Button("OK", role: .cancel) {}
            } message: { profile in
                Text(Self.signInStartedMessage(profile))
            }
    }

    private var withDialogs: some View {
        withSignInAlerts
            .alert(Text(removeTitle), isPresented: isSet($confirmRemove), presenting: confirmRemove) { profile in
                Button("Move to Trash", role: .destructive) { remove(profile) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text(Self.removeMessage)
            }
            .alert(Text("Something went wrong"), isPresented: isSet($errorMessage), presenting: errorMessage) { _ in
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message)
            }
    }

    private var withImportDialogs: some View {
        withDialogs
            .sheet(isPresented: $showingImport) {
                ImportSheet(onImported: importFinished)
            }
            .alert(Text("Import finished"), isPresented: isSet($importDone), presenting: importDone) { profile in
                Button("Open " + profile.displayName) { open(profile) }
                Button("Later", role: .cancel) {}
            } message: { profile in
                Text(Self.importDoneMessage(profile))
            }
            .alert(Text(undoTitle), isPresented: isSet($confirmUndo), presenting: confirmUndo) { profile in
                Button("Undo Import", role: .destructive) { undoImport(profile) }
                Button("Cancel", role: .cancel) {}
            } message: { profile in
                Text(Self.undoMessage(profile))
            }
    }

    @ViewBuilder
    private var busyOverlay: some View {
        if let message = store.busyMessage, !showingImport {
            ZStack {
                Color.black.opacity(0.2)
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(message)
                }
                .padding(16)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private var importButton: some View {
        Button {
            showingImport = true
        } label: {
            Label("Import from Regular Claude", systemImage: "square.and.arrow.down")
        }
        .disabled(!store.canImport)
        .help("Import chats from the regular Claude app into a profile")
    }

    private var newProfileButton: some View {
        Button {
            showingAdd = true
        } label: {
            Label("New Profile", systemImage: "plus")
        }
        .keyboardShortcut("n", modifiers: .command)
        .disabled(!store.claudeInstalled)
        .help("New Profile (\u{2318}N)")
    }

    // MARK: - Texts

    private var removeTitle: String {
        let name = confirmRemove?.displayName ?? "profile"
        return "Move \u{201C}" + name + "\u{201D} to the Trash?"
    }

    private static func offerSignInMessage(_ profile: Profile) -> String {
        "\u{201C}" + profile.displayName + "\u{201D} is ready. Sign in once with the account you want to use in it, and it will stay signed in."
    }

    private static let quitMessage: String =
        "After you sign in in the browser, macOS sends you back to just one Claude window. "
        + "To make sure it lands in the new profile, every open Claude window will be closed first. "
        + "You can open them again once you're signed in."

    private static func signInStartedMessage(_ profile: Profile) -> String {
        "Sign in to \u{201C}" + profile.displayName + "\u{201D} with the account you want for it. "
            + "When you're done, you can open your other Claude apps again. They can all run at the same time."
    }

    private var undoTitle: String {
        let name = confirmUndo?.displayName ?? "profile"
        return "Undo the import into \u{201C}" + name + "\u{201D}?"
    }

    private static func importDoneMessage(_ profile: Profile) -> String {
        "Open \u{201C}" + profile.displayName + "\u{201D} and check your chats. "
            + "If they belong to a different account, choose Undo Import in the profile's \u{22EF} menu."
    }

    private static func undoMessage(_ profile: Profile) -> String {
        var when = "the import"
        if let date = profile.lastBackup?.date {
            when = "the import on " + date.formatted(date: .abbreviated, time: .shortened)
        }
        return "\u{201C}" + profile.displayName + "\u{201D} goes back to how it was before " + when + ". "
            + "Its current data is moved to the Trash."
    }

    private static let removeMessage: String =
        "This removes the app and signs this profile out. Your chats stay in your Claude account. "
        + "Local data goes to the Trash, so you can still restore it."

    private func profileCreated(_ profile: Profile) {
        // Let the sheet finish closing before showing the next dialog.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { offerSignIn = profile }
    }

    // MARK: - Sections

    private var profileList: some View {
        List {
            Section {
                ForEach(store.profiles) { profile in
                    ProfileRow(
                        profile: profile,
                        isRunning: store.isRunning(profile),
                        onOpen: { open(profile) },
                        onSignIn: { startSignIn(profile) },
                        onReveal: { store.revealInFinder(profile) },
                        onRebuild: { rebuild(profile) },
                        onRemove: { requestRemove(profile) },
                        onUndoImport: { confirmUndo = profile }
                    )
                }
            } footer: {
                Text("Find each profile in Spotlight or Launchpad by its name. Your regular Claude app stays as it is.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.inset)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "person.2.circle")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("No profiles yet")
                .font(.title3).bold()
            Text("Create a profile for each Claude account you use, for example \u{201C}Claude Acme\u{201D}. Each one becomes its own app in Applications and keeps its own sign-in, so you can run them side by side.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 380)
            Button("New Profile\u{2026}") { showingAdd = true }
                .buttonStyle(.borderedProminent)
                .disabled(!store.claudeInstalled)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var notInstalledBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text("Claude Desktop isn't installed on this Mac.")
            Spacer()
            Link("Download Claude", destination: URL(string: "https://claude.ai/download")!)
        }
        .padding(10)
        .background(.yellow.opacity(0.12))
    }

    // MARK: - Actions

    private func open(_ profile: Profile) {
        Task {
            do { try await store.open(profile) } catch { errorMessage = error.localizedDescription }
        }
    }

    private func startSignIn(_ profile: Profile) {
        if store.anyClaudeRunning { confirmQuit = profile } else { performSignIn(profile) }
    }

    private func performSignIn(_ profile: Profile) {
        Task {
            do {
                try await store.signIn(profile)
                signInStarted = profile
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func rebuild(_ profile: Profile) {
        do { try store.rebuildLauncher(profile) } catch { errorMessage = error.localizedDescription }
    }

    private func importFinished(_ profile: Profile) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { importDone = profile }
    }

    private func undoImport(_ profile: Profile) {
        Task {
            do { try await store.undoImport(profile) } catch { errorMessage = error.localizedDescription }
        }
    }

    private func requestRemove(_ profile: Profile) {
        if store.isRunning(profile) {
            errorMessage = "Quit \u{201C}" + profile.displayName + "\u{201D} (\u{2318}Q in its window) before removing it."
        } else {
            confirmRemove = profile
        }
    }

    private func remove(_ profile: Profile) {
        do { try store.remove(profile) } catch { errorMessage = error.localizedDescription }
    }

    /// A Bool binding that is true while the optional holds a value.
    private func isSet<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
}

private struct ProfileRow: View {
    let profile: Profile
    let isRunning: Bool
    let onOpen: () -> Void
    let onSignIn: () -> Void
    let onReveal: () -> Void
    let onRebuild: () -> Void
    let onRemove: () -> Void
    let onUndoImport: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let icon = ClaudeDesktop.icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary)
                }
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(profile.displayName).font(.headline)
                HStack(spacing: 4) {
                    if isRunning {
                        Circle().fill(.green).frame(width: 7, height: 7)
                    }
                    Text(status).font(.caption).foregroundStyle(.secondary)
                }
            }

            Spacer()

            if profile.isEmpty && !isRunning {
                Button("Sign In", action: onSignIn).buttonStyle(.borderedProminent)
            } else {
                Button(isRunning ? "Show" : "Open", action: onOpen)
            }

            Menu {
                Button("Sign In Again\u{2026}", action: onSignIn)
                Button("Show in Finder", action: onReveal)
                Button(profile.launcherURL == nil ? "Create App" : "Rebuild App", action: onRebuild)
                if profile.lastBackup != nil {
                    Button("Undo Import\u{2026}", action: onUndoImport)
                }
                Divider()
                Button("Remove\u{2026}", role: .destructive, action: onRemove)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { profile.isEmpty ? onSignIn() : onOpen() }
    }

    private var status: String {
        if isRunning { return "Running" }
        if profile.launcherURL == nil { return "App missing. Use \u{201C}Create App\u{201D} in the menu." }
        if profile.isEmpty { return "Not signed in yet" }
        let folder = profile.launcherURL!.deletingLastPathComponent().path
            .replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
        return "In \(folder)"
    }
}
