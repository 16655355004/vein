import SwiftUI

// MARK: - Repository Switcher Popover

struct RepoSwitcherPopover: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("REPOSITORIES")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundColor(VeinTheme.textMuted)
                Spacer()
                Button {
                    appState.isRepoPopoverOpen = false
                    appState.openRepositoryDialog()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .semibold))
                        Text("Open…")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(VeinTheme.accent)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            ScrollView {
                VStack(spacing: 2) {
                    if appState.recentRepos.isEmpty {
                        Text("No recent repositories")
                            .font(.system(size: 12))
                            .foregroundColor(VeinTheme.textMuted)
                            .padding(16)
                    } else {
                        ForEach(appState.recentRepos) { repo in
                            let isCurrent = appState.currentRepo?.path == repo.path
                            Button {
                                appState.isRepoPopoverOpen = false
                                appState.openRepository(at: repo.url)
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(isCurrent ? VeinTheme.accent : Color.clear)
                                        .frame(width: 6, height: 6)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(repo.name)
                                            .font(.system(size: 12.2, weight: isCurrent ? .semibold : .medium))
                                            .foregroundColor(VeinTheme.textPrimary)
                                        Text(repo.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                            .font(.system(size: 10.2, design: .monospaced))
                                            .foregroundColor(VeinTheme.textMuted)
                                            .lineLimit(1)
                                            .truncationMode(.head)
                                    }

                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(isCurrent ? VeinTheme.selectedRow : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(6)
            }
            .frame(maxHeight: 260)

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            HStack(spacing: 12) {
                Button {
                    appState.isRepoPopoverOpen = false
                    appState.revealInFinder()
                } label: {
                    Label("Finder", systemImage: "folder")
                        .font(.system(size: 11.2))
                        .foregroundColor(VeinTheme.textSecondary)
                }
                .buttonStyle(.plain)

                Button {
                    appState.isRepoPopoverOpen = false
                    appState.openInTerminal()
                } label: {
                    Label("Terminal", systemImage: "terminal")
                        .font(.system(size: 11.2))
                        .foregroundColor(VeinTheme.textSecondary)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    appState.isRepoPopoverOpen = false
                    appState.initializeRepositoryDialog()
                } label: {
                    Text("Init New…")
                        .font(.system(size: 11.2))
                        .foregroundColor(VeinTheme.textSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: 310)
        .background(VeinTheme.sidebar)
    }
}

// MARK: - Branch & Stash Manager Popover

struct BranchAndStashPopover: View {
    @EnvironmentObject var appState: AppState
    @State private var filter = ""
    @State private var section: SectionTab = .branches

    enum SectionTab: String, CaseIterable {
        case branches = "Branches"
        case stashes = "Stashes"
    }

    private var filteredBranches: [BranchInfo] {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return appState.branches }
        return appState.branches.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top segmented + New Branch button
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(SectionTab.allCases, id: \.self) { tab in
                        let active = section == tab
                        Button {
                            section = tab
                        } label: {
                            HStack(spacing: 4) {
                                Text(tab.rawValue)
                                    .font(.system(size: 11.2, weight: active ? .semibold : .medium))
                                if tab == .stashes && !appState.stashes.isEmpty {
                                    Text("\(appState.stashes.count)")
                                        .font(.system(size: 9.8, weight: .semibold).monospacedDigit())
                                        .foregroundColor(VeinTheme.accent)
                                }
                            }
                            .foregroundColor(active ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(active ? VeinTheme.elevated : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(VeinTheme.canvas)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                Spacer()

                if section == .branches {
                    Button {
                        appState.isBranchPopoverOpen = false
                        appState.newBranchStartPoint = nil
                        appState.isNewBranchSheetOpen = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .semibold))
                            Text("New")
                                .font(.system(size: 11.2, weight: .medium))
                        }
                        .foregroundColor(VeinTheme.accent)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        appState.isBranchPopoverOpen = false
                        appState.stashChanges()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "tray.and.arrow.down")
                                .font(.system(size: 10, weight: .semibold))
                            Text("Stash")
                                .font(.system(size: 11.2, weight: .medium))
                        }
                        .foregroundColor(appState.status.hasChanges ? VeinTheme.accent : VeinTheme.textMuted)
                    }
                    .buttonStyle(.plain)
                    .disabled(!appState.status.hasChanges)
                }
            }
            .padding(10)

            if section == .branches {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundColor(VeinTheme.textMuted)
                    TextField("Filter branches…", text: $filter)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundColor(VeinTheme.textPrimary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(VeinTheme.canvas)
                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .stroke(VeinTheme.hairline, lineWidth: 1)
                )
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            if section == .branches {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredBranches) { branch in
                            BranchRowItem(branch: branch)
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 280)
            } else {
                if appState.stashes.isEmpty {
                    VStack(spacing: 6) {
                        Text("No stashes")
                            .font(.system(size: 12.2, weight: .medium))
                            .foregroundColor(VeinTheme.textSecondary)
                        Text("Temporarily shelve work with ⌥⌘S")
                            .font(.system(size: 11))
                            .foregroundColor(VeinTheme.textMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(appState.stashes) { stash in
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(stash.message)
                                            .font(.system(size: 11.8, weight: .medium))
                                            .foregroundColor(VeinTheme.textPrimary)
                                            .lineLimit(1)
                                        Text("\(stash.ref) · \(stash.relativeDate)")
                                            .font(.system(size: 10.2, design: .monospaced))
                                            .foregroundColor(VeinTheme.textMuted)
                                    }
                                    Spacer()
                                    Button("Pop") { appState.popStash(stash) }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 10.8, weight: .medium))
                                        .foregroundColor(VeinTheme.accent)
                                    Button("Drop") { appState.dropStash(stash) }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 10.8, weight: .medium))
                                        .foregroundColor(VeinTheme.delText)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(VeinTheme.elevated.opacity(0.6))
                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 260)
                }
            }
        }
        .frame(width: 320)
        .background(VeinTheme.sidebar)
    }
}

