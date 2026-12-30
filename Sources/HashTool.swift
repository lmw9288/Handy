import SwiftUI
import CryptoKit

struct HashToolView: View {
    @State private var input = ""
    @State private var uppercase = false
    @State private var results: [(String, String)] = []
    @State private var byteCount = 0
    @State private var status = ""
    @State private var debouncer = Debouncer()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolHeader(tool: .hash)

            HStack(spacing: 10) {
                Button("粘贴") {
                    if let s = NSPasteboard.general.string(forType: .string) { input = s }
                }
                Button("清空") { input = "" }
                Toggle("大写", isOn: $uppercase)
                    .toggleStyle(.checkbox)
                Spacer()
                Text("\(byteCount) 字节 · \(input.count) 字符")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.bordered)

            MonoEditor(text: $input, placeholder: "输入要计算摘要的文本…")
                .frame(height: 170)

            GroupBox("摘要结果") {
                VStack(spacing: 2) {
                    if results.isEmpty {
                        Text(input.isEmpty ? "输入文本后自动计算" : "无结果")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                    } else {
                        ForEach(Array(results.enumerated()), id: \.offset) { _, item in
                            ResultRow(label: item.0, value: item.1)
                        }
                    }
                }
                .padding(6)
            }

            if !status.isEmpty {
                Text(status).font(.callout).foregroundStyle(.red)
            }
        }
        .padding(16)
        .onChange(of: input) { _, _ in debouncer.run(after: 0.15) { compute() } }
        .onChange(of: uppercase) { _, _ in compute() }
        .onAppear { compute() }
    }

    private func compute() {
        byteCount = input.utf8.count
        guard !input.isEmpty else { results = []; return }
        let data = Data(input.utf8)

        func hex(_ bytes: [UInt8]) -> String {
            let s = bytes.map { String(format: "%02x", $0) }.joined()
            return uppercase ? s.uppercased() : s
        }

        results = [
            ("MD5", hex(Insecure.MD5.hash(data: data).map { $0 })),
            ("SHA-1", hex(Insecure.SHA1.hash(data: data).map { $0 })),
            ("SHA-256", hex(SHA256.hash(data: data).map { $0 })),
            ("SHA-512", hex(SHA512.hash(data: data).map { $0 }))
        ]
    }
}