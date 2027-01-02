import SwiftUI
import Foundation

struct JSONToolView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case pretty = "格式化"
        case compact = "压缩"
        case escape = "转义"
        case unescape = "去转义"
        var id: String { rawValue }
    }

    @EnvironmentObject private var appState: AppState
    @State private var input = ""
    @State private var output = ""
    @State private var mode: Mode = .pretty
    @State private var status = ""
    @State private var statusIsError = false
    @State private var errorSnippet = ""
    @State private var sortKeys = false
    @State private var indentUnit = "  "
    @State private var looksEscapedJSON = false
    @State private var debouncer = Debouncer()

    private let indentOptions = [("2 空格", "  "), ("4 空格", "    "), ("Tab", "\t")]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolHeader(tool: .json)

            HStack(spacing: 10) {
                Picker("模式", selection: $mode) {
                    ForEach(Mode.allCases) { m in Text(m.rawValue).tag(m) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .labelsHidden()

                Button("去转义并格式化") { unescapeAndPretty() }
                    .help("先去掉外层引号与转义，再格式化内部 JSON")

                Button("一键修复") { repairAndPretty() }
                    .help("移除 // 与 /* */ 注释、尾随逗号，并将中文引号替换为标准双引号")

                if mode == .pretty {
                    Divider().frame(height: 18)
                    Toggle("键名排序", isOn: $sortKeys)
                        .toggleStyle(.checkbox)
                    Picker("缩进", selection: $indentUnit) {
                        ForEach(indentOptions, id: \.1) { opt in
                            Text(opt.0).tag(opt.1)
                        }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .labelsHidden()
                }

                Spacer()
                Button("清空") {
                    input = ""; output = ""; status = ""; errorSnippet = ""; looksEscapedJSON = false
                }
            }
            .buttonStyle(.bordered)

            if looksEscapedJSON && mode == .pretty {
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb.fill").foregroundStyle(.orange)
                    Text("检测到输入是一个转义后的 JSON 字符串")
                        .font(.caption)
                    Button("一键去转义并格式化") { unescapeAndPretty() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("输入").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        PasteButton { s in input = s }
                            .buttonStyle(.borderless).font(.caption)
                    }
                    MonoEditor(text: $input, placeholder: "在此粘贴 JSON（输入后自动处理）…")
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("结果").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        SendToMenu(text: output, exclude: .json)
                            .font(.caption)
                        Button("结果 → 输入") {
                            input = output
                        }
                        .buttonStyle(.borderless).font(.caption)
                        .disabled(output.isEmpty)
                        CopyButton(text: output).buttonStyle(.borderless).font(.caption)
                    }
                    MonoEditor(text: $output, placeholder: "处理结果", readOnly: true)
                }
            }

            if !status.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(status)
                        .font(.callout)
                        .foregroundStyle(statusIsError ? Color.red : Color.green)
                        .textSelection(.enabled)
                    if statusIsError && !errorSnippet.isEmpty {
                        Text(errorSnippet)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .padding(16)
        .onChange(of: input) { _, _ in debouncer.run(after: 0.15) { process() } }
        .onChange(of: mode) { _, _ in process() }
        .onChange(of: sortKeys) { _, _ in process() }
        .onChange(of: indentUnit) { _, _ in process() }
        .onToolInput(.json, appState: appState) { text in
            input = text
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if (t.hasPrefix("\"{") && t.hasSuffix("}\"")) || (t.hasPrefix("\"[") && t.hasSuffix("]\"")) {
                unescapeAndPretty()
            } else {
                mode = .pretty
                process()
            }
        }
    }

    private func process() {
        looksEscapedJSON = false
        errorSnippet = ""
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            output = ""
            status = ""
            statusIsError = false
            return
        }
        guard let data = trimmed.data(using: .utf8) else {
            output = ""
            statusIsError = true
            status = "✗ 输入不是有效的 UTF-8 文本"
            return
        }
        do {
            switch mode {
            case .escape:
                let d = try JSONSerialization.data(withJSONObject: input, options: [.fragmentsAllowed, .withoutEscapingSlashes])
                let s = String(data: d, encoding: .utf8) ?? ""
                output = s
                statusIsError = false
                status = "✓ 已转义为 JSON 字符串（\(d.count) 字节）"
            case .unescape:
                let obj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
                if let s = obj as? String {
                    output = s
                    statusIsError = false
                    status = "✓ 已去除转义（\(s.utf8.count) 字节）"
                } else {
                    output = ""
                    statusIsError = true
                    status = "✗ 输入不是 JSON 字符串字面量（应以双引号包裹）"
                }
            case .pretty, .compact:
                let obj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
                if mode == .pretty, let str = obj as? String {
                    let inner = str.trimmingCharacters(in: .whitespacesAndNewlines)
                    if (inner.hasPrefix("{") || inner.hasPrefix("[")),
                       let innerData = inner.data(using: .utf8),
                       (try? JSONSerialization.jsonObject(with: innerData, options: [.fragmentsAllowed])) != nil {
                        looksEscapedJSON = true
                    }
                }
                var opts: JSONSerialization.WritingOptions = [.fragmentsAllowed, .withoutEscapingSlashes]
                if sortKeys { opts.insert(.sortedKeys) }
                if mode == .pretty { opts.insert(.prettyPrinted) }
                let d = try JSONSerialization.data(withJSONObject: obj, options: opts)
                var s = String(data: d, encoding: .utf8) ?? ""
                if mode == .pretty { s = reindent(s) }
                output = s
                statusIsError = false
                let lines = s.components(separatedBy: "\n").count
                status = "✓ 有效 JSON · \(describeRoot(obj)) · \(lines) 行 · \(d.count) 字节"
            }
        } catch {
            output = ""
            statusIsError = true
            let nsErr = error as NSError
            let detail = (nsErr.userInfo[NSDebugDescriptionErrorKey] as? String) ?? error.localizedDescription
            let formatted = formatJSONError(detail: detail, source: trimmed)
            status = "✗ 解析失败：\(formatted.message)"
            errorSnippet = formatted.snippet
        }
    }

    /// 将 JSONSerialization 的 "around line X, column Y" 或 "around character N" 转成中文定位与指示片段
    private func formatJSONError(detail: String, source: String) -> (message: String, snippet: String) {
        let lines = source.components(separatedBy: "\n")
        var lineIdx: Int?
        var colIdx: Int?

        if let re = try? NSRegularExpression(pattern: #"line\s+(\d+),\s*column\s+(\d+)"#, options: .caseInsensitive),
           let m = re.firstMatch(in: detail, range: NSRange(location: 0, length: (detail as NSString).length)) {
            let ns = detail as NSString
            lineIdx = max(0, (Int(ns.substring(with: m.range(at: 1))) ?? 1) - 1)
            colIdx = max(0, (Int(ns.substring(with: m.range(at: 2))) ?? 1) - 1)
        } else if let re = try? NSRegularExpression(pattern: #"character\s+(\d+)"#, options: .caseInsensitive),
                  let m = re.firstMatch(in: detail, range: NSRange(location: 0, length: (detail as NSString).length)) {
            let ns = detail as NSString
            let offset = Int(ns.substring(with: m.range(at: 1))) ?? 0
            var remain = offset
            for (i, l) in lines.enumerated() {
                if remain <= l.count {
                    lineIdx = i
                    colIdx = remain
                    break
                }
                remain -= (l.count + 1)
            }
        }

        guard let li = lineIdx, lines.indices.contains(li) else {
            return (detail, "")
        }
        let ci = min(colIdx ?? 0, lines[li].count)
        let lineText = lines[li]
        // 超长单行时截取错误点前后片段
        let window = 36
        let start = max(0, ci - window)
        let end = min(lineText.count, ci + window)
        let sIdx = lineText.index(lineText.startIndex, offsetBy: start)
        let eIdx = lineText.index(lineText.startIndex, offsetBy: end)
        let slice = (start > 0 ? "…" : "") + String(lineText[sIdx..<eIdx]) + (end < lineText.count ? "…" : "")
        let caretPad = (start > 0 ? 1 : 0) + (ci - start)
        let snippet = slice + "\n" + String(repeating: " ", count: max(0, caretPad)) + "^"
        return ("第 \(li + 1) 行第 \(ci + 1) 列 — \(detail)", snippet)
    }

    private func repairAndPretty() {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusIsError = true; status = "✗ 请输入需要修复的 JSON"
            return
        }
        let repaired = Self.repairJSON(trimmed)
        input = repaired
        mode = .pretty
        process()
        if !statusIsError {
            status = "✓ 已修复常见问题并格式化 · " + status.replacingOccurrences(of: "✓ 有效 JSON · ", with: "")
        }
    }

    /// 宽松修复 JSON：替换中文弯引号、移除字符串外的 // 与 /* */ 注释、移除尾随逗号
    private static func repairJSON(_ raw: String) -> String {
        // 1. 弯引号转标准引号
        var s = raw
            .replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "’", with: "'")

        // 2. 状态机移除字符串外的注释
        var noComments = ""
        noComments.reserveCapacity(s.count)
        let chars = Array(s)
        var i = 0
        var inString = false
        var escaped = false
        while i < chars.count {
            let c = chars[i]
            if inString {
                noComments.append(c)
                if escaped {
                    escaped = false
                } else if c == "\\" {
                    escaped = true
                } else if c == "\"" {
                    inString = false
                }
                i += 1
            } else if c == "\"" {
                inString = true
                noComments.append(c)
                i += 1
            } else if c == "/" && i + 1 < chars.count && chars[i + 1] == "/" {
                i += 2
                while i < chars.count && chars[i] != "\n" { i += 1 }
            } else if c == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                i += 2
                while i + 1 < chars.count && !(chars[i] == "*" && chars[i + 1] == "/") { i += 1 }
                i = min(i + 2, chars.count)
            } else {
                noComments.append(c)
                i += 1
            }
        }
        s = noComments

        // 3. 移除字符串外的尾随逗号（, 后仅跟空白与 } 或 ]）
        var cleaned = ""
        cleaned.reserveCapacity(s.count)
        let c2 = Array(s)
        i = 0
        inString = false
        escaped = false
        while i < c2.count {
            let c = c2[i]
            if inString {
                cleaned.append(c)
                if escaped { escaped = false }
                else if c == "\\" { escaped = true }
                else if c == "\"" { inString = false }
                i += 1
            } else if c == "\"" {
                inString = true
                cleaned.append(c)
                i += 1
            } else if c == "," {
                var j = i + 1
                while j < c2.count && c2[j].isWhitespace { j += 1 }
                if j < c2.count && (c2[j] == "}" || c2[j] == "]") {
                    i += 1
                    continue
                }
                cleaned.append(c)
                i += 1
            } else {
                cleaned.append(c)
                i += 1
            }
        }
        return cleaned
    }

    private func unescapeAndPretty() {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            statusIsError = true; status = "✗ 请输入转义后的 JSON 字符串"
            return
        }
        do {
            let first = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            guard let inner = first as? String, let innerData = inner.data(using: .utf8) else {
                statusIsError = true; status = "✗ 输入不是字符串字面量，无法去转义"
                return
            }
            let obj = try JSONSerialization.jsonObject(with: innerData, options: [.fragmentsAllowed])
            var opts: JSONSerialization.WritingOptions = [.fragmentsAllowed, .withoutEscapingSlashes, .prettyPrinted]
            if sortKeys { opts.insert(.sortedKeys) }
            let d = try JSONSerialization.data(withJSONObject: obj, options: opts)
            let s = reindent(String(data: d, encoding: .utf8) ?? "")
            output = s
            looksEscapedJSON = false
            statusIsError = false
            status = "✓ 已去转义并格式化 · \(describeRoot(obj)) · \(s.components(separatedBy: "\n").count) 行 · \(d.count) 字节"
        } catch {
            statusIsError = true
            let nsErr = error as NSError
            let detail = (nsErr.userInfo[NSDebugDescriptionErrorKey] as? String) ?? error.localizedDescription
            status = "✗ 去转义并格式化失败：\(detail)"
        }
    }

    private func describeRoot(_ obj: Any) -> String {
        if let dict = obj as? [String: Any] { return "对象（\(dict.count) 个键）" }
        if let arr = obj as? [Any] { return "数组（\(arr.count) 项）" }
        if obj is String { return "字符串" }
        if obj is NSNull { return "null" }
        if let num = obj as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() { return "布尔值" }
            return "数字"
        }
        return "值"
    }

    private func reindent(_ s: String) -> String {
        guard indentUnit != "  " else { return s }
        return s.components(separatedBy: "\n").map { line in
            let spaces = line.prefix(while: { $0 == " " }).count
            let level = spaces / 2
            return String(repeating: indentUnit, count: level) + line.drop(while: { $0 == " " })
        }.joined(separator: "\n")
    }
}