private struct BranchRowItem: View {
    @EnvironmentObject var appState: AppState
    let branch: BranchInfo
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: branch.isCurrent ? "checkmark" : (branch.isRemote ? "cloud" : "arrow.triangle.branch"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(branch.isCurrent ? VeinTheme.accent : VeinTheme.textMuted)
                .frame(width: 14)

            Text(branch.name)
                .font(.system(size: 12, weight: branch.isCurrent ? .semibold : .regular, design: .monospaced))
                .foregroundColor(branch.isCurrent ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer()

            if !branch.isCurrent && isHovered {
                HStack(spacing: 4) {
                    Button("Merge") {
                        appState.mergeBranch(branch)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.2, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(VeinTheme.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                    if !branch.isRemote {
                        Button {
                            appState.deleteBranch(branch)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 10))
                                .foregroundColor(VeinTheme.delText)
                        }
                        .buttonStyle(.plain)
                        .padding(3)
                    }
                }
            } else {
                Text(branch.commitHash)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(VeinTheme.textMuted)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(branch.isCurrent ? VeinTheme.selectedRow : (isHovered ? VeinTheme.hover : Color.clear))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            if !branch.isCurrent {
                appState.checkoutBranch(branch)
            }
        }
    }
}

// MARK: - New Branch Sheet

struct NewBranchSheet: View {
    @EnvironmentObject var appState: AppState
    @State private var name = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New Branch")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(VeinTheme.textPrimary)

            if let start = appState.newBranchStartPoint {
                Text("Starting from commit \(String(start.prefix(7)))")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundColor(VeinTheme.textSecondary)
            }

            TextField("feature/minimal-ui", text: $name)
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .foregroundColor(VeinTheme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(VeinTheme.canvas)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(VeinTheme.hairline, lineWidth: 1)
                )
                .focused($isFocused)
                .onSubmit {
                    submit()
                }

            HStack {
                Spacer()
                Button("Cancel") {
                    appState.isNewBranchSheetOpen = false
                }
                .keyboardShortcut(.escape, modifiers: [])

                Button("Create & Switch") {
                    submit()
                }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 340)
        .background(VeinTheme.sidebar)
        .onAppear { isFocused = true }
    }

    private func submit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        appState.createBranch(name: trimmed, startPoint: appState.newBranchStartPoint)
    }
}
