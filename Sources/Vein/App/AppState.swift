import SwiftUI
import AppKit

enum PendingDestructiveAction: Identifiable {
    case discardFiles([FileChange], scopeLabel: String?)
    case discardHunk(DiffHunk, fileName: String)
    case forceDeleteBranch(BranchInfo)
    case deleteTag(TagInfo)
    case dropStash(StashEntry)
    case abortRepoOperation(RepoOperationState)

    var id: String {
        switch self {
        case .discardFiles(let files, let scope): return "discard-files:\(scope ?? ""):\(files.map(\.id).joined(separator: ","))"
        case .discardHunk(let hunk, let fileName): return "discard-hunk:\(fileName):\(hunk.id)"
        case .forceDeleteBranch(let branch): return "force-delete-branch:\(branch.id)"
        case .deleteTag(let tag): return "delete-tag:\(tag.id)"
        case .dropStash(let stash): return "drop-stash:\(stash.id)"
        case .abortRepoOperation(let state): return "abort-op:\(String(describing: state))"
        }
    }

    var title: String {
        switch self {
        case .discardFiles(let files, let scopeLabel):
            if let scopeLabel, !scopeLabel.isEmpty {
                return "确认放弃目录「\(scopeLabel)」下 \(files.count) 个文件的改动？"
            }
            if files.count == 1, let single = files.first {
                return "确认放弃 \(single.fileName) 的改动？"
            }
            return "确认放弃所选 \(files.count) 个文件的改动？"
        case .discardHunk(_, let fileName):
            return "确认放弃 \(fileName) 中的此改动块？"
        case .forceDeleteBranch(let branch):
            return "确认强制删除分支 \(branch.name) (-D)？"
        case .deleteTag(let tag):
            return "确认删除本地标签 \(tag.name)？"
        case .dropStash(let stash):
            return "确认删除贮藏 \(stash.ref)？"
        case .abortRepoOperation(let state):
            return "确认中止当前\(state.badgeText ?? "操作")？"
        }
    }

    var confirmButtonTitle: String {
        switch self {
        case .discardFiles(let files, _):
            return files.count > 1 ? "放弃全部 \(files.count) 个文件" : "放弃改动"
        case .discardHunk: return "放弃此改动块"
        case .forceDeleteBranch: return "强制删除 (-D)"
        case .deleteTag: return "删除标签"
        case .dropStash: return "删除贮藏"
        case .abortRepoOperation(let state): return "中止\(state.badgeText ?? "操作")"
        }
    }

    var message: String {
        switch self {
        case .discardFiles(let files, _):
            let untrackedCount = files.filter { $0.kind == .untracked }.count
            let previewPaths = files.prefix(5).map(\.path).joined(separator: "\n")
            let overflow = files.count > 5 ? "\n… 等共 \(files.count) 个文件" : ""
            let untrackedNote = untrackedCount > 0 ? "（其中 \(untrackedCount) 个未跟踪文件将移至废纸篓）" : ""
            return "已跟踪文件的未提交修改将被永久还原且无法恢复\(untrackedNote)：\n\(previewPaths)\(overflow)"
        case .discardHunk(let hunk, _):
            return "将永久撤销该改动块（\(hunk.header)）中未暂存的修改，无法通过撤销恢复。"
        case .forceDeleteBranch(let branch):
            return "强制删除将忽略分支 \(branch.name) 是否已合并，该分支上尚未合并的提交可能难以找回。"
        case .deleteTag(let tag):
            return "将从本地仓库移除标签 \(tag.name)（\(tag.commitHash)），不会影响远程标签。"
        case .dropStash(let stash):
            return "将永久删除贮藏 \(stash.ref)（\(stash.message)），删除后无法直接恢复。"
        case .abortRepoOperation(let state):
            return "将中止正在进行的\(state.badgeText ?? "操作")并恢复到操作前状态，当前已解决的冲突修改会被丢弃。"
        }
    }
}

enum PendingCloudAIAction: Identifiable {
    case generateCommit
    case reviewDiff

    var id: String {
        switch self {
        case .generateCommit: return "generateCommit"
        case .reviewDiff: return "reviewDiff"
        }
    }

    var title: String {
        switch self {
        case .generateCommit: return "确认向云端 AI 发送变更摘要？"
        case .reviewDiff: return "确认向云端 AI 发送代码审查上下文？"
        }
    }

    var confirmButtonTitle: String {
        switch self {
        case .generateCommit: return "信任并生成"
        case .reviewDiff: return "信任并审查"
        }
    }
}

@MainActor
final class AppState: ObservableObject, Identifiable {
    let id = UUID()
    weak var workspace: WorkspaceManager?

    // MARK: - Shared Global Services
    let updater: AppUpdaterService
    let aiCommit: AICommitService
    @Published var currentRepo: RepositoryInfo?
    @Published var activeTab: AppTab = .changes
    @Published var diffDisplayMode: DiffDisplayMode = .unified
    @Published var useFileTreeView: Bool = true {
        didSet {
            UserDefaults.standard.set(useFileTreeView, forKey: Self.useFileTreeViewKey)
        }
    }
    @Published var useBranchTreeView: Bool = true {
        didSet {
            UserDefaults.standard.set(useBranchTreeView, forKey: Self.useBranchTreeViewKey)
        }
    }
    @Published var ignoreWhitespace: Bool = false {
        didSet {
            UserDefaults.standard.set(ignoreWhitespace, forKey: Self.ignoreWhitespaceKey)
            reloadVisibleDiffs()
        }
    }
    @Published var diffSoftWrap: Bool = false {
        didSet {
            UserDefaults.standard.set(diffSoftWrap, forKey: Self.diffSoftWrapKey)
        }
    }
    @Published var diffContextMode: DiffContextMode = .compact {
        didSet {
            UserDefaults.standard.set(diffContextMode.rawValue, forKey: Self.diffContextModeKey)
            reloadVisibleDiffs()
        }
    }
    @Published var activePane: ActiveWorkspacePane = .middle
    @Published var lastFetchDate: Date? = nil
    @Published var installedEditors: [ExternalEditor] = []
    @Published var preferredEditorID: String = "" {
        didSet {
            UserDefaults.standard.set(preferredEditorID, forKey: Self.preferredEditorKey)
        }
    }
    @Published var pullStrategy: PullStrategy = .rebase {
        didSet {
            UserDefaults.standard.set(pullStrategy.rawValue, forKey: Self.pullStrategyKey)
        }
    }

    var recentRepos: [RepositoryInfo] {
        workspace?.recentRepos ?? []
    }

    var appearance: AppAppearance {
        get { workspace?.appearance ?? .dark }
        set { workspace?.appearance = newValue }
    }

    var showRepoSidebar: Bool {
        get { workspace?.showRepoSidebar ?? true }
        set { workspace?.showRepoSidebar = newValue }
    }

    // MARK: - Repository State
    @Published var status: RepoStatusSummary = RepoStatusSummary()
    @Published var branches: [BranchInfo] = []
    @Published var worktrees: [WorktreeInfo] = []
    @Published var stashes: [StashEntry] = []
    @Published var tags: [TagInfo] = []
    @Published var submodules: [SubmoduleInfo] = []
    @Published var commits: [CommitSummary] = []
    @Published var graphRows: [GraphRowLayout] = []

    // MARK: - Changes Selection & Diff
    @Published var changesFileFilter: String = ""
    @Published var selectedFile: FileChange?
    @Published var currentWorkingDiff: DiffFile?
    @Published var currentWorkingImageDiff: ImageDiffSnapshot?
    @Published var currentConflictDoc: ConflictDocument?
    @Published var selectedDiffLineIDs: Set<Int> = []
    @Published var commitMessage: String = ""
    @Published var isAmend: Bool = false
    @Published var autoPushAfterCommit: Bool = false {
        didSet {
            UserDefaults.standard.set(autoPushAfterCommit, forKey: Self.autoPushKey)
        }
    }

    // MARK: - History Selection & Diff
    @Published var historySearch: String = ""
    @Published var historySearchScope: HistorySearchScope = .message
    @Published var historyRefFilter: String? = nil
    @Published var selectedSidebarRefID: String? = nil
    @Published var historyScrollRequestID: Int = 0
    @Published var commitLimit: Int = 600
    @Published var hasMoreCommits: Bool = false
    @Published var showAllBranches: Bool = true
    @Published var selectedCommit: CommitSummary?
    @Published var selectedCommitDetail: CommitDetail?
    @Published var selectedCommitFile: CommitFileChange?
    @Published var currentCommitDiff: DiffFile?
    @Published var currentCommitImageDiff: ImageDiffSnapshot?

    // MARK: - Overlays & Feedback
    @Published var isCommandPaletteOpen: Bool = false
    @Published var isBranchPopoverOpen: Bool = false
    @Published var isRepoPopoverOpen: Bool = false
    @Published var isNewBranchSheetOpen: Bool = false
    @Published var isNewWorktreeSheetOpen: Bool = false
    @Published var newWorktreeContext: WorktreeCreationContext? = nil
    @Published var worktreePendingRemoval: WorktreeInfo? = nil
    @Published var worktreePendingMove: WorktreeInfo? = nil
    @Published var isWorktreeBusy: Bool = false
    @Published var mergeBranchRequest: MergeBranchRequest? = nil
    @Published var isMergingBranches: Bool = false
    @Published var isCloneSheetOpen: Bool = false
    @Published var isCloning: Bool = false
    @Published var isNewTagSheetOpen: Bool = false
    @Published var tagTargetCommit: CommitSummary? = nil
    @Published var isAISettingsSheetOpen: Bool = false
    @Published var generateAIAfterSettingsSave: Bool = false
    @Published var reviewAIAfterSettingsSave: Bool = false
    @Published var isAIReviewSheetOpen: Bool = false
    @Published var aiReviewResult: String = ""
    @Published var aiReviewError: String? = nil
    @Published var isUpdateNotesSheetOpen: Bool = false
    @Published var stashPreview: StashPreviewState? = nil
    @Published var newBranchStartPoint: String? = nil
    @Published var filePendingDiscard: FileChange? = nil
    @Published var pendingHardResetCommit: CommitSummary? = nil
    @Published var pendingForcePush: Bool = false
    @Published var pendingDestructiveAction: PendingDestructiveAction? = nil
    @Published var pendingCloudAIConsent: PendingCloudAIAction? = nil

