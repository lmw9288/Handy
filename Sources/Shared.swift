import SwiftUI
import AppKit

func copyText(_ s: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
}

/// 轻量防抖器：把连续输入合并成一次计算，避免每敲一个字就跑重活
final class Debouncer {
    private var work: DispatchWorkItem?

    func run(after delay: Double = 0.15, _ block: @escaping () -> Void) {
        work?.cancel()
        let item = DispatchWorkItem(block: block)
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func cancel() {
        work?.cancel()
        work = nil
    }
}

/// 把重活挪到后台线程，回到主线程再改 UI 状态
func computeInBackground(_ work: @escaping () -> Void, completion: @escaping () -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
        work()
        DispatchQueue.main.async(execute: completion)
    }
}

/// 复制按钮：点击后短暂显示“已复制”
struct CopyButton: View {
    let text: String
    var compact: Bool = false
    @State private var copied = false

    var body: some View {
        Button {
            copyText(text)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
        } label: {
            if compact {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
            } else {
                Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
        }
        .disabled(text.isEmpty)
        .help("复制到剪贴板")
    }
}

// MARK: - 原生文本编辑器

/// 基于 NSTextView 的等宽编辑器。
/// SwiftUI 的 TextEditor 在 macOS 上每敲一个字符都会重建整页视图并重新排版，
/// 长文本时输入卡顿明显；这里直接用 AppKit 的 NSTextView，输入只更新绑定，不重建编辑器。
struct MonoTextView: NSViewRepresentable {
    @Binding var text: String
    var readOnly: Bool = false
    var fontSize: CGFloat = 12.5

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 8
        scroll.layer?.masksToBounds = true

        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        let layout = NSLayoutManager()
        layout.addTextContainer(container)
        let storage = NSTextStorage()
        storage.addLayoutManager(layout)

        let tv = NSTextView(frame: .zero, textContainer: container)
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainerInset = NSSize(width: 4, height: 8)
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.usesFindBar = true
        tv.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        tv.textColor = NSColor.textColor
        tv.backgroundColor = NSColor.textBackgroundColor
        tv.drawsBackground = true
        tv.insertionPointColor = NSColor.textColor
        tv.string = text
        tv.isEditable = !readOnly
        tv.delegate = context.coordinator

        scroll.documentView = tv
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let tv = scroll.documentView as? NSTextView else { return }
        context.coordinator.parent = self
        tv.isEditable = !readOnly
        // 只在外部真的改了文本时回写，避免打断光标与输入法组字
        if tv.string != text {
            let sel = tv.selectedRange()
            tv.string = text
            let limit = (text as NSString).length
            tv.setSelectedRange(NSRange(location: min(sel.location, limit), length: 0))
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MonoTextView

        init(_ parent: MonoTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            if parent.text != tv.string { parent.text = tv.string }
        }
    }
}

/// 等宽字体输入/输出编辑器，带占位提示与边框
struct MonoEditor: View {
    @Binding var text: String
    var placeholder: String = ""
    var readOnly: Bool = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            MonoTextView(text: $text, readOnly: readOnly)
            if text.isEmpty && !placeholder.isEmpty {
                Text(placeholder)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 9)
                    .allowsHitTesting(false)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }
}

/// 每秒的时钟源。用单个 Timer 实例（带 tolerance）常驻，
/// 避免每次视图重建都新建一个 publisher 再重新订阅。
final class ClockModel: ObservableObject {
    @Published var now = Date()
    private var timer: Timer?

    init() {
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.now = Date()
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    deinit { timer?.invalidate() }
}

/// 工具页标题
struct ToolHeader: View {
    let tool: Tool
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: tool.icon)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(tool.title).font(.title3.bold())
                Text(tool.subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

/// 一行「标签 + 值 + 复制」的结果展示
struct ResultRow: View {
    let label: String
    let value: String
    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .trailing)
            Text(value)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
            Spacer()
            CopyButton(text: value, compact: true)
                .buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
    }
}