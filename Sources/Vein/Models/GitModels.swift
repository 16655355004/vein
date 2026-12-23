import Foundation

// MARK: - Core Navigation & Preferences

enum AppTab: String, CaseIterable, Identifiable {
    case changes
    case history

    var id: String { rawValue }
    var title: String {
        switch self {
        case .changes: return "变更"
        case .history: return "历史"
        }
    }
}

enum DiffDisplayMode: String, CaseIterable, Identifiable {
    case unified
    case split

    var id: String { rawValue }
    var label: String {
        switch self {
        case .unified: return "统一"
        case .split: return "分栏"
        }
    }
}

enum DiffContextMode: Int, CaseIterable, Identifiable {
    case compact = 3
    case expanded = 10
    case full = 99999

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .compact: return "3 行"
        case .expanded: return "10 行"
        case .full: return "全文"
        }
    }

    var shortLabel: String {
        switch self {
        case .compact: return "3行"
        case .expanded: return "10行"
        case .full: return "全文"
        }
    }

    var unifiedArg: String {
        "--unified=\(rawValue)"
    }
}

enum ActiveWorkspacePane: Equatable {
    case sidebar
    case middle
    case detail
}

struct ImageDiffSnapshot: Equatable {
    let path: String
    let oldPath: String?
    let oldData: Data?
    let newData: Data?

    var hasAnyImage: Bool {
        oldData != nil || newData != nil
    }

    static let supportedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "gif", "heic", "bmp", "tiff", "tif", "ico", "svg"
    ]

    static func isSupportedImageExtension(_ ext: String) -> Bool {
        supportedExtensions.contains(ext.lowercased())
    }

    static func formattedByteSize(_ byteCount: Int) -> String {
        if byteCount < 1024 {
            return "\(byteCount) B"
        }
        let kb = Double(byteCount) / 1024.0
        if kb < 1024.0 {
            return String(format: "%.1f KB", kb)
        }
        let mb = kb / 1024.0
        return String(format: "%.2f MB", mb)
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case dark
    case light

    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .dark: return "曜石黑"
        case .light: return "雪花白"
        }
    }
}

enum PullStrategy: String, CaseIterable, Identifiable {
    case rebase
    case merge
    case ffOnly

    var id: String { rawValue }
    var label: String {
        switch self {
        case .rebase: return "变基拉取 (Rebase)"
        case .merge: return "合并拉取 (Merge)"
        case .ffOnly: return "仅快进 (FF-Only)"
        }
    }

    var shortLabel: String {
        switch self {
        case .rebase: return "Rebase"
        case .merge: return "Merge"
        case .ffOnly: return "FF-Only"
        }
    }
}

enum ResetMode: String, CaseIterable, Identifiable {
    case soft
    case mixed
    case hard

    var id: String { rawValue }
    var gitFlag: String { "--\(rawValue)" }

    var label: String {
        switch self {
        case .soft: return "软重置 (Soft)"
        case .mixed: return "混合重置 (Mixed)"
        case .hard: return "硬重置 (Hard)"
        }
    }

    var detail: String {
        switch self {
        case .soft: return "仅回退 HEAD，所有改动保留在暂存区"
        case .mixed: return "回退 HEAD 与暂存区，改动保留在工作区"
        case .hard: return "永久丢弃工作区与暂存区所有未提交改动"
        }
    }
}

enum HistorySearchScope: String, CaseIterable, Identifiable {
    case message
    case author
    case path
    case hash

    var id: String { rawValue }
    var label: String {
        switch self {
        case .message: return "说明"
        case .author: return "作者"
        case .path: return "路径"
        case .hash: return "哈希"
        }
    }

    var placeholder: String {
        switch self {
        case .message: return "搜索提交说明…"
        case .author: return "按作者名或邮箱筛选…"
        case .path: return "按文件路径筛选…"
        case .hash: return "输入提交哈希前缀…"
        }
    }
}

enum AICommitDetailLevel: String, CaseIterable, Identifiable {
    case detailed
    case standard
    case concise

    var id: String { rawValue }
    var label: String {
        switch self {
        case .detailed: return "详细"
        case .standard: return "标准"
        case .concise: return "精简"
        }
    }

