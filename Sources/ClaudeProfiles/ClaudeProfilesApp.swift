import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when started with `swift run` instead of from the .app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ClaudeProfilesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = ProfileStore()

    var body: some Scene {
        WindowGroup("Claude Profiles") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 520, minHeight: 360)
        }
        .defaultSize(width: 580, height: 440)
        .commands {
            // One window is enough; ⌘N creates a profile instead (toolbar button).
            CommandGroup(replacing: .newItem) {}
        }
    }
}
