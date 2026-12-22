import SwiftUI

struct FileSemanticIconInfo {
    let symbolName: String
    let tint: Color
}

/// Lightweight extension-to-SF-Symbol mapper for instant file-type recognition
/// with zero third-party assets or icon packs.
enum FileSemanticIcon {
    static func info(forFileName fileName: String, extension ext: String) -> FileSemanticIconInfo {
        let lowerName = fileName.lowercased()
        let lowerExt = ext.lowercased()

        // Special filenames
        switch lowerName {
        case "dockerfile", "containerfile":
            return FileSemanticIconInfo(symbolName: "shippingbox", tint: Color(red: 0.25, green: 0.62, blue: 0.96))
        case "makefile", "cmakelists.txt", "package.swift":
            return FileSemanticIconInfo(symbolName: "hammer", tint: Color(red: 0.92, green: 0.56, blue: 0.24))
        case ".gitignore", ".gitattributes", ".gitmodules":
            return FileSemanticIconInfo(symbolName: "arrow.triangle.branch", tint: Color(red: 0.88, green: 0.44, blue: 0.30))
        case "readme.md", "changelog.md", "license", "license.md":
            return FileSemanticIconInfo(symbolName: "book.closed", tint: Color(red: 0.44, green: 0.72, blue: 0.96))
        default:
            break
        }

        if lowerName.hasSuffix(".lock") || lowerName == "package-lock.json" || lowerName == "package.resolved" {
            return FileSemanticIconInfo(symbolName: "lock.doc", tint: VeinTheme.textMuted)
        }

        switch lowerExt {
        // Apple / Swift
        case "swift":
            return FileSemanticIconInfo(symbolName: "swift", tint: Color(red: 0.95, green: 0.42, blue: 0.25))
        case "m", "mm", "h", "hpp", "c", "cc", "cpp":
            return FileSemanticIconInfo(symbolName: "c.square", tint: Color(red: 0.42, green: 0.64, blue: 0.96))
        case "xcodeproj", "xcworkspace", "plist", "entitlements", "xcconfig":
            return FileSemanticIconInfo(symbolName: "gearshape", tint: Color(red: 0.56, green: 0.66, blue: 0.80))

        // Web / JS / TS
        case "ts", "tsx":
            return FileSemanticIconInfo(symbolName: "chevron.left.forwardslash.chevron.right", tint: Color(red: 0.28, green: 0.58, blue: 0.96))
        case "js", "jsx", "mjs", "cjs":
            return FileSemanticIconInfo(symbolName: "chevron.left.forwardslash.chevron.right", tint: Color(red: 0.94, green: 0.78, blue: 0.28))
        case "html", "htm", "xml", "svg":
            return FileSemanticIconInfo(symbolName: "globe", tint: Color(red: 0.92, green: 0.48, blue: 0.26))
        case "css", "scss", "sass", "less":
            return FileSemanticIconInfo(symbolName: "paintbrush", tint: Color(red: 0.54, green: 0.52, blue: 0.96))

        // Backend / Systems
        case "rs":
            return FileSemanticIconInfo(symbolName: "gearshape.2", tint: Color(red: 0.88, green: 0.48, blue: 0.30))
        case "go":
            return FileSemanticIconInfo(symbolName: "bolt.horizontal", tint: Color(red: 0.24, green: 0.74, blue: 0.86))
        case "py", "pyi":
            return FileSemanticIconInfo(symbolName: "terminal", tint: Color(red: 0.36, green: 0.66, blue: 0.90))
        case "cs", "java", "kt", "kts", "scala", "rb", "php":
            return FileSemanticIconInfo(symbolName: "curlybraces", tint: Color(red: 0.66, green: 0.52, blue: 0.94))
        case "sh", "zsh", "bash", "fish":
            return FileSemanticIconInfo(symbolName: "terminal", tint: Color(red: 0.40, green: 0.78, blue: 0.48))
        case "sql":
            return FileSemanticIconInfo(symbolName: "cylinder", tint: Color(red: 0.36, green: 0.72, blue: 0.82))

        // Data & Config
        case "json", "jsonc", "jsonl":
            return FileSemanticIconInfo(symbolName: "curlybraces.square", tint: Color(red: 0.90, green: 0.72, blue: 0.30))
        case "yaml", "yml", "toml", "ini", "conf", "env":
            return FileSemanticIconInfo(symbolName: "slider.horizontal.3", tint: Color(red: 0.76, green: 0.56, blue: 0.88))
        case "csv", "tsv":
            return FileSemanticIconInfo(symbolName: "tablecells", tint: Color(red: 0.40, green: 0.76, blue: 0.52))

        // Docs
        case "md", "markdown", "mdx", "rst":
            return FileSemanticIconInfo(symbolName: "doc.richtext", tint: Color(red: 0.44, green: 0.72, blue: 0.96))
        case "txt", "log":
            return FileSemanticIconInfo(symbolName: "doc.text", tint: VeinTheme.textSecondary)
        case "pdf":
            return FileSemanticIconInfo(symbolName: "doc.fill", tint: Color(red: 0.90, green: 0.38, blue: 0.36))

        // Media & Archives
        case "png", "jpg", "jpeg", "gif", "webp", "heic", "icns", "ico", "bmp", "tiff":
            return FileSemanticIconInfo(symbolName: "photo", tint: Color(red: 0.78, green: 0.48, blue: 0.92))
        case "mp4", "mov", "webm", "avi", "mkv":
            return FileSemanticIconInfo(symbolName: "film", tint: Color(red: 0.88, green: 0.44, blue: 0.62))
        case "mp3", "wav", "aac", "m4a", "flac":
            return FileSemanticIconInfo(symbolName: "waveform", tint: Color(red: 0.88, green: 0.56, blue: 0.32))
        case "zip", "tar", "gz", "tgz", "dmg", "pkg", "7z", "rar":
            return FileSemanticIconInfo(symbolName: "doc.zipper", tint: VeinTheme.textMuted)

        default:
            return FileSemanticIconInfo(symbolName: "doc", tint: VeinTheme.textMuted)
        }
    }
}
