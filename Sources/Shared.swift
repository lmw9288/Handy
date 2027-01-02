import SwiftUI
import AppKit
import Security

func copyText(_ s: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
}

// MARK: - 加密级随机数

/// 加密级均匀随机整数 [0, n)，拒绝采样消除取模偏差
func secureRandomInt(below n: Int) -> Int {
    guard n > 1 else { return 0 }
    let ub = UInt32(n)
    let limit = (UInt32(0) &- ub) % ub
    var r: UInt32 = 0
    repeat {
        _ = withUnsafeMutableBytes(of: &r) {
            SecRandomCopyBytes(kSecRandomDefault, 4, $0.baseAddress!)
        }
    } while r < limit
    return Int(r % ub)
}

/// 加密级均匀随机 UInt64 [0, n)，拒绝采样消除取模偏差
func secureRandomUInt64(below n: UInt64) -> UInt64 {
    guard n > 1 else { return 0 }
    var buf = [UInt8](repeating: 0, count: 8)
    var r: UInt64 = 0
    let limit = (UInt64.max &- (n - 1)) % n
    repeat {
        _ = SecRandomCopyBytes(kSecRandomDefault, 8, &buf)
        r = buf.withUnsafeBytes { $0.load(as: UInt64.self) }
    } while r < limit
    return r % n
}

// MARK: - 防抖与后台计算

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

// MARK: - 剪贴板智能识别

struct ClipboardHint: Equatable {
    let tool: Tool
    let label: String
    let preview: String
    let content: String
}

enum SmartDetector {
    private static let colorRegex = try? NSRegularExpression(
        pattern: #"^(?:#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})|0[xX][0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?|rgba?\([^)]+\)|hsla?\([^)]+\))$"#,
        options: [.caseInsensitive]
    )
    private static let dateRegex = try? NSRegularExpression(
        pattern: #"^\d{4}[-/]\d{2}[-/]\d{2}(?:[T ]\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:?\d{2})?)?$"#
    )
    private static let urlEncodedRegex = try? NSRegularExpression(
        pattern: #"%[0-9A-Fa-f]{2}"#
    )
    private static let base64URLRegex = try? NSRegularExpression(
        pattern: #"^[A-Za-z0-9_-]+$"#
    )
    private static let hexRegex = try? NSRegularExpression(
        pattern: #"^[0-9a-fA-F]+$"#
    )

    static func matches(_ regex: NSRegularExpression?, _ s: String) -> Bool {
        guard let regex else { return false }
        let range = NSRange(location: 0, length: (s as NSString).length)
        return regex.firstMatch(in: s, options: [], range: range) != nil
    }

    static func countMatches(_ regex: NSRegularExpression?, _ s: String) -> Int {
        guard let regex else { return 0 }
        let range = NSRange(location: 0, length: (s as NSString).length)
        return regex.numberOfMatches(in: s, options: [], range: range)
    }

    static func makePreview(_ s: String) -> String {
        let single = s
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if single.count <= 48 { return single }
        return String(single.prefix(48)) + "…"
    }

    static func detect(_ raw: String) -> ClipboardHint? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 200_000 else { return nil }
        let preview = makePreview(trimmed)

        // 1. JWT（支持可选 Authorization: / Bearer 前缀与引号包裹）
        var jwtCandidate = trimmed
        if jwtCandidate.lowercased().hasPrefix("authorization:") {
            jwtCandidate = String(jwtCandidate.dropFirst("authorization:".count))
                .trimmingCharacters(in: .whitespaces)
        }
        if jwtCandidate.lowercased().hasPrefix("bearer ") {
            jwtCandidate = String(jwtCandidate.dropFirst(7))
                .trimmingCharacters(in: .whitespaces)
        }
        if (jwtCandidate.hasPrefix("\"") && jwtCandidate.hasSuffix("\"")) ||
            (jwtCandidate.hasPrefix("'") && jwtCandidate.hasSuffix("'")) {
            jwtCandidate = String(jwtCandidate.dropFirst().dropLast())
        }
        let jwtParts = jwtCandidate.components(separatedBy: ".")
        if jwtParts.count == 3,
           jwtParts[0].hasPrefix("eyJ"),
           jwtParts[0].count >= 10,
           jwtParts[1].count >= 10,
           jwtParts.allSatisfy({ !$0.isEmpty && matches(base64URLRegex, $0) }) {
            return ClipboardHint(tool: .jwt, label: "JWT Token", preview: preview, content: trimmed)
        }

