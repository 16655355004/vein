import SwiftUI
import AppKit

/// 多仓库标签页工作区管理器：
/// 负责统一托管全局服务（自动更新、AI 接口、最近仓库、外观、侧栏开关）与多个独立保活的仓库标签页。
@MainActor
final class WorkspaceManager: ObservableObject {
    let updater = AppUpdaterService()
    let aiCommit = AICommitService()

    @Published var tabs: [AppState] = []
    @Published var activeTabID: UUID
    @Published var recentRepos: [RepositoryInfo] = []
    @Published var showRepoSidebar: Bool = true {
        didSet {
            UserDefaults.standard.set(showRepoSidebar, forKey: Self.sidebarVisibleKey)
        }
    }
    @Published var appearance: AppAppearance = .dark {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: Self.appearanceKey)
            applyWindowAppearance()
        }
    }
    @Published var fontScale: CGFloat = 1.0 {
        didSet {
            let clamped = Self.clampFontScale(fontScale)
            if abs(clamped - fontScale) > 0.0001 {
                fontScale = clamped
                return
            }
            UserDefaults.standard.set(Double(fontScale), forKey: Self.fontScaleKey)
        }
    }

    static let minFontScale: CGFloat = 0.85
    static let maxFontScale: CGFloat = 1.45
    static let fontScaleStep: CGFloat = 0.05

    private let launchedAt = Date()
    private var lastActivationSyncAt: Date = .distantPast
    private nonisolated(unsafe) var activationObserver: NSObjectProtocol?

    var fontScalePercent: Int {
        Int((fontScale * 100).rounded())
    }

    static func clampFontScale(_ value: CGFloat) -> CGFloat {
        let clamped = min(max(value, minFontScale), maxFontScale)
        return (clamped * 100).rounded() / 100
    }

    func increaseFontSize(showToast: Bool = true) {
        let next = Self.clampFontScale(fontScale + 0.10)
        fontScale = next
        if showToast {
            activeState.showToast("字体大小：\(fontScalePercent)%")
        }
    }

    func decreaseFontSize(showToast: Bool = true) {
        let next = Self.clampFontScale(fontScale - 0.10)
        fontScale = next
        if showToast {
            activeState.showToast("字体大小：\(fontScalePercent)%")
        }
    }

    func resetFontSize(showToast: Bool = true) {
        fontScale = 1.0
        if showToast {
            activeState.showToast("已恢复默认字体大小 (100%)")
        }
    }

    func setFontScale(_ scale: CGFloat, showToast: Bool = false) {
        fontScale = Self.clampFontScale(scale)
        if showToast {
            activeState.showToast("字体大小：\(fontScalePercent)%")
        }
    }

    private static let openRepoPathsKey = "com.vein.openRepoPaths"
    private static let activeRepoPathKey = "com.vein.activeRepoPath"
    private static let recentReposKey = "com.vein.recentRepos"
    private static let lastRepoKey = "com.vein.lastRepoPath"
    private static let appearanceKey = "com.vein.appearance"
    private static let sidebarVisibleKey = "com.vein.showRepoSidebar"
    private static let fontScaleKey = "com.vein.fontScale"

    var activeState: AppState {
        if let found = tabs.first(where: { $0.id == activeTabID }) {
            return found
        }
        if let first = tabs.first {
            return first
        }
        let fallback = makeTab()
        tabs = [fallback]
        activeTabID = fallback.id
        return fallback
    }

    init() {
        let initialTab = AppState(sharedUpdater: updater, sharedAI: aiCommit)
        self.tabs = [initialTab]
        self.activeTabID = initialTab.id
        initialTab.workspace = self

        loadGlobalPreferences()

        updater.onStatusToast = { [weak self] message, isError in
            self?.activeState.showToast(message, isError: isError)
        }
        updater.onBeforeRelaunchTerminate = { [weak self] in
            self?.tabs.forEach { $0.stopFileWatcher() }
        }
        updater.start()

        restoreOpenTabs()
        registerApplicationActivationObserver()
    }

    deinit {
        if let observer = activationObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func registerApplicationActivationObserver() {
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleApplicationDidBecomeActive()
            }
        }
    }

    /// 当用户从外部终端、IDE、访达或其他程序切回 Vein 时，自动对账所有打开标签页并刷新前台仓库状态，
    /// 确保外部删除 Worktree、删除分支或切换分支后零延迟一致展示。
    func handleApplicationDidBecomeActive() {
        let now = Date()
        guard now.timeIntervalSince(launchedAt) >= 0.8 else { return }
        guard now.timeIntervalSince(lastActivationSyncAt) >= 0.4 else { return }
        lastActivationSyncAt = now

        reconcileAllOpenTabsExistence()

        let currentActiveID = activeTabID
        for tab in tabs where tab.currentRepo != nil {
            if tab.id == currentActiveID {
                if !tab.isBranchOperationRunning && !tab.isWorktreeBusy {
                    tab.refreshAll(includeCommits: true, silent: true)
                }
            } else {
                tab.markNeedsRefreshOnActivate(scope: .refsAndHistory)
            }
        }
    }

    /// 用户主动触发的本地全量状态刷新（不发起远程网络请求，专用于快速同步本地 Worktree / 分支 / 提交拓扑）。
    func refreshActiveRepositoryState() {
        reconcileAllOpenTabsExistence()
        guard activeState.currentRepo != nil else { return }
        activeState.refreshAll(includeCommits: true, silent: false)
        activeState.showToast("已同步最新仓库与分支状态")
    }

    private func reconcileAllOpenTabsExistence() {
        let snapshot = tabs
        for tab in snapshot {
            guard let repo = tab.currentRepo else { continue }
            if !GitRunner.isValidRepositoryRoot(repo.url) {
                handleExternalTabRepositoryMissing(tab)
            }
        }
        pruneMissingRecentRepos()
    }

    private func pruneMissingRecentRepos() {
        let beforeCount = recentRepos.count
        recentRepos.removeAll { !GitRunner.isValidRepositoryRoot($0.url) }
        if recentRepos.count != beforeCount {
            persistRecentRepos()
        }
    }

    private func loadGlobalPreferences() {
        if let rawAppearance = UserDefaults.standard.string(forKey: Self.appearanceKey),
           let parsed = AppAppearance(rawValue: rawAppearance) {
            self.appearance = parsed
        }
        if UserDefaults.standard.object(forKey: Self.sidebarVisibleKey) != nil {
            self.showRepoSidebar = UserDefaults.standard.bool(forKey: Self.sidebarVisibleKey)
        }
        let savedScale = UserDefaults.standard.double(forKey: Self.fontScaleKey)
        if savedScale >= Double(Self.minFontScale) && savedScale <= Double(Self.maxFontScale) {
            self.fontScale = Self.clampFontScale(CGFloat(savedScale))
        }
        if let data = UserDefaults.standard.data(forKey: Self.recentReposKey),
           let decoded = try? JSONDecoder().decode([RepositoryInfo].self, from: data) {
            self.recentRepos = decoded.filter { GitRunner.isValidRepositoryRoot($0.url) }
        }
    }

    private func restoreOpenTabs() {
        var paths = UserDefaults.standard.stringArray(forKey: Self.openRepoPathsKey) ?? []
        if paths.isEmpty,
           let legacyPath = UserDefaults.standard.string(forKey: Self.lastRepoKey),
           FileManager.default.fileExists(atPath: legacyPath) {
            paths = [legacyPath]
        }

        let validRoots: [URL] = paths.compactMap { path in
            let url = URL(fileURLWithPath: path)
            guard GitRunner.isValidRepositoryRoot(url) else { return nil }
            return GitRunner.findRepoRoot(from: url)
        }

        var uniqueRoots: [URL] = []
        for root in validRoots where !uniqueRoots.contains(where: { $0.path == root.path }) {
            uniqueRoots.append(root)
        }

        guard !uniqueRoots.isEmpty else { return }

        let savedActivePath = UserDefaults.standard.string(forKey: Self.activeRepoPathKey)
        for (idx, root) in uniqueRoots.enumerated() {
            if idx == 0 {
                tabs[0].loadRepositoryDirectly(at: root)
                recordRecentRepo(at: root)
            } else {
                let tab = makeTab()
                tab.loadRepositoryDirectly(at: root)
                recordRecentRepo(at: root)
                tabs.append(tab)
            }
        }

        if let savedActivePath,
           let match = tabs.first(where: { $0.currentRepo?.path == savedActivePath }) {
            activeTabID = match.id
        } else if let first = tabs.first {
            activeTabID = first.id
        }
        persistOpenTabs()
    }

    private func makeTab() -> AppState {
        let tab = AppState(sharedUpdater: updater, sharedAI: aiCommit)
        tab.workspace = self
        return tab
    }

    func applyWindowAppearance() {
        let nsApp = NSApplication.shared
        switch appearance {
        case .system:
            nsApp.appearance = nil
        case .dark:
            nsApp.appearance = NSAppearance(named: .darkAqua)
        case .light:
            nsApp.appearance = NSAppearance(named: .aqua)
        }
    }

    // MARK: - Multi-Repository Tab Lifecycle

    func openRepository(at url: URL, inNewTab: Bool = true) {
        guard let root = GitRunner.findRepoRoot(from: url) else {
            activeState.showToast("不是 Git 仓库：\(url.lastPathComponent)", isError: true)
            return
        }

        let targetCanonical = GitRunner.canonicalPath(for: root)

        // 若该仓库 / Worktree 已在某个标签页打开，直接切换过去不重复打开
        if let existing = tabs.first(where: { tab in
            guard let path = tab.currentRepo?.path else { return false }
            return GitRunner.canonicalPath(for: path) == targetCanonical
        }) {
            activeTabID = existing.id
            existing.handleTabBecameActive()
            recordRecentRepo(at: root)
            persistOpenTabs()
            return
        }

        // 若当前标签页为空欢迎页，直接复用它；否则根据 inNewTab 新建标签页或替换当前页
        if activeState.currentRepo == nil || !inNewTab {
            activeState.loadRepositoryDirectly(at: root)
        } else {
            let newTab = makeTab()
            newTab.loadRepositoryDirectly(at: root)
            tabs.append(newTab)
            activeTabID = newTab.id
        }

        recordRecentRepo(at: root)
        persistOpenTabs()
    }

    func isPathOpenInTab(_ path: String) -> Bool {
        let targetCanonical = GitRunner.canonicalPath(for: path)
        let targetStandardized = URL(fileURLWithPath: path).standardizedFileURL.path
        return tabs.contains { tab in
            guard let repoPath = tab.currentRepo?.path else { return false }
            return GitRunner.canonicalPath(for: repoPath) == targetCanonical ||
                URL(fileURLWithPath: repoPath).standardizedFileURL.path == targetStandardized
        }
    }

    func refreshSiblingWorktreeTabs(
        sharingCommonGitDir commonGitDirPath: String?,
        excluding tabID: UUID? = nil,
        includeCommits: Bool = true
    ) {
        guard let commonGitDirPath, !commonGitDirPath.isEmpty else { return }
        let targetCommon = GitRunner.canonicalPath(for: commonGitDirPath)
        for tab in tabs where tab.id != tabID {
            if let tabCommon = tab.commonGitDirPath,
               GitRunner.canonicalPath(for: tabCommon) == targetCommon {
                tab.refreshAll(includeCommits: includeCommits, silent: true, propagateToSiblings: false)
            }
        }
    }

    /// 当任意已打开标签页的仓库或 Worktree 在外部程序中被删除时，自动回收失效标签页、清理最近列表，
    /// 并平滑切回同一仓库的主工作树标签页（或自动加载主工作树），同步刷新分支与提交历史。
    func handleExternalTabRepositoryMissing(_ tab: AppState) {
        guard tabs.contains(where: { $0.id == tab.id }),
              let removedRepo = tab.currentRepo else { return }

        let removedPath = removedRepo.path
        let removedCanonical = tab.cachedRepoCanonicalPath ?? GitRunner.canonicalPath(for: removedPath)
        let removedName = removedRepo.name
        let wasLinked = tab.isLinkedWorktree || tab.cachedIsLinkedWorktree
        let commonDir = tab.commonGitDirPath
        let fallbackMainURL: URL? = {
            if let mainPath = tab.cachedMainWorktreePath {
                let candidate = URL(fileURLWithPath: mainPath).standardizedFileURL
                if GitRunner.isValidRepositoryRoot(candidate) {
                    return candidate
                }
            }
            return GitRunner.resolveMainWorktreeRoot(fromCommonGitDir: commonDir)
        }()
        let wasActive = (activeTabID == tab.id)

        removePathFromRecentRepos(removedPath, extraCanonicalPath: removedCanonical)

        let targetCommon = commonDir.map { GitRunner.canonicalPath(for: $0) }
        let liveSiblingTabs: [AppState] = tabs.filter { candidate in
            guard candidate.id != tab.id,
                  let repo = candidate.currentRepo,
                  GitRunner.isValidRepositoryRoot(repo.url) else { return false }
            if let targetCommon, let candCommon = candidate.commonGitDirPath {
                return GitRunner.canonicalPath(for: candCommon) == targetCommon
            }
            if let fallbackMainURL {
                return GitRunner.canonicalPath(for: repo.url) == GitRunner.canonicalPath(for: fallbackMainURL)
            }
            return false
        }

        // 优先切回已打开的主工作树标签页（或任意存活兄弟 Worktree 标签页）
        if let preferredSibling = liveSiblingTabs.first(where: { !$0.isLinkedWorktree }) ?? liveSiblingTabs.first {
            if let idx = tabs.firstIndex(where: { $0.id == tab.id }) {
                tab.cleanup()
                tabs.remove(at: idx)
            }
            if wasActive {
                activeTabID = preferredSibling.id
            }
            persistOpenTabs()
            refreshSiblingWorktreeTabs(sharingCommonGitDir: commonDir, includeCommits: true)
            activeState.showToast("Worktree「\(removedName)」已在外部移除，已自动同步")
            return
        }

        // 若当前没有其他兄弟标签页打开，但主工作树依然存在，则在当前标签页平滑回退打开主工作树
        if wasLinked,
           let mainURL = fallbackMainURL,
           GitRunner.canonicalPath(for: mainURL) != removedCanonical,
           mainURL.standardizedFileURL.path != URL(fileURLWithPath: removedPath).standardizedFileURL.path,
           (tabs.count == 1 || wasActive) {
            tab.loadRepositoryDirectly(at: mainURL)
            recordRecentRepo(at: mainURL)
            persistOpenTabs()
            tab.showToast("Worktree「\(removedName)」已在外部移除，已切回主工作树")
            return
        }

        closeTab(tab)
        let kindLabel = wasLinked ? "Worktree" : "仓库"
        activeState.showToast("\(kindLabel)「\(removedName)」已在外部移除，已关闭标签页")
    }

    /// 当某个存活标签页刷新出最新 `worktrees` 列表时，自动核对并关闭同一仓库下已被外部移除或目录失效的后台兄弟标签页。
    func reconcileOpenWorktreeTabs(
        validWorktrees: [WorktreeInfo],
        commonGitDirPath: String?,
        sourceTabID: UUID
    ) {
        guard let commonGitDirPath, !commonGitDirPath.isEmpty else { return }
        let targetCommon = GitRunner.canonicalPath(for: commonGitDirPath)

        let activeWorktreePaths: [(canonical: String, standardized: String)] = validWorktrees
            .filter { !$0.isBare && !$0.isPrunable }
            .map {
                (
                    GitRunner.canonicalPath(for: $0.path),
                    URL(fileURLWithPath: $0.path).standardizedFileURL.path
                )
            }

        let candidates = tabs.filter { $0.id != sourceTabID }
        for candidate in candidates {
            guard let repo = candidate.currentRepo else { continue }
            if !GitRunner.isValidRepositoryRoot(repo.url) {
                handleExternalTabRepositoryMissing(candidate)
                continue
            }
            guard let candCommon = candidate.commonGitDirPath,
                  GitRunner.canonicalPath(for: candCommon) == targetCommon else {
                continue
            }
            let candCanonical = candidate.cachedRepoCanonicalPath ?? GitRunner.canonicalPath(for: repo.path)
            let candStandardized = URL(fileURLWithPath: repo.path).standardizedFileURL.path
            let stillListedAndValid = activeWorktreePaths.contains { entry in
                entry.canonical == candCanonical || entry.standardized == candStandardized
            }
            if !stillListedAndValid && !activeWorktreePaths.isEmpty {
                handleExternalTabRepositoryMissing(candidate)
            }
        }
    }

    func handleWorktreeRemoved(at path: String, canonicalPath: String? = nil, commonGitDirPath: String?) {
        let targetCanonical = canonicalPath ?? GitRunner.canonicalPath(for: path)
        let targetStandardized = URL(fileURLWithPath: path).standardizedFileURL.path
        let matchesTarget: (String) -> Bool = { candidate in
            let candCanonical = GitRunner.canonicalPath(for: candidate)
            let candStandardized = URL(fileURLWithPath: candidate).standardizedFileURL.path
            return candCanonical == targetCanonical || candStandardized == targetStandardized
        }
        let matchingTabs = tabs.filter { tab in
            guard let repoPath = tab.currentRepo?.path else { return false }
            return matchesTarget(repoPath)
        }
        for tab in matchingTabs {
            closeTab(tab)
        }
        recentRepos.removeAll { matchesTarget($0.path) }
        persistRecentRepos()
        refreshSiblingWorktreeTabs(sharingCommonGitDir: commonGitDirPath, includeCommits: true)
    }

    func handleWorktreeMoved(from oldPath: String, to newPath: String, commonGitDirPath: String?) {
        let oldCanonical = GitRunner.canonicalPath(for: oldPath)
        let newURL = URL(fileURLWithPath: newPath).standardizedFileURL
        for tab in tabs {
            if let repoPath = tab.currentRepo?.path,
               GitRunner.canonicalPath(for: repoPath) == oldCanonical {
                tab.loadRepositoryDirectly(at: newURL)
            }
        }
        recentRepos.removeAll { GitRunner.canonicalPath(for: $0.path) == oldCanonical }
        recordRecentRepo(at: newURL)
        persistOpenTabs()
        refreshSiblingWorktreeTabs(sharingCommonGitDir: commonGitDirPath, includeCommits: true)
    }

    func openNewEmptyTab() {
        if let existingEmpty = tabs.first(where: { $0.currentRepo == nil }) {
            activeTabID = existingEmpty.id
            return
        }
        let tab = makeTab()
        tabs.append(tab)
        activeTabID = tab.id
    }

    func selectTab(_ tab: AppState) {
        activeTabID = tab.id
        tab.handleTabBecameActive()
        persistOpenTabs()
    }

    func selectAdjacentTab(offset: Int) {
        guard tabs.count > 1,
              let idx = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        let nextIdx = (idx + offset + tabs.count) % tabs.count
        activeTabID = tabs[nextIdx].id
        tabs[nextIdx].handleTabBecameActive()
        persistOpenTabs()
    }

    func closeTab(_ tab: AppState) {
        guard let idx = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        tab.cleanup()

        if tabs.count == 1 {
            // 最后一个标签页：重置为空欢迎页，保持窗口不退出
            let fresh = makeTab()
            tabs = [fresh]
            activeTabID = fresh.id
        } else {
            tabs.remove(at: idx)
            if activeTabID == tab.id {
                let nextIdx = min(idx, tabs.count - 1)
                activeTabID = tabs[nextIdx].id
                tabs[nextIdx].handleTabBecameActive()
            }
        }
        persistOpenTabs()
    }

    func closeActiveTab() {
        closeTab(activeState)
    }

    func openRepositoryDialog(inNewTab: Bool = true) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "打开仓库"
        panel.message = "选择一个或多个 Git 仓库目录（支持多选同时打开）"

        if panel.runModal() == .OK {
            for url in panel.urls {
                openRepository(at: url, inNewTab: inNewTab)
            }
        }
    }

    func recordRecentRepo(at root: URL) {
        let info = RepositoryInfo(path: root.path, name: root.lastPathComponent, lastOpened: Date())
        recentRepos.removeAll { $0.path == info.path }
        recentRepos.insert(info, at: 0)
        if recentRepos.count > 16 {
            recentRepos = Array(recentRepos.prefix(16))
        }
        persistRecentRepos()
        UserDefaults.standard.set(root.path, forKey: Self.lastRepoKey)
    }

    func removeRecentRepo(_ repo: RepositoryInfo) {
        removePathFromRecentRepos(repo.path)
    }

    private func removePathFromRecentRepos(_ path: String, extraCanonicalPath: String? = nil) {
        let targetCanonical = GitRunner.canonicalPath(for: path)
        let targetStandardized = URL(fileURLWithPath: path).standardizedFileURL.path
        recentRepos.removeAll { candidate in
            let candCanonical = GitRunner.canonicalPath(for: candidate.path)
            let candStandardized = URL(fileURLWithPath: candidate.path).standardizedFileURL.path
            return candCanonical == targetCanonical ||
                candStandardized == targetStandardized ||
                (extraCanonicalPath != nil && candCanonical == extraCanonicalPath)
        }
        persistRecentRepos()
    }

    private func persistRecentRepos() {
        if let data = try? JSONEncoder().encode(recentRepos) {
            UserDefaults.standard.set(data, forKey: Self.recentReposKey)
        }
    }

    private func persistOpenTabs() {
        let paths = tabs.compactMap { $0.currentRepo?.path }
        UserDefaults.standard.set(paths, forKey: Self.openRepoPathsKey)
        if let activePath = activeState.currentRepo?.path {
            UserDefaults.standard.set(activePath, forKey: Self.activeRepoPathKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.activeRepoPathKey)
        }
    }
}