    var currentRepoHasCommitRulesFile: Bool {
        guard let root = currentRepo?.url else { return false }
        let candidates = [".vein-commit-rules", ".git-commit-rules", ".commit-rules"]
        return candidates.contains { FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path) }
    }

    // MARK: - Worktree Derived Properties

    var currentWorktree: WorktreeInfo? {
        worktrees.first(where: { $0.isCurrent })
    }

    var mainWorktree: WorktreeInfo? {
        worktrees.first(where: { $0.isMain })
    }

    var linkedWorktrees: [WorktreeInfo] {
        worktrees.filter { !$0.isMain }
    }

    var isLinkedWorktree: Bool {
        guard let current = currentWorktree else { return false }
        return !current.isMain
    }

    var displayRepoTitle: String {
        guard let repo = currentRepo else { return "打开仓库" }
        if isLinkedWorktree, let main = mainWorktree, main.directoryName != repo.name {
            return "\(main.directoryName): \(repo.name)"
        }
        return repo.name
    }

    var prunableWorktreeCount: Int {
        worktrees.filter { $0.isPrunable }.count
    }

    private(set) var cachedRepoCanonicalPath: String? = nil
    private(set) var cachedCommonGitDirPath: String? = nil
    private(set) var cachedMainWorktreePath: String? = nil
    private(set) var cachedIsLinkedWorktree: Bool = false

    var commonGitDirPath: String? {
        if let repo = currentRepo,
           let live = GitRunner.resolveCommonGitDir(for: repo.url)?.path {
            return GitRunner.canonicalPath(for: live)
        }
        return cachedCommonGitDirPath
    }

    /// 返回当前有效（目录存在且未失效）的检出该本地分支的 Worktree
    func worktree(forLocalBranch branchName: String) -> WorktreeInfo? {
        worktrees.first { !$0.isBare && !$0.isPrunable && $0.branchName == branchName }
    }

    /// 返回因目录被外部删除而处于待清理（prunable）状态、但元数据仍指向该分支的 Worktree
    func prunableWorktree(forLocalBranch branchName: String) -> WorktreeInfo? {
        worktrees.first { !$0.isBare && $0.isPrunable && $0.branchName == branchName }
    }

    /// 判断某个 Worktree 记录所关联的本地分支引用是否已在外部程序中被删除
    func isWorktreeBranchDeleted(_ worktree: WorktreeInfo) -> Bool {
        guard !worktree.isBare, !worktree.isDetached,
              let branch = worktree.branchName, !branch.isEmpty else {
            return false
        }
        if status.isUnborn && worktree.isCurrent {
            return false
        }
        if worktree.isUnbornOrZeroHead && !status.isUnborn {
            return true
        }
        guard !branches.isEmpty else { return false }
        return !branches.contains(where: { !$0.isRemote && $0.name == branch })
    }

    @Published var isSyncing: Bool = false
    @Published var activeOperation: ActiveGitOperation? = nil
    @Published var recentBranchFeedback: [String: BranchCompletionFeedback] = [:]
    @Published var isLoadingStatus: Bool = false
    @Published var isLoadingCommits: Bool = false
    @Published var toast: ToastMessage?

    var isBranchOperationRunning: Bool {
        activeOperation != nil || isSyncing || isMergingBranches
    }

    // MARK: - Internals
    private var repository: GitRepository?
    private var fileWatcher: FileWatcher?
    private var directoryLifelineWatcher: DirectoryLifelineWatcher?
    private var refreshTask: Task<Void, Never>?
    private var workingDiffTask: Task<Void, Never>?
    private var commitDetailTask: Task<Void, Never>?
    private var commitDiffTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var branchFeedbackTask: Task<Void, Never>?
    private var conflictUndoStacks: [String: [String]] = [:]
    @Published private(set) var conflictUndoRevision: Int = 0
    private var pendingBackgroundRefreshScope: FileWatchScope? = nil

    var canUndoConflictResolution: Bool {
        _ = conflictUndoRevision
        guard let path = currentConflictDoc?.path else { return false }
        return !(conflictUndoStacks[path]?.isEmpty ?? true)
    }

    private static let diffModeKey = "com.vein.diffDisplayMode"
    private static let useFileTreeViewKey = "com.vein.useFileTreeView"
    private static let useBranchTreeViewKey = "com.vein.useBranchTreeView"
    private static let autoPushKey = "com.vein.autoPushAfterCommit"
    private static let pullStrategyKey = "com.vein.pullStrategy"
    private static let ignoreWhitespaceKey = "com.vein.ignoreWhitespace"
    private static let diffSoftWrapKey = "com.vein.diffSoftWrap"
    private static let diffContextModeKey = "com.vein.diffContextMode"
    private static let preferredEditorKey = "com.vein.preferredEditorBundleID"

    var preferredEditor: ExternalEditor? {
        ExternalEditorService.resolvePreferredEditor(savedBundleID: preferredEditorID, installed: installedEditors)
    }

    var statusBarLineTotals: (additions: Int, deletions: Int) {
        var adds = 0
        var dels = 0
        for f in status.staged {
            adds += f.additions ?? 0
            dels += f.deletions ?? 0
        }
        for f in status.unstaged {
            adds += f.additions ?? 0
            dels += f.deletions ?? 0
        }
        return (adds, dels)
    }

    init(
        sharedUpdater: AppUpdaterService? = nil,
        sharedAI: AICommitService? = nil
    ) {
        self.updater = sharedUpdater ?? AppUpdaterService()
        self.aiCommit = sharedAI ?? AICommitService()
        loadPreferences()
    }

    func stopFileWatcher() {
        fileWatcher?.stop()
        directoryLifelineWatcher?.stop()
    }

    func cleanup() {
        fileWatcher?.stop()
        fileWatcher = nil
        directoryLifelineWatcher?.stop()
        directoryLifelineWatcher = nil
        refreshTask?.cancel()
        workingDiffTask?.cancel()
        commitDetailTask?.cancel()
        commitDiffTask?.cancel()
        searchTask?.cancel()
        toastTask?.cancel()
        branchFeedbackTask?.cancel()
    }

    private func loadPreferences() {
        if let rawMode = UserDefaults.standard.string(forKey: Self.diffModeKey),
           let parsed = DiffDisplayMode(rawValue: rawMode) {
            self.diffDisplayMode = parsed
        }
        if UserDefaults.standard.object(forKey: Self.useFileTreeViewKey) != nil {
            self.useFileTreeView = UserDefaults.standard.bool(forKey: Self.useFileTreeViewKey)
        } else {
            self.useFileTreeView = true
        }
        if UserDefaults.standard.object(forKey: Self.useBranchTreeViewKey) != nil {
            self.useBranchTreeView = UserDefaults.standard.bool(forKey: Self.useBranchTreeViewKey)
        } else {
            self.useBranchTreeView = true
        }
        if let rawStrategy = UserDefaults.standard.string(forKey: Self.pullStrategyKey),
           let parsed = PullStrategy(rawValue: rawStrategy) {
            self.pullStrategy = parsed
        }
        self.ignoreWhitespace = UserDefaults.standard.bool(forKey: Self.ignoreWhitespaceKey)
        self.diffSoftWrap = UserDefaults.standard.bool(forKey: Self.diffSoftWrapKey)
        let savedCtx = UserDefaults.standard.integer(forKey: Self.diffContextModeKey)
        if let parsedCtx = DiffContextMode(rawValue: savedCtx) {
            self.diffContextMode = parsedCtx
        }
        self.installedEditors = ExternalEditorService.detectInstalledEditors()
        let savedEditor = UserDefaults.standard.string(forKey: Self.preferredEditorKey) ?? ""
        self.preferredEditorID = ExternalEditorService.resolvePreferredEditor(savedBundleID: savedEditor, installed: self.installedEditors)?.id ?? ""
        self.autoPushAfterCommit = UserDefaults.standard.bool(forKey: Self.autoPushKey)
    }

    func setDiffDisplayMode(_ mode: DiffDisplayMode) {
        diffDisplayMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: Self.diffModeKey)
    }

    func toggleDiffDisplayMode() {
        setDiffDisplayMode(diffDisplayMode == .unified ? .split : .unified)
    }

    func reloadVisibleDiffs() {
        if let file = selectedFile {
            loadDiff(for: file)
        }
        if let commitFile = selectedCommitFile {
            selectCommitFile(commitFile)
        }
    }

    func applyWindowAppearance() {
        workspace?.applyWindowAppearance()
    }

    // MARK: - Repository Opening & Switching

    func openRepositoryDialog(inNewTab: Bool = true) {
        if let workspace {
            workspace.openRepositoryDialog(inNewTab: inNewTab)
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "打开仓库"
        panel.message = "选择一个 Git 仓库目录"

        if panel.runModal() == .OK, let url = panel.url {
            openRepository(at: url, inNewTab: inNewTab)
        }
    }

    func openRepository(at url: URL, inNewTab: Bool = true) {
        if let workspace {
            workspace.openRepository(at: url, inNewTab: inNewTab)
            return
        }
        loadRepositoryDirectly(at: url)
    }

    func loadRepositoryDirectly(at url: URL) {
        guard let root = GitRunner.findRepoRoot(from: url) else {
            showToast("不是 Git 仓库：\(url.lastPathComponent)", isError: true)
            return
        }

        cachedRepoCanonicalPath = GitRunner.canonicalPath(for: root)
        let resolvedGitDir = GitRunner.resolveGitDir(for: root).map { GitRunner.canonicalPath(for: $0) }
        let resolvedCommonDir = GitRunner.resolveCommonGitDir(for: root).map { GitRunner.canonicalPath(for: $0) }
        cachedCommonGitDirPath = resolvedCommonDir
        cachedMainWorktreePath = GitRunner.resolveMainWorktreeRoot(fromCommonGitDir: resolvedCommonDir).map { GitRunner.canonicalPath(for: $0) }
        if let resolvedGitDir, let resolvedCommonDir {
            cachedIsLinkedWorktree = resolvedGitDir != resolvedCommonDir
        } else {
            cachedIsLinkedWorktree = false
        }
        pendingBackgroundRefreshScope = nil

        let info = RepositoryInfo(path: root.path, name: root.lastPathComponent, lastOpened: Date())
        currentRepo = info
        repository = GitRepository(rootURL: root)

        // Reset view state cleanly
        changesFileFilter = ""
        selectedFile = nil
        currentWorkingDiff = nil
        currentWorkingImageDiff = nil
        currentConflictDoc = nil
        selectedDiffLineIDs = []
        selectedCommit = nil
        selectedCommitDetail = nil
        selectedCommitFile = nil
        currentCommitDiff = nil
        currentCommitImageDiff = nil
        lastFetchDate = nil
        historySearch = ""
        historySearchScope = .message
        historyRefFilter = nil
        selectedSidebarRefID = nil
        commitLimit = 600
        hasMoreCommits = false
        isAmend = false
        stashPreview = nil
        submodules = []
        worktrees = []

        setupWatcher(for: root)
        refreshAll(includeCommits: true)
    }

    func removeRecentRepo(_ repo: RepositoryInfo) {
        workspace?.removeRecentRepo(repo)
    }

    func initializeRepositoryDialog() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "在此初始化"
        panel.message = "选择文件夹以初始化新的 Git 仓库"

        if panel.runModal() == .OK, let url = panel.url {
            Task {
                do {
                    try await GitRepository.initRepository(at: url)
                    openRepository(at: url)
                    showToast("已在 \(url.lastPathComponent) 初始化 Git 仓库")
                } catch {
                    showToast(error.localizedDescription, isError: true)
                }
            }
        }
    }

    private func setupWatcher(for root: URL) {
        fileWatcher?.stop()
        directoryLifelineWatcher?.stop()

        var watchPaths = [root.path]
        var gitDirs: [String] = []
        if let gitDir = GitRunner.resolveGitDir(for: root) {
            gitDirs.append(gitDir.path)
            if !gitDir.path.hasPrefix(root.path + "/") {
                watchPaths.append(gitDir.path)
            }
        }
        if let commonGitDir = GitRunner.resolveCommonGitDir(for: root) {
            gitDirs.append(commonGitDir.path)
            if !commonGitDir.path.hasPrefix(root.path + "/") {
                watchPaths.append(commonGitDir.path)
            }
        }
        let watcher = FileWatcher(paths: watchPaths, gitDirs: gitDirs) { [weak self] scope in
            Task { @MainActor [weak self] in
                self?.handleFileWatchEvent(scope: scope)
            }
        }
        watcher.start()
        self.fileWatcher = watcher

        let lifeline = DirectoryLifelineWatcher { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleWatchedDirectoryRemovedOrMoved()
            }
        }
        lifeline.updateWatchedDirectories([root.path])
        self.directoryLifelineWatcher = lifeline
    }

    private func updateLifelineWatchedPaths(root: URL, worktrees: [WorktreeInfo]) {
        guard let lifeline = directoryLifelineWatcher else { return }
        var paths: [String] = [root.path]
        for wt in worktrees where !wt.isBare && !wt.isPrunable {
            paths.append(wt.path)
        }
        lifeline.updateWatchedDirectories(paths)
    }

    private func handleWatchedDirectoryRemovedOrMoved() {
        if let repo = currentRepo, !GitRunner.isValidRepositoryRoot(repo.url) {
            handleCurrentRepositoryMissing()
            return
        }
        handleFileWatchEvent(scope: .refsAndHistory)
    }

    func markNeedsRefreshOnActivate(scope: FileWatchScope = .refsAndHistory) {
        if pendingBackgroundRefreshScope == nil {
            pendingBackgroundRefreshScope = scope
        } else {
            pendingBackgroundRefreshScope?.merge(scope)
        }
    }

    /// P1-1: 前台标签页按事件分级刷新（工作区保存不重算提交图）；后台标签页先校验根目录存活，再标脏待激活时刷新。
    private func handleFileWatchEvent(scope: FileWatchScope) {
        if let repo = currentRepo, !GitRunner.isValidRepositoryRoot(repo.url) {
            handleCurrentRepositoryMissing()
            return
        }
        if let workspace, workspace.activeTabID != id {
            markNeedsRefreshOnActivate(scope: scope)
            return
        }
        refreshAll(includeCommits: scope == .refsAndHistory, silent: true)
    }

    func handleTabBecameActive() {
        if let repo = currentRepo, !GitRunner.isValidRepositoryRoot(repo.url) {
            handleCurrentRepositoryMissing()
            return
        }
        guard let pending = pendingBackgroundRefreshScope else { return }
        pendingBackgroundRefreshScope = nil
        refreshAll(includeCommits: pending == .refsAndHistory, silent: true)
    }

    private func handleCurrentRepositoryMissing() {
        isLoadingStatus = false
        isLoadingCommits = false
        if let workspace {
            workspace.handleExternalTabRepositoryMissing(self)
        } else {
            cleanup()
            currentRepo = nil
            repository = nil
            status = RepoStatusSummary()
            branches = []
            worktrees = []
            stashes = []
            tags = []
            submodules = []
            commits = []
            graphRows = []
        }
    }

    /// 当外部程序删除分支、标签或 Worktree 后，自动收敛侧栏选中态、历史分支筛选与待确认弹窗，避免悬挂引用导致空历史或误操作。
    private func reconcileRefsAndOverlaysAfterRefresh(
        newBranches: [BranchInfo],
        newTags: [TagInfo],
        newWorktrees: [WorktreeInfo]
    ) -> Bool {
        var clearedHistoryRefFilter = false

        if let selectedID = selectedSidebarRefID {
            if selectedID.hasPrefix("tag:") {
                if !newTags.contains(where: { "tag:\($0.name)" == selectedID }) {
                    selectedSidebarRefID = nil
                }
            } else if !newBranches.contains(where: { $0.id == selectedID }) {
                selectedSidebarRefID = nil
            }
        }

        if let refFilter = historyRefFilter {
            let matchesBranch = newBranches.contains { $0.name == refFilter || $0.fullName == refFilter }
            let matchesTag = newTags.contains { $0.name == refFilter || "refs/tags/\($0.name)" == refFilter }
            if !matchesBranch && !matchesTag {
                historyRefFilter = nil
                clearedHistoryRefFilter = true
            }
        }

        if let pendingRemoval = worktreePendingRemoval,
           !newWorktrees.contains(where: {
               $0.path == pendingRemoval.path ||
               GitRunner.canonicalPath(for: $0.path) == GitRunner.canonicalPath(for: pendingRemoval.path)
           }) {
            worktreePendingRemoval = nil
        }

        if let pendingMove = worktreePendingMove,
           !newWorktrees.contains(where: {
               !$0.isPrunable && (
                   $0.path == pendingMove.path ||
                   GitRunner.canonicalPath(for: $0.path) == GitRunner.canonicalPath(for: pendingMove.path)
               )
           }) {
            worktreePendingMove = nil
        }

        if let mergeReq = mergeBranchRequest,
           !newBranches.contains(where: { $0.id == mergeReq.sourceBranch.id }) {
            mergeBranchRequest = nil
        }

        return clearedHistoryRefFilter
    }

    // MARK: - Parallel Refresh

    func refreshAll(
        includeCommits: Bool = true,
        silent: Bool = false,
        propagateToSiblings: Bool = true
    ) {
        guard let repo = repository else { return }
        guard GitRunner.isValidRepositoryRoot(repo.rootURL) else {
            handleCurrentRepositoryMissing()
            return
        }

        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            guard let self else { return }
            if !silent { self.isLoadingStatus = true }

            await repo.invalidateDiffCache()

            do {
                async let statusTask = repo.loadStatus()
                async let branchesTask = repo.loadBranches()
                async let worktreesTask = repo.loadWorktrees()
                async let stashesTask = repo.loadStashes()
                async let tagsTask = repo.loadTags()
                async let submodulesTask = repo.loadSubmodules()

                let (newStatus, newBranches, newWorktrees, newStashes, newTags, newSubmodules) = try await (statusTask, branchesTask, worktreesTask, stashesTask, tagsTask, submodulesTask)
                try Task.checkCancellation()

                guard GitRunner.isValidRepositoryRoot(repo.rootURL) else {
                    self.handleCurrentRepositoryMissing()
                    return
                }

                let oldTagSig = self.tags.map { "\($0.name):\($0.commitHash)" }
                let newTagSig = newTags.map { "\($0.name):\($0.commitHash)" }
                let refsTopologyChanged =
                    self.status.headOID != newStatus.headOID ||
                    self.status.branchName != newStatus.branchName ||
                    self.branches != newBranches ||
                    self.worktrees != newWorktrees ||
                    oldTagSig != newTagSig

                self.status = newStatus
                self.branches = newBranches
                self.worktrees = newWorktrees
                self.stashes = newStashes
                self.tags = newTags
                self.submodules = newSubmodules
                self.lastFetchDate = await repo.readLastFetchDate()
                self.isLoadingStatus = false

                if let mainWT = newWorktrees.first(where: { $0.isMain }) {
                    self.cachedMainWorktreePath = mainWT.path
                }
                if let currentWT = newWorktrees.first(where: { $0.isCurrent }) {
                    self.cachedIsLinkedWorktree = !currentWT.isMain
                }
                self.updateLifelineWatchedPaths(root: repo.rootURL, worktrees: newWorktrees)

                let filterCleared = self.reconcileRefsAndOverlaysAfterRefresh(
                    newBranches: newBranches,
                    newTags: newTags,
                    newWorktrees: newWorktrees
                )

                let commonDir = self.commonGitDirPath
                self.workspace?.reconcileOpenWorktreeTabs(
                    validWorktrees: newWorktrees,
                    commonGitDirPath: commonDir,
                    sourceTabID: self.id
                )
                if propagateToSiblings && refsTopologyChanged {
                    self.workspace?.refreshSiblingWorktreeTabs(
                        sharingCommonGitDir: commonDir,
                        excluding: self.id,
                        includeCommits: true
                    )
                }

                self.reconcileSelectedFile()

                if includeCommits || refsTopologyChanged || filterCleared {
                    await self.reloadCommits(silent: silent)
                }
            } catch is CancellationError {
                // Coalesced by newer refresh
            } catch {
                self.isLoadingStatus = false
                if !GitRunner.isValidRepositoryRoot(repo.rootURL) {
                    self.handleCurrentRepositoryMissing()
                    return
                }
                if !silent {
                    self.showToast(error.localizedDescription, isError: true)
                }
            }
        }
    }

    func reloadCommits(silent: Bool = false) async {
        guard let repo = repository else { return }
        if !silent { isLoadingCommits = true }
        let limit = commitLimit
        let search = historySearch
        let scope = historySearchScope
        let allBranches = showAllBranches
        let refFilter = historyRefFilter
        do {
            let loaded = try await repo.loadCommits(
                limit: limit + 1,
                search: search,
                scope: scope,
                allBranches: allBranches,
                refFilter: refFilter
            )
            try Task.checkCancellation()
            let hasMore = loaded.count > limit
            let trimmedLoaded = hasMore ? Array(loaded.prefix(limit)) : loaded
            let layout = await Task.detached(priority: .userInitiated) {
                GraphLayoutEngine.computeLayout(for: trimmedLoaded)
            }.value
            try Task.checkCancellation()

            self.commits = trimmedLoaded
            self.graphRows = layout
            self.hasMoreCommits = hasMore
            self.isLoadingCommits = false

            if let selected = selectedCommit, trimmedLoaded.contains(where: { $0.hash == selected.hash }) {
                // keep existing selection
            } else if let first = trimmedLoaded.first {
                selectCommit(first)
            } else {
                selectedCommit = nil
                selectedCommitDetail = nil
                selectedCommitFile = nil
                currentCommitDiff = nil
            }
        } catch is CancellationError {
            // Cancelled
        } catch {
            self.isLoadingCommits = false
        }
    }

    func loadMoreCommits() {
        commitLimit += 600
        Task { await reloadCommits(silent: false) }
    }

    func updateHistorySearch(_ query: String) {
        historySearch = query
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 160_000_000)
            guard !Task.isCancelled else { return }
            await self?.reloadCommits(silent: true)
        }
    }

    func setHistorySearchScope(_ scope: HistorySearchScope) {
        historySearchScope = scope
        if !historySearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Task { await reloadCommits(silent: true) }
        }
    }

    func clearHistoryRefFilter() {
        guard historyRefFilter != nil else { return }
        historyRefFilter = nil
        Task { await reloadCommits(silent: true) }
    }

    /// 点击左侧任意本地/远程分支时，切换到历史图谱并自动定位滚动到该分支的最新提交记录。
    func locateBranchInHistory(_ branch: BranchInfo) {
        selectedSidebarRefID = branch.id
        locateRefInHistory(ref: branch.fullName, displayName: branch.name, shortHashHint: branch.commitHash)
    }

    /// 点击左侧任意标签时，切换到历史图谱并自动定位滚动到该标签指向的提交记录。
    func locateTagInHistory(_ tag: TagInfo) {
        selectedSidebarRefID = "tag:\(tag.name)"
        locateRefInHistory(ref: "refs/tags/\(tag.name)", displayName: tag.name, shortHashHint: tag.commitHash)
    }

    private func locateRefInHistory(ref: String, displayName: String, shortHashHint: String) {
        guard let repo = repository else { return }
        activeTab = .history

        Task { [weak self] in
            guard let self else { return }
            let resolvedHash = await repo.resolveCommitHash(for: ref)

            // 1. 优先在当前已加载的提交图谱中直接查找并滚动定位
            let needsReloadAll = !self.historySearch.isEmpty || !self.showAllBranches || self.historyRefFilter != nil
            if !needsReloadAll, let match = self.findCommit(fullHash: resolvedHash, shortHashHint: shortHashHint) {
                self.selectCommit(match)
                self.historyScrollRequestID += 1
                return
            }

            // 2. 重置过滤条件并在全部分支图谱中查找（必要时扩大一次窗口至 1500 条）
            self.historySearch = ""
            self.showAllBranches = true
            self.historyRefFilter = nil
            await self.reloadCommits(silent: true)

            if let match = self.findCommit(fullHash: resolvedHash, shortHashHint: shortHashHint) {
                self.selectCommit(match)
                self.historyScrollRequestID += 1
                return
            }

            if self.hasMoreCommits && self.commitLimit < 1500 {
                self.commitLimit = 1500
                await self.reloadCommits(silent: true)
                if let match = self.findCommit(fullHash: resolvedHash, shortHashHint: shortHashHint) {
                    self.selectCommit(match)
                    self.historyScrollRequestID += 1
                    return
                }
            }

            // 3. 若该分支非常古老（超出全分支前 1500 条），自动切换为该分支专属历史流，保证必能定位
            self.historyRefFilter = displayName
            await self.reloadCommits(silent: true)
            if let first = self.commits.first {
                self.selectCommit(first)
                self.historyScrollRequestID += 1
            } else {
                self.showToast("未找到 \(displayName) 对应的提交记录", isError: true)
            }
        }
    }

    private func findCommit(fullHash: String?, shortHashHint: String) -> CommitSummary? {
        if let fullHash, let exact = commits.first(where: { $0.hash == fullHash }) {
            return exact
        }
        if !shortHashHint.isEmpty,
           let prefixMatch = commits.first(where: { $0.hash.hasPrefix(shortHashHint) || $0.shortHash == shortHashHint }) {
            return prefixMatch
        }
        return nil
    }

    // MARK: - Working File Selection & Diff Loading

    private func reconcileSelectedFile() {
        let allFiles = status.staged + status.unstaged
        if let current = selectedFile {
            if let exact = allFiles.first(where: { $0.id == current.id }) {
                selectedFile = exact
                loadDiff(for: exact)
                return
            }
            // If file moved between staged/unstaged, follow it smoothly
            if let samePath = allFiles.first(where: { $0.path == current.path }) {
                selectedFile = samePath
                loadDiff(for: samePath)
                return
            }
        }
        if let first = status.unstaged.first ?? status.staged.first {
            selectFile(first)
        } else {
            selectedFile = nil
            currentWorkingDiff = nil
            selectedDiffLineIDs = []
        }
    }

    func selectFile(_ file: FileChange) {
        selectedFile = file
        selectedDiffLineIDs = []
        loadDiff(for: file)
    }

    private func loadDiff(for file: FileChange) {
        guard let repo = repository else { return }
        workingDiffTask?.cancel()
        let ignoreWS = ignoreWhitespace
        let ctxLines = diffContextMode.rawValue
        workingDiffTask = Task { [weak self] in
            guard let self else { return }
            if file.kind == .unmerged {
                let conflictDoc = await repo.readConflictDocument(path: file.path)
                guard !Task.isCancelled else { return }
                self.currentConflictDoc = conflictDoc
            } else {
                self.currentConflictDoc = nil
            }
            do {
                let diff = try await repo.loadWorkingDiff(for: file, ignoreWhitespace: ignoreWS, contextLines: ctxLines)
                try Task.checkCancellation()
                self.currentWorkingDiff = diff
                self.selectedDiffLineIDs = []
                if ImageDiffSnapshot.isSupportedImageExtension(file.fileExtension) && (diff.isBinary || file.fileExtension == "svg") {
                    let imgSnap = await repo.loadWorkingImageDiff(for: file)
                    guard !Task.isCancelled else { return }
                    self.currentWorkingImageDiff = imgSnap
                } else {
                    self.currentWorkingImageDiff = nil
                }
            } catch is CancellationError {
                // superseded
            } catch {
                self.currentWorkingDiff = .empty(path: file.path, isStaged: file.isStaged)
                self.currentWorkingImageDiff = nil
            }
        }
    }

    // MARK: - History Selection & Diff Loading

    func selectCommit(_ commit: CommitSummary) {
        selectedCommit = commit
        commitDetailTask?.cancel()
        commitDiffTask?.cancel()

        guard let repo = repository else { return }
        commitDetailTask = Task { [weak self] in
            guard let self else { return }
            do {
                let detail = try await repo.loadCommitDetail(for: commit)
                try Task.checkCancellation()
                self.selectedCommitDetail = detail
                if let firstFile = detail.files.first {
                    self.selectCommitFile(firstFile)
                } else {
                    self.selectedCommitFile = nil
                    self.currentCommitDiff = nil
                    self.currentCommitImageDiff = nil
                }
            } catch is CancellationError {
                // superseded
            } catch {
                self.selectedCommitDetail = nil
            }
        }
    }

    func selectCommitFile(_ file: CommitFileChange) {
        selectedCommitFile = file
        commitDiffTask?.cancel()
        guard let repo = repository else { return }
        let ignoreWS = ignoreWhitespace
        let ctxLines = diffContextMode.rawValue
        let ext = (file.path as NSString).pathExtension.lowercased()
        commitDiffTask = Task { [weak self] in
            guard let self else { return }
            do {
                let diff = try await repo.loadCommitFileDiff(commitHash: file.commitHash, file: file, ignoreWhitespace: ignoreWS, contextLines: ctxLines)
                try Task.checkCancellation()
                self.currentCommitDiff = diff
                if ImageDiffSnapshot.isSupportedImageExtension(ext) && (diff.isBinary || ext == "svg") {
                    let imgSnap = await repo.loadCommitImageDiff(commitHash: file.commitHash, file: file)
                    guard !Task.isCancelled else { return }
                    self.currentCommitImageDiff = imgSnap
                } else {
                    self.currentCommitImageDiff = nil
                }
            } catch is CancellationError {
                // superseded
            } catch {
                self.currentCommitDiff = .empty(path: file.path, isStaged: false)
                self.currentCommitImageDiff = nil
            }
        }
    }

    // MARK: - Staging, Unstaging, Hunk & Line Actions

    func stageFile(_ file: FileChange) {
        stageFiles([file])
    }

    func stageFiles(_ files: [FileChange]) {
        guard let repo = repository else { return }
        let paths = Array(Set(files.map(\.path))).sorted()
        guard !paths.isEmpty else { return }
        Task {
            do {
                try await repo.stage(paths: paths)
                refreshAll(includeCommits: false, silent: true)
                if paths.count > 1 {
                    showToast("已暂存 \(paths.count) 个文件")
                }
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func unstageFile(_ file: FileChange) {
        unstageFiles([file])
    }

    func unstageFiles(_ files: [FileChange]) {
        guard let repo = repository else { return }
        let paths = Array(Set(files.map(\.path))).sorted()
        guard !paths.isEmpty else { return }
        Task {
            do {
                try await repo.unstage(paths: paths)
                refreshAll(includeCommits: false, silent: true)
                if paths.count > 1 {
                    showToast("已取消暂存 \(paths.count) 个文件")
                }
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func stageAll() {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.stageAll()
                refreshAll(includeCommits: false, silent: true)
                showToast("已暂存全部改动")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func unstageAll() {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.unstageAll()
                refreshAll(includeCommits: false, silent: true)
                showToast("已取消全部暂存")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func confirmDiscard(_ file: FileChange) {
        filePendingDiscard = file
    }

    func requestDiscardFiles(_ files: [FileChange], scopeLabel: String? = nil) {
        guard !files.isEmpty else { return }
        if files.count == 1 && scopeLabel == nil, let single = files.first {
            filePendingDiscard = single
            return
        }
        pendingDestructiveAction = .discardFiles(files, scopeLabel: scopeLabel)
    }

    func executeDiscard(_ file: FileChange) {
        guard let repo = repository else { return }
        filePendingDiscard = nil
        Task {
            do {
                try await repo.discard(file: file)
                refreshAll(includeCommits: false, silent: true)
                showToast("已放弃 \(file.fileName) 的改动")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func executeDiscardFiles(_ files: [FileChange]) {
        guard let repo = repository, !files.isEmpty else { return }
        Task {
            do {
                try await repo.discard(files: files)
                refreshAll(includeCommits: false, silent: true)
                if files.count == 1, let single = files.first {
                    showToast("已放弃 \(single.fileName) 的改动")
                } else {
                    showToast("已放弃 \(files.count) 个文件的改动")
                }
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func stageOrUnstageHunk(_ hunk: DiffHunk) {
        guard let repo = repository, let diff = currentWorkingDiff, let file = selectedFile else { return }
        if file.kind == .untracked {
            stageFile(file)
            return
        }
        let patch = DiffParser.buildHunkPatch(file: diff, hunk: hunk)
        let isUnstaging = diff.isStaged
        Task {
            do {
                try await repo.applyPatch(patch, cached: true, reverse: isUnstaging)
                refreshAll(includeCommits: false, silent: true)
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func requestDiscardHunk(_ hunk: DiffHunk) {
        guard let diff = currentWorkingDiff, !diff.isStaged else { return }
        let name = selectedFile?.fileName ?? (diff.path as NSString).lastPathComponent
        pendingDestructiveAction = .discardHunk(hunk, fileName: name)
    }

    func requestForceDeleteBranch(_ branch: BranchInfo) {
        pendingDestructiveAction = .forceDeleteBranch(branch)
    }

    func requestDeleteTag(_ tag: TagInfo) {
        pendingDestructiveAction = .deleteTag(tag)
    }

    func requestDropStash(_ stash: StashEntry) {
        pendingDestructiveAction = .dropStash(stash)
    }

    func requestAbortRepoOperation() {
        guard status.repoState != .clean else { return }
        pendingDestructiveAction = .abortRepoOperation(status.repoState)
    }

    func executePendingDestructiveAction() {
        guard let action = pendingDestructiveAction else { return }
        pendingDestructiveAction = nil
        switch action {
        case .discardFiles(let files, _):
            executeDiscardFiles(files)
        case .discardHunk(let hunk, _):
            discardHunk(hunk)
        case .forceDeleteBranch(let branch):
            deleteBranch(branch, force: true)
        case .deleteTag(let tag):
            deleteTag(tag)
        case .dropStash(let stash):
            dropStash(stash)
        case .abortRepoOperation:
            abortRepoOperation()
        }
    }

    func discardHunk(_ hunk: DiffHunk) {
        guard let repo = repository, let diff = currentWorkingDiff, !diff.isStaged else { return }
        let patch = DiffParser.buildHunkPatch(file: diff, hunk: hunk)
        Task {
            do {
                try await repo.applyPatch(patch, cached: false, reverse: true)
                refreshAll(includeCommits: false, silent: true)
                showToast("已放弃此改动块")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func applySelectedLines(in hunk: DiffHunk) {
        guard let repo = repository, let diff = currentWorkingDiff, let file = selectedFile else { return }
        guard !selectedDiffLineIDs.isEmpty else { return }
        if file.kind == .untracked {
            stageFile(file)
            return
        }

        let isUnstaging = diff.isStaged
        guard let patch = DiffParser.buildLineSelectionPatch(
            file: diff,
            hunk: hunk,
            selectedLineIDs: selectedDiffLineIDs,
            reverse: isUnstaging
        ) else { return }

        Task {
            do {
                try await repo.applyPatch(patch, cached: true, reverse: isUnstaging)
                selectedDiffLineIDs = []
                refreshAll(includeCommits: false, silent: true)
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - Commit & Amend

    func toggleAmend(_ enabled: Bool) {
        isAmend = enabled
        if enabled && commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let repo = repository else { return }
            Task {
                let lastMsg = await repo.lastCommitMessage()
                if self.commitMessage.isEmpty {
                    self.commitMessage = lastMsg
                }
            }
        }
    }

    func performCommit() {
        guard let repo = repository else { return }
        let trimmed = commitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showToast("请先输入提交说明", isError: true)
            return
        }
        guard !status.staged.isEmpty || isAmend else {
            showToast("请先暂存改动后再提交", isError: true)
            return
        }

        executeCommitFlow(repo: repo, message: trimmed, stageAllFirst: false, amend: isAmend)
    }

    /// P1-3: 暂存区为空且有未暂存改动时，一键「暂存并提交」（支持联动自动推送）。
    func stageAllAndCommit() {
        guard let repo = repository else { return }
        let trimmed = commitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showToast("请先输入提交说明", isError: true)
            return
        }
        guard status.hasChanges else {
            showToast("当前工作区没有可提交的改动", isError: true)
            return
        }

        executeCommitFlow(repo: repo, message: trimmed, stageAllFirst: true, amend: false)
    }

    private func executeCommitFlow(repo: GitRepository, message: String, stageAllFirst: Bool, amend: Bool) {
        let shouldAutoPush = autoPushAfterCommit
        let branchName = status.branchName
        let hasUpstream = status.upstream != nil
        Task {
            do {
                if stageAllFirst {
                    try await repo.stageAll()
                }
                try await repo.commit(message: message, amend: amend)
                self.commitMessage = ""
                self.isAmend = false
                refreshAll(includeCommits: true, silent: true)

                let baseSuccessMsg = amend ? "已修订上一次提交" : (stageAllFirst ? "已暂存并提交" : "提交成功")
                let pushSuccessMsg = amend
                    ? "已修订并推送到 \(branchName)"
                    : (stageAllFirst ? "已暂存、提交并推送到 \(branchName)" : "已提交并推送到 \(branchName)")

                if shouldAutoPush {
                    guard !self.isSyncing else {
                        showToast(baseSuccessMsg)
                        return
                    }
                    self.isSyncing = true
                    let op = beginOperation(
                        kind: .push,
                        title: "正在推送 \(branchName) 到远程…",
                        involvedBranchNames: branchName.isEmpty ? [] : [branchName],
                        sourceBranchName: branchName
                    )
                    do {
                        try await repo.push(branchName: branchName, hasUpstream: hasUpstream)
                        refreshAll(includeCommits: true, silent: true)
                        await finishOperation(
                            op,
                            isSuccess: true,
                            feedbackBranches: branchName.isEmpty ? [] : [branchName],
                            feedbackLabel: "已推送"
                        )
                        self.isSyncing = false
                        showToast(pushSuccessMsg)
                    } catch {
                        await finishOperation(
                            op,
                            isSuccess: false,
                            feedbackBranches: branchName.isEmpty ? [] : [branchName],
                            feedbackLabel: "推送失败"
                        )
                        self.isSyncing = false
                        showToast("提交成功，但推送失败：\(error.localizedDescription)", isError: true)
                    }
                } else {
                    showToast(baseSuccessMsg)
                }
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - AI 生成提交说明

    func confirmCloudAIConsent() {
        guard let action = pendingCloudAIConsent else { return }
        pendingCloudAIConsent = nil
        aiCommit.markCloudPrivacyAcknowledged()
        switch action {
        case .generateCommit:
            generateAICommitMessage(bypassCloudConsent: true)
        case .reviewDiff:
            reviewChangesWithAI(bypassCloudConsent: true)
        }
    }

    func generateAICommitMessage(bypassCloudConsent: Bool = false) {
        if aiCommit.isGenerating {
            aiCommit.cancel()
            showToast("已取消 AI 生成")
            return
        }

        guard aiCommit.config.isConfigured else {
            generateAIAfterSettingsSave = true
            isAISettingsSheetOpen = true
            return
        }

        guard let repo = repository else { return }
        guard status.hasChanges else {
            showToast("当前工作区没有可分析的改动", isError: true)
            return
        }

        if !bypassCloudConsent && !aiCommit.config.isLoopbackEndpoint && !aiCommit.hasAcknowledgedCloudPrivacy {
            pendingCloudAIConsent = .generateCommit
            return
        }

        let stagedSnapshot = status.staged
        let unstagedSnapshot = status.unstaged
        let branchSnapshot = status.branchName
        let trustRepoRules = currentRepo.map { aiCommit.isRepositoryRulesTrusted(for: $0.path) } ?? false
        let shouldRedact = aiCommit.config.redactSensitiveData

        Task { [weak self] in
            guard let self else { return }
            let context = await repo.loadCommitDiffSummary(
                staged: stagedSnapshot,
                unstaged: unstagedSnapshot,
                branchName: branchSnapshot,
                includeRepositoryRules: trustRepoRules,
                redactSecrets: shouldRedact
            )
            guard !context.isEmpty else {
                self.showToast("未检测到可分析的文本改动", isError: true)
                return
            }
            let previousMessage = self.commitMessage
            do {
                let generated = try await self.aiCommit.generateCommitMessage(from: context) { partial in
                    self.commitMessage = partial
                }
                self.commitMessage = generated
                self.showToast("AI 已生成完整提交说明（\(self.aiCommit.config.detailLevel.label)）")
            } catch is CancellationError {
                if self.commitMessage.isEmpty {
                    self.commitMessage = previousMessage
                }
            } catch {
                if self.commitMessage.isEmpty {
                    self.commitMessage = previousMessage
                }
                self.showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func openAISettings(autoGenerateOnSave: Bool = false, autoReviewOnSave: Bool = false) {
        generateAIAfterSettingsSave = autoGenerateOnSave
        reviewAIAfterSettingsSave = autoReviewOnSave
        isAISettingsSheetOpen = true
    }

    func reviewChangesWithAI(bypassCloudConsent: Bool = false) {
        if aiCommit.isReviewing {
            aiCommit.cancelReview()
            showToast("已取消 AI 代码审查")
            return
        }

        guard aiCommit.config.isConfigured else {
            openAISettings(autoGenerateOnSave: false, autoReviewOnSave: true)
            return
        }

        guard let repo = repository else { return }
        guard status.hasChanges else {
            showToast("当前工作区没有可审查的改动", isError: true)
            return
        }

        if !bypassCloudConsent && !aiCommit.config.isLoopbackEndpoint && !aiCommit.hasAcknowledgedCloudPrivacy {
            pendingCloudAIConsent = .reviewDiff
            return
        }

        let stagedSnapshot = status.staged
        let unstagedSnapshot = status.unstaged
        let branchSnapshot = status.branchName
        let trustRepoRules = currentRepo.map { aiCommit.isRepositoryRulesTrusted(for: $0.path) } ?? false
        let shouldRedact = aiCommit.config.redactSensitiveData
        aiReviewResult = ""
        aiReviewError = nil
        isAIReviewSheetOpen = true

        Task {
            let context = await repo.loadCommitDiffSummary(
                staged: stagedSnapshot,
                unstaged: unstagedSnapshot,
                branchName: branchSnapshot,
                includeRepositoryRules: trustRepoRules,
                redactSecrets: shouldRedact
            )
            guard !context.isEmpty else {
                aiReviewError = "未检测到可分析的文本改动"
                return
            }
            do {
                let report = try await aiCommit.reviewDiff(from: context)
                aiReviewResult = report
            } catch is CancellationError {
                // 用户取消
            } catch {
                aiReviewError = error.localizedDescription
            }
        }
    }

    // MARK: - Sync (Fetch / Pull / Push / Force Push)

    func fetch() {
        guard let repo = repository, !isSyncing else { return }
        isSyncing = true
        let op = beginOperation(
            kind: .fetch,
            title: "正在获取远程更新…"
        )
        Task {
            defer { isSyncing = false }
            do {
                try await repo.fetch()
                self.lastFetchDate = Date()
                refreshAll(includeCommits: true, silent: true)
                await finishOperation(op, isSuccess: true)
                showToast("已获取远程更新")
            } catch {
                await finishOperation(op, isSuccess: false)
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func pull(strategy: PullStrategy? = nil) {
        guard let repo = repository, !isSyncing else { return }
        let chosen = strategy ?? pullStrategy
        let branchName = status.branchName
        isSyncing = true
        let op = beginOperation(
            kind: .pull,
            title: branchName.isEmpty ? "正在拉取最新代码…" : "正在拉取 \(branchName)（\(chosen.shortLabel)）…",
            involvedBranchNames: branchName.isEmpty ? [] : [branchName],
            targetBranchName: branchName.isEmpty ? nil : branchName
        )
        Task {
            defer { isSyncing = false }
            do {
                try await repo.pull(strategy: chosen)
                refreshAll(includeCommits: true, silent: true)
                await finishOperation(
                    op,
                    isSuccess: true,
                    feedbackBranches: branchName.isEmpty ? [] : [branchName],
                    feedbackLabel: "已更新"
                )
                showToast("已拉取最新代码（\(chosen.shortLabel)）")
            } catch {
                refreshAll(includeCommits: true, silent: true)
                await finishOperation(
                    op,
                    isSuccess: false,
                    feedbackBranches: branchName.isEmpty ? [] : [branchName],
                    feedbackLabel: "拉取失败"
                )
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func push(forceWithLease: Bool = false) {
        guard let repo = repository, !isSyncing else { return }
        let branchName = status.branchName
        let hasUpstream = status.upstream != nil
        isSyncing = true
        let op = beginOperation(
            kind: forceWithLease ? .forcePush : .push,
            title: forceWithLease ? "正在安全强推 \(branchName)…" : "正在推送 \(branchName) 到远程…",
            involvedBranchNames: branchName.isEmpty ? [] : [branchName],
            sourceBranchName: branchName.isEmpty ? nil : branchName
        )
        Task {
            defer { isSyncing = false }
            do {
                try await repo.push(branchName: branchName, hasUpstream: hasUpstream, forceWithLease: forceWithLease)
                refreshAll(includeCommits: true, silent: true)
                await finishOperation(
                    op,
                    isSuccess: true,
                    feedbackBranches: branchName.isEmpty ? [] : [branchName],
                    feedbackLabel: "已推送"
                )
                showToast(forceWithLease ? "已安全强推分支 \(branchName)" : "已推送分支 \(branchName)")
            } catch {
                await finishOperation(
                    op,
                    isSuccess: false,
                    feedbackBranches: branchName.isEmpty ? [] : [branchName],
                    feedbackLabel: "推送失败"
                )
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - Conflict Resolution & In-Progress Operations

    func resolveConflictBlock(_ blockID: Int, choice: ConflictResolutionChoice) {
        guard let repo = repository, let doc = currentConflictDoc else { return }
        let snapshot = ConflictParser.serialize(doc)
        let updated = ConflictParser.resolve(document: doc, blockID: blockID, choice: choice)
        Task {
            do {
                try await repo.writeWorkingFile(path: doc.path, content: updated)
                var stack = self.conflictUndoStacks[doc.path] ?? []
                stack.append(snapshot)
                if stack.count > 25 { stack.removeFirst() }
                self.conflictUndoStacks[doc.path] = stack
                self.conflictUndoRevision += 1
                let newDoc = ConflictParser.parse(content: updated, path: doc.path)
                self.currentConflictDoc = newDoc
                if !newDoc.hasConflicts {
                    showToast("此文件所有冲突已解决，可点击「标记已解决并暂存」")
                }
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func resolveAllConflictsInCurrentFile(choice: ConflictResolutionChoice) {
        guard let repo = repository, let doc = currentConflictDoc else { return }
        let snapshot = ConflictParser.serialize(doc)
        let updated = ConflictParser.resolveAll(document: doc, choice: choice)
        Task {
            do {
                try await repo.writeWorkingFile(path: doc.path, content: updated)
                var stack = self.conflictUndoStacks[doc.path] ?? []
                stack.append(snapshot)
                if stack.count > 25 { stack.removeFirst() }
                self.conflictUndoStacks[doc.path] = stack
                self.conflictUndoRevision += 1
                self.currentConflictDoc = ConflictParser.parse(content: updated, path: doc.path)
                showToast("已解决全部冲突块，请确认后暂存")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func undoConflictResolution() {
        guard let repo = repository, let doc = currentConflictDoc else { return }
        guard var stack = conflictUndoStacks[doc.path], let previous = stack.popLast() else { return }
        Task {
            do {
                try await repo.writeWorkingFile(path: doc.path, content: previous)
                self.conflictUndoStacks[doc.path] = stack
                self.conflictUndoRevision += 1
                self.currentConflictDoc = ConflictParser.parse(content: previous, path: doc.path)
                showToast("已撤销上一步冲突解决")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func resolveConflictUsingGitSide(path: String, useOurs: Bool) {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.resolveConflictWholeFile(path: path, useOurs: useOurs)
                self.conflictUndoStacks.removeValue(forKey: path)
                self.conflictUndoRevision += 1
                refreshAll(includeCommits: false, silent: true)
                showToast(useOurs ? "已采用当前版本并暂存" : "已采用传入版本并暂存")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func removeConflictedFile(path: String) {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.removeConflictedFile(path: path)
                self.conflictUndoStacks.removeValue(forKey: path)
                self.conflictUndoRevision += 1
                refreshAll(includeCommits: false, silent: true)
                showToast("已删除冲突文件并暂存")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func continueRepoOperation() {
        guard let repo = repository, status.repoState != .clean else { return }
        let state = status.repoState
        Task {
            do {
                try await repo.continueOperation(state: state)
                refreshAll(includeCommits: true, silent: true)
                showToast("已完成\(state.badgeText ?? "操作")")
            } catch {
                refreshAll(includeCommits: true, silent: true)
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func abortRepoOperation() {
        guard let repo = repository, status.repoState != .clean else { return }
        let state = status.repoState
        Task {
            do {
                try await repo.abortOperation(state: state)
                refreshAll(includeCommits: true, silent: true)
                showToast("已中止\(state.badgeText ?? "操作")")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - Clone, .gitignore, External Editor

    func cloneRepository(remoteURL: String, destinationURL: URL) {
        guard !isCloning else { return }
        isCloning = true
        Task {
            defer { isCloning = false }
            do {
                try await GitRepository.cloneRepository(from: remoteURL, into: destinationURL)
                isCloneSheetOpen = false
                openRepository(at: destinationURL)
                showToast("已克隆并打开 \(destinationURL.lastPathComponent)")
            } catch {
                showToast("克隆失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    func addFileToGitignore(_ file: FileChange) {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.addToGitignore(pattern: file.path)
                refreshAll(includeCommits: false, silent: true)
                showToast("已将 \(file.fileName) 添加到 .gitignore")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func openFileInDefaultApp(relativePath: String) {
        guard let repo = currentRepo else { return }
        let url = repo.url.appendingPathComponent(relativePath)
        NSWorkspace.shared.open(url)
    }

    // MARK: - Branches & Stashes & Commit Actions

    func checkoutBranch(_ branch: BranchInfo) {
        guard let repo = repository, !isBranchOperationRunning else { return }
        isBranchPopoverOpen = false

        // 若该本地分支已在其他存活 Worktree 检出，直接切换到对应 Worktree 标签页，避免 Git 报错
        if !branch.isRemote,
           let otherWorktree = worktree(forLocalBranch: branch.name),
           !otherWorktree.isCurrent {
            openWorktree(otherWorktree, inNewTab: true)
            if GitRunner.isValidRepositoryRoot(otherWorktree.url) {
                workspace?.activeState.showToast("分支 \(branch.name) 已在 Worktree「\(otherWorktree.displayName)」检出，已为你切换")
            }
            return
        }

        let shouldAutoPrune = !branch.isRemote && (prunableWorktree(forLocalBranch: branch.name)?.isLocked == false)
        let op = beginOperation(
            kind: .checkout,
            title: "正在切换到分支 \(branch.name)…",
            involvedBranchNames: [branch.name],
            targetBranchName: branch.name
        )
        Task {
            do {
                if shouldAutoPrune {
                    try? await repo.pruneWorktrees()
                }
                try await repo.checkout(branch: branch)
                refreshAll(includeCommits: true, silent: true)
                workspace?.refreshSiblingWorktreeTabs(sharingCommonGitDir: commonGitDirPath, excluding: id)
                await finishOperation(op, isSuccess: true, feedbackBranches: [branch.name], feedbackLabel: "已切换")
                showToast("已切换到分支 \(branch.name)")
            } catch {
                await finishOperation(op, isSuccess: false, feedbackBranches: [branch.name], feedbackLabel: "切换失败")
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - Worktree Management

    func openWorktree(_ worktree: WorktreeInfo, inNewTab: Bool = true) {
        guard !worktree.isBare else {
            showToast("裸仓库无法作为工作目录打开", isError: true)
            return
        }
        guard GitRunner.isValidRepositoryRoot(worktree.url) else {
            refreshAll(includeCommits: true, silent: true)
            showToast("该 Worktree 目录已不存在，可先执行清理 (Prune)", isError: true)
            return
        }
        openRepository(at: worktree.url, inNewTab: inNewTab)
    }

    func openNewWorktreeSheet(branch: BranchInfo? = nil, commit: CommitSummary? = nil) {
        isBranchPopoverOpen = false
        isRepoPopoverOpen = false
        if let branch {
            newWorktreeContext = WorktreeCreationContext(
                initialMode: .existingBranch,
                preselectedBranch: branch,
                preselectedStartPoint: branch.name
            )
        } else if let commit {
            newWorktreeContext = WorktreeCreationContext(
                initialMode: .newBranch,
                preselectedBranch: nil,
                preselectedStartPoint: commit.hash
            )
        } else {
            newWorktreeContext = WorktreeCreationContext(
                initialMode: .newBranch,
                preselectedBranch: nil,
                preselectedStartPoint: status.branchName.isEmpty ? nil : status.branchName
            )
        }
        isNewWorktreeSheetOpen = true
    }

    func createWorktree(destinationURL: URL, mode: WorktreeAddMode, openInNewTab: Bool) {
        guard let repo = repository, !isWorktreeBusy else { return }
        isWorktreeBusy = true
        let commonDir = commonGitDirPath
        let hasUnlockedPrunable = worktrees.contains { $0.isPrunable && !$0.isLocked }
        Task {
            defer { isWorktreeBusy = false }
            do {
                if hasUnlockedPrunable {
                    try? await repo.pruneWorktrees()
                }
                try await repo.addWorktree(at: destinationURL, mode: mode)
                isNewWorktreeSheetOpen = false
                newWorktreeContext = nil
                refreshAll(includeCommits: true, silent: true)
                workspace?.refreshSiblingWorktreeTabs(sharingCommonGitDir: commonDir, excluding: id)
                if openInNewTab {
                    openRepository(at: destinationURL, inNewTab: true)
                    workspace?.activeState.showToast("已创建并打开 Worktree「\(destinationURL.lastPathComponent)」")
                } else {
                    showToast("已创建 Worktree「\(destinationURL.lastPathComponent)」")
                }
            } catch {
                showToast("创建 Worktree 失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    func requestRemoveWorktree(_ worktree: WorktreeInfo) {
        guard !worktree.isMain else {
            showToast("主工作树不可移除", isError: true)
            return
        }
        worktreePendingRemoval = worktree
    }

    func executeRemoveWorktree(_ worktree: WorktreeInfo, force: Bool) {
        guard let repo = repository, !isWorktreeBusy else { return }
        worktreePendingRemoval = nil
        isWorktreeBusy = true
        let commonDir = commonGitDirPath
        let removedPath = worktree.path
        // 删除前先解析规范路径，避免目录删除后符号链接无法解析导致对应标签页未被关闭
        let canonicalRemovedPath = GitRunner.canonicalPath(for: removedPath)
        let executionRepo = (worktree.isCurrent ? mainWorktree.map { GitRepository(rootURL: $0.url) } : nil) ?? repo
        let name = worktree.displayName
        Task {
            defer { isWorktreeBusy = false }
            do {
                try await executionRepo.removeWorktree(path: removedPath, force: force)
                workspace?.handleWorktreeRemoved(
                    at: removedPath,
                    canonicalPath: canonicalRemovedPath,
                    commonGitDirPath: commonDir
                )
                if !worktree.isCurrent {
                    refreshAll(includeCommits: true, silent: true)
                }
                workspace?.activeState.showToast("已移除 Worktree「\(name)」")
            } catch {
                showToast("移除 Worktree 失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    func toggleLockWorktree(_ worktree: WorktreeInfo) {
        guard let repo = repository, !worktree.isMain else { return }
        let commonDir = commonGitDirPath
        Task {
            do {
                if worktree.isLocked {
                    try await repo.unlockWorktree(path: worktree.path)
                    showToast("已解锁 Worktree「\(worktree.displayName)」")
                } else {
                    try await repo.lockWorktree(path: worktree.path, reason: nil)
                    showToast("已锁定 Worktree「\(worktree.displayName)」")
                }
                refreshAll(includeCommits: false, silent: true)
                workspace?.refreshSiblingWorktreeTabs(sharingCommonGitDir: commonDir, excluding: id)
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func requestMoveWorktree(_ worktree: WorktreeInfo) {
        guard !worktree.isMain else {
            showToast("主工作树不支持移动", isError: true)
            return
        }
        worktreePendingMove = worktree
    }

    func executeMoveWorktree(_ worktree: WorktreeInfo, to destinationURL: URL) {
        guard let repo = repository, !isWorktreeBusy else { return }
        isWorktreeBusy = true
        let oldPath = worktree.path
        let newPath = destinationURL.standardizedFileURL.path
        let commonDir = commonGitDirPath
        Task {
            defer { isWorktreeBusy = false }
            do {
                try await repo.moveWorktree(from: oldPath, to: newPath)
                worktreePendingMove = nil
                workspace?.handleWorktreeMoved(from: oldPath, to: newPath, commonGitDirPath: commonDir)
                refreshAll(includeCommits: false, silent: true)
                workspace?.activeState.showToast("已将 Worktree 移动至 \(destinationURL.lastPathComponent)")
            } catch {
                showToast("移动 Worktree 失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    func pruneWorktrees() {
        guard let repo = repository else { return }
        let commonDir = commonGitDirPath
        Task {
            do {
                try await repo.pruneWorktrees()
                refreshAll(includeCommits: false, silent: true)
                workspace?.refreshSiblingWorktreeTabs(sharingCommonGitDir: commonDir, excluding: id)
                showToast("已清理失效的 Worktree 记录")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func revealWorktreeInFinder(_ worktree: WorktreeInfo) {
        guard FileManager.default.fileExists(atPath: worktree.path) else {
            showToast("目录不存在：\(worktree.path)", isError: true)
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([worktree.url])
    }

    func openWorktreeInTerminal(_ worktree: WorktreeInfo) {
        guard FileManager.default.fileExists(atPath: worktree.path) else {
            showToast("目录不存在：\(worktree.path)", isError: true)
            return
        }
        launchTerminal(at: worktree.url)
    }

    func createBranch(name: String, startPoint: String? = nil) {
        guard let repo = repository else { return }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        isNewBranchSheetOpen = false
        newBranchStartPoint = nil
        let commonDir = commonGitDirPath
        Task {
            do {
                try await repo.createBranch(name: clean, startPoint: startPoint, checkout: true)
                refreshAll(includeCommits: true, silent: true)
                workspace?.refreshSiblingWorktreeTabs(sharingCommonGitDir: commonDir, excluding: id)
                showToast("已创建并切换到 \(clean)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func deleteBranch(_ branch: BranchInfo, force: Bool = false) {
        guard let repo = repository else { return }
        let commonDir = commonGitDirPath
        let shouldAutoPrune = !branch.isRemote && (prunableWorktree(forLocalBranch: branch.name)?.isLocked == false)
        Task {
            do {
                if shouldAutoPrune {
                    try? await repo.pruneWorktrees()
                }
                try await repo.deleteBranch(name: branch.name, force: force)
                refreshAll(includeCommits: true, silent: true)
                workspace?.refreshSiblingWorktreeTabs(sharingCommonGitDir: commonDir, excluding: id)
                showToast("已删除分支 \(branch.name)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func mergeBranch(_ branch: BranchInfo) {
        guard let repo = repository, !isBranchOperationRunning else { return }
        isBranchPopoverOpen = false
        let currentName = status.branchName
        var involved: Set<String> = [branch.name]
        if !currentName.isEmpty { involved.insert(currentName) }
        let op = beginOperation(
            kind: .merge,
            title: currentName.isEmpty ? "正在合并分支 \(branch.name)…" : "正在将 \(branch.name) 合并到 \(currentName)…",
            involvedBranchNames: involved,
            sourceBranchName: branch.name,
            targetBranchName: currentName.isEmpty ? nil : currentName
        )
        Task {
            do {
                try await repo.merge(branchName: branch.name)
                refreshAll(includeCommits: true, silent: true)
                await finishOperation(op, isSuccess: true, feedbackBranches: involved, feedbackLabel: "已合并")
                showToast("已合并分支 \(branch.name)")
            } catch {
                refreshAll(includeCommits: true, silent: true)
                await finishOperation(op, isSuccess: false, feedbackBranches: involved, feedbackLabel: "合并失败")
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func rebaseBranch(_ branch: BranchInfo) {
        guard let repo = repository, !isBranchOperationRunning else { return }
        isBranchPopoverOpen = false
        let currentName = status.branchName
        var involved: Set<String> = [branch.name]
        if !currentName.isEmpty { involved.insert(currentName) }
        let op = beginOperation(
            kind: .rebase,
            title: currentName.isEmpty ? "正在变基到 \(branch.name)…" : "正在将 \(currentName) 变基到 \(branch.name)…",
            involvedBranchNames: involved,
            sourceBranchName: currentName.isEmpty ? nil : currentName,
            targetBranchName: branch.name
        )
        Task {
            do {
                try await repo.rebase(onto: branch.name)
                refreshAll(includeCommits: true, silent: true)
                await finishOperation(op, isSuccess: true, feedbackBranches: involved, feedbackLabel: "已变基")
                showToast("已变基到分支 \(branch.name)")
            } catch {
                refreshAll(includeCommits: true, silent: true)
                await finishOperation(op, isSuccess: false, feedbackBranches: involved, feedbackLabel: "变基失败")
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    /// 无需切换当前分支，一键快进更新其他本地分支（如 main 5↓、dev 6↓）。
    func updateBranchFastForward(_ branch: BranchInfo) {
        guard let repo = repository, !isSyncing else { return }
        isSyncing = true
        let op = beginOperation(
            kind: .fastForward,
            title: "正在拉取并快进更新 \(branch.name)…",
            involvedBranchNames: [branch.name],
            targetBranchName: branch.name
        )
        Task {
            defer { isSyncing = false }
            do {
                try await repo.fastForwardUpdateBranch(branch)
                refreshAll(includeCommits: true, silent: true)
                await finishOperation(op, isSuccess: true, feedbackBranches: [branch.name], feedbackLabel: "已更新")
                showToast("已快进更新分支 \(branch.name)")
            } catch {
                refreshAll(includeCommits: true, silent: true)
                await finishOperation(op, isSuccess: false, feedbackBranches: [branch.name], feedbackLabel: "更新失败")
                showToast("更新 \(branch.name) 失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    /// 无需切换当前分支，直接推送任意本地分支到远程。
    func pushLocalBranch(_ branch: BranchInfo) {
        guard let repo = repository, !isSyncing else { return }
        if branch.isCurrent {
            push(forceWithLease: false)
            return
        }
        isSyncing = true
        let op = beginOperation(
            kind: .push,
            title: "正在推送 \(branch.name) 到远程…",
            involvedBranchNames: [branch.name],
            sourceBranchName: branch.name
        )
        Task {
            defer { isSyncing = false }
            do {
                try await repo.pushLocalBranch(branch, forceWithLease: false)
                refreshAll(includeCommits: true, silent: true)
                await finishOperation(op, isSuccess: true, feedbackBranches: [branch.name], feedbackLabel: "已推送")
                showToast("已推送分支 \(branch.name) 到远程")
            } catch {
                await finishOperation(op, isSuccess: false, feedbackBranches: [branch.name], feedbackLabel: "推送失败")
                showToast("推送 \(branch.name) 失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    /// 先 fetch 并一键更新所有落后于远程的非当前本地分支。
    func updateAllBehindBranches() {
        guard let repo = repository, !isSyncing else { return }
        isSyncing = true
        let initialBehind = Set(branches.filter { !$0.isRemote && !$0.isCurrent && $0.behind > 0 }.map(\.name))
        let op = beginOperation(
            kind: .batchUpdate,
            title: "正在获取远程并更新落后分支…",
            involvedBranchNames: initialBehind
        )
        Task {
            defer { isSyncing = false }
            do {
                try await repo.fetch()
                let latestBranches = try await repo.loadBranches()
                let behindLocals = latestBranches.filter { !$0.isRemote && !$0.isCurrent && $0.behind > 0 }
                var updatedNames: [String] = []
                var failedNames: [String] = []
                for (index, b) in behindLocals.enumerated() {
                    updateOperation(
                        op.id,
                        title: "正在快进更新 \(b.name)（\(index + 1)/\(behindLocals.count)）…",
                        involvedBranchNames: [b.name]
                    )
                    do {
                        try await repo.fastForwardUpdateBranch(b)
                        updatedNames.append(b.name)
                    } catch {
                        failedNames.append(b.name)
                    }
                }
                refreshAll(includeCommits: true, silent: true)
                await finishOperation(
                    op,
                    isSuccess: failedNames.isEmpty,
                    feedbackBranches: Set(updatedNames),
                    feedbackLabel: "已更新"
                )
                if !failedNames.isEmpty {
                    flashBranchFeedback(for: Set(failedNames), isSuccess: false, label: "更新失败")
                }
                if !updatedNames.isEmpty && failedNames.isEmpty {
                    showToast("已更新 \(updatedNames.count) 个分支：\(updatedNames.joined(separator: "、"))")
                } else if !updatedNames.isEmpty {
                    showToast("已更新 \(updatedNames.joined(separator: "、"))；无法快进：\(failedNames.joined(separator: "、"))", isError: true)
                } else if !failedNames.isEmpty {
                    showToast("以下分支存在分叉无法快进：\(failedNames.joined(separator: "、"))", isError: true)
                } else {
                    showToast("所有其他本地分支已是最新")
                }
            } catch {
                await finishOperation(op, isSuccess: false)
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    /// 打开「更新并合并到指定分支」弹窗。
    func openMergeIntoBranchSheet(source: BranchInfo, suggestedTarget: BranchInfo? = nil) {
        isBranchPopoverOpen = false
        mergeBranchRequest = MergeBranchRequest(sourceBranch: source, suggestedTarget: suggestedTarget)
    }

    /// 先快进更新指定分支，再立即并入当前分支。
    func updateAndMergeIntoCurrent(_ branch: BranchInfo) {
        guard let repo = repository, !isSyncing else { return }
        isBranchPopoverOpen = false
        isSyncing = true
        let currentName = status.branchName
        var involved: Set<String> = [branch.name]
        if !currentName.isEmpty { involved.insert(currentName) }
        let op = beginOperation(
            kind: .merge,
            title: "正在更新 \(branch.name)…",
            involvedBranchNames: involved,
            sourceBranchName: branch.name,
            targetBranchName: currentName.isEmpty ? nil : currentName
        )
        Task {
            defer { isSyncing = false }
            do {
                if !branch.isRemote {
                    try await repo.fastForwardUpdateBranch(branch)
                } else {
                    try await repo.fetch()
                }
                updateOperation(op.id, title: "正在将 \(branch.name) 合并到 \(currentName)…")
                try await repo.merge(branchName: branch.name)
                refreshAll(includeCommits: true, silent: true)
                await finishOperation(op, isSuccess: true, feedbackBranches: involved, feedbackLabel: "已合并")
                showToast("已更新 \(branch.name) 并合并到当前分支")
            } catch {
                refreshAll(includeCommits: true, silent: true)
                await finishOperation(op, isSuccess: false, feedbackBranches: involved, feedbackLabel: "合并失败")
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    /// 快捷并入指定目标分支（支持直接并入或先更新再并入，不弹窗，合并完成后自动切回原分支）。
    func quickMergeBranch(source: BranchInfo, into target: BranchInfo, updateFirst: Bool) {
        isBranchPopoverOpen = false
        // P1-5: 脏工作区下禁止直接跨分支切换合并，明确提示用户先提交或贮藏
        if !target.isCurrent && status.hasChanges {
            showToast("工作区存在未提交改动，请先提交或按 ⌥⌘S 贮藏后再并入 \(target.name)", isError: true)
            return
        }
        executeMergeBranch(
            source: source,
            into: target,
            updateTargetFirst: updateFirst,
            pushTargetAfter: false,
            returnToOriginalBranch: true
        )
    }

    /// 将任意源分支并入任意指定目标分支（支持更新、推送与自动切回原分支）。
    func executeMergeBranch(
        source: BranchInfo,
        into target: BranchInfo,
        updateTargetFirst: Bool,
        pushTargetAfter: Bool,
        returnToOriginalBranch: Bool
    ) {
        guard let repo = repository, !isBranchOperationRunning else { return }
        let originalBranch = status.branchName
        isSyncing = true
        isMergingBranches = true
        let involved: Set<String> = [source.name, target.name]
        let initialTitle = updateTargetFirst
            ? "正在更新并将 \(source.name) 并入 \(target.name)…"
            : "正在将 \(source.name) 直接并入 \(target.name)…"
        let op = beginOperation(
            kind: .merge,
            title: initialTitle,
            involvedBranchNames: involved,
            sourceBranchName: source.name,
            targetBranchName: target.name
        )
        let opID = op.id
        Task { [weak self] in
            guard let self else { return }
            defer {
                self.isMergingBranches = false
                self.isSyncing = false
            }
            do {
                let summary = try await repo.mergeBranch(
                    source: source,
                    into: target,
                    updateTargetFirst: updateTargetFirst,
                    pushTargetAfter: pushTargetAfter,
                    returnToOriginalBranch: returnToOriginalBranch,
                    originalBranchName: originalBranch,
                    onProgress: { [weak state = self] stepText in
                        Task { @MainActor [weak state] in
                            state?.updateOperation(opID, title: stepText)
                        }
                    }
                )
                self.refreshAll(includeCommits: true, silent: true)
                await self.finishOperation(op, isSuccess: true, feedbackBranches: involved, feedbackLabel: "已并入")
                self.mergeBranchRequest = nil
                self.showToast(summary)
            } catch {
                self.refreshAll(includeCommits: true, silent: true)
                await self.finishOperation(op, isSuccess: false, feedbackBranches: involved, feedbackLabel: "合并失败")
                self.mergeBranchRequest = nil
                self.showToast(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - Tags

    func openNewTagSheet(for commit: CommitSummary) {
        tagTargetCommit = commit
        isNewTagSheetOpen = true
    }

    func createTag(name: String, message: String, pushToOrigin: Bool) {
        guard let repo = repository, let target = tagTargetCommit else { return }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        isNewTagSheetOpen = false
        tagTargetCommit = nil
        Task {
            do {
                try await repo.createTag(name: clean, target: target.hash, message: message, pushToOrigin: pushToOrigin)
                refreshAll(includeCommits: true, silent: true)
                showToast(pushToOrigin ? "已创建并推送标签 \(clean)" : "已创建标签 \(clean)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func pushTag(_ tag: TagInfo) {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.pushTag(name: tag.name)
                showToast("已推送标签 \(tag.name) 到远程")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func deleteTag(_ tag: TagInfo) {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.deleteTag(name: tag.name)
                refreshAll(includeCommits: true, silent: true)
                showToast("已删除本地标签 \(tag.name)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - Stash Preview

    func openStashPreview(_ stash: StashEntry) {
        guard let repo = repository else { return }
        isBranchPopoverOpen = false
        stashPreview = StashPreviewState(stash: stash, files: [], selectedFile: nil, diff: nil, isLoading: true)
        Task {
            do {
                let files = try await repo.loadStashFiles(ref: stash.ref)
                var state = StashPreviewState(stash: stash, files: files, selectedFile: files.first, diff: nil, isLoading: false)
                if let first = files.first {
                    state.diff = try? await repo.loadStashFileDiff(ref: stash.ref, file: first, ignoreWhitespace: ignoreWhitespace)
                }
                self.stashPreview = state
            } catch {
                self.stashPreview = nil
                showToast("加载贮藏详情失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    func selectStashPreviewFile(_ file: CommitFileChange) {
        guard let repo = repository, var current = stashPreview else { return }
        current.selectedFile = file
        stashPreview = current
        let ref = current.stash.ref
        let ignoreWS = ignoreWhitespace
        Task {
            let diff = try? await repo.loadStashFileDiff(ref: ref, file: file, ignoreWhitespace: ignoreWS)
            if var latest = self.stashPreview, latest.stash.ref == ref, latest.selectedFile?.id == file.id {
                latest.diff = diff
                self.stashPreview = latest
            }
        }
    }

    func stashChanges(message: String = "") {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.stashPush(message: message, includeUntracked: true)
                refreshAll(includeCommits: false, silent: true)
                showToast("已贮藏当前改动")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func popStash(_ stash: StashEntry) {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.stashPop(ref: stash.ref)
                refreshAll(includeCommits: false, silent: true)
                showToast("已弹出贮藏 \(stash.ref)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func applyStash(_ stash: StashEntry) {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.stashApply(ref: stash.ref)
                refreshAll(includeCommits: false, silent: true)
                showToast("已应用贮藏 \(stash.ref)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func dropStash(_ stash: StashEntry) {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.stashDrop(ref: stash.ref)
                refreshAll(includeCommits: false, silent: true)
                showToast("已删除贮藏 \(stash.ref)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func cherryPick(commit: CommitSummary) {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.cherryPick(hash: commit.hash)
                refreshAll(includeCommits: true, silent: true)
                showToast("已拣选提交 \(commit.shortHash)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func revert(commit: CommitSummary) {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.revert(hash: commit.hash)
                refreshAll(includeCommits: true, silent: true)
                showToast("已还原提交 \(commit.shortHash)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func checkoutCommit(_ commit: CommitSummary) {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.checkoutCommit(hash: commit.hash)
                refreshAll(includeCommits: true, silent: true)
                showToast("已检出提交 \(commit.shortHash)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func requestReset(to commit: CommitSummary, mode: ResetMode) {
        if mode == .hard {
            pendingHardResetCommit = commit
        } else {
            executeReset(to: commit, mode: mode)
        }
    }

    func executeReset(to commit: CommitSummary, mode: ResetMode) {
        guard let repo = repository else { return }
        pendingHardResetCommit = nil
        Task {
            do {
                try await repo.reset(to: commit.hash, mode: mode)
                refreshAll(includeCommits: true, silent: true)
                showToast("已\(mode.label)到 \(commit.shortHash)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func copyToClipboard(_ text: String, label: String = "已复制") {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast(label)
    }

    func revealInFinder(relativePath: String? = nil) {
        guard let repo = currentRepo else { return }
        let url = relativePath.map { repo.url.appendingPathComponent($0) } ?? repo.url
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// P2-2: 使用首选本机 IDE 打开仓库目录或指定文件。
    func openInPreferredEditor(relativePath: String? = nil) {
        guard let repo = currentRepo else { return }
        let targetURL = relativePath.map { repo.url.appendingPathComponent($0) } ?? repo.url
        guard FileManager.default.fileExists(atPath: targetURL.path) else {
            showToast("路径不存在：\(targetURL.lastPathComponent)", isError: true)
            return
        }
        if let editor = preferredEditor {
            ExternalEditorService.open(urls: [targetURL], with: editor) { [weak self] error in
                if let error {
                    Task { @MainActor [weak self] in
                        self?.showToast("无法在 \(editor.name) 中打开：\(error.localizedDescription)", isError: true)
                    }
                }
            }
        } else if let relativePath {
            openFileInDefaultApp(relativePath: relativePath)
        } else {
            revealInFinder()
        }
    }

    /// P2-2: 跳转到历史视图并按路径筛选，直接查看单文件提交历史（File History）。
    func showFileHistory(relativePath: String) {
        let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        activeTab = .history
        activePane = .middle
        historyRefFilter = nil
        showAllBranches = true
        historySearchScope = .path
        historySearch = trimmed
        Task {
            await reloadCommits(silent: false)
            if let detail = selectedCommitDetail,
               let matchedFile = detail.files.first(where: { $0.path == trimmed }) {
                selectCommitFile(matchedFile)
            }
        }
        let fileName = (trimmed as NSString).lastPathComponent
        showToast("正在查看 \(fileName) 的提交历史")
    }

    func openInTerminal() {
        guard let repo = currentRepo else { return }
        launchTerminal(at: repo.url)
    }

    private func launchTerminal(at directoryURL: URL) {
        let targetURL = directoryURL.standardizedFileURL
        guard FileManager.default.fileExists(atPath: targetURL.path) else {
            showToast("目录不存在：\(targetURL.path)", isError: true)
            return
        }

        if let terminalURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.open([targetURL], withApplicationAt: terminalURL, configuration: config) { [weak self] _, error in
                if let error {
                    Task { @MainActor [weak self] in
                        self?.showToast("无法在终端中打开：\(error.localizedDescription)", isError: true)
                    }
                }
            }
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", "Terminal", targetURL.path]
        do {
            try process.run()
        } catch {
            showToast("无法在终端中打开：\(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Live Operation Feedback & Toast

    @discardableResult
    private func beginOperation(
        kind: BranchOperationKind,
        title: String,
        detail: String? = nil,
        involvedBranchNames: Set<String> = [],
        sourceBranchName: String? = nil,
        targetBranchName: String? = nil
    ) -> ActiveGitOperation {
        let op = ActiveGitOperation(
            kind: kind,
            title: title,
            detail: detail,
            involvedBranchNames: involvedBranchNames,
            sourceBranchName: sourceBranchName,
            targetBranchName: targetBranchName
        )
        toastTask?.cancel()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            toast = nil
            for name in involvedBranchNames {
                recentBranchFeedback.removeValue(forKey: name)
            }
            activeOperation = op
        }
        return op
    }

    private func updateOperation(
        _ id: UUID,
        title: String? = nil,
        detail: String? = nil,
        involvedBranchNames: Set<String>? = nil
    ) {
        guard var current = activeOperation, current.id == id else { return }
        if let title { current.title = title }
        if let detail { current.detail = detail }
        if let involvedBranchNames { current.involvedBranchNames = involvedBranchNames }
        withAnimation(.easeInOut(duration: 0.18)) {
            activeOperation = current
        }
    }

    private func finishOperation(
        _ op: ActiveGitOperation,
        isSuccess: Bool,
        feedbackBranches: Set<String> = [],
        feedbackLabel: String? = nil
    ) async {
        // 保证极快本地操作也能优雅展示旋转动画，避免一帧闪烁
        let minDisplaySeconds: TimeInterval = 0.26
        let elapsed = Date().timeIntervalSince(op.startedAt)
        if elapsed < minDisplaySeconds {
            let remainingNs = UInt64((minDisplaySeconds - elapsed) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: remainingNs)
        }
        if activeOperation?.id == op.id {
            withAnimation(.easeOut(duration: 0.22)) {
                activeOperation = nil
            }
        }
        if !feedbackBranches.isEmpty, let label = feedbackLabel {
            flashBranchFeedback(for: feedbackBranches, isSuccess: isSuccess, label: label)
        }
    }

    private func flashBranchFeedback(for branchNames: Set<String>, isSuccess: Bool, label: String) {
        guard !branchNames.isEmpty else { return }
        branchFeedbackTask?.cancel()
        let entry = BranchCompletionFeedback(isSuccess: isSuccess, label: label)
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
            for name in branchNames {
                recentBranchFeedback[name] = entry
            }
        }
        let idsToClear = Dictionary(uniqueKeysWithValues: branchNames.map { ($0, entry.id) })
        branchFeedbackTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: isSuccess ? 1_650_000_000 : 2_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.28)) {
                guard let self else { return }
                for (name, fid) in idsToClear where self.recentBranchFeedback[name]?.id == fid {
                    self.recentBranchFeedback.removeValue(forKey: name)
                }
            }
        }
    }

    func showToast(_ text: String, isError: Bool = false) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            toast = ToastMessage(text: text, isError: isError)
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: isError ? 4_000_000_000 : 2_300_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                self?.toast = nil
            }
        }
    }
}