    var description: String {
        switch self {
        case .detailed: return "标题 + 完整分点变更清单（对标 Qoder / 通义灵码）"
        case .standard: return "标题 + 3~5 条核心改动要点"
        case .concise: return "仅输出单行 Conventional Commits 标题"
        }
    }
}

enum AICommitLanguage: String, CaseIterable, Identifiable {
    case chinese
    case english

    var id: String { rawValue }
    var label: String {
        switch self {
        case .chinese: return "中文"
        case .english: return "English"
        }
    }
}

struct SubmoduleInfo: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let commitHash: String
    let statusChar: Character
    let describe: String

    var name: String {
        (path as NSString).lastPathComponent
    }
}

// MARK: - Git Worktrees

struct WorktreeInfo: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let headOID: String
    let branchName: String?
    let isBare: Bool
    let isDetached: Bool
    let isMain: Bool
    let isCurrent: Bool
    let isLocked: Bool
    let lockReason: String?
    let isPrunable: Bool
    let prunableReason: String?

    var url: URL { URL(fileURLWithPath: path) }
    var directoryName: String { (path as NSString).lastPathComponent }
    var isUnbornOrZeroHead: Bool { !headOID.isEmpty && headOID.allSatisfy { $0 == "0" } }
    var shortHash: String { (headOID.isEmpty || isUnbornOrZeroHead) ? "" : String(headOID.prefix(7)) }
    var displayName: String { directoryName }
}

enum WorktreeAddMode: Equatable {
    case newBranch(name: String, startPoint: String?)
    case existingLocalBranch(name: String)
    case existingRemoteBranch(remoteBranch: String, localName: String)
    case detached(commitish: String)
}

struct WorktreeCreationContext: Equatable {
    enum InitialMode: String, CaseIterable, Identifiable {
        case newBranch
        case existingBranch
        case detached

        var id: String { rawValue }
        var label: String {
            switch self {
            case .newBranch: return "新建分支"
            case .existingBranch: return "已有分支"
            case .detached: return "分离 HEAD"
            }
        }
    }

    var initialMode: InitialMode = .newBranch
    var preselectedBranch: BranchInfo? = nil
    var preselectedStartPoint: String? = nil
}

struct MergeBranchRequest: Identifiable, Equatable {
    let id = UUID()
    let sourceBranch: BranchInfo
    let suggestedTarget: BranchInfo?
}

// MARK: - Live Branch & Sync Operation Feedback

enum BranchOperationKind: Equatable {
    case fetch
    case pull
    case fastForward
    case push
    case forcePush
    case merge
    case rebase
    case checkout
    case batchUpdate

    var shortStatusText: String {
        switch self {
        case .fetch: return "获取中"
        case .pull: return "拉取中"
        case .fastForward: return "更新中"
        case .push: return "推送中"
        case .forcePush: return "强推中"
        case .merge: return "合并中"
        case .rebase: return "变基中"
        case .checkout: return "切换中"
        case .batchUpdate: return "更新中"
        }
    }

    var symbolName: String {
        switch self {
        case .fetch: return "arrow.clockwise"
        case .pull, .fastForward, .batchUpdate: return "arrow.down"
        case .push, .forcePush: return "arrow.up"
        case .merge: return "arrow.triangle.merge"
        case .rebase: return "arrow.triangle.swap"
        case .checkout: return "arrow.triangle.branch"
        }
    }
}

struct ActiveGitOperation: Identifiable, Equatable {
    let id: UUID
    let kind: BranchOperationKind
    var title: String
    var detail: String?
    var involvedBranchNames: Set<String>
    var sourceBranchName: String?
    var targetBranchName: String?
    let startedAt: Date

    init(
        id: UUID = UUID(),
        kind: BranchOperationKind,
        title: String,
        detail: String? = nil,
        involvedBranchNames: Set<String> = [],
        sourceBranchName: String? = nil,
        targetBranchName: String? = nil,
        startedAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
        self.involvedBranchNames = involvedBranchNames
        self.sourceBranchName = sourceBranchName
        self.targetBranchName = targetBranchName
        self.startedAt = startedAt
    }

    func involves(branch: BranchInfo) -> Bool {
        if involvedBranchNames.contains(branch.name) {
            return true
        }
        return false
    }

