import AppKit

/// Zero-dependency, single-pass, regex-free syntax highlighter.
/// Scans a single line in microseconds — safe to run lazily for visible rows in a 120Hz NSTableView.
enum SyntaxHighlighter {
    enum Language {
        case swift
        case jsTs
        case python
        case rust
        case go
        case cLike
        case json
        case yaml
        case shell
        case htmlXml
        case css
        case markdown
        case plain

        static func detect(extension ext: String) -> Language {
            switch ext.lowercased() {
            case "swift": return .swift
            case "js", "jsx", "ts", "tsx", "mjs", "cjs", "vue", "svelte": return .jsTs
            case "py", "pyi": return .python
            case "rs": return .rust
            case "go": return .go
            case "c", "h", "cpp", "cc", "cxx", "hpp", "m", "mm", "java", "kt", "cs": return .cLike
            case "json", "jsonc": return .json
            case "yml", "yaml", "toml": return .yaml
            case "sh", "bash", "zsh", "fish": return .shell
            case "html", "htm", "xml", "plist", "svg": return .htmlXml
            case "css", "scss", "less": return .css
            case "md", "markdown": return .markdown
            default: return .plain
            }
        }
    }

    struct Palette {
        let base: NSColor
        let keyword: NSColor
        let type: NSColor
        let string: NSColor
        let number: NSColor
        let comment: NSColor
        let property: NSColor

        static func forAppearance(isDark: Bool) -> Palette {
            if isDark {
                return Palette(
                    base: NSColor(srgbRed: 0.88, green: 0.89, blue: 0.92, alpha: 1),
                    keyword: NSColor(srgbRed: 0.78, green: 0.56, blue: 0.94, alpha: 1),   // Soft violet
                    type: NSColor(srgbRed: 0.48, green: 0.78, blue: 0.96, alpha: 1),      // Crisp sky
                    string: NSColor(srgbRed: 0.62, green: 0.85, blue: 0.66, alpha: 1),    // Muted sage
                    number: NSColor(srgbRed: 0.93, green: 0.72, blue: 0.50, alpha: 1),    // Warm amber
                    comment: NSColor(srgbRed: 0.48, green: 0.51, blue: 0.57, alpha: 1),   // Slate gray
                    property: NSColor(srgbRed: 0.56, green: 0.83, blue: 0.82, alpha: 1)   // Subtle teal
                )
            } else {
                return Palette(
                    base: NSColor(srgbRed: 0.14, green: 0.15, blue: 0.18, alpha: 1),
                    keyword: NSColor(srgbRed: 0.54, green: 0.21, blue: 0.72, alpha: 1),
                    type: NSColor(srgbRed: 0.08, green: 0.42, blue: 0.68, alpha: 1),
                    string: NSColor(srgbRed: 0.14, green: 0.49, blue: 0.24, alpha: 1),
                    number: NSColor(srgbRed: 0.72, green: 0.36, blue: 0.05, alpha: 1),
                    comment: NSColor(srgbRed: 0.46, green: 0.49, blue: 0.54, alpha: 1),
                    property: NSColor(srgbRed: 0.09, green: 0.47, blue: 0.46, alpha: 1)
                )
            }
        }
    }

