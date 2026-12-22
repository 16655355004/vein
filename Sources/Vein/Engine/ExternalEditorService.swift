import Foundation
import AppKit

/// 已安装的外部代码编辑器 / IDE 描述（零第三方依赖，基于 macOS LaunchServices 自动探测）。
struct ExternalEditor: Identifiable, Hashable, Sendable {
    let id: String          // macOS Bundle Identifier
    let name: String
    let symbolName: String
    let appURL: URL
}

enum ExternalEditorService {
    struct Descriptor: Sendable {
        let bundleID: String
        let name: String
        let symbolName: String
    }

    /// 常见 macOS 开发编辑器探测列表（按常见优先级排序）。
    static let knownDescriptors: [Descriptor] = [
        Descriptor(bundleID: "com.todesktop.230313mzl4w4u92", name: "Cursor", symbolName: "chevron.left.forwardslash.chevron.right"),
        Descriptor(bundleID: "com.microsoft.VSCode", name: "VS Code", symbolName: "chevron.left.forwardslash.chevron.right"),
        Descriptor(bundleID: "com.microsoft.VSCodeInsiders", name: "VS Code Insiders", symbolName: "chevron.left.forwardslash.chevron.right"),
        Descriptor(bundleID: "com.apple.dt.Xcode", name: "Xcode", symbolName: "hammer"),
        Descriptor(bundleID: "dev.zed.Zed", name: "Zed", symbolName: "bolt.horizontal"),
        Descriptor(bundleID: "com.exafunction.windsurf", name: "Windsurf", symbolName: "wind"),
        Descriptor(bundleID: "com.google.antigravity", name: "Antigravity", symbolName: "sparkles"),
        Descriptor(bundleID: "com.jetbrains.intellij", name: "IntelliJ IDEA", symbolName: "cube"),
        Descriptor(bundleID: "com.jetbrains.intellij.ce", name: "IntelliJ IDEA CE", symbolName: "cube"),
        Descriptor(bundleID: "com.jetbrains.rider", name: "Rider", symbolName: "cube"),
        Descriptor(bundleID: "com.jetbrains.WebStorm", name: "WebStorm", symbolName: "cube"),
        Descriptor(bundleID: "com.sublimetext.4", name: "Sublime Text", symbolName: "doc.text"),
        Descriptor(bundleID: "com.sublimetext.3", name: "Sublime Text 3", symbolName: "doc.text")
    ]

    /// 自动探测本机已安装的外部编辑器。
    static func detectInstalledEditors() -> [ExternalEditor] {
        var found: [ExternalEditor] = []
        var seenNames: Set<String> = []
        for desc in knownDescriptors {
            guard !seenNames.contains(desc.name),
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: desc.bundleID) else {
                continue
            }
            seenNames.insert(desc.name)
            found.append(ExternalEditor(
                id: desc.bundleID,
                name: desc.name,
                symbolName: desc.symbolName,
                appURL: url
            ))
        }
        return found
    }

    /// 根据持久化偏好解析首选编辑器（若偏好为空或已卸载，则回退到探测列表第一项）。
    static func resolvePreferredEditor(savedBundleID: String?, installed: [ExternalEditor]) -> ExternalEditor? {
        if let savedBundleID, !savedBundleID.isEmpty,
           let matched = installed.first(where: { $0.id == savedBundleID }) {
            return matched
        }
        return installed.first
    }

    /// 使用指定外部编辑器打开文件或仓库目录。
    static func open(urls: [URL], with editor: ExternalEditor, completion: @escaping @Sendable (Error?) -> Void) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: editor.appURL, configuration: config) { _, error in
            completion(error)
        }
    }
}
