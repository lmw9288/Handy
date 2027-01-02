import SwiftUI

struct RegexToolView: View {
    struct MatchInfo: Identifiable {
        let id: Int
        let rangeText: String
        let text: String
        let groups: [(String, String)]
    }

    struct Preset: Identifiable {
        let id = UUID()
        let name: String
        let pattern: String
        let sample: String
    }

    private static let presets: [Preset] = [
        Preset(name: "邮箱地址", pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, sample: "联系我们：dev@example.com 或 support+1@handy.app"),
        Preset(name: "中国手机号", pattern: #"1[3-9]\d{9}"#, sample: "电话：13800138000 / 15912345678 / 123456"),
        Preset(name: "URL 链接", pattern: #"https?://[^\s<>"']+"#, sample: "访问 https://example.com/a?b=1 或 http://localhost:8080/api"),
        Preset(name: "IPv4 地址", pattern: #"\b(?:\d{1,3}\.){3}\d{1,3}\b"#, sample: "内网 192.168.1.1，回环 127.0.0.1，网关 10.0.0.254"),
        Preset(name: "日期 (YYYY-MM-DD)", pattern: #"(?<year>\d{4})-(?<month>\d{2})-(?<day>\d{2})"#, sample: "发布日期：2026-12-30，上次更新：2026-01-05"),
        Preset(name: "中文字符", pattern: #"[\u4e00-\u9fff]+"#, sample: "Hello 手边 Handy，原生 macOS 工具箱！"),
        Preset(name: "整数 / 小数", pattern: #"-?\d+(?:\.\d+)?"#, sample: "温度 -3.5℃，数量 42，价格 19.99"),
        Preset(name: "HTML 标签", pattern: #"<([a-zA-Z][a-zA-Z0-9]*)\b[^>]*>(.*?)</\1>"#, sample: "<div class=\"a\">内容</div><span>提示</span>"),
        Preset(name: "双引号内容", pattern: #""([^"\\]*(?:\\.[^"\\]*)*)""#, sample: #"name="handy" desc="macOS \"toolkit\"""#)
    ]

    @EnvironmentObject private var appState: AppState
    @State private var pattern = ""
    @State private var testText = ""
    @State private var replacement = ""
    @State private var showReplace = false
    @State private var ignoreCase = false
    @State private var dotAll = false
    @State private var multiline = false

    @State private var error = ""
    @State private var matches: [MatchInfo] = []
    @State private var highlighted = AttributedString("")
    @State private var replacedText = ""
    @State private var hasRun = false
    @State private var debouncer = Debouncer()

    private var allMatchesText: String {
        matches.map(\.text).joined(separator: "\n")
    }

    private var uniqueMatchesText: String {
        var seen = Set<String>()
        return matches.map(\.text).filter { seen.insert($0).inserted }.joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ToolHeader(tool: .regex)

            HStack(spacing: 8) {
                Text("/").font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
                TextField("正则表达式，如 (\\w+)@(\\w+\\.\\w+)", text: $pattern)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                Text("/").font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)

                Menu("常用模板") {
                    ForEach(Self.presets) { preset in
                        Button(preset.name) {
                            pattern = preset.pattern
                            if testText.isEmpty { testText = preset.sample }
                            run()
                        }
                    }
                }
                .fixedSize()

                Toggle("i", isOn: $ignoreCase).toggleStyle(.checkbox).help("忽略大小写")
                Toggle("s", isOn: $dotAll).toggleStyle(.checkbox).help("点号匹配换行")
                Toggle("m", isOn: $multiline).toggleStyle(.checkbox).help("多行模式（^/$ 匹配行首尾）")
            }

            if !error.isEmpty {
                Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("测试文本").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        PasteButton { s in testText = s }
                            .buttonStyle(.borderless).font(.caption)
                        Button("清空") { testText = "" }
                            .buttonStyle(.borderless).font(.caption)
                    }
                    MonoEditor(text: $testText, placeholder: "粘贴要测试的文本…")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(hasRun ? "匹配高亮（共 \(matches.count) 处，双色交替）" : "匹配高亮")
                        .font(.caption).foregroundStyle(.secondary)
                    ScrollView {
                        Text(highlighted)
                            .font(.system(size: appState.editorFontSize, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
                }
            }

            HStack(spacing: 8) {
                Text("替换为").font(.callout).foregroundStyle(.secondary)
                TextField("替换模板，支持 $1、$2、${name}", text: $replacement)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                Toggle("预览替换", isOn: $showReplace)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                CopyButton(text: replacedText)
                    .buttonStyle(.bordered)
                    .disabled(!hasRun || !error.isEmpty)
            }

            if hasRun && error.isEmpty && (showReplace || !replacement.isEmpty) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("替换结果").font(.caption).foregroundStyle(.secondary)
                    ScrollView {
                        Text(replacedText.isEmpty ? "（结果为空）" : replacedText)
                            .font(.system(size: appState.editorFontSize, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    .frame(height: 80)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
                }
            }

            if !matches.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("匹配明细（\(matches.count) 处）").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        SendToMenu(text: allMatchesText, exclude: .regex)
                            .font(.caption)
                        CopyButton(text: allMatchesText, label: "复制全部匹配")
                            .buttonStyle(.borderless).font(.caption)
                        CopyButton(text: uniqueMatchesText, label: "去重复制")
                            .buttonStyle(.borderless).font(.caption)
                    }
                    List(matches) { m in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text("#\(m.id + 1)").foregroundStyle(.secondary).font(.caption)
                                Text(m.rangeText).foregroundStyle(.tertiary).font(.caption)
                                Text(m.text).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                            }
                            if !m.groups.isEmpty {
                                Text(m.groups.map { "\($0.0): \($0.1)" }.joined(separator: "   "))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(.vertical, 1)
                    }
                    .frame(minHeight: 110, maxHeight: 190)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
                }
            }
        }
        .padding(16)
        .onChange(of: pattern) { _, _ in debouncer.run(after: 0.12) { run() } }
        .onChange(of: testText) { _, _ in debouncer.run(after: 0.12) { run() } }
        .onChange(of: replacement) { _, _ in debouncer.run(after: 0.12) { run() } }
        .onChange(of: ignoreCase) { _, _ in run() }
        .onChange(of: dotAll) { _, _ in run() }
        .onChange(of: multiline) { _, _ in run() }
        .onToolInput(.regex, appState: appState) { text in
            testText = text
            run()
        }
    }

    private func run() {
        matches = []
        replacedText = ""
        highlighted = AttributedString(testText)
        guard !pattern.isEmpty else {
            error = ""; hasRun = false; return
        }
        hasRun = true
        var opts: NSRegularExpression.Options = []
        if ignoreCase { opts.insert(.caseInsensitive) }
        if dotAll { opts.insert(.dotMatchesLineSeparators) }
        if multiline { opts.insert(.anchorsMatchLines) }

        do {
            let re = try NSRegularExpression(pattern: pattern, options: opts)
            let ns = testText as NSString
            let full = NSRange(location: 0, length: ns.length)
            let results = re.matches(in: testText, options: [], range: full)

            var names: [String] = []
            if let nameRe = try? NSRegularExpression(pattern: "\\(\\?<([A-Za-z_][A-Za-z0-9_]*)>") {
                for m in nameRe.matches(in: pattern, range: NSRange(location: 0, length: (pattern as NSString).length)) {
                    names.append((pattern as NSString).substring(with: m.range(at: 1)))
                }
            }

            var attr = AttributedString(testText)
            for (idx, m) in results.enumerated() {
                var groups: [(String, String)] = []
                for g in 1..<re.numberOfCaptureGroups + 1 {
                    let r = m.range(at: g)
                    if r.location != NSNotFound {
                        groups.append(("$\(g)", ns.substring(with: r)))
                    }
                }
                for name in names {
                    let r = m.range(withName: name)
                    if r.location != NSNotFound {
                        groups.append((name, ns.substring(with: r)))
                    }
                }
                matches.append(MatchInfo(
                    id: idx,
                    rangeText: "[\(m.range.location), \(m.range.location + m.range.length))",
                    text: ns.substring(with: m.range),
                    groups: groups
                ))
                if m.range.length > 0,
                   let strRange = Range(m.range, in: testText),
                   let attrRange = Range(strRange, in: attr) {
                    attr[attrRange].backgroundColor = idx % 2 == 0
                        ? .yellow.opacity(0.45)
                        : .cyan.opacity(0.35)
                }
            }
            highlighted = attr
            replacedText = re.stringByReplacingMatches(in: testText, options: [], range: full, withTemplate: replacement)
            error = ""
        } catch let e {
            error = "正则无效：\(e.localizedDescription)"
        }
    }
}