        // 2. JSON（对象 / 数组 / 转义后的 JSON 字符串）
        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) ||
            (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")) {
            if let data = trimmed.data(using: .utf8),
               (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) != nil {
                return ClipboardHint(tool: .json, label: "JSON 数据", preview: preview, content: trimmed)
            }
        } else if trimmed.hasPrefix("\"{"), trimmed.hasSuffix("}\""),
                  let data = trimmed.data(using: .utf8),
                  (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) is String {
            return ClipboardHint(tool: .json, label: "转义 JSON 字符串", preview: preview, content: trimmed)
        } else if trimmed.hasPrefix("\"["), trimmed.hasSuffix("]\""),
                  let data = trimmed.data(using: .utf8),
                  (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) is String {
            return ClipboardHint(tool: .json, label: "转义 JSON 字符串", preview: preview, content: trimmed)
        }

        // 3. 颜色值
        if trimmed.count <= 64, matches(colorRegex, trimmed) {
            return ClipboardHint(tool: .color, label: "颜色值", preview: preview, content: trimmed)
        }

        // 4. 时间戳（10 / 13 / 16 / 19 位整数，约 1975–2100 年）
        let digitBody = trimmed.hasPrefix("-") ? String(trimmed.dropFirst()) : trimmed
        if [10, 13, 16, 19].contains(digitBody.count),
           digitBody.allSatisfy({ $0.isASCII && $0.isNumber }),
           let num = Double(trimmed) {
            let secs: Double
            switch digitBody.count {
            case 19: secs = num / 1_000_000_000
            case 16: secs = num / 1_000_000
            case 13: secs = num / 1_000
            default: secs = num
            }
            if secs >= 157_766_400 && secs <= 4_102_444_800 {
                return ClipboardHint(tool: .timestamp, label: "时间戳", preview: preview, content: trimmed)
            }
        }

        // 5. 日期时间字符串
        if (10...35).contains(trimmed.count), matches(dateRegex, trimmed) {
            return ClipboardHint(tool: .timestamp, label: "日期时间", preview: preview, content: trimmed)
        }

        // 6. URL 编码文本（至少两处 %XX）
        if countMatches(urlEncodedRegex, trimmed) >= 2,
           let decoded = trimmed.removingPercentEncoding,
           decoded != trimmed {
            return ClipboardHint(tool: .codec, label: "URL 编码文本", preview: preview, content: trimmed)
        }

        // 7. 哈希摘要（MD5 / SHA-1 / SHA-256 / SHA-512）
        if [32, 40, 64, 128].contains(trimmed.count), matches(hexRegex, trimmed) {
            return ClipboardHint(tool: .hash, label: "哈希摘要", preview: preview, content: trimmed)
        }

        // 8. 带查询参数的 URL
        let lower = trimmed.lowercased()
        if (lower.hasPrefix("http://") || lower.hasPrefix("https://")),
           !trimmed.contains("\n"), !trimmed.contains(" "),
           trimmed.contains("?"), trimmed.contains("=") {
            return ClipboardHint(tool: .codec, label: "带参数 URL", preview: preview, content: trimmed)
        }

        // 9. 普通 URL → 二维码
        if (lower.hasPrefix("http://") || lower.hasPrefix("https://")),
           !trimmed.contains("\n"), !trimmed.contains(" "),
           trimmed.count <= 500 {
            return ClipboardHint(tool: .qr, label: "网址（可生成二维码）", preview: preview, content: trimmed)
        }

        return nil
    }
}

