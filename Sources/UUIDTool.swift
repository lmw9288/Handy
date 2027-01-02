import SwiftUI
import Security

struct UUIDToolView: View {
    enum ShortCharset: String, CaseIterable, Identifiable {
        case base62 = "Base62"
        case hex = "Hex"
        case digits = "纯数字"
        var id: String { rawValue }

        var chars: [Character] {
            switch self {
            case .base62: return Array("0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
            case .hex:    return Array("0123456789abcdef")
            case .digits: return Array("0123456789")
            }
        }
    }

    @EnvironmentObject private var appState: AppState
    @State private var count = 1
    @State private var uppercase = false
    @State private var stripHyphen = false
    @State private var wrapBraces = false
    @State private var rawUUIDs: [UUID] = []

    @State private var shortLength: Double = 12
    @State private var shortCharset: ShortCharset = .base62
    @State private var shortId = ""

    @State private var minValue = "1"
    @State private var maxValue = "100"
    @State private var randomInt = ""
    @State private var intError = ""
    @State private var copiedUUIDFeedback = false

    private var formattedItems: [String] {
        rawUUIDs.map { uuid in
            var s = uuid.uuidString.lowercased()
            if stripHyphen { s = s.replacingOccurrences(of: "-", with: "") }
            if uppercase { s = s.uppercased() }
            if wrapBraces { s = "{" + s + "}" }
            return s
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ToolHeader(tool: .uuid)

                GroupBox("UUID v4") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 14) {
                            Picker("数量", selection: $count) {
                                ForEach([1, 3, 5, 10], id: \.self) { Text("\($0) 个").tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .fixedSize()
                            .labelsHidden()
                            Toggle("大写", isOn: $uppercase).toggleStyle(.checkbox)
                            Toggle("去掉连字符", isOn: $stripHyphen).toggleStyle(.checkbox)
                            Toggle("加花括号", isOn: $wrapBraces).toggleStyle(.checkbox)
                            Spacer()
                            Button {
                                generateUUIDs()
                            } label: {
                                Label("重新生成", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .buttonStyle(.bordered)
                            Button {
                                generateUUIDs()
                                copyText(formattedItems.joined(separator: "\n"))
                                copiedUUIDFeedback = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copiedUUIDFeedback = false }
                            } label: {
                                Label(copiedUUIDFeedback ? "已生成并复制" : "生成并复制",
                                      systemImage: copiedUUIDFeedback ? "checkmark" : "doc.on.doc")
                            }
                            .buttonStyle(.borderedProminent)
                            CopyButton(text: formattedItems.joined(separator: "\n")).buttonStyle(.bordered)
                        }
                        if !formattedItems.isEmpty {
                            VStack(spacing: 4) {
                                ForEach(Array(formattedItems.enumerated()), id: \.offset) { _, item in
                                    HStack(spacing: 8) {
                                        Text(item)
                                            .font(.system(size: 14, design: .monospaced))
                                            .textSelection(.enabled)
                                        Spacer()
                                        CopyButton(text: item, compact: true).buttonStyle(.borderless)
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(Color(nsColor: .textBackgroundColor))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                            }
                        }
                    }
                    .padding(6)
                }

                GroupBox("短 ID") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Text("长度 \(Int(shortLength))")
                                .font(.callout.monospacedDigit())
                                .frame(width: 68, alignment: .leading)
                            Slider(value: $shortLength, in: 4...40, step: 1)
                                .frame(maxWidth: 220)
                            Picker("字符集", selection: $shortCharset) {
                                ForEach(ShortCharset.allCases) { cs in Text(cs.rawValue).tag(cs) }
                            }
                            .pickerStyle(.segmented)
                            .fixedSize()
                            .labelsHidden()
                            Button("生成") { generateShortID() }
                                .buttonStyle(.bordered)
                        }
                        if !shortId.isEmpty {
                            HStack(spacing: 8) {
                                Text(shortId)
                                    .font(.system(size: 15, design: .monospaced))
                                    .textSelection(.enabled)
                                Spacer()
                                CopyButton(text: shortId, compact: true).buttonStyle(.borderless)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color(nsColor: .textBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    .padding(6)
                }

                GroupBox("随机整数") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Text("范围").font(.callout).foregroundStyle(.secondary)
                            TextField("最小", text: $minValue)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 130)
                                .onSubmit { generateInt() }
                            Text("~").foregroundStyle(.secondary)
                            TextField("最大", text: $maxValue)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 130)
                                .onSubmit { generateInt() }
                            Button("生成") { generateInt() }
                                .buttonStyle(.bordered)
                            if !randomInt.isEmpty {
                                Text(randomInt)
                                    .font(.system(size: 16, design: .monospaced).bold())
                                    .textSelection(.enabled)
                                CopyButton(text: randomInt, compact: true).buttonStyle(.borderless)
                            }
                            Spacer()
                        }
                        HStack(spacing: 6) {
                            Text("快捷范围").font(.caption).foregroundStyle(.secondary)
                            ForEach([("0 ~ 1", "0", "1"), ("1 ~ 6", "1", "6"), ("1 ~ 100", "1", "100"), ("1000 ~ 9999", "1000", "9999")], id: \.0) { preset in
                                Button(preset.0) {
                                    minValue = preset.1
                                    maxValue = preset.2
                                    generateInt()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            Spacer()
                        }
                        if !intError.isEmpty {
                            Text(intError).font(.caption).foregroundStyle(.red)
                        }
                    }
                    .padding(6)
                }

                Text("切换大小写 / 连字符 / 花括号选项会实时格式化当前 UUID（默认小写）；短 ID 与随机整数使用 SecRandomCopyBytes 拒绝采样，并支持完整 Int64 范围。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .onAppear {
            if rawUUIDs.isEmpty { generateUUIDs() }
            if shortId.isEmpty { generateShortID() }
            if randomInt.isEmpty { generateInt() }
        }
        .onChange(of: count) { _, _ in generateUUIDs() }
        .onChange(of: shortLength) { _, _ in generateShortID() }
        .onChange(of: shortCharset) { _, _ in generateShortID() }
    }

    private func generateUUIDs() {
        rawUUIDs = (0..<count).map { _ in UUID() }
    }

    private func generateShortID() {
        let pool = shortCharset.chars
        shortId = (0..<Int(shortLength))
            .map { _ in String(pool[secureRandomInt(below: pool.count)]) }
            .joined()
    }

    private func generateInt() {
        intError = ""
        randomInt = ""
        guard let lo = Int64(minValue.trimmingCharacters(in: .whitespaces)),
              let hi = Int64(maxValue.trimmingCharacters(in: .whitespaces)) else {
            intError = "请输入合法的 64 位整数"
            return
        }
        guard lo <= hi else {
            intError = "最小值不能大于最大值"
            return
        }
        // 使用无符号位模式相减，避免 lo < 0 且 hi > 0 时有符号溢出
        let diff = UInt64(bitPattern: hi) &- UInt64(bitPattern: lo)
        if diff == UInt64.max {
            var r: UInt64 = 0
            _ = withUnsafeMutableBytes(of: &r) {
                SecRandomCopyBytes(kSecRandomDefault, 8, $0.baseAddress!)
            }
            randomInt = String(Int64(bitPattern: r))
        } else {
            let offset = secureRandomUInt64(below: diff + 1)
            randomInt = String(Int64(bitPattern: UInt64(bitPattern: lo) &+ offset))
        }
    }
}
