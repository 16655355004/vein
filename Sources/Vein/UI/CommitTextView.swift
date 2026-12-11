import SwiftUI
import AppKit

/// 提交说明输入框：基于 NSTextView，自行控制文本内边距，
/// 保证光标、文字与占位符的起点完全一致（SwiftUI TextEditor 的内部边距在不同系统版本上不一致）。
struct CommitTextView: NSViewRepresentable {
    @Binding var text: String

    /// 文本起点的内边距，占位符需使用同样的数值对齐
    static let insetX: CGFloat = 9
    static let insetY: CGFloat = 8
    static let fontSize: CGFloat = 12.2

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay

        let textView = NSTextView()
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.font = NSFont.systemFont(ofSize: Self.fontSize)
        textView.textColor = VeinTheme.nsTextPrimary
        textView.insertionPointColor = VeinTheme.nsAccent
        textView.textContainerInset = NSSize(width: Self.insetX, height: Self.insetY)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.string = text

        scrollView.documentView = textView
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        textView.textColor = VeinTheme.nsTextPrimary
        textView.insertionPointColor = VeinTheme.nsAccent
        if textView.string != text {
            textView.string = text
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CommitTextView
        weak var textView: NSTextView?

        init(_ parent: CommitTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            if parent.text != tv.string {
                parent.text = tv.string
            }
        }
    }
}
