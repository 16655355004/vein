import SwiftUI

struct PaletteAction: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let shortcut: String?
    let perform: () -> Void
}

/// Raycast-style floating Command Palette (⌘K) for keyboard-first Git navigation.
struct CommandPaletteOverlay: View {
    @EnvironmentObject var appState: AppState
    @State private var query = ""
    @State private var selectedIndex = 0
    @FocusState private var isSearchFocused: Bool

    private var allActions: [PaletteAction] {
        var items: [PaletteAction] = []

        if appState.currentRepo != nil {
            items.append(PaletteAction(
                id: "tab-changes", title: "Go to Changes", subtitle: "Working tree & staging",
                icon: "doc.badge.plus", shortcut: "⌘1",
                perform: { appState.activeTab = .changes }
            ))
            items.append(PaletteAction(
                id: "tab-history", title: "Go to History", subtitle: "Commit graph & inspector",
                icon: "clock", shortcut: "⌘2",
                perform: { appState.activeTab = .history }
            ))
            items.append(PaletteAction(
                id: "diff-toggle",
                title: "Switch Diff to \(appState.diffDisplayMode == .unified ? "Split" : "Unified")",
                subtitle: "Toggle side-by-side or unified diff",
                icon: "rectangle.split.2x1", shortcut: "⌘D",
                perform: { appState.toggleDiffDisplayMode() }
            ))
            items.append(PaletteAction(
                id: "stage-all", title: "Stage All Changes", subtitle: "git add -A",
                icon: "plus.circle", shortcut: "⇧⌘A",
                perform: { appState.stageAll() }
            ))
            items.append(PaletteAction(
                id: "unstage-all", title: "Unstage All Changes", subtitle: "git reset HEAD",
                icon: "minus.circle", shortcut: nil,
                perform: { appState.unstageAll() }
            ))
            items.append(PaletteAction(
                id: "new-branch", title: "Create New Branch…", subtitle: "Branch from current HEAD",
                icon: "arrow.triangle.branch", shortcut: "⌘B",
                perform: {
                    appState.newBranchStartPoint = nil
                    appState.isNewBranchSheetOpen = true
                }
            ))
            items.append(PaletteAction(
                id: "fetch", title: "Fetch Remote Updates", subtitle: "git fetch --all --prune",
                icon: "arrow.clockwise", shortcut: "⌘R",
                perform: { appState.fetch() }
            ))
            items.append(PaletteAction(
                id: "pull", title: "Pull Latest Changes", subtitle: "git pull --ff-only",
                icon: "arrow.down.circle", shortcut: "⇧⌘P",
                perform: { appState.pull() }
            ))
            items.append(PaletteAction(
                id: "push", title: "Push Current Branch", subtitle: "git push",
                icon: "arrow.up.circle", shortcut: "⌘P",
                perform: { appState.push() }
            ))
            items.append(PaletteAction(
                id: "stash", title: "Stash Working Changes", subtitle: "git stash push -u",
                icon: "tray.and.arrow.down", shortcut: "⌥⌘S",
                perform: { appState.stashChanges() }
            ))
            items.append(PaletteAction(
                id: "terminal", title: "Open Repository in Terminal", subtitle: appState.currentRepo?.name ?? "",
                icon: "terminal", shortcut: nil,
                perform: { appState.openInTerminal() }
            ))
            items.append(PaletteAction(
                id: "finder", title: "Reveal Repository in Finder", subtitle: appState.currentRepo?.name ?? "",
                icon: "folder", shortcut: nil,
                perform: { appState.revealInFinder() }
            ))
        }

        items.append(PaletteAction(
            id: "open-repo", title: "Open Repository…", subtitle: "Browse for a Git folder",
            icon: "folder.badge.plus", shortcut: "⌘O",
            perform: { appState.openRepositoryDialog() }
        ))

        items.append(PaletteAction(
            id: "theme-dark", title: "Theme: Obsidian (Dark)", subtitle: "Deep matte dark canvas",
            icon: "moon.fill", shortcut: nil,
            perform: { appState.appearance = .dark }
        ))
        items.append(PaletteAction(
            id: "theme-light", title: "Theme: Alabaster (Light)", subtitle: "Crisp high-contrast light canvas",
            icon: "sun.max.fill", shortcut: nil,
            perform: { appState.appearance = .light }
        ))

        // Branches for instant checkout
        for branch in appState.branches where !branch.isCurrent {
            items.append(PaletteAction(
                id: "branch-\(branch.fullName)",
                title: "Checkout \(branch.name)",
                subtitle: branch.isRemote ? "Remote branch" : "Local branch",
                icon: branch.isRemote ? "cloud" : "arrow.triangle.branch",
                shortcut: nil,
                perform: { appState.checkoutBranch(branch) }
            ))
        }

        // Recent repositories for instant switching
        for repo in appState.recentRepos where repo.path != appState.currentRepo?.path {
            items.append(PaletteAction(
                id: "repo-\(repo.path)",
                title: "Switch to \(repo.name)",
                subtitle: repo.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                icon: "folder",
                shortcut: nil,
                perform: { appState.openRepository(at: repo.url) }
            ))
        }

        return items
    }

