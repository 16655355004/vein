import SwiftUI
import AppKit

@main
struct VeinApp: App {
    @NSApplicationDelegateAdaptor(VeinAppDelegate.self) var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(appState)
                .frame(minWidth: 860, minHeight: 560)
                .onAppear {
                    appState.applyWindowAppearance()
                    configureMainWindow()
                    // Support opening a repo passed via CLI argument (e.g. `open -a Vein /path/to/repo`)
                    if let argPath = ProcessInfo.processInfo.arguments.dropFirst().first,
                       !argPath.hasPrefix("-"),
                       FileManager.default.fileExists(atPath: argPath) {
                        appState.openRepository(at: URL(fileURLWithPath: argPath))
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Repository…") {
                    appState.openRepositoryDialog()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("Initialize Repository…") {
                    appState.initializeRepositoryDialog()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }

            CommandMenu("Git") {
                Button("Command Palette") {
                    withAnimation(.easeOut(duration: 0.12)) {
                        appState.isCommandPaletteOpen.toggle()
                    }
                }
                .keyboardShortcut("k", modifiers: [.command])

                Divider()

                Button("Changes View") { appState.activeTab = .changes }
                    .keyboardShortcut("1", modifiers: [.command])
                Button("History View") { appState.activeTab = .history }
                    .keyboardShortcut("2", modifiers: [.command])
                Button("Toggle Unified / Split Diff") { appState.toggleDiffDisplayMode() }
                    .keyboardShortcut("d", modifiers: [.command])

                Divider()

                Button("Stage All Changes") { appState.stageAll() }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                Button("Stash Changes") { appState.stashChanges() }
                    .keyboardShortcut("s", modifiers: [.command, .option])
                Button("New Branch…") {
                    appState.newBranchStartPoint = nil
                    appState.isNewBranchSheetOpen = true
                }
                .keyboardShortcut("b", modifiers: [.command])

                Divider()

                Button("Fetch & Refresh") { appState.fetch() }
                    .keyboardShortcut("r", modifiers: [.command])
                Button("Push") { appState.push() }
                    .keyboardShortcut("p", modifiers: [.command])
                Button("Pull") { appState.pull() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
            }

            CommandMenu("Appearance") {
                ForEach(AppAppearance.allCases) { mode in
                    Button(mode.label) {
                        appState.appearance = mode
                    }
                }
            }
        }
    }

    private func configureMainWindow() {
        DispatchQueue.main.async {
            for window in NSApplication.shared.windows {
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.isMovableByWindowBackground = false
                window.backgroundColor = VeinTheme.nsCanvas
            }
        }
    }
}

final class VeinAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