    func roleBadge(for branch: BranchInfo) -> String {
        if kind == .merge {
            if let src = sourceBranchName, let dst = targetBranchName, src != dst {
                if branch.name == src { return "并出中" }
                if branch.name == dst { return "合入中" }
            }
        }
        return kind.shortStatusText
    }
}

struct BranchCompletionFeedback: Equatable {
    let id = UUID()
    let isSuccess: Bool
    let label: String
}

// MARK: - Repository Metadata

struct RepositoryInfo: Identifiable, Hashable, Codable {
    var id: String { path }
    let path: String
    let name: String
    var lastOpened: Date

    var url: URL { URL(fileURLWithPath: path) }
}

struct RepoStatusSummary: Equatable {
    var branchName: String = ""
    var headOID: String = ""
    var upstream: String? = nil
    var ahead: Int = 0
    var behind: Int = 0
    var isDetachedHead: Bool = false
    var isUnborn: Bool = false
    var repoState: RepoOperationState = .clean
    var staged: [FileChange] = []
    var unstaged: [FileChange] = []

    var totalChanges: Int { staged.count + unstaged.count }
    var hasChanges: Bool { !staged.isEmpty || !unstaged.isEmpty }
}

enum RepoOperationState: Equatable {
    case clean
    case merging
    case rebasing
    case cherryPicking
    case reverting

    var badgeText: String? {
        switch self {
        case .clean: return nil
        case .merging: return "合并中"
        case .rebasing: return "变基中"
        case .cherryPicking: return "拣选中"
        case .reverting: return "还原中"
        }
    }
}

// MARK: - Working Tree Changes

enum ChangeKind: String, Hashable {
    case modified = "M"
    case added = "A"
    case deleted = "D"
    case renamed = "R"
    case copied = "C"
    case untracked = "?"
    case unmerged = "U"
    case typeChanged = "T"

    var label: String { rawValue }

    var description: String {
        switch self {
        case .modified: return "已修改"
        case .added: return "已新增"
        case .deleted: return "已删除"
        case .renamed: return "重命名"
        case .copied: return "已复制"
        case .untracked: return "未跟踪"
        case .unmerged: return "有冲突"
        case .typeChanged: return "类型变更"
        }
    }
}

struct FileChange: Identifiable, Hashable {
    var id: String { "\(isStaged ? "S" : "U"):\(path)" }
    let path: String
    let oldPath: String?
    let kind: ChangeKind
    let isStaged: Bool
    var additions: Int?
    var deletions: Int?

    var fileName: String {
        (path as NSString).lastPathComponent
    }

    var directoryPath: String {
        let dir = (path as NSString).deletingLastPathComponent
        return dir == "." ? "" : dir
    }

    var fileExtension: String {
        (path as NSString).pathExtension.lowercased()
    }
}

// MARK: - Branches & Stashes

struct BranchInfo: Identifiable, Hashable {
    var id: String { fullName }
    let name: String
    let fullName: String
    let isRemote: Bool
    let isCurrent: Bool
    let upstream: String?
    let commitHash: String
    let commitDate: Date?
    let ahead: Int
    let behind: Int
}

struct StashEntry: Identifiable, Hashable {
    var id: String { ref }
    let index: Int
    let ref: String
    let message: String
    let relativeDate: String
    let branch: String?
}

struct TagInfo: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let commitHash: String
    let message: String
    let relativeDate: String
    let isAnnotated: Bool
}

struct StashPreviewState: Equatable {
    let stash: StashEntry
    var files: [CommitFileChange]
    var selectedFile: CommitFileChange?
    var diff: DiffFile?
    var isLoading: Bool
}

enum ConflictResolutionChoice {
    case ours
    case theirs
    case both
}

struct ConflictBlock: Identifiable, Equatable {
    let id: Int
    let startLine: Int // 1-based line number in file
    let oursLabel: String
    let theirsLabel: String
    let oursLines: [String]
    let baseLines: [String]?
    let theirsLines: [String]
}

struct ConflictDocument: Equatable {
    enum Segment: Equatable {
        case normal([String])
        case conflict(ConflictBlock)
    }

    let path: String
    let lineEnding: String
    let trailingNewline: Bool
    let segments: [Segment]

    var conflicts: [ConflictBlock] {
        segments.compactMap {
            if case .conflict(let block) = $0 { return block }
            return nil
        }
    }

