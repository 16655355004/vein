import Foundation

/// Protocol for files that can be rendered inside a hierarchical file tree.
protocol TreeDisplayableFile: Identifiable, Hashable {
    var treePath: String { get }
    var treeFileName: String { get }
    var treeFileExtension: String { get }
    var treeChangeKind: ChangeKind { get }
    var treeAdditions: Int { get }
    var treeDeletions: Int { get }
}

extension FileChange: TreeDisplayableFile {
    var treePath: String { path }
    var treeFileName: String { fileName }
    var treeFileExtension: String { fileExtension }
    var treeChangeKind: ChangeKind { kind }
    var treeAdditions: Int { additions ?? 0 }
    var treeDeletions: Int { deletions ?? 0 }
}

extension CommitFileChange: TreeDisplayableFile {
    var treePath: String { path }
    var treeFileName: String { fileName }
    var treeFileExtension: String { (path as NSString).pathExtension.lowercased() }
    var treeChangeKind: ChangeKind { kind }
    var treeAdditions: Int { isBinary ? 0 : additions }
    var treeDeletions: Int { isBinary ? 0 : deletions }
}

struct FileTreeFolder<File: TreeDisplayableFile>: Identifiable {
    let id: String
    let displayPath: String
    let fullPath: String
    let fileCount: Int
    let totalAdditions: Int
    let totalDeletions: Int
    let children: [FileTreeNode<File>]

    var allFiles: [File] {
        var result: [File] = []
        result.reserveCapacity(fileCount)
        collectFiles(into: &result)
        return result
    }

    private func collectFiles(into result: inout [File]) {
        for child in children {
            switch child {
            case .folder(let sub):
                sub.collectFiles(into: &result)
            case .file(let file):
                result.append(file)
            }
        }
    }
}

enum FileTreeNode<File: TreeDisplayableFile>: Identifiable {
    case folder(FileTreeFolder<File>)
    case file(File)

    var id: String {
        switch self {
        case .folder(let folder): return folder.id
        case .file(let file): return "file:\(file.id)"
        }
    }
}

enum FlatFileTreeRow<File: TreeDisplayableFile>: Identifiable {
    case folder(depth: Int, folder: FileTreeFolder<File>, isCollapsed: Bool)
    case file(depth: Int, file: File)

    var id: String {
        switch self {
        case .folder(_, let folder, _): return "F:\(folder.fullPath)"
        case .file(_, let file): return "I:\(file.id)"
        }
    }

    var depth: Int {
        switch self {
        case .folder(let d, _, _): return d
        case .file(let d, _): return d
        }
    }
}

/// Pure value-type builder that converts flat file paths into a sorted, single-child-compacted
/// directory tree and flattens it for high-speed virtualized rendering.
enum FileTreeBuilder {
    private final class TrieNode<File: TreeDisplayableFile> {
        let name: String
        let fullPath: String
        var subfolders: [String: TrieNode<File>] = [:]
        var files: [File] = []

        init(name: String, fullPath: String) {
            self.name = name
            self.fullPath = fullPath
        }
    }

    static func buildTree<File: TreeDisplayableFile>(
        from files: [File],
        compactSingleChildFolders: Bool = true
    ) -> [FileTreeNode<File>] {
        guard !files.isEmpty else { return [] }

        let root = TrieNode<File>(name: "", fullPath: "")
        for file in files {
            let components = file.treePath
                .split(separator: "/", omittingEmptySubsequences: true)
                .map(String.init)
            if components.count <= 1 {
                root.files.append(file)
                continue
            }
            var current = root
            var pathSoFar = ""
            for dirName in components.dropLast() {
                pathSoFar = pathSoFar.isEmpty ? dirName : "\(pathSoFar)/\(dirName)"
                if let existing = current.subfolders[dirName] {
                    current = existing
                } else {
                    let next = TrieNode<File>(name: dirName, fullPath: pathSoFar)
                    current.subfolders[dirName] = next
                    current = next
                }
            }
            current.files.append(file)
        }

        return materializeChildren(of: root, compact: compactSingleChildFolders)
    }

    private static func materializeChildren<File: TreeDisplayableFile>(
        of node: TrieNode<File>,
        compact: Bool
    ) -> [FileTreeNode<File>] {
        let sortedSubfolders = node.subfolders.values.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        let sortedFiles = node.files.sorted {
            $0.treeFileName.localizedStandardCompare($1.treeFileName) == .orderedAscending
        }

        var result: [FileTreeNode<File>] = []
        result.reserveCapacity(sortedSubfolders.count + sortedFiles.count)

        for sub in sortedSubfolders {
            let folder = buildFolder(from: sub, compact: compact)
            result.append(.folder(folder))
        }
        for file in sortedFiles {
            result.append(.file(file))
        }
        return result
    }

    private static func buildFolder<File: TreeDisplayableFile>(
        from startNode: TrieNode<File>,
        compact: Bool
    ) -> FileTreeFolder<File> {
        var current = startNode
        var displayParts = [startNode.name]

        if compact {
            while current.files.isEmpty && current.subfolders.count == 1,
                  let onlyChild = current.subfolders.values.first {
                displayParts.append(onlyChild.name)
                current = onlyChild
            }
        }

        let children = materializeChildren(of: current, compact: compact)
        var fileCount = 0
        var totalAdditions = 0
        var totalDeletions = 0

        for child in children {
            switch child {
            case .folder(let f):
                fileCount += f.fileCount
                totalAdditions += f.totalAdditions
                totalDeletions += f.totalDeletions
            case .file(let file):
                fileCount += 1
                totalAdditions += file.treeAdditions
                totalDeletions += file.treeDeletions
            }
        }

        return FileTreeFolder(
            id: "folder:\(current.fullPath)",
            displayPath: displayParts.joined(separator: "/"),
            fullPath: current.fullPath,
            fileCount: fileCount,
            totalAdditions: totalAdditions,
            totalDeletions: totalDeletions,
            children: children
        )
    }

    static func flatten<File: TreeDisplayableFile>(
        _ nodes: [FileTreeNode<File>],
        collapsedPaths: Set<String>,
        forceExpandAll: Bool = false
    ) -> [FlatFileTreeRow<File>] {
        var rows: [FlatFileTreeRow<File>] = []
        appendRows(nodes, depth: 0, collapsedPaths: collapsedPaths, forceExpandAll: forceExpandAll, into: &rows)
        return rows
    }

    private static func appendRows<File: TreeDisplayableFile>(
        _ nodes: [FileTreeNode<File>],
        depth: Int,
        collapsedPaths: Set<String>,
        forceExpandAll: Bool,
        into rows: inout [FlatFileTreeRow<File>]
    ) {
        for node in nodes {
            switch node {
            case .folder(let folder):
                let isCollapsed = !forceExpandAll && collapsedPaths.contains(folder.fullPath)
                rows.append(.folder(depth: depth, folder: folder, isCollapsed: isCollapsed))
                if !isCollapsed {
                    appendRows(folder.children, depth: depth + 1, collapsedPaths: collapsedPaths, forceExpandAll: forceExpandAll, into: &rows)
                }
            case .file(let file):
                rows.append(.file(depth: depth, file: file))
            }
        }
    }

    static func visibleFiles<File: TreeDisplayableFile>(from rows: [FlatFileTreeRow<File>]) -> [File] {
        rows.compactMap { row in
            if case .file(_, let file) = row { return file }
            return nil
        }
    }
}
