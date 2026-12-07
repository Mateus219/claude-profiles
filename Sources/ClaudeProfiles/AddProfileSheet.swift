import SwiftUI

struct AddProfileSheet: View {
    @EnvironmentObject private var store: ProfileStore
    @Environment(\.dismiss) private var dismiss
    let onCreated: (Profile) -> Void

    @State private var name = ""
    @State private var error: String?
    @FocusState private var nameFocused: Bool

    private var validName: String? { try? Paths.validatedName(name) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New Claude Profile")
                .font(.title2).bold()
            Text("Name it after the company or account. You'll open it by typing this name in Spotlight.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 6) {
                Text("Claude")
                    .foregroundStyle(.secondary)
                TextField("Company", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($nameFocused)
                    .onSubmit(create)
            }

            Group {
                if let error {
                    Text(error).foregroundStyle(.red)
                } else if let validName {
                    Text("Creates \u{201C}Claude \(validName)\u{201D} in \(Paths.launchersDir.path)")
                        .foregroundStyle(.secondary)
                } else {
                    Text(" ")
                }
            }
            .font(.callout)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create", action: create)
                    .keyboardShortcut(.defaultAction)
                    .disabled(validName == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear { nameFocused = true }
        .onChange(of: name) { _ in error = nil }
    }

    private func create() {
        do {
            let profile = try store.add(rawName: name)
            dismiss()
            onCreated(profile)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
