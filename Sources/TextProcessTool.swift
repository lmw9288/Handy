import SwiftUI

struct TextProcessToolView: View {
    @EnvironmentObject private var appState: AppState
    @State private var input = ""
    @State private var output = ""
    @State private var separator = ","
    @State private var prefix = ""
    @State private var suffix = ""
    @State private var inPlaceMode = false
    @State private var undoStack: [String] = []
    @State private var inputStats = ""
    @State private var outputStats = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ToolHeader(tool: .textProcess)

            // 控制栏
            HStack(spacing: 10) {
                Toggle("连续就地处理（结果自动覆盖输入，便于多步串联）", isOn: $inPlaceMode)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                Spacer()
                Button {
                    if let prev = undoStack.popLast() {
                        input = prev
                        output = prev
                    }
                } label: {
                    Label("撤销上一步", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.bordered)
                .disabled(undoStack.isEmpty)
                Button("清空") {
                    if !input.isEmpty { pushUndo(input) }
                    input = ""; output = ""
                }
                .buttonStyle(.bordered)
            }

            // 大小写 / 命名转换
            HStack(spacing: 6) {
                Text("转换").font(.caption).foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                Button("UPPER") { apply { $0.uppercased() } }
                Button("lower") { apply { $0.lowercased() } }
                Button("Title") { apply { $0.capitalized } }
                Button("camelCase") { apply { transformLines($0, toCase: .camel) } }
                Button("PascalCase") { apply { transformLines($0, toCase: .pascal) } }
                Button("snake_case") { apply { transformLines($0, toCase: .snake) } }
                Button("kebab-case") { apply { transformLines($0, toCase: .kebab) } }
                Button("CONSTANT") { apply { transformLines($0, toCase: .constant) } }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            // 行操作
            HStack(spacing: 6) {
                Text("行操作").font(.caption).foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                Button("去空行") {
                    apply { lines($0).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: "\n") }
                }
                Button("去首尾空白") {
                    apply { lines($0).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n") }
                }
                Button("去重（保序）") {
                    apply {
                        var seen = Set<String>()
                        return lines($0).filter { seen.insert($0).inserted }.joined(separator: "\n")
                    }
                }
                Button("去重并计数") {
                    apply {
                        var order: [String] = []
                        var counts: [String: Int] = [:]
                        for line in lines($0) {
                            if counts[line] == nil { order.append(line) }
                            counts[line, default: 0] += 1
                        }
                        return order.map { "\($0)\t(\(counts[$0] ?? 0))" }.joined(separator: "\n")
                    }
                }
                Button("排序") { apply { lines($0).sorted().joined(separator: "\n") } }
                Button("倒序排序") { apply { lines($0).sorted(by: >).joined(separator: "\n") } }
                Button("反转行序") { apply { lines($0).reversed().joined(separator: "\n") } }
                Button("反转字符") { apply { String($0.reversed()) } }
                Button("加行号") {
                    apply {
                        lines($0).enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
                    }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            // 拆分 / 合并 / 前后缀
            HStack(spacing: 6) {
                Text("包装").font(.caption).foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                TextField("分隔符", text: $separator)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 54)
                Button("合并一行") {
                    apply {
                        lines($0)
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty }
                            .joined(separator: separator)
                    }
                }
                Button("按分隔符拆分") {
                    apply {
                        guard !separator.isEmpty else { return $0 }
                        return $0.components(separatedBy: separator)
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                            .joined(separator: "\n")
                    }
                }
                Divider().frame(height: 16)
                TextField("前缀", text: $prefix)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 60)
                TextField("后缀", text: $suffix)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 60)
                Button("每行加前后缀") {
                    apply {
                        lines($0).map { "\(prefix)\($0)\(suffix)" }.joined(separator: "\n")
                    }
                }
                Menu("快捷包装") {
                    Button("SQL IN ('a', 'b')") {
                        apply {
                            let ls = nonEmptyTrimmed($0)
                            return "(\(ls.map { "'\($0.replacingOccurrences(of: "'", with: "''"))'" }.joined(separator: ", ")))"
                        }
                    }
                    Button("JSON 字符串数组") {
                        apply {
                            let ls = nonEmptyTrimmed($0)
                            if let d = try? JSONSerialization.data(withJSONObject: ls, options: [.prettyPrinted, .withoutEscapingSlashes]),
                               let s = String(data: d, encoding: .utf8) {
                                return s
                            }
                            return $0
                        }
                    }
                    Button("双引号 + 逗号") {
                        apply {
                            nonEmptyTrimmed($0).map { "\"\($0)\"" }.joined(separator: ", ")
                        }
                    }
                    Button("单引号逐行") {
                        apply {
                            nonEmptyTrimmed($0).map { "'\($0)'" }.joined(separator: "\n")
                        }
                    }
                }
                .fixedSize()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("输入").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        PasteButton { s in input = s }
                            .buttonStyle(.borderless).font(.caption)
                    }
                    MonoEditor(text: $input, placeholder: "粘贴文本…")
                    Text(inputStats)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("结果").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        SendToMenu(text: output, exclude: .textProcess)
                            .font(.caption)
                        Button("结果 → 输入") { input = output; output = "" }
                            .buttonStyle(.borderless).font(.caption)
                            .disabled(output.isEmpty)
                        CopyButton(text: output).buttonStyle(.borderless).font(.caption)
                    }
                    MonoEditor(text: $output, placeholder: "处理结果", readOnly: true)
                    Text(output.isEmpty ? " " : outputStats)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .onChange(of: input) { _, _ in inputStats = computeStats(input) }
        .onChange(of: output) { _, _ in outputStats = computeStats(output) }
        .onAppear {
            inputStats = computeStats(input)
            outputStats = computeStats(output)
        }
        .onToolInput(.textProcess, appState: appState) { text in
            input = text
        }
    }

    private func pushUndo(_ snapshot: String) {
        if undoStack.last == snapshot { return }
        undoStack.append(snapshot)
        if undoStack.count > 20 { undoStack.removeFirst() }
    }

    private func apply(_ transform: (String) -> String) {
        let res = transform(input)
        if inPlaceMode && res != input {
            pushUndo(input)
        }
        output = res
        if inPlaceMode {
            input = res
        }
    }

    private func lines(_ s: String) -> [String] {
        s.components(separatedBy: "\n")
    }

    private func nonEmptyTrimmed(_ s: String) -> [String] {
        lines(s).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private enum NamingStyle { case camel, pascal, snake, kebab, constant }

    private func splitWords(_ s: String) -> [String] {
        // 先在 camelCase / ACRONYMWord 边界插入空格，再按非字母数字切分
        var normalized = ""
        let chars = Array(s)
        for i in chars.indices {
            let c = chars[i]
            if i > 0 && c.isUppercase {
                let prev = chars[i - 1]
                let nextIsLower = (i + 1 < chars.count) && chars[i + 1].isLowercase
                if prev.isLowercase || prev.isNumber || (prev.isUppercase && nextIsLower) {
                    normalized.append(" ")
                }
            }
            if c == "_" || c == "-" || c == "." || c == "/" || c.isWhitespace {
                normalized.append(" ")
            } else {
                normalized.append(c)
            }
        }
        return normalized.split(separator: " ").map { $0.lowercased() }
    }

    private func transformLines(_ text: String, toCase style: NamingStyle) -> String {
        lines(text).map { line in
            let words = splitWords(line)
            guard !words.isEmpty else { return line }
            switch style {
            case .camel:
                return words[0] + words.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
            case .pascal:
                return words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
            case .snake:
                return words.joined(separator: "_")
            case .kebab:
                return words.joined(separator: "-")
            case .constant:
                return words.map { $0.uppercased() }.joined(separator: "_")
            }
        }.joined(separator: "\n")
    }

    private func computeStats(_ s: String) -> String {
        let ls = lines(s)
        let chars = s.count
        let noSpace = s.filter { !$0.isWhitespace }.count
        let cjk = s.unicodeScalars.filter { $0.value >= 0x4E00 && $0.value <= 0x9FFF }.count
        let words = s.split { $0.isWhitespace || $0.isNewline }.count
        let bytes = s.utf8.count
        return "行 \(s.isEmpty ? 0 : ls.count) · 字符 \(chars) · 非空 \(noSpace) · 中文 \(cjk) · 词 \(words) · \(bytes) 字节"
    }
}
