import SwiftUI
import Foundation

struct JSONToolView: View {
    @State private var input = ""
    @State private var output = ""
    @State private var status = ""
    @State private var statusIsError = false
    @State private var sortKeys = false
    @State private var indentUnit = "  "

    private let indentOptions = [("2 空格", "  "), ("4 空格", "    "), ("Tab", "\t")]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolHeader(tool: .json)

            HStack(spacing: 10) {
                Button("格式化") { process(.pretty) }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                Button("压缩") { process(.compact) }
                Button("校验") { process(.validate) }
                Button("转义为字符串") { process(.escape) }
                Button("去除转义") { process(.unescape) }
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
                Spacer()
                Button("清空") { input = ""; output = ""; status = "" }
            }
            .buttonStyle(.bordered)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("输入").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("粘贴") {
                            if let s = NSPasteboard.general.string(forType: .string) { input = s }
                        }
                        .buttonStyle(.borderless).font(.caption)
                    }
                    MonoEditor(text: $input, placeholder: "在此粘贴 JSON…")
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("结果").font(.caption).foregroundStyle(.secondary)
                        Spacer()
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
    }

    private enum Action { case pretty, compact, validate, escape, unescape }

    private func process(_ action: Action) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusIsError = true; status = "请输入内容"
            return
        }
        guard let data = trimmed.data(using: .utf8) else {
            statusIsError = true; status = "输入不是有效的 UTF-8 文本"
            return
        }
        do {
            switch action {
            case .escape:
                // 把任意文本转义成 JSON 字符串字面量（带引号）
                let d = try JSONSerialization.data(withJSONObject: input, options: [.fragmentsAllowed, .withoutEscapingSlashes])
                output = String(data: d, encoding: .utf8) ?? ""
                statusIsError = false; status = "✓ 已转义为 JSON 字符串"
            case .unescape:
                let obj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
                if let s = obj as? String {
                    output = s
                    statusIsError = false; status = "✓ 已去除转义"
                } else {
                    statusIsError = true; status = "输入不是 JSON 字符串字面量（应以引号包裹）"
                }
            case .pretty, .compact, .validate:
                let obj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
                var opts: JSONSerialization.WritingOptions = [.fragmentsAllowed, .withoutEscapingSlashes]
                if sortKeys { opts.insert(.sortedKeys) }
                if action == .pretty { opts.insert(.prettyPrinted) }
                let d = try JSONSerialization.data(withJSONObject: obj, options: opts)
                var s = String(data: d, encoding: .utf8) ?? ""
                if action == .pretty { s = reindent(s) }
                if action != .validate { output = s }
                statusIsError = false
                status = "✓ JSON 有效（\(d.count) 字节）"
            }
        } catch {
            statusIsError = true
            status = "✗ 解析失败：\(error.localizedDescription)"
        }
    }

    /// JSONSerialization 固定输出 2 空格缩进；按行首空格数换算成用户选择的缩进。
    /// 行首空白一定是结构性缩进（字符串内部换行已被转义），因此安全。
    private func reindent(_ s: String) -> String {
        guard indentUnit != "  " else { return s }
        return s.components(separatedBy: "\n").map { line in
            let spaces = line.prefix(while: { $0 == " " }).count
            let level = spaces / 2
            return String(repeating: indentUnit, count: level) + line.drop(while: { $0 == " " })
        }.joined(separator: "\n")
    }
}