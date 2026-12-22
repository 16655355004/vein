import Foundation

enum CommitSubjectLengthStatus: Equatable {
    case optimal   // <= 50
    case caution   // 51...72
    case overflow  // > 72
}

/// 提交说明标题 / 正文双向拆分与合并工具（遵循 Git 50/72 规范，兼容流式 AI 生成与 Amend）。
struct CommitMessageParts: Equatable {
    var subject: String
    var body: String

    static func parse(_ message: String) -> CommitMessageParts {
        let normalized = message.replacingOccurrences(of: "\r\n", with: "\n")
        guard let firstNewline = normalized.firstIndex(of: "\n") else {
            return CommitMessageParts(subject: normalized, body: "")
        }

        let subject = String(normalized[..<firstNewline])
        let afterFirst = normalized[normalized.index(after: firstNewline)...]

        if afterFirst.first == "\n" {
            let body = String(afterFirst.dropFirst())
            return CommitMessageParts(subject: subject, body: body)
        } else {
            return CommitMessageParts(subject: subject, body: String(afterFirst))
        }
    }

    func composed() -> String {
        if body.isEmpty {
            return subject
        }
        if subject.isEmpty {
            return body
        }
        return "\(subject)\n\n\(body)"
    }

    static func subjectLengthStatus(for subject: String) -> CommitSubjectLengthStatus {
        let count = subject.count
        if count > 72 {
            return .overflow
        } else if count > 50 {
            return .caution
        }
        return .optimal
    }
}