    static func highlight(
        line: String,
        language: Language,
        font: NSFont,
        isDark: Bool
    ) -> NSMutableAttributedString {
        let palette = Palette.forAppearance(isDark: isDark)
        let attr = NSMutableAttributedString(
            string: line,
            attributes: [
                .font: font,
                .foregroundColor: palette.base
            ]
        )

        guard language != .plain && !line.isEmpty && line.utf16.count <= 1200 else {
            return attr
        }

        let utf16 = Array(line.utf16)
        let n = utf16.count

        if language == .markdown {
            highlightMarkdown(attr, utf16: utf16, palette: palette)
            return attr
        }

        let keywords = keywordSet(for: language)
        let hashComment = (language == .python || language == .shell || language == .yaml)
        let slashComment = (language == .swift || language == .jsTs || language == .rust ||
                            language == .go || language == .cLike || language == .css || language == .json)

        var i = 0
        while i < n {
            let c = utf16[i]

            // Line comments
            if slashComment && c == 47 /* '/' */ && i + 1 < n && utf16[i + 1] == 47 {
                attr.addAttribute(.foregroundColor, value: palette.comment, range: NSRange(location: i, length: n - i))
                break
            }
            if hashComment && c == 35 /* '#' */ {
                attr.addAttribute(.foregroundColor, value: palette.comment, range: NSRange(location: i, length: n - i))
                break
            }
            // Block comment on same line
            if slashComment && c == 47 && i + 1 < n && utf16[i + 1] == 42 /* '*' */ {
                let start = i
                i += 2
                while i + 1 < n && !(utf16[i] == 42 && utf16[i + 1] == 47) { i += 1 }
                i = min(n, i + 2)
                attr.addAttribute(.foregroundColor, value: palette.comment, range: NSRange(location: start, length: i - start))
                continue
            }

            // Strings ("...", '...', `...`)
            if c == 34 || c == 39 || (c == 96 && (language == .jsTs || language == .go || language == .shell)) {
                let quote = c
                let start = i
                i += 1
                while i < n {
                    if utf16[i] == 92 /* '\\' */ {
                        i += 2
                        continue
                    }
                    if utf16[i] == quote {
                        i += 1
                        break
                    }
                    i += 1
                }
                let len = min(n, i) - start
                if language == .json {
                    // Check if followed by ':' -> JSON key
                    var j = i
                    while j < n && (utf16[j] == 32 || utf16[j] == 9) { j += 1 }
                    let color = (j < n && utf16[j] == 58 /* ':' */) ? palette.property : palette.string
                    attr.addAttribute(.foregroundColor, value: color, range: NSRange(location: start, length: len))
                } else {
                    attr.addAttribute(.foregroundColor, value: palette.string, range: NSRange(location: start, length: len))
                }
                continue
            }

            // Swift / Python / TS attributes (@MainActor, @objc, etc.)
            if c == 64 /* '@' */ && i + 1 < n && isIdentStart(utf16[i + 1]) {
                let start = i
                i += 1
                while i < n && isIdentPart(utf16[i]) { i += 1 }
                attr.addAttribute(.foregroundColor, value: palette.keyword, range: NSRange(location: start, length: i - start))
                continue
            }

            // Numbers
            if isDigit(c) && (i == 0 || !isIdentPart(utf16[i - 1])) {
                let start = i
                i += 1
                while i < n && (isDigit(utf16[i]) || utf16[i] == 46 || utf16[i] == 95 ||
                                utf16[i] == 120 || utf16[i] == 88 ||
                                (utf16[i] >= 97 && utf16[i] <= 102) || (utf16[i] >= 65 && utf16[i] <= 70)) {
                    i += 1
                }
                attr.addAttribute(.foregroundColor, value: palette.number, range: NSRange(location: start, length: i - start))
                continue
            }

            // Identifiers / Keywords / Types
            if isIdentStart(c) {
                let start = i
                i += 1
                while i < n && isIdentPart(utf16[i]) { i += 1 }
                let len = i - start
                let word = String(utf16CodeUnits: Array(utf16[start..<i]), count: len)

                if keywords.contains(word) {
                    attr.addAttribute(.foregroundColor, value: palette.keyword, range: NSRange(location: start, length: len))
                } else if language == .yaml && i < n && utf16[i] == 58 {
                    attr.addAttribute(.foregroundColor, value: palette.property, range: NSRange(location: start, length: len))
                } else if len > 1 && c >= 65 && c <= 90 {
                    // UpperCamelCase -> likely a Type
                    attr.addAttribute(.foregroundColor, value: palette.type, range: NSRange(location: start, length: len))
                } else if start > 0 && utf16[start - 1] == 46 /* '.' */ {
                    attr.addAttribute(.foregroundColor, value: palette.property, range: NSRange(location: start, length: len))
                }
                continue
            }

            // HTML/XML tag names
            if language == .htmlXml && c == 60 /* '<' */ {
                var j = i + 1
                if j < n && utf16[j] == 47 { j += 1 }
                let tagStart = j
                while j < n && (isIdentPart(utf16[j]) || utf16[j] == 45) { j += 1 }
                if j > tagStart {
                    attr.addAttribute(.foregroundColor, value: palette.type, range: NSRange(location: tagStart, length: j - tagStart))
                }
                i = max(i + 1, j)
                continue
            }

            i += 1
        }

        return attr
    }

