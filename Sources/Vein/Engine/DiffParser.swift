import Foundation

/// High-speed unified diff parser with:
/// - Zero-regex hunk header parsing
/// - Intra-line changed-span computation for paired deletion/addition blocks
/// - Surgical Hunk-level and Line-level unified patch generation for `git apply --cached`
enum DiffParser {
    private static let maxLinesBeforeTruncation = 8_000

    static func parse(rawDiff: String, path: String, oldPath: String?, isStaged: Bool) -> DiffFile {
        let ext = (path as NSString).pathExtension.lowercased()
        if rawDiff.isEmpty {
            return .empty(path: path, isStaged: isStaged)
        }

        let allLines = rawDiff.split(separator: "\n", omittingEmptySubsequences: false)
        if allLines.count > maxLinesBeforeTruncation {
            return DiffFile(
                path: path,
                oldPath: oldPath,
                isStaged: isStaged,
                isBinary: false,
                isTooLarge: true,
                totalAdditions: 0,
                totalDeletions: 0,
                headerLines: [],
                hunks: [],
                fileExtension: ext
            )
        }

        var headerLines: [String] = []
        var hunks: [DiffHunk] = []
        var isBinary = false

        var currentHunkHeader: String?
        var currentHunkContext = ""
        var currentOldStart = 0
        var currentOldCount = 0
        var currentNewStart = 0
        var currentNewCount = 0
        var currentOldLine = 0
        var currentNewLine = 0
        var currentLines: [DiffLine] = []

        var globalLineId = 0
        var totalAdditions = 0
        var totalDeletions = 0

        func flushHunk() {
            guard let header = currentHunkHeader else { return }
            computeIntraLineDiffs(for: &currentLines)
            let hunk = DiffHunk(
                id: hunks.count,
                header: header,
                contextHeading: currentHunkContext,
                oldStart: currentOldStart,
                oldCount: currentOldCount,
                newStart: currentNewStart,
                newCount: currentNewCount,
                lines: currentLines
            )
            hunks.append(hunk)
            currentHunkHeader = nil
            currentLines.removeAll(keepingCapacity: true)
        }

        var inHunks = false

        for (idx, subLine) in allLines.enumerated() {
            // Skip trailing empty element caused by final newline
            if idx == allLines.count - 1 && subLine.isEmpty { continue }
            let line = String(subLine)

            if line.hasPrefix("@@ ") {
                flushHunk()
                inHunks = true
                if let parsed = parseHunkHeader(line) {
                    currentHunkHeader = line
                    currentOldStart = parsed.oldStart
                    currentOldCount = parsed.oldCount
                    currentNewStart = parsed.newStart
                    currentNewCount = parsed.newCount
                    currentHunkContext = parsed.context
                    currentOldLine = parsed.oldStart
                    currentNewLine = parsed.newStart
                }
                continue
            }

            if !inHunks {
                if line.hasPrefix("Binary files ") || line == "GIT binary patch" {
                    isBinary = true
                }
                headerLines.append(line)
                continue
            }

            guard currentHunkHeader != nil else { continue }
            let firstChar = line.first

            if firstChar == "+" {
                let text = String(line.dropFirst())
                currentLines.append(DiffLine(
                    id: globalLineId,
                    kind: .addition,
                    oldLineNumber: nil,
                    newLineNumber: currentNewLine,
                    text: text,
                    rawLine: line,
                    hunkIndex: hunks.count,
                    lineIndexInHunk: currentLines.count
                ))
                globalLineId += 1
                currentNewLine += 1
                totalAdditions += 1
            } else if firstChar == "-" {
                let text = String(line.dropFirst())
                currentLines.append(DiffLine(
                    id: globalLineId,
                    kind: .deletion,
                    oldLineNumber: currentOldLine,
                    newLineNumber: nil,
                    text: text,
                    rawLine: line,
                    hunkIndex: hunks.count,
                    lineIndexInHunk: currentLines.count
                ))
                globalLineId += 1
                currentOldLine += 1
                totalDeletions += 1
            } else if firstChar == "\\" {
                currentLines.append(DiffLine(
                    id: globalLineId,
                    kind: .noNewline,
                    oldLineNumber: nil,
                    newLineNumber: nil,
                    text: line,
                    rawLine: line,
                    hunkIndex: hunks.count,
                    lineIndexInHunk: currentLines.count
                ))
                globalLineId += 1
            } else {
                let text = line.isEmpty ? "" : String(line.dropFirst())
                currentLines.append(DiffLine(
                    id: globalLineId,
                    kind: .context,
                    oldLineNumber: currentOldLine,
                    newLineNumber: currentNewLine,
                    text: text,
                    rawLine: line.isEmpty ? " " : line,
                    hunkIndex: hunks.count,
                    lineIndexInHunk: currentLines.count
                ))
                globalLineId += 1
                currentOldLine += 1
                currentNewLine += 1
            }
        }

        flushHunk()

        return DiffFile(
            path: path,
            oldPath: oldPath,
            isStaged: isStaged,
            isBinary: isBinary,
            isTooLarge: false,
            totalAdditions: totalAdditions,
            totalDeletions: totalDeletions,
            headerLines: headerLines,
            hunks: hunks,
            fileExtension: ext
        )
    }