    private var filteredActions: [PaletteAction] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return Array(allActions.prefix(12)) }
        return allActions.filter {
            $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q)
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.38)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(VeinTheme.accent)

                    TextField("Type a command, branch, or repository…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .foregroundColor(VeinTheme.textPrimary)
                        .focused($isSearchFocused)
                        .onChange(of: query) { _, _ in
                            selectedIndex = 0
                        }
                        .onSubmit {
                            runSelected()
                        }

                    Text("ESC")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(VeinTheme.textMuted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(VeinTheme.canvas)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)

                Rectangle().fill(VeinTheme.hairline).frame(height: 1)

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(filteredActions.enumerated()), id: \.element.id) { idx, item in
                                let isSelected = idx == selectedIndex
                                Button {
                                    execute(item)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: item.icon)
                                            .font(.system(size: 12.5))
                                            .foregroundColor(isSelected ? VeinTheme.accent : VeinTheme.textSecondary)
                                            .frame(width: 20)

                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(item.title)
                                                .font(.system(size: 12.6, weight: .medium))
                                                .foregroundColor(VeinTheme.textPrimary)
                                            Text(item.subtitle)
                                                .font(.system(size: 10.6))
                                                .foregroundColor(VeinTheme.textMuted)
                                                .lineLimit(1)
                                        }

                                        Spacer()

                                        if let shortcut = item.shortcut {
                                            Text(shortcut)
                                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                                .foregroundColor(VeinTheme.textMuted)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(VeinTheme.canvas)
                                                .clipShape(RoundedRectangle(cornerRadius: 4.5))
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7.5)
                                    .background(isSelected ? VeinTheme.selectedRow : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id(idx)
                                .onHover { hovering in
                                    if hovering { selectedIndex = idx }
                                }
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 330)
                    .onChange(of: selectedIndex) { _, newIdx in
                        proxy.scrollTo(newIdx, anchor: .center)
                    }
                }
            }
            .frame(width: 520)
            .background(VeinTheme.elevated)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(VeinTheme.hairline, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.45), radius: 32, y: 14)
            .padding(.top, 84)
            .onKeyPress(.downArrow) {
                if !filteredActions.isEmpty {
                    selectedIndex = (selectedIndex + 1) % filteredActions.count
                }
                return .handled
            }
            .onKeyPress(.upArrow) {
                if !filteredActions.isEmpty {
                    selectedIndex = (selectedIndex - 1 + filteredActions.count) % filteredActions.count
                }
                return .handled
            }
            .onKeyPress(.escape) {
                close()
                return .handled
            }
        }
        .onAppear {
            isSearchFocused = true
        }
    }

    private func runSelected() {
        let items = filteredActions
        guard selectedIndex >= 0 && selectedIndex < items.count else { return }
        execute(items[selectedIndex])
    }

    private func execute(_ item: PaletteAction) {
        close()
        item.perform()
    }

    private func close() {
        withAnimation(.easeOut(duration: 0.12)) {
            appState.isCommandPaletteOpen = false
        }
    }
}
