import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    @EnvironmentObject var appState: AppState
    @State private var isDropTargeted = false

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                UnifiedHeaderBar()

                Rectangle()
                    .fill(VeinTheme.hairline)
                    .frame(height: 1)

                if appState.currentRepo != nil {
                    Group {
                        switch appState.activeTab {
                        case .changes:
                            ChangesView()
                        case .history:
                            HistoryView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    WelcomeEmptyView()
                }
            }
            .background(VeinTheme.canvas)

            // Floating Raycast-style Command Palette (⌘K)
            if appState.isCommandPaletteOpen {
                CommandPaletteOverlay()
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    .zIndex(50)
            }

            // Minimalist Floating Toast
            if let toast = appState.toast {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        Circle()
                            .fill(toast.isError ? VeinTheme.delText : VeinTheme.addText)
                            .frame(width: 6, height: 6)
                        Text(toast.text)
                            .font(.system(size: 11.8, weight: .medium))
                            .foregroundColor(VeinTheme.textPrimary)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(VeinTheme.elevated)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .stroke(VeinTheme.hairline, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.28), radius: 14, y: 6)
                    .padding(.bottom, 18)
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(60)
            }

            // Drag & drop highlight overlay
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(VeinTheme.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                    .background(VeinTheme.accent.opacity(0.06))
                    .padding(10)
                    .allowsHitTesting(false)
                    .zIndex(70)
            }
        }
        .ignoresSafeArea(.all, edges: .top)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .sheet(isPresented: $appState.isNewBranchSheetOpen) {
            NewBranchSheet()
                .environmentObject(appState)
        }
        .confirmationDialog(
            "Discard changes in \(appState.filePendingDiscard?.fileName ?? "")?",
            isPresented: Binding(
                get: { appState.filePendingDiscard != nil },
                set: { if !$0 { appState.filePendingDiscard = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let file = appState.filePendingDiscard {
                Button(file.kind == .untracked ? "Move to Trash" : "Discard Changes", role: .destructive) {
                    appState.executeDiscard(file)
                }
            }
            Button("Cancel", role: .cancel) {
                appState.filePendingDiscard = nil
            }
        } message: {
            if let file = appState.filePendingDiscard {
                Text(file.kind == .untracked
                     ? "This untracked file will be moved to Trash."
                     : "Unstaged edits to \(file.path) will be permanently reverted.")
            }
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            Task { @MainActor in
                appState.openRepository(at: url)
            }
        }
        return true
    }
}

// MARK: - Whisper-Thin Unified Header Bar (44pt)

private struct UnifiedHeaderBar: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        ZStack {
            // Subtle drag area for moving the borderless window
            WindowDragRegion()

            HStack(spacing: 8) {
                // Leave clean breathing room for macOS traffic lights
                Spacer().frame(width: 72)

                // Repo Switcher Pill
                Button {
                    appState.isRepoPopoverOpen.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(VeinTheme.textSecondary)
                        Text(appState.currentRepo?.name ?? "Open Repository")
                            .font(.system(size: 12.2, weight: .semibold))
                            .foregroundColor(VeinTheme.textPrimary)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundColor(VeinTheme.textMuted)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(VeinTheme.elevated.opacity(0.85))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(VeinTheme.hairline, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .popover(isPresented: $appState.isRepoPopoverOpen, arrowEdge: .bottom) {
                    RepoSwitcherPopover()
                        .environmentObject(appState)
                }

                // Branch & Stash Pill
                if appState.currentRepo != nil {
                    Button {
                        appState.isBranchPopoverOpen.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.triangle.branch")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(VeinTheme.accent)
                            Text(appState.status.branchName.isEmpty ? "HEAD" : appState.status.branchName)
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundColor(VeinTheme.textPrimary)
                                .lineLimit(1)

                            if appState.status.ahead > 0 || appState.status.behind > 0 {
                                HStack(spacing: 3) {
                                    if appState.status.ahead > 0 {
                                        Text("↑\(appState.status.ahead)")
                                            .foregroundColor(VeinTheme.addText)
                                    }
                                    if appState.status.behind > 0 {
                                        Text("↓\(appState.status.behind)")
                                            .foregroundColor(VeinTheme.modText)
                                    }
                                }
                                .font(.system(size: 10.2, weight: .semibold).monospacedDigit())
                            }

                            if let stateBadge = appState.status.repoState.badgeText {
                                Text(stateBadge)
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(VeinTheme.delText)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(VeinTheme.delText.opacity(0.15))
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(VeinTheme.elevated.opacity(0.85))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(VeinTheme.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $appState.isBranchPopoverOpen, arrowEdge: .bottom) {
                        BranchAndStashPopover()
                            .environmentObject(appState)
                    }
                }

                Spacer()

                // Right Minimal Action Icons
                if appState.currentRepo != nil {
                    HStack(spacing: 4) {
                        HeaderIconButton(
                            icon: "arrow.down",
                            badge: appState.status.behind > 0 ? "\(appState.status.behind)" : nil,
                            helpText: "Pull (⇧⌘P)"
                        ) {
                            appState.pull()
                        }

                        HeaderIconButton(
                            icon: "arrow.up",
                            badge: appState.status.ahead > 0 ? "\(appState.status.ahead)" : nil,
                            helpText: "Push (⌘P)"
                        ) {
                            appState.push()
                        }

                        HeaderIconButton(
                            icon: appState.isSyncing ? "arrow.triangle.2.circlepath" : "arrow.clockwise",
                            isSpinning: appState.isSyncing,
                            helpText: "Fetch & Refresh (⌘R)"
                        ) {
                            appState.fetch()
                        }

                        Rectangle()
                            .fill(VeinTheme.hairline)
                            .frame(width: 1, height: 15)
                            .padding(.horizontal, 3)

                        Button {
                            withAnimation(.easeOut(duration: 0.14)) {
                                appState.isCommandPaletteOpen.toggle()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "command")
                                    .font(.system(size: 10, weight: .medium))
                                Text("K")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            .foregroundColor(VeinTheme.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4.5)
                            .background(VeinTheme.elevated.opacity(0.85))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(VeinTheme.hairline, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Command Palette (⌘K)")
                    }
                }
            }
            .padding(.trailing, 14)

            // Perfectly Centered Minimalist Tab Pill
            if appState.currentRepo != nil {
                HStack(spacing: 2) {
                    ForEach(AppTab.allCases) { tab in
                        let active = appState.activeTab == tab
                        Button {
                            appState.activeTab = tab
                        } label: {
                            HStack(spacing: 5) {
                                Text(tab.title)
                                    .font(.system(size: 11.8, weight: active ? .semibold : .medium))
                                    .foregroundColor(active ? VeinTheme.textPrimary : VeinTheme.textSecondary)

                                if tab == .changes && appState.status.totalChanges > 0 {
                                    Text("\(appState.status.totalChanges)")
                                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                        .foregroundColor(active ? VeinTheme.accent : VeinTheme.textMuted)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(active ? VeinTheme.accent.opacity(0.16) : VeinTheme.hover)
                                        .clipShape(Capsule())
                                }
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 4.5)
                            .background(active ? VeinTheme.elevated : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2.5)
                .background(VeinTheme.sidebar)
                .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .stroke(VeinTheme.hairline, lineWidth: 1)
                )
            }
        }
        .frame(height: 44)
        .background(VeinTheme.canvas)
    }
}

private struct HeaderIconButton: View {
    let icon: String
    var badge: String? = nil
    var isSpinning: Bool = false
    let helpText: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .medium))
                    .rotationEffect(.degrees(isSpinning ? 360 : 0))
                    .animation(isSpinning ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default, value: isSpinning)

                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                }
            }
            .foregroundColor(isHovered ? VeinTheme.textPrimary : VeinTheme.textSecondary)
            .padding(.horizontal, 7)
            .frame(height: 26)
            .background(isHovered ? VeinTheme.elevated : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

// MARK: - Window Drag Helper for Custom Header

private struct WindowDragRegion: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DraggableNSView()
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class DraggableNSView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
}

// MARK: - Minimalist Welcome Empty State

private struct WelcomeEmptyView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            VStack(spacing: 10) {
                // Iconic geometric vein mark
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(VeinTheme.elevated)
                        .frame(width: 58, height: 58)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(VeinTheme.hairline, lineWidth: 1)
                        )
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [VeinTheme.accent, VeinTheme.addText],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }

                Text("Vein")
                    .font(.system(size: 24, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundColor(VeinTheme.textPrimary)

                Text("Native Git for macOS — effortless speed, zero clutter.")
                    .font(.system(size: 13))
                    .foregroundColor(VeinTheme.textSecondary)
            }

            HStack(spacing: 10) {
                Button {
                    appState.openRepositoryDialog()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder")
                            .font(.system(size: 11.5))
                        Text("Open Repository")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8.5)
                    .background(VeinTheme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    appState.initializeRepositoryDialog()
                } label: {
                    Text("Initialize New…")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(VeinTheme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8.5)
                        .background(VeinTheme.elevated)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(VeinTheme.hairline, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }

            if !appState.recentRepos.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("RECENT")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.8)
                        .foregroundColor(VeinTheme.textMuted)
                        .padding(.horizontal, 8)

                    VStack(spacing: 2) {
                        ForEach(appState.recentRepos.prefix(6)) { repo in
                            Button {
                                appState.openRepository(at: repo.url)
                            } label: {
                                HStack {
                                    Text(repo.name)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundColor(VeinTheme.textPrimary)
                                    Spacer()
                                    Text(repo.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(VeinTheme.textMuted)
                                        .lineLimit(1)
                                        .truncationMode(.head)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(VeinTheme.elevated.opacity(0.6))
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: 420)
                .padding(.top, 8)
            }

            Text("Or drop any Git folder onto this window")
                .font(.system(size: 11.2))
                .foregroundColor(VeinTheme.textMuted)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