    static func makeUntrackedFileDiff(path: String, content: String) -> DiffFile {
        let ext = (path as NSString).pathExtension.lowercased()
        let rawLines = content.split(separator: "\n", omittingEmptySubsequences: false)
        let count = rawLines.last?.isEmpty == true ? max(0, rawLines.count - 1) : rawLines.count

        if count > maxLinesBeforeTruncation {
            return DiffFile(
                path: path,
                oldPath: nil,
                isStaged: false,
                isBinary: false,
                isTooLarge: true,
                totalAdditions: count,
                totalDeletions: 0,
                headerLines: [],
                hunks: [],
                fileExtension: ext
            )
        }

        var lines: [DiffLine] = []
        lines.reserveCapacity(count)
        for i in 0..<count {
            let txt = String(rawLines[i])
            lines.append(DiffLine(
                id: i,
                kind: .addition,
                oldLineNumber: nil,
                newLineNumber: i + 1,
                text: txt,
                rawLine: "+" + txt,
                hunkIndex: 0,
                lineIndexInHunk: i
            ))
        }

        let hunk = DiffHunk(
            id: 0,
            header: "@@ -0,0 +1,\(count) @@",
            contextHeading: "新增未跟踪文件",
            oldStart: 0,
            oldCount: 0,
            newStart: 1,
            newCount: count,
            lines: lines
        )

        return DiffFile(
            path: path,
            oldPath: nil,
            isStaged: false,
            isBinary: false,
            isTooLarge: false,
            totalAdditions: count,
            totalDeletions: 0,
            headerLines: ["--- /dev/null", "+++ b/\(path)"],
            hunks: lines.isEmpty ? [] : [hunk],
            fileExtension: ext
        )
    }

    // MARK: - Zero-Regex Hunk Header Parser

    private struct ParsedHunkHeader {
        let oldStart: Int
        let oldCount: Int
        let newStart: Int
        let newCount: Int
        let context: String
    }

    private static func parseHunkHeader(_ line: String) -> ParsedHunkHeader? {
        // Format: @@ -oldStart[,oldCount] +newStart[,newCount] @@[ context]
        guard line.hasPrefix("@@ ") else { return nil }
        let afterOpen = line.dropFirst(3)
        guard let closeRange = afterOpen.range(of: " @@") else { return nil }

        let rangeSpec = afterOpen[..<closeRange.lowerBound]
        let context = String(afterOpen[closeRange.upperBound...]).trimmingCharacters(in: .whitespaces)

        let parts = rangeSpec.split(separator: " ")
        guard parts.count >= 2 else { return nil }

        let oldSpec = parts[0].dropFirst() // drop '-'
        let newSpec = parts[1].dropFirst() // drop '+'

        let (oldStart, oldCount) = parseRangePair(oldSpec)
        let (newStart, newCount) = parseRangePair(newSpec)

        return ParsedHunkHeader(
            oldStart: oldStart,
            oldCount: oldCount,
            newStart: newStart,
            newCount: newCount,
            context: context
        )
    }