// MARK: - 全局应用状态

final class AppState: ObservableObject {
    private static let lastToolKey = "handy.lastTool"
    private static let favoritesKey = "handy.favorites"
    private static let editorFontSizeKey = "handy.editorFontSize"

    @Published var selection: Tool {
        didSet {
            visitedTools.insert(selection)
            UserDefaults.standard.set(selection.rawValue, forKey: Self.lastToolKey)
        }
    }
    @Published var visitedTools: Set<Tool>
    @Published var favorites: [Tool] {
        didSet {
            UserDefaults.standard.set(favorites.map(\.rawValue), forKey: Self.favoritesKey)
        }
    }
    @Published var editorFontSize: CGFloat {
        didSet {
            UserDefaults.standard.set(Double(editorFontSize), forKey: Self.editorFontSizeKey)
        }
    }
    @Published var showQuickSwitcher = false
    @Published var clipboardHint: ClipboardHint?
    @Published var pendingNonce = 0

    private var lastCheckedChangeCount = -1
    private var dismissedChangeCount = -1
    private var pendingInput: [Tool: String] = [:]

    init() {
        let savedTool = UserDefaults.standard.string(forKey: Self.lastToolKey).flatMap(Tool.init(rawValue:)) ?? .json
        let savedFavs = (UserDefaults.standard.stringArray(forKey: Self.favoritesKey) ?? []).compactMap(Tool.init(rawValue:))
        let savedFont = UserDefaults.standard.double(forKey: Self.editorFontSizeKey)
        self.selection = savedTool
        self.visitedTools = [savedTool]
        self.favorites = savedFavs
        self.editorFontSize = (savedFont >= 10 && savedFont <= 24) ? CGFloat(savedFont) : 12.5
    }

    func adjustEditorFontSize(delta: CGFloat) {
        editorFontSize = min(max(editorFontSize + delta, 10), 22)
    }

    func resetEditorFontSize() {
        editorFontSize = 12.5
    }

    func select(_ tool: Tool) {
        if selection != tool {
            selection = tool
        } else {
            visitedTools.insert(tool)
        }
    }

    func isFavorite(_ tool: Tool) -> Bool {
        favorites.contains(tool)
    }

    func toggleFavorite(_ tool: Tool) {
        if let idx = favorites.firstIndex(of: tool) {
            favorites.remove(at: idx)
        } else {
            favorites.append(tool)
        }
    }

    func sendInput(_ text: String, to tool: Tool) {
        pendingInput[tool] = text
        select(tool)
        pendingNonce += 1
    }

    func consumePendingInput(for tool: Tool) -> String? {
        pendingInput.removeValue(forKey: tool)
    }

    func refreshClipboardHint(force: Bool = false) {
        let pb = NSPasteboard.general
        let cc = pb.changeCount
        if !force && cc == lastCheckedChangeCount { return }
        lastCheckedChangeCount = cc
        if cc == dismissedChangeCount {
            clipboardHint = nil
            return
        }
        guard let str = pb.string(forType: .string),
              let hint = SmartDetector.detect(str) else {
            clipboardHint = nil
            return
        }
        clipboardHint = hint
    }

    func dismissClipboardHint() {
        dismissedChangeCount = NSPasteboard.general.changeCount
        clipboardHint = nil
    }

    func applyClipboardHint(_ hint: ClipboardHint) {
        sendInput(hint.content, to: hint.tool)
        dismissClipboardHint()
    }

    func smartPasteFromClipboard() {
        guard let str = NSPasteboard.general.string(forType: .string), !str.isEmpty else { return }
        if let hint = SmartDetector.detect(str) {
            sendInput(hint.content, to: hint.tool)
            dismissClipboardHint()
        } else {
            sendInput(str, to: selection)
        }
    }
}

