import Foundation

/// 零依赖 Git 合并冲突解析与块级解决引擎（支持标准两路标记与 diff3 三路标记）。
enum ConflictParser {
    static func parse(content: String, path: String) -> ConflictDocument {
        let lineEnding = content.contains("\r\n") ? "\r\n" : "\n"
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n")
        let trailingNewline = normalized.hasSuffix("\n")

        var rawLines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if trailingNewline && !rawLines.isEmpty {
            rawLines.removeLast()
        }

        var segments: [ConflictDocument.Segment] = []
        var normalBuffer: [String] = []
        var conflictID = 0
        var i = 0

        func flushNormal() {
            if !normalBuffer.isEmpty {
                segments.append(.normal(normalBuffer))
                normalBuffer.removeAll(keepingCapacity: true)
            }
        }

        while i < rawLines.count {
            let line = rawLines[i]
            if line.hasPrefix("<<<<<<<") {
                let startLine = i + 1
                let oursLabel = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces)
                var ours: [String] = []
                var base: [String]? = nil
                var theirs: [String] = []
                var theirsLabel = ""

                enum State { case ours, base, theirs }
                var state: State = .ours
                var j = i + 1
                var closed = false

                while j < rawLines.count {
                    let cur = rawLines[j]
                    if state == .ours && cur.hasPrefix("|||||||") {
                        state = .base
                        base = []
                    } else if (state == .ours || state == .base) && cur.hasPrefix("=======") {
                        state = .theirs
                    } else if state == .theirs && cur.hasPrefix(">>>>>>>") {
                        theirsLabel = String(cur.dropFirst(7)).trimmingCharacters(in: .whitespaces)
                        closed = true
                        j += 1
                        break
                    } else {
                        switch state {
                        case .ours: ours.append(cur)
                        case .base: base?.append(cur)
                        case .theirs: theirs.append(cur)
                        }
                    }
                    j += 1
                }

                if closed {
                    flushNormal()
                    segments.append(.conflict(ConflictBlock(
                        id: conflictID,
                        startLine: startLine,
                        oursLabel: oursLabel.isEmpty ? "当前更改 (HEAD)" : oursLabel,
                        theirsLabel: theirsLabel.isEmpty ? "传入更改" : theirsLabel,
                        oursLines: ours,
                        baseLines: base,
                        theirsLines: theirs
                    )))
                    conflictID += 1
                    i = j
                    continue
                }
            }

            normalBuffer.append(line)
            i += 1
        }

        flushNormal()
        return ConflictDocument(
            path: path,
            lineEnding: lineEnding,
            trailingNewline: trailingNewline,
            segments: segments
        )
    }

    /// 将当前 ConflictDocument 完整还原为文本（用于解决前压入撤销栈）。
    static func serialize(_ document: ConflictDocument) -> String {
        var outputLines: [String] = []
        for segment in document.segments {
            switch segment {
            case .normal(let lines):
                outputLines.append(contentsOf: lines)
            case .conflict(let block):
                outputLines.append(contentsOf: reconstructConflictLines(for: block))
            }
        }
        return joinLines(outputLines, lineEnding: document.lineEnding, trailingNewline: document.trailingNewline)
    }

    /// 解决单个冲突块，返回更新后的完整文件内容。
    static func resolve(
        document: ConflictDocument,
        blockID: Int,
        choice: ConflictResolutionChoice
    ) -> String {
        var outputLines: [String] = []
        for segment in document.segments {
            switch segment {
            case .normal(let lines):
                outputLines.append(contentsOf: lines)
            case .conflict(let block):
                if block.id == blockID {
                    outputLines.append(contentsOf: resolvedLines(for: block, choice: choice))
                } else {
                    outputLines.append(contentsOf: reconstructConflictLines(for: block))
                }
            }
        }
        return joinLines(outputLines, lineEnding: document.lineEnding, trailingNewline: document.trailingNewline)
    }

    /// 一次性解决文件中所有冲突块。
    static func resolveAll(
        document: ConflictDocument,
        choice: ConflictResolutionChoice
    ) -> String {
        var outputLines: [String] = []
        for segment in document.segments {
            switch segment {
            case .normal(let lines):
                outputLines.append(contentsOf: lines)
            case .conflict(let block):
                outputLines.append(contentsOf: resolvedLines(for: block, choice: choice))
            }
        }
        return joinLines(outputLines, lineEnding: document.lineEnding, trailingNewline: document.trailingNewline)
    }

    private static func resolvedLines(for block: ConflictBlock, choice: ConflictResolutionChoice) -> [String] {
        switch choice {
        case .ours:
            return block.oursLines
        case .theirs:
            return block.theirsLines
        case .both:
            return block.oursLines + block.theirsLines
        }
    }

    private static func reconstructConflictLines(for block: ConflictBlock) -> [String] {
        var lines: [String] = []
        lines.append("<<<<<<< \(block.oursLabel)")
        lines.append(contentsOf: block.oursLines)
        if let base = block.baseLines {
            lines.append("||||||| base")
            lines.append(contentsOf: base)
        }
        lines.append("=======")
        lines.append(contentsOf: block.theirsLines)
        lines.append(">>>>>>> \(block.theirsLabel)")
        return lines
    }

    private static func joinLines(_ lines: [String], lineEnding: String, trailingNewline: Bool) -> String {
        if lines.isEmpty { return "" }
        let body = lines.joined(separator: lineEnding)
        return trailingNewline ? body + lineEnding : body
    }
}