    private static func parseRangePair(_ spec: Substring) -> (Int, Int) {
        if let comma = spec.firstIndex(of: ",") {
            let start = Int(spec[..<comma]) ?? 0
            let count = Int(spec[spec.index(after: comma)...]) ?? 0
            return (start, count)
        } else {
            let start = Int(spec) ?? 0
            return (start, 1)
        }
    }

    // MARK: - Fast Intra-Line Word Highlighting

    /// Pairs consecutive deletion & addition runs inside a hunk and computes exact changed UTF-16 ranges
    /// using fast prefix/suffix trimming (O(L) per line, handles huge files effortlessly).
    private static func computeIntraLineDiffs(for lines: inout [DiffLine]) {
        var i = 0
        while i < lines.count {
            if lines[i].kind != .deletion {
                i += 1
                continue
            }
            let delStart = i
            while i < lines.count && lines[i].kind == .deletion { i += 1 }
            let delEnd = i

            let addStart = i
            while i < lines.count && lines[i].kind == .addition { i += 1 }
            let addEnd = i

            let delCount = delEnd - delStart
            let addCount = addEnd - addStart
            let pairCount = min(delCount, addCount)
            guard pairCount > 0 && pairCount <= 32 else { continue }

            for p in 0..<pairCount {
                let dIdx = delStart + p
                let aIdx = addStart + p
                let (dRange, aRange) = diffPairUTF16(lines[dIdx].text, lines[aIdx].text)
                if let dRange { lines[dIdx].intraLineRanges = [dRange] }
                if let aRange { lines[aIdx].intraLineRanges = [aRange] }
            }
        }
    }

    private static func diffPairUTF16(_ oldStr: String, _ newStr: String) -> (IntraLineRange?, IntraLineRange?) {
        let oldU = Array(oldStr.utf16)
        let newU = Array(newStr.utf16)
        guard !oldU.isEmpty && !newU.isEmpty else { return (nil, nil) }
        guard oldU.count <= 1024 && newU.count <= 1024 else { return (nil, nil) }

        var prefix = 0
        let minLen = min(oldU.count, newU.count)
        while prefix < minLen && oldU[prefix] == newU[prefix] {
            prefix += 1
        }

        var suffix = 0
        while suffix < (minLen - prefix) &&
              oldU[oldU.count - 1 - suffix] == newU[newU.count - 1 - suffix] {
            suffix += 1
        }

        // If the entire line changed with almost no common prefix/suffix, skip noisy full-line highlight
        let commonLen = prefix + suffix
        if commonLen < 2 {
            return (nil, nil)
        }

        let oldDiffLen = oldU.count - prefix - suffix
        let newDiffLen = newU.count - prefix - suffix

        let dRange = oldDiffLen > 0 ? IntraLineRange(start: prefix, length: oldDiffLen) : nil
        let aRange = newDiffLen > 0 ? IntraLineRange(start: prefix, length: newDiffLen) : nil
        return (dRange, aRange)
    }

    // MARK: - Surgical Patch Builders (Hunk-level & Line-level)

    /// Builds a valid unified patch for a single hunk.
    static func buildHunkPatch(file: DiffFile, hunk: DiffHunk) -> String {
        var out: [String] = patchFileHeaders(for: file)
        out.append(hunk.header)
        for line in hunk.lines {
            out.append(line.rawLine)
        }
        return out.joined(separator: "\n") + "\n"
    }

