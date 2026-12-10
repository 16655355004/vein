import Foundation

// MARK: - Core Navigation & Preferences

enum AppTab: String, CaseIterable, Identifiable {
    case changes
    case history

    var id: String { rawValue }
    var title: String {
        switch self {
        case .changes: return "Changes"
        case .history: return "History"
        }
    }
}

enum DiffDisplayMode: String, CaseIterable, Identifiable {
    case unified
    case split

    var id: String { rawValue }
    var label: String {
        switch self {
        case .unified: return "Unified"
        case .split: return "Split"
        }
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case dark
    case light

    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "System"
        case .dark: return "Obsidian"
        case .light: return "Alabaster"
        }
    }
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
        case .merging: return "MERGING"
        case .rebasing: return "REBASING"
        case .cherryPicking: return "CHERRY-PICK"
        case .reverting: return "REVERTING"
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
        case .modified: return "Modified"
        case .added: return "Added"
        case .deleted: return "Deleted"
        case .renamed: return "Renamed"
        case .copied: return "Copied"
        case .untracked: return "Untracked"
        case .unmerged: return "Conflict"
        case .typeChanged: return "Type Changed"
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
