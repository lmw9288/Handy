import SwiftUI

struct TextProcessToolView: View {
    @State private var input = ""
    @State private var output = ""
    @State private var separator = " "
    @State private var stats = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolHeader(tool: .textProcess)

            // 大小写 / 反转
            HStack(spacing: 8) {
                Text("大小写").font(.caption).foregroundStyle(.secondary)
                Button("UPPER") { output = input.uppercased() }
                Button("lower") { output = input.lowercased() }
                Button("Title Case") { output = input.capitalized }
                Button("反转字符") { output = String(input.reversed()) }
                Button("反转行序") {
                    output = input.components(separatedBy: "\n").reversed().joined(separator: "\n")
                }
            }
            .buttonStyle(.bordered)

            // 行处理
            HStack(spacing: 8) {
                Text("行操作").font(.caption).foregroundStyle(.secondary)
                Button("去空行") {
                    output = lines(input).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: "\n")
                }
                Button("去重（保序）") {
                    var seen = Set<String>()
                    output = lines(input).filter { seen.insert($0).inserted }.joined(separator: "\n")
                }
                Button("排序") { output = lines(input).sorted().joined(separator: "\n") }
                Button("去行首尾空白") {
                    output = lines(input).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
                }
                HStack(spacing: 4) {
                    TextField("分隔符", text: $separator)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 60)
                    Button("合并为一行") {
                        output = lines(input)
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty }
                            .joined(separator: separator)
                    }
                }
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
                    MonoEditor(text: $input, placeholder: "粘贴文本…")
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("结果").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        CopyButton(text: output).buttonStyle(.borderless).font(.caption)
                        Button("结果转回输入") { input = output; output = "" }
                            .buttonStyle(.borderless).font(.caption)
                    }
                    MonoEditor(text: $output, placeholder: "处理结果", readOnly: true)
                }
            }

            if !stats.isEmpty {
                Text(stats)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(16)
        .onChange(of: input) { _, _ in updateStats() }
        .onAppear { updateStats() }
    }

    private func lines(_ s: String) -> [String] {
        s.components(separatedBy: "\n")
    }

    private func updateStats() {
        let ls = lines(input)
        let chars = input.count
        let noSpace = input.filter { !$0.isWhitespace }.count
        let cjk = input.unicodeScalars.filter { $0.value >= 0x4E00 && $0.value <= 0x9FFF }.count
        let words = input.split { $0.isWhitespace || $0.isNewline }.count
        let bytes = input.utf8.count
        stats = "行数 \(input.isEmpty ? 0 : ls.count) · 字符 \(chars) · 不含空白 \(noSpace) · 中日韩字 \(cjk) · 词 \(words) · UTF-8 \(bytes) 字节"
    }
}