extension View {
    func onToolInput(_ tool: Tool, appState: AppState, perform: @escaping (String) -> Void) -> some View {
        self
            .onAppear {
                if let text = appState.consumePendingInput(for: tool) {
                    perform(text)
                }
            }
            .onChange(of: appState.pendingNonce) { _, _ in
                if let text = appState.consumePendingInput(for: tool) {
                    perform(text)
                }
            }
    }
}

// MARK: - 通用按钮

/// 复制按钮：点击后短暂显示“已复制”
struct CopyButton: View {
    let text: String
    var label: String = "复制"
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
                    .foregroundStyle(copied ? Color.green : Color.primary)
            } else {
                Label(copied ? "已复制" : label, systemImage: copied ? "checkmark" : "doc.on.doc")
            }
        }
        .disabled(text.isEmpty)
        .help("复制到剪贴板")
    }
}

/// 粘贴按钮：从系统剪贴板读取纯文本
struct PasteButton: View {
    var compact: Bool = false
    let action: (String) -> Void

    var body: some View {
        Button {
            if let s = NSPasteboard.general.string(forType: .string) {
                action(s)
            }
        } label: {
            if compact {
                Image(systemName: "doc.on.clipboard")
            } else {
                Label("粘贴", systemImage: "doc.on.clipboard")
            }
        }
        .help("从剪贴板粘贴")
    }
}

/// 跨工具流转菜单：把当前结果一键发送到另一个工具继续处理
struct SendToMenu: View {
    @EnvironmentObject private var appState: AppState
    let text: String
    var exclude: Tool? = nil

    private let targets: [Tool] = [
        .json, .codec, .hash, .jwt, .timestamp, .baseConvert, .regex, .diff, .textProcess, .qr, .color
    ]

    var body: some View {
        Menu {
            ForEach(targets.filter { $0 != exclude }) { tool in
                Button {
                    appState.sendInput(text, to: tool)
                } label: {
                    Label(tool.title, systemImage: tool.icon)
                }
            }
        } label: {
            Label("发送到", systemImage: "arrowshape.turn.up.right")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(text.isEmpty)
        .help("将此内容发送到其他工具继续处理")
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
        if tv.font?.pointSize != fontSize {
            tv.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        }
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

/// 等宽字体输入/输出编辑器，带占位提示与边框，支持全局字号缩放
struct MonoEditor: View {
    @EnvironmentObject private var appState: AppState
    @Binding var text: String
    var placeholder: String = ""
    var readOnly: Bool = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            MonoTextView(text: $text, readOnly: readOnly, fontSize: appState.editorFontSize)
            if text.isEmpty && !placeholder.isEmpty {
                Text(placeholder)
                    .font(.system(size: appState.editorFontSize, design: .monospaced))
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
/// 并支持在页面隐藏时暂停，避免无谓刷新。
final class ClockModel: ObservableObject {
    @Published var now = Date()
    var isPaused = false
    private var timer: Timer?

    init() {
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, !self.isPaused else { return }
            self.now = Date()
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

/// 一行「标签 + 值 + 可选角标 + 复制」的结果展示
struct ResultRow: View {
    let label: String
    let value: String
    var copyValue: String? = nil
    var badge: String? = nil
    var badgeColor: Color = .green
    var highlighted: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: 118, alignment: .trailing)
            Text(value)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
            if let badge {
                Text(badge)
                    .font(.caption2.bold())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .foregroundStyle(badgeColor)
                    .background(badgeColor.opacity(0.14))
                    .clipShape(Capsule())
            }
            Spacer(minLength: 4)
            CopyButton(text: copyValue ?? value, compact: true)
                .buttonStyle(.borderless)
        }
        .padding(.vertical, highlighted ? 4 : 2)
        .padding(.horizontal, highlighted ? 6 : 0)
        .background(
            highlighted
                ? RoundedRectangle(cornerRadius: 6).fill(badgeColor.opacity(0.10))
                : nil
        )
        .overlay(
            highlighted
                ? RoundedRectangle(cornerRadius: 6).stroke(badgeColor.opacity(0.35), lineWidth: 1)
                : nil
        )
    }
}
