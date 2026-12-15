import SwiftUI
import AppKit

/// 提交说明输入框：基于 NSTextView，严格同步文本容器宽度与滚动区尺寸，
/// 保证光标、文字与占位符对齐且滚动时绝不裁切首尾行。
struct CommitTextView: NSViewRepresentable {
    @Binding var text: String
    var isStreaming: Bool = false

    static let insetX: CGFloat = 8
    static let insetY: CGFloat = 2
    static let fontSize: CGFloat = 11.8

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = CommitTextScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 64))
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false

        let fontScale = context.environment.veinFontScale
        let scaledFont = NSFont.systemFont(ofSize: Self.fontSize * fontScale)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2.0 * fontScale
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [
            .font: scaledFont,
            .foregroundColor: VeinTheme.nsTextPrimary,
            .paragraphStyle: paragraph
        ]
        textView.font = scaledFont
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
        scrollView.managedTextView = textView
        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.lastFontScale = fontScale
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let wasStreaming = context.coordinator.wasStreaming
        let fontScale = context.environment.veinFontScale
        let scaleChanged = abs(fontScale - context.coordinator.lastFontScale) > 0.001
        context.coordinator.parent = self
        context.coordinator.wasStreaming = isStreaming
        context.coordinator.lastFontScale = fontScale

        guard let textView = context.coordinator.textView else { return }
        let scaledFont = NSFont.systemFont(ofSize: Self.fontSize * fontScale)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2.0 * fontScale
        textView.font = scaledFont
        textView.textColor = VeinTheme.nsTextPrimary
        textView.insertionPointColor = VeinTheme.nsAccent
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [
            .font: scaledFont,
            .foregroundColor: VeinTheme.nsTextPrimary,
            .paragraphStyle: paragraph
        ]

        if textView.string != text {
            let selected = textView.selectedRange()
            textView.string = text
            let fullRange = NSRange(location: 0, length: (text as NSString).length)
            textView.textStorage?.addAttributes([
                .font: scaledFont,
                .foregroundColor: VeinTheme.nsTextPrimary,
                .paragraphStyle: paragraph
            ], range: fullRange)

            if let managedScroll = scrollView as? CommitTextScrollView {
                managedScroll.syncTextViewGeometry()
            }

            if isStreaming {
                // 流式生成时平滑跟随末尾
                textView.scrollRangeToVisible(NSRange(location: fullRange.length, length: 0))
            } else if wasStreaming {
                // 生成完成后滚回顶部，第一时间看清完整标题
                scrollView.contentView.scroll(to: .zero)
                scrollView.reflectScrolledClipView(scrollView.contentView)
            } else {
                let clampedLoc = min(selected.location, fullRange.length)
                textView.setSelectedRange(NSRange(location: clampedLoc, length: 0))
            }
        } else if scaleChanged {
            let fullRange = NSRange(location: 0, length: (textView.string as NSString).length)
            textView.textStorage?.addAttributes([
                .font: scaledFont,
                .foregroundColor: VeinTheme.nsTextPrimary,
                .paragraphStyle: paragraph
            ], range: fullRange)
            if let managedScroll = scrollView as? CommitTextScrollView {
                managedScroll.syncTextViewGeometry()
            }
        } else if wasStreaming && !isStreaming {
            scrollView.contentView.scroll(to: .zero)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CommitTextView
        weak var textView: NSTextView?
        weak var scrollView: NSScrollView?
        var wasStreaming: Bool = false
        var lastFontScale: CGFloat = 1.0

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

/// 在布局变化时强制同步 NSTextView 与 NSTextContainer 尺寸，避免宽度错位导致文本裁切或行高计算异常。
private final class CommitTextScrollView: NSScrollView {
    weak var managedTextView: NSTextView?

    override func layout() {
        super.layout()
        syncTextViewGeometry()
    }

    func syncTextViewGeometry() {
        guard let textView = managedTextView else { return }
        let contentW = contentSize.width
        let contentH = contentSize.height
        guard contentW > 0 else { return }

        if abs(textView.frame.width - contentW) > 0.5 {
            textView.setFrameSize(NSSize(width: contentW, height: max(textView.frame.height, contentH)))
        }
        textView.minSize = NSSize(width: contentW, height: contentH)
        if let container = textView.textContainer {
            let targetContainerW = max(1, contentW - textView.textContainerInset.width * 2)
            if abs(container.containerSize.width - targetContainerW) > 0.5 {
                container.containerSize = NSSize(width: targetContainerW, height: CGFloat.greatestFiniteMagnitude)
            }
            textView.layoutManager?.ensureLayout(for: container)
        }
    }
}
