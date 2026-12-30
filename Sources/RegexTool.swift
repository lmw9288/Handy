import SwiftUI

struct RegexToolView: View {
    struct MatchInfo: Identifiable {
        let id: Int
        let rangeText: String
        let text: String
        let groups: [(String, String)]
    }

    @State private var pattern = ""
    @State private var testText = ""
    @State private var replacement = ""
    @State private var ignoreCase = false
    @State private var dotAll = false
    @State private var multiline = false

    @State private var error = ""
    @State private var matches: [MatchInfo] = []
    @State private var highlighted = AttributedString("")
    @State private var replacedText = ""
    @State private var hasRun = false
    @State private var debouncer = Debouncer()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ToolHeader(tool: .regex)

            HStack(spacing: 8) {
                Text("/").font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
                TextField("正则表达式，如 (\\w+)@(\\w+\\.\\w+)", text: $pattern)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                Text("/").font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
                Toggle("i 忽略大小写", isOn: $ignoreCase).toggleStyle(.checkbox)
                Toggle("s 点匹配换行", isOn: $dotAll).toggleStyle(.checkbox)
                Toggle("m 多行", isOn: $multiline).toggleStyle(.checkbox)
            }

            if !error.isEmpty {
                Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("测试文本").font(.caption).foregroundStyle(.secondary)
                    MonoEditor(text: $testText, placeholder: "粘贴要测试的文本…")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(hasRun ? "匹配高亮（共 \(matches.count) 处）" : "匹配高亮")
                        .font(.caption).foregroundStyle(.secondary)
                    ScrollView {
                        Text(highlighted)
                            .font(.system(size: 12.5, design: .monospaced))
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
                TextField("替换模板，支持 $1、$2、${name}（留空则删除匹配）", text: $replacement)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                CopyButton(text: replacedText)
                    .buttonStyle(.bordered)
                    .disabled(!hasRun || !error.isEmpty)
            }

            if hasRun && error.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("替换结果").font(.caption).foregroundStyle(.secondary)
                    ScrollView {
                        Text(replacedText.isEmpty ? "（结果为空）" : replacedText)
                            .font(.system(size: 12.5, design: .monospaced))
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
                VStack(alignment: .leading, spacing: 2) {
                    Text("匹配明细").font(.caption).foregroundStyle(.secondary)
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
                    .frame(minHeight: 100, maxHeight: 180)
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

            // 提取命名分组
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
                    attr[attrRange].backgroundColor = .yellow.opacity(0.5)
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