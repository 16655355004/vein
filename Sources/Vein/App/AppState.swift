import SwiftUI
import AppKit

@MainActor
final class AppState: ObservableObject {
    // MARK: - Workspace & Navigation
    let updater = AppUpdaterService()
    let aiCommit = AICommitService()
    @Published var currentRepo: RepositoryInfo?
    @Published var recentRepos: [RepositoryInfo] = []
    @Published var activeTab: AppTab = .changes
    @Published var diffDisplayMode: DiffDisplayMode = .unified
    @Published var appearance: AppAppearance = .dark {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: Self.appearanceKey)
            applyWindowAppearance()
        }
    }

    // MARK: - Repository State
    @Published var status: RepoStatusSummary = RepoStatusSummary()
    @Published var branches: [BranchInfo] = []
    @Published var stashes: [StashEntry] = []
    @Published var commits: [CommitSummary] = []
    @Published var graphRows: [GraphRowLayout] = []

    // MARK: - Changes Selection & Diff
    @Published var selectedFile: FileChange?
    @Published var currentWorkingDiff: DiffFile?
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
    @Published var showAllBranches: Bool = true
    @Published var selectedCommit: CommitSummary?
    @Published var selectedCommitDetail: CommitDetail?
    @Published var selectedCommitFile: CommitFileChange?
    @Published var currentCommitDiff: DiffFile?

    // MARK: - Overlays & Feedback
    @Published var isCommandPaletteOpen: Bool = false
    @Published var isBranchPopoverOpen: Bool = false
    @Published var isRepoPopoverOpen: Bool = false
    @Published var isNewBranchSheetOpen: Bool = false
    @Published var isAISettingsSheetOpen: Bool = false
    @Published var generateAIAfterSettingsSave: Bool = false
    @Published var newBranchStartPoint: String? = nil
    @Published var filePendingDiscard: FileChange? = nil
    @Published var isSyncing: Bool = false
    @Published var isLoadingStatus: Bool = false
    @Published var isLoadingCommits: Bool = false
    @Published var toast: ToastMessage?

    // MARK: - Internals
    private var repository: GitRepository?
    private var fileWatcher: FileWatcher?
    private var refreshTask: Task<Void, Never>?
    private var workingDiffTask: Task<Void, Never>?
    private var commitDetailTask: Task<Void, Never>?
    private var commitDiffTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    private static let recentReposKey = "com.vein.recentRepos"
    private static let lastRepoKey = "com.vein.lastRepoPath"
    private static let appearanceKey = "com.vein.appearance"
    private static let diffModeKey = "com.vein.diffDisplayMode"
    private static let autoPushKey = "com.vein.autoPushAfterCommit"

    init() {
        loadPreferences()
        updater.onStatusToast = { [weak self] message, isError in
            self?.showToast(message, isError: isError)
        }
        updater.onBeforeRelaunchTerminate = { [weak self] in
            self?.fileWatcher?.stop()
        }
        updater.start()
        if let savedPath = UserDefaults.standard.string(forKey: Self.lastRepoKey),
           FileManager.default.fileExists(atPath: savedPath),
           let root = GitRunner.findRepoRoot(from: URL(fileURLWithPath: savedPath)) {
            openRepository(at: root)
        }
    }

    private func loadPreferences() {
        if let rawAppearance = UserDefaults.standard.string(forKey: Self.appearanceKey),
           let parsed = AppAppearance(rawValue: rawAppearance) {
            self.appearance = parsed
        }
        if let rawMode = UserDefaults.standard.string(forKey: Self.diffModeKey),
           let parsed = DiffDisplayMode(rawValue: rawMode) {
            self.diffDisplayMode = parsed
        }
        self.autoPushAfterCommit = UserDefaults.standard.bool(forKey: Self.autoPushKey)
        if let data = UserDefaults.standard.data(forKey: Self.recentReposKey),
           let decoded = try? JSONDecoder().decode([RepositoryInfo].self, from: data) {
            self.recentRepos = decoded.filter { FileManager.default.fileExists(atPath: $0.path) }
        }
    }

    private func saveRecentRepos() {
        if let data = try? JSONEncoder().encode(recentRepos) {
            UserDefaults.standard.set(data, forKey: Self.recentReposKey)
        }
    }

    func setDiffDisplayMode(_ mode: DiffDisplayMode) {
        diffDisplayMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: Self.diffModeKey)
    }

    func toggleDiffDisplayMode() {
        setDiffDisplayMode(diffDisplayMode == .unified ? .split : .unified)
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

    // MARK: - Repository Opening & Switching

    func openRepositoryDialog() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "打开仓库"
        panel.message = "选择一个 Git 仓库目录"

        if panel.runModal() == .OK, let url = panel.url {
            openRepository(at: url)
        }
    }

    func openRepository(at url: URL) {
        guard let root = GitRunner.findRepoRoot(from: url) else {
            showToast("不是 Git 仓库：\(url.lastPathComponent)", isError: true)
            return
        }

        let info = RepositoryInfo(path: root.path, name: root.lastPathComponent, lastOpened: Date())
        currentRepo = info
        repository = GitRepository(rootURL: root)
        UserDefaults.standard.set(root.path, forKey: Self.lastRepoKey)

        recentRepos.removeAll { $0.path == info.path }
        recentRepos.insert(info, at: 0)
        if recentRepos.count > 12 {
            recentRepos = Array(recentRepos.prefix(12))
        }
        saveRecentRepos()

        // Reset view state cleanly
        selectedFile = nil
        currentWorkingDiff = nil
        selectedDiffLineIDs = []
        selectedCommit = nil
        selectedCommitDetail = nil
        selectedCommitFile = nil
        currentCommitDiff = nil
        historySearch = ""
        isAmend = false

        setupWatcher(for: root.path)
        refreshAll(includeCommits: true)
    }

    func removeRecentRepo(_ repo: RepositoryInfo) {
        recentRepos.removeAll { $0.path == repo.path }
        saveRecentRepos()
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

    private func setupWatcher(for path: String) {
        fileWatcher?.stop()
        let watcher = FileWatcher(path: path) { [weak self] in
            Task { @MainActor [weak self] in
                self?.refreshAll(includeCommits: true, silent: true)
            }
        }
        watcher.start()
        self.fileWatcher = watcher
    }

    // MARK: - Parallel Refresh

    func refreshAll(includeCommits: Bool = true, silent: Bool = false) {
        guard let repo = repository else { return }

        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            guard let self else { return }
            if !silent { self.isLoadingStatus = true }

            await repo.invalidateDiffCache()

            do {
                async let statusTask = repo.loadStatus()
                async let branchesTask = repo.loadBranches()
                async let stashesTask = repo.loadStashes()

                let (newStatus, newBranches, newStashes) = try await (statusTask, branchesTask, stashesTask)
                try Task.checkCancellation()

                self.status = newStatus
                self.branches = newBranches
                self.stashes = newStashes
                self.isLoadingStatus = false

                self.reconcileSelectedFile()

                if includeCommits {
                    await self.reloadCommits(silent: silent)
                }
            } catch is CancellationError {
                // Coalesced by newer refresh
            } catch {
                self.isLoadingStatus = false
                if !silent {
                    self.showToast(error.localizedDescription, isError: true)
                }
            }
        }
    }

    func reloadCommits(silent: Bool = false) async {
        guard let repo = repository else { return }
        if !silent { isLoadingCommits = true }
        do {
            let loaded = try await repo.loadCommits(limit: 600, search: historySearch, allBranches: showAllBranches)
            try Task.checkCancellation()
            let layout = await Task.detached(priority: .userInitiated) {
                GraphLayoutEngine.computeLayout(for: loaded)
            }.value
            try Task.checkCancellation()

            self.commits = loaded
            self.graphRows = layout
            self.isLoadingCommits = false

            if let selected = selectedCommit, loaded.contains(where: { $0.hash == selected.hash }) {
                // keep existing selection
            } else if let first = loaded.first {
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

    func updateHistorySearch(_ query: String) {
        historySearch = query
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 160_000_000)
            guard !Task.isCancelled else { return }
            await self?.reloadCommits(silent: true)
        }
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
        workingDiffTask = Task { [weak self] in
            guard let self else { return }
            do {
                let diff = try await repo.loadWorkingDiff(for: file)
                try Task.checkCancellation()
                self.currentWorkingDiff = diff
                self.selectedDiffLineIDs = []
            } catch is CancellationError {
                // superseded
            } catch {
                self.currentWorkingDiff = .empty(path: file.path, isStaged: file.isStaged)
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
        commitDiffTask = Task { [weak self] in
            guard let self else { return }
            do {
                let diff = try await repo.loadCommitFileDiff(commitHash: file.commitHash, file: file)
                try Task.checkCancellation()
                self.currentCommitDiff = diff
            } catch is CancellationError {
                // superseded
            } catch {
                self.currentCommitDiff = .empty(path: file.path, isStaged: false)
            }
        }
    }

    // MARK: - Staging, Unstaging, Hunk & Line Actions

    func stageFile(_ file: FileChange) {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.stage(paths: [file.path])
                refreshAll(includeCommits: false, silent: true)
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func unstageFile(_ file: FileChange) {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.unstage(paths: [file.path])
                refreshAll(includeCommits: false, silent: true)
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

        let amend = isAmend
        let shouldAutoPush = autoPushAfterCommit
        let branchName = status.branchName
        let hasUpstream = status.upstream != nil
        Task {
            do {
                try await repo.commit(message: trimmed, amend: amend)
                self.commitMessage = ""
                self.isAmend = false
                refreshAll(includeCommits: true, silent: true)

                if shouldAutoPush {
                    guard !self.isSyncing else {
                        showToast(amend ? "已修订上一次提交" : "提交成功")
                        return
                    }
                    self.isSyncing = true
                    defer { self.isSyncing = false }
                    do {
                        try await repo.push(branchName: branchName, hasUpstream: hasUpstream)
                        refreshAll(includeCommits: true, silent: true)
                        showToast(amend ? "已修订并推送到 \(branchName)" : "已提交并推送到 \(branchName)")
                    } catch {
                        showToast("提交成功，但推送失败：\(error.localizedDescription)", isError: true)
                    }
                } else {
                    showToast(amend ? "已修订上一次提交" : "提交成功")
                }
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - AI 生成提交说明

    func generateAICommitMessage() {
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

        let stagedSnapshot = status.staged
        let unstagedSnapshot = status.unstaged

        Task {
            let context = await repo.loadCommitDiffSummary(staged: stagedSnapshot, unstaged: unstagedSnapshot)
            guard !context.isEmpty else {
                showToast("未检测到可分析的文本改动", isError: true)
                return
            }
            do {
                let generated = try await aiCommit.generateCommitMessage(from: context)
                self.commitMessage = generated
                showToast("AI 已生成提交说明")
            } catch is CancellationError {
                // 用户主动取消
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func openAISettings(autoGenerateOnSave: Bool = false) {
        generateAIAfterSettingsSave = autoGenerateOnSave
        isAISettingsSheetOpen = true
    }

    // MARK: - Sync (Fetch / Pull / Push)

    func fetch() {
        guard let repo = repository, !isSyncing else { return }
        isSyncing = true
        Task {
            defer { isSyncing = false }
            do {
                try await repo.fetch()
                refreshAll(includeCommits: true, silent: true)
                showToast("已获取远程更新")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func pull() {
        guard let repo = repository, !isSyncing else { return }
        isSyncing = true
        Task {
            defer { isSyncing = false }
            do {
                try await repo.pull()
                refreshAll(includeCommits: true, silent: true)
                showToast("已拉取最新代码")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func push() {
        guard let repo = repository, !isSyncing else { return }
        let branchName = status.branchName
        let hasUpstream = status.upstream != nil
        isSyncing = true
        Task {
            defer { isSyncing = false }
            do {
                try await repo.push(branchName: branchName, hasUpstream: hasUpstream)
                refreshAll(includeCommits: true, silent: true)
                showToast("已推送分支 \(branchName)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - Branches & Stashes & Commit Actions

    func checkoutBranch(_ branch: BranchInfo) {
        guard let repo = repository else { return }
        isBranchPopoverOpen = false
        Task {
            do {
                try await repo.checkout(branch: branch)
                refreshAll(includeCommits: true, silent: true)
                showToast("已切换到分支 \(branch.name)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func createBranch(name: String, startPoint: String? = nil) {
        guard let repo = repository else { return }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        isNewBranchSheetOpen = false
        newBranchStartPoint = nil
        Task {
            do {
                try await repo.createBranch(name: clean, startPoint: startPoint, checkout: true)
                refreshAll(includeCommits: true, silent: true)
                showToast("已创建并切换到 \(clean)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func deleteBranch(_ branch: BranchInfo, force: Bool = false) {
        guard let repo = repository else { return }
        Task {
            do {
                try await repo.deleteBranch(name: branch.name, force: force)
                refreshAll(includeCommits: true, silent: true)
                showToast("已删除分支 \(branch.name)")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func mergeBranch(_ branch: BranchInfo) {
        guard let repo = repository else { return }
        isBranchPopoverOpen = false
        Task {
            do {
                try await repo.merge(branchName: branch.name)
                refreshAll(includeCommits: true, silent: true)
                showToast("已合并分支 \(branch.name)")
            } catch {
                showToast(error.localizedDescription, isError: true)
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

    func openInTerminal() {
        guard let repo = currentRepo else { return }
        let script = """
        tell application "Terminal"
            activate
            do script "cd " & quoted form of "\(repo.path)"
        end tell
        """
        if let appleScript = NSAppleScript(source: script) {
            var err: NSDictionary?
            appleScript.executeAndReturnError(&err)
        }
    }

    // MARK: - Toast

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
