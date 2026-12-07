import SwiftUI

/// "Import from Regular Claude": copies the regular Claude app's chats into a profile.
struct ImportSheet: View {
    @EnvironmentObject private var store: ProfileStore
    @Environment(\.dismiss) private var dismiss
    let onImported: (Profile) -> Void

    @State private var selection = ""
    @State private var error: String?
    @State private var working = false

    private static let intro: String =
        "Copies chats, Cowork sessions, settings and the sign-in from the regular Claude app into a profile. "
        + "Choose the profile for the account that is signed in to the regular Claude app."

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Import from Regular Claude")
                .font(.title2).bold()
            Text(Self.intro)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker("Into profile:", selection: $selection) {
                ForEach(store.profiles) { profile in
                    Text(profile.displayName).tag(profile.name)
                }
            }

            notes

            if let error {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            buttons
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            if selection.isEmpty { selection = store.profiles.first?.name ?? "" }
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("All Claude windows will be closed first.", systemImage: "xmark.app")
            Label("What's in the profile now is backed up. \u{201C}Undo Import\u{201D} in its \u{22EF} menu brings it back.",
                  systemImage: "arrow.uturn.backward")
            Label("The regular Claude app stays as it is.", systemImage: "checkmark.circle")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var buttons: some View {
        HStack {
            if working {
                ProgressView().controlSize(.small)
                Text(store.busyMessage ?? "Working\u{2026}")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
                .disabled(working)
            Button("Import", action: runImport)
                .keyboardShortcut(.defaultAction)
                .disabled(selection.isEmpty || working)
        }
    }

    private func runImport() {
        guard let profile = store.profiles.first(where: { $0.name == selection }) else { return }
        working = true
        error = nil
        Task {
            do {
                try await store.importRegularClaude(into: profile)
                dismiss()
                onImported(profile)
            } catch {
                self.error = error.localizedDescription
                working = false
            }
        }
    }
}
