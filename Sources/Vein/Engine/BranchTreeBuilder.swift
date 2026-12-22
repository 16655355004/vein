import Foundation

struct BranchTreeFolder: Identifiable, Hashable {
    let id: String
    let fullPath: String
    let displayPath: String
    let branchCount: Int
    let containsCurrent: Bool
    let totalAhead: Int
    let totalBehind: Int
    let allBranches: [BranchInfo]
    let children: [BranchTreeNode]
}

enum BranchTreeNode: Identifiable, Hashable {
    case folder(BranchTreeFolder)
    case branch(displayName: String, branch: BranchInfo)

    var id: String {
        switch self {
        case .folder(let f): return "folder:\(f.id)"
        case .branch(_, let b): return "branch:\(b.id)"
        }
    }
}

enum FlatBranchTreeRow: Identifiable {
    case folder(depth: Int, folder: BranchTreeFolder, isCollapsed: Bool)
    case branch(depth: Int, displayName: String, branch: BranchInfo)

    var id: String {
        switch self {
        case .folder(_, let f, _): return "row-folder:\(f.id)"
        case .branch(_, _, let b): return "row-branch:\(b.id)"
        }
    }
}

/// 纯值分支命名空间树构建器：按 `/` 将分支自动分组为可折叠目录（支持单子目录路径压缩与远程前缀剥离）。
enum BranchTreeBuilder {

    private final class MutableFolder {
        let segment: String
        let fullPath: String
        var subfolders: [String: MutableFolder] = [:]
        var branches: [(displayName: String, branch: BranchInfo)] = []

        init(segment: String, fullPath: String) {
            self.segment = segment
            self.fullPath = fullPath
        }
    }

    static func buildTree(
        from branches: [BranchInfo],
        stripPrefix: String? = nil,
        scopeID: String = "local",
        compactSingleChildFolders: Bool = true
    ) -> [BranchTreeNode] {
        guard !branches.isEmpty else { return [] }

        let root = MutableFolder(segment: "", fullPath: "")

        for branch in branches {
            let relativeName: String
            if let prefix = stripPrefix, branch.name.hasPrefix(prefix) {
                let stripped = String(branch.name.dropFirst(prefix.count))
                relativeName = stripped.isEmpty ? branch.name : stripped
            } else {
                relativeName = branch.name
            }

            let components = relativeName.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            guard components.count > 1, let leafName = components.last else {
                root.branches.append((displayName: relativeName, branch: branch))
                continue
            }

            var current = root
            var pathPrefix = ""
            for dir in components.dropLast() {
                pathPrefix = pathPrefix.isEmpty ? dir : "\(pathPrefix)/\(dir)"
                if let existing = current.subfolders[dir] {
                    current = existing
                } else {
                    let next = MutableFolder(segment: dir, fullPath: pathPrefix)
                    current.subfolders[dir] = next
                    current = next
                }
            }
            current.branches.append((displayName: leafName, branch: branch))
        }

        // 根层级优先展示顶层常规分支（如 main / develop，当前分支置顶），再展示 `/` 命名空间文件夹
        let sortedRootBranches = sortBranches(root.branches)
            .map { BranchTreeNode.branch(displayName: $0.displayName, branch: $0.branch) }

        let sortedRootFolders = root.subfolders.values
            .sorted { $0.segment.localizedStandardCompare($1.segment) == .orderedAscending }
            .map {
                BranchTreeNode.folder(
                    freeze(
                        folder: $0,
                        scopeID: scopeID,
                        compactSingleChildFolders: compactSingleChildFolders
                    )
                )
            }

        return sortedRootBranches + sortedRootFolders
    }

    static func flatten(
        _ nodes: [BranchTreeNode],
        collapsedFolderIDs: Set<String>,
        forceExpandAll: Bool = false
    ) -> [FlatBranchTreeRow] {
        var result: [FlatBranchTreeRow] = []
        appendFlattened(
            nodes,
            depth: 0,
            collapsedFolderIDs: collapsedFolderIDs,
            forceExpandAll: forceExpandAll,
            into: &result
        )
        return result
    }

    static func allFolderIDs(in nodes: [BranchTreeNode]) -> Set<String> {
        var ids: Set<String> = []
        collectFolderIDs(from: nodes, into: &ids)
        return ids
    }

    private static func collectFolderIDs(from nodes: [BranchTreeNode], into ids: inout Set<String>) {
        for node in nodes {
            if case .folder(let folder) = node {
                ids.insert(folder.id)
                collectFolderIDs(from: folder.children, into: &ids)
            }
        }
    }

    private static func appendFlattened(
        _ nodes: [BranchTreeNode],
        depth: Int,
        collapsedFolderIDs: Set<String>,
        forceExpandAll: Bool,
        into output: inout [FlatBranchTreeRow]
    ) {
        for node in nodes {
            switch node {
            case .folder(let folder):
                let isCollapsed = !forceExpandAll && collapsedFolderIDs.contains(folder.id)
                output.append(.folder(depth: depth, folder: folder, isCollapsed: isCollapsed))
                if !isCollapsed {
                    appendFlattened(
                        folder.children,
                        depth: depth + 1,
                        collapsedFolderIDs: collapsedFolderIDs,
                        forceExpandAll: forceExpandAll,
                        into: &output
                    )
                }
            case .branch(let displayName, let branch):
                output.append(.branch(depth: depth, displayName: displayName, branch: branch))
            }
        }
    }

    private static func freeze(
        folder: MutableFolder,
        scopeID: String,
        compactSingleChildFolders: Bool
    ) -> BranchTreeFolder {
        var target = folder
        var displaySegments = [folder.segment]

        if compactSingleChildFolders {
            while target.branches.isEmpty && target.subfolders.count == 1,
                  let onlyChild = target.subfolders.values.first {
                displaySegments.append(onlyChild.segment)
                target = onlyChild
            }
        }

        let childFolders = target.subfolders.values
            .sorted { $0.segment.localizedStandardCompare($1.segment) == .orderedAscending }
            .map {
                freeze(
                    folder: $0,
                    scopeID: scopeID,
                    compactSingleChildFolders: compactSingleChildFolders
                )
            }

        let sortedBranches = sortBranches(target.branches)

        var children: [BranchTreeNode] = []
        children.reserveCapacity(childFolders.count + sortedBranches.count)
        for sub in childFolders {
            children.append(.folder(sub))
        }
        for item in sortedBranches {
            children.append(.branch(displayName: item.displayName, branch: item.branch))
        }

        var collected: [BranchInfo] = []
        for sub in childFolders {
            collected.append(contentsOf: sub.allBranches)
        }
        collected.append(contentsOf: sortedBranches.map(\.branch))

        let containsCurrent = collected.contains(where: \.isCurrent)
        let totalAhead = collected.reduce(0) { $0 + $1.ahead }
        let totalBehind = collected.reduce(0) { $0 + $1.behind }

        return BranchTreeFolder(
            id: "\(scopeID):\(target.fullPath)",
            fullPath: target.fullPath,
            displayPath: displaySegments.joined(separator: "/"),
            branchCount: collected.count,
            containsCurrent: containsCurrent,
            totalAhead: totalAhead,
            totalBehind: totalBehind,
            allBranches: collected,
            children: children
        )
    }

    private static func sortBranches(
        _ items: [(displayName: String, branch: BranchInfo)]
    ) -> [(displayName: String, branch: BranchInfo)] {
        items.sorted { lhs, rhs in
            if lhs.branch.isCurrent != rhs.branch.isCurrent {
                return lhs.branch.isCurrent
            }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
    }
}
