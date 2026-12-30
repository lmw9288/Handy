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
                    input = ""; output = ""; status = ""; looksEscapedJSON = false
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
                Text(status)
                    .font(.callout)
                    .foregroundStyle(statusIsError ? Color.red : Color.green)
                    .textSelection(.enabled)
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
            status = "✗ 解析失败：\(detail)"
        }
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