    var hasConflicts: Bool { !conflicts.isEmpty }
}

// MARK: - Commits & Graph

struct RefBadge: Identifiable, Hashable {
    var id: String { "\(kind.rawValue):\(name)" }
    let name: String
    let kind: RefBadgeKind

    enum RefBadgeKind: String, Hashable {
        case head
        case localBranch
        case remoteBranch
        case tag
    }
}

struct CommitSummary: Identifiable, Hashable {
    var id: String { hash }
    let hash: String
    let shortHash: String
    let parents: [String]
    let authorName: String
    let authorEmail: String
    let timestamp: Date
    let relativeDate: String
    let subject: String
    let refs: [RefBadge]
}

struct CommitFileChange: Identifiable, Hashable {
    var id: String { "\(commitHash):\(path)" }
    let commitHash: String
    let path: String
    let oldPath: String?
    let kind: ChangeKind
    let additions: Int
    let deletions: Int
    let isBinary: Bool

    var fileName: String { (path as NSString).lastPathComponent }
    var directoryPath: String {
        let dir = (path as NSString).deletingLastPathComponent
        return dir == "." ? "" : dir
    }
}

struct CommitDetail: Hashable {
    let summary: CommitSummary
    let body: String
    let files: [CommitFileChange]
}

// MARK: - Commit Graph Layout

struct GraphEdge: Hashable {
    let fromColumn: Int
    let toColumn: Int
    let colorIndex: Int
}

struct GraphRowLayout: Hashable {
    let commit: CommitSummary
    let column: Int
    let colorIndex: Int
    let maxColumns: Int
    let activeColumnsBefore: [(column: Int, colorIndex: Int)]
    let incomingEdges: [GraphEdge]
    let outgoingEdges: [GraphEdge]
    let isMerge: Bool

    static func == (lhs: GraphRowLayout, rhs: GraphRowLayout) -> Bool {
        lhs.commit.hash == rhs.commit.hash &&
        lhs.column == rhs.column &&
        lhs.colorIndex == rhs.colorIndex &&
        lhs.maxColumns == rhs.maxColumns &&
        lhs.incomingEdges == rhs.incomingEdges &&
        lhs.outgoingEdges == rhs.outgoingEdges
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(commit.hash)
        hasher.combine(column)
        hasher.combine(colorIndex)
        hasher.combine(maxColumns)
    }
}

// MARK: - Diff Structures

struct IntraLineRange: Hashable {
    let start: Int // UTF-16 offset
    let length: Int // UTF-16 length
}

enum DiffLineKind: Equatable, Hashable {
    case context
    case addition
    case deletion
    case noNewline
}

struct DiffLine: Identifiable, Hashable {
    let id: Int
    let kind: DiffLineKind
    let oldLineNumber: Int?
    let newLineNumber: Int?
    let text: String
    let rawLine: String
    let hunkIndex: Int
    let lineIndexInHunk: Int
    var intraLineRanges: [IntraLineRange] = []
}

struct DiffHunk: Identifiable, Hashable {
    let id: Int
    let header: String
    let contextHeading: String
    let oldStart: Int
    let oldCount: Int
    let newStart: Int
    let newCount: Int
    var lines: [DiffLine]

    var additionsCount: Int {
        lines.reduce(0) { $0 + ($1.kind == .addition ? 1 : 0) }
    }

    var deletionsCount: Int {
        lines.reduce(0) { $0 + ($1.kind == .deletion ? 1 : 0) }
    }
}

struct DiffFile: Identifiable, Hashable {
    var id: String { "\(path):\(isStaged)" }
    let path: String
    let oldPath: String?
    let isStaged: Bool
    let isBinary: Bool
    let isTooLarge: Bool
    let totalAdditions: Int
    let totalDeletions: Int
    let headerLines: [String]
    let hunks: [DiffHunk]
    let fileExtension: String

    static func empty(path: String, isStaged: Bool) -> DiffFile {
        DiffFile(
            path: path,
            oldPath: nil,
            isStaged: isStaged,
            isBinary: false,
            isTooLarge: false,
            totalAdditions: 0,
            totalDeletions: 0,
            headerLines: [],
            hunks: [],
            fileExtension: (path as NSString).pathExtension.lowercased()
        )
    }
}

// MARK: - Toast Notification

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
}