    private static func highlightMarkdown(_ attr: NSMutableAttributedString, utf16: [UInt16], palette: Palette) {
        let n = utf16.count
        var i = 0
        while i < n && utf16[i] == 32 { i += 1 }
        if i < n && utf16[i] == 35 /* '#' */ {
            attr.addAttribute(.foregroundColor, value: palette.type, range: NSRange(location: 0, length: n))
        } else if i + 2 < n && utf16[i] == 96 && utf16[i + 1] == 96 && utf16[i + 2] == 96 {
            attr.addAttribute(.foregroundColor, value: palette.comment, range: NSRange(location: 0, length: n))
        }
    }

    @inline(__always) private static func isDigit(_ c: UInt16) -> Bool {
        c >= 48 && c <= 57
    }

    @inline(__always) private static func isIdentStart(_ c: UInt16) -> Bool {
        (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95
    }

    @inline(__always) private static func isIdentPart(_ c: UInt16) -> Bool {
        isIdentStart(c) || isDigit(c)
    }

    private static func keywordSet(for language: Language) -> Set<String> {
        switch language {
        case .swift:
            return ["import", "struct", "class", "enum", "actor", "protocol", "extension", "func", "var", "let",
                    "if", "else", "guard", "switch", "case", "default", "for", "while", "repeat", "in", "return",
                    "throw", "throws", "try", "catch", "async", "await", "private", "fileprivate", "internal",
                    "public", "open", "static", "final", "override", "mutating", "init", "deinit", "self", "Self",
                    "super", "true", "false", "nil", "some", "any", "where", "typealias", "weak", "unowned", "defer"]
        case .jsTs:
            return ["import", "export", "from", "default", "const", "let", "var", "function", "return", "if",
                    "else", "switch", "case", "for", "while", "of", "in", "try", "catch", "finally", "throw",
                    "async", "await", "class", "extends", "implements", "interface", "type", "enum", "new",
                    "this", "super", "true", "false", "null", "undefined", "typeof", "as", "readonly", "public", "private"]
        case .python:
            return ["import", "from", "as", "def", "class", "return", "if", "elif", "else", "for", "while", "in",
                    "try", "except", "finally", "with", "yield", "lambda", "async", "await", "pass", "break",
                    "continue", "raise", "True", "False", "None", "and", "or", "not", "is", "self"]
        case .rust:
            return ["use", "mod", "pub", "fn", "struct", "enum", "trait", "impl", "for", "in", "while", "loop",
                    "if", "else", "match", "let", "mut", "const", "static", "return", "async", "await", "move",
                    "where", "type", "self", "Self", "true", "false", "unsafe", "crate", "super"]
        case .go:
            return ["package", "import", "func", "type", "struct", "interface", "var", "const", "if", "else",
                    "for", "range", "switch", "case", "default", "return", "go", "defer", "chan", "select",
                    "map", "true", "false", "nil", "break", "continue"]
        case .cLike:
            return ["include", "define", "if", "else", "for", "while", "do", "switch", "case", "default", "return",
                    "struct", "class", "enum", "union", "typedef", "const", "static", "extern", "inline", "void",
                    "int", "long", "float", "double", "bool", "char", "auto", "public", "private", "protected",
                    "virtual", "override", "namespace", "using", "template", "true", "false", "nullptr", "NULL", "nil"]
        case .shell:
            return ["if", "then", "else", "elif", "fi", "for", "in", "do", "done", "while", "case", "esac",
                    "function", "export", "local", "return", "exit", "echo", "set", "true", "false"]
        case .json:
            return ["true", "false", "null"]
        case .yaml:
            return ["true", "false", "null", "yes", "no"]
        default:
            return []
        }
    }
}