    /// Builds a valid unified patch applying ONLY the selected line IDs inside a hunk.
    /// - When `reverse == false` (staging from working tree):
    ///   - Selected `+` lines are kept as `+`
    ///   - Unselected `+` lines are dropped
    ///   - Selected `-` lines are kept as `-`
    ///   - Unselected `-` lines become context (` `)
    /// - When `reverse == true` (unstaging from index or discarding from working tree):
    ///   - Selected `-` lines are kept as `-` (reversed to `+` by git apply -R)
    ///   - Unselected `-` lines are dropped
    ///   - Selected `+` lines are kept as `+` (reversed to `-` by git apply -R)
    ///   - Unselected `+` lines become context (` `)
    static func buildLineSelectionPatch(
        file: DiffFile,
        hunk: DiffHunk,
        selectedLineIDs: Set<Int>,
        reverse: Bool
    ) -> String? {
        var patchLines: [String] = []
        var oldCount = 0
        var newCount = 0
        var hasEffectiveChange = false
        var lastLineEmitted = false

        for line in hunk.lines {
            let isSelected = selectedLineIDs.contains(line.id)
            switch line.kind {
            case .context:
                patchLines.append(" " + line.text)
                oldCount += 1
                newCount += 1
                lastLineEmitted = true

            case .addition:
                if !reverse {
                    if isSelected {
                        patchLines.append("+" + line.text)
                        newCount += 1
                        hasEffectiveChange = true
                        lastLineEmitted = true
                    } else {
                        // unselected addition omitted when staging forward
                        lastLineEmitted = false
                    }
                } else {
                    if isSelected {
                        patchLines.append("+" + line.text)
                        newCount += 1
                        hasEffectiveChange = true
                        lastLineEmitted = true
                    } else {
                        patchLines.append(" " + line.text)
                        oldCount += 1
                        newCount += 1
                        lastLineEmitted = true
                    }
                }

            case .deletion:
                if !reverse {
                    if isSelected {
                        patchLines.append("-" + line.text)
                        oldCount += 1
                        hasEffectiveChange = true
                        lastLineEmitted = true
                    } else {
                        patchLines.append(" " + line.text)
                        oldCount += 1
                        newCount += 1
                        lastLineEmitted = true
                    }
                } else {
                    if isSelected {
                        patchLines.append("-" + line.text)
                        oldCount += 1
                        hasEffectiveChange = true
                        lastLineEmitted = true
                    } else {
                        // unselected deletion omitted when applying in reverse
                        lastLineEmitted = false
                    }
                }

            case .noNewline:
                // P2-2: 仅当紧邻的前一行被保留到补丁中时才附带 `\ No newline at end of file`
                if lastLineEmitted {
                    patchLines.append(line.rawLine)
                }
            }
        }

        guard hasEffectiveChange else { return nil }

        let hunkHeader = "@@ -\(hunk.oldStart),\(oldCount) +\(hunk.newStart),\(newCount) @@"
        var out = patchFileHeaders(for: file)
        out.append(hunkHeader)
        out.append(contentsOf: patchLines)
        return out.joined(separator: "\n") + "\n"
    }

    private static func patchFileHeaders(for file: DiffFile) -> [String] {
        var headers: [String] = []
        for h in file.headerLines {
            if h.hasPrefix("diff --git ") || h.hasPrefix("--- ") || h.hasPrefix("+++ ") ||
               h.hasPrefix("new file mode") || h.hasPrefix("deleted file mode") ||
               h.hasPrefix("old mode") || h.hasPrefix("new mode") ||
               h.hasPrefix("rename from") || h.hasPrefix("rename to") {
                headers.append(h)
            }
        }
        if !headers.contains(where: { $0.hasPrefix("--- ") }) {
            headers.append("--- a/\(file.oldPath ?? file.path)")
        }
        if !headers.contains(where: { $0.hasPrefix("+++ ") }) {
            headers.append("+++ b/\(file.path)")
        }
        return headers
    }
}
