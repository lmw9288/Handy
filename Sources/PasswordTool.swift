import SwiftUI

struct PasswordRecord: Identifiable, Codable, Equatable {
    let id: UUID
    let value: String
    let createdAt: Date
    let length: Int
    let entropy: Double

    init(id: UUID = UUID(), value: String, createdAt: Date = Date(), length: Int, entropy: Double) {
        self.id = id
        self.value = value
        self.createdAt = createdAt
        self.length = length
        self.entropy = entropy
    }
}

struct PasswordToolView: View {
    @EnvironmentObject private var appState: AppState
    @State private var length: Double = 16
    @State private var useUpper = true
    @State private var useLower = true
    @State private var useDigits = true
    @State private var useSymbols = true
    @State private var excludeAmbiguous = false
    @State private var count = 1
    @State private var passwords: [String] = []
    @State private var history: [PasswordRecord] = []
    @State private var error = ""
    @State private var copiedFeedback = false
    @State private var copiedIndex: Int?

    private static let historyKey = "handy.passwordHistory"
    private static let maxHistoryCount = 50
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        f.timeZone = .current
        return f
    }()

    private let upperSet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    private let lowerSet = "abcdefghijklmnopqrstuvwxyz"
    private let digitSet = "0123456789"
    private let symbolSet = "!@#$%^&*()-_=+[]{}<>?/~"
    private let ambiguous = Set("Il1O0|")
    private let lengthPresets = [8, 12, 16, 24, 32]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ToolHeader(tool: .password)

                GroupBox("选项") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Text("长度：\(Int(length))")
                                .font(.callout.monospacedDigit())
                                .frame(width: 72, alignment: .leading)
                            Slider(value: $length, in: 4...64, step: 1)
                                .frame(maxWidth: 280)
                            Stepper("", value: $length, in: 4...64)
                                .labelsHidden()
                            Divider().frame(height: 16)
                            ForEach(lengthPresets, id: \.self) { p in
                                Button("\(p)") { length = Double(p) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                        }
                        HStack(spacing: 18) {
                            Toggle("大写 A-Z", isOn: $useUpper).toggleStyle(.checkbox)
                            Toggle("小写 a-z", isOn: $useLower).toggleStyle(.checkbox)
                            Toggle("数字 0-9", isOn: $useDigits).toggleStyle(.checkbox)
                            Toggle("符号 !@#$…", isOn: $useSymbols).toggleStyle(.checkbox)
                            Toggle("排除易混淆 (I l 1 O 0 |)", isOn: $excludeAmbiguous).toggleStyle(.checkbox)
                        }
                        HStack(spacing: 12) {
                            Text("生成数量")
                            Picker("", selection: $count) {
                                ForEach([1, 3, 5, 10], id: \.self) { Text("\($0) 个").tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .fixedSize()
                            .labelsHidden()
                            Spacer()
                            Button {
                                generate(recordToHistory: true)
                            } label: {
                                Label("重新生成", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .buttonStyle(.bordered)
                            .keyboardShortcut(appState.selection == .password ? KeyboardShortcut("g", modifiers: .command) : nil)

                            Button {
                                generate(recordToHistory: true)
                                if !passwords.isEmpty {
                                    copyText(passwords.joined(separator: "\n"))
                                    copiedFeedback = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copiedFeedback = false }
                                }
                            } label: {
                                Label(copiedFeedback ? "已生成并复制" : "生成并复制",
                                      systemImage: copiedFeedback ? "checkmark" : "doc.on.doc")
                            }
                            .buttonStyle(.borderedProminent)

                            Button {
                                guard !passwords.isEmpty else { return }
                                copyText(passwords.joined(separator: "\n"))
                                recordPasswords(passwords)
                            } label: {
                                Label("复制", systemImage: "doc.on.doc")
                            }
                            .buttonStyle(.bordered)
                            .disabled(passwords.isEmpty)
                            .help("复制到剪贴板并保存到历史记录")
                        }
                    }
                    .padding(6)
                }

                if !error.isEmpty {
                    Text(error).font(.callout).foregroundStyle(.red)
                }

                if !passwords.isEmpty {
                    GroupBox("结果") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(passwords.enumerated()), id: \.offset) { idx, pw in
                                HStack(spacing: 8) {
                                    Text(pw)
                                        .font(.system(size: 15, design: .monospaced))
                                        .textSelection(.enabled)
                                    Spacer()
                                    Button {
                                        copyText(pw)
                                        recordPasswords([pw])
                                        copiedIndex = idx
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                            if copiedIndex == idx { copiedIndex = nil }
                                        }
                                    } label: {
                                        Image(systemName: copiedIndex == idx ? "checkmark" : "doc.on.doc")
                                            .foregroundStyle(copiedIndex == idx ? Color.green : Color.primary)
                                    }
                                    .buttonStyle(.borderless)
                                    .help("复制并保存到历史记录")
                                }
                                .padding(.vertical, 3)
                                .padding(.horizontal, 6)
                                .background(Color(nsColor: .textBackgroundColor))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            HStack(spacing: 10) {
                                Text("强度：")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                ProgressView(value: min(entropy / 128.0, 1.0))
                                    .tint(strength.color)
                                    .frame(width: 160)
                                Text(strength.label)
                                    .font(.callout.bold())
                                    .foregroundStyle(strength.color)
                                Text(String(format: "（约 %.0f bit 熵）", entropy))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.top, 4)
                        }
                        .padding(6)
                    }
                }

                // 历史记录
                GroupBox {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("历史记录（\(history.count) 条）")
                                .font(.callout.weight(.medium))
                            Spacer()
                            if !history.isEmpty {
                                CopyButton(text: history.map(\.value).joined(separator: "\n"), label: "复制全部")
                                    .buttonStyle(.borderless)
                                    .font(.caption)
                                Button {
                                    clearHistory()
                                } label: {
                                    Label("清空记录", systemImage: "trash")
                                }
                                .buttonStyle(.borderless)
                                .font(.caption)
                                .foregroundStyle(.red)
                            }
                        }

                        if history.isEmpty {
                            Text("暂无记录。点击「重新生成」「生成并复制」或复制当前结果时会自动保留（本地持久化，最多 \(Self.maxHistoryCount) 条）。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 4)
                        } else {
                            LazyVStack(spacing: 4) {
                                ForEach(history) { item in
                                    HStack(spacing: 8) {
                                        Text(Self.timeFormatter.string(from: item.createdAt))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.tertiary)
                                            .frame(width: 96, alignment: .leading)
                                        Text(item.value)
                                            .font(.system(size: 13, design: .monospaced))
                                            .textSelection(.enabled)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                        Text("\(item.length) 位")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                        CopyButton(text: item.value, compact: true)
                                            .buttonStyle(.borderless)
                                        Button {
                                            deleteRecord(item)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.borderless)
                                        .help("删除此条记录")
                                    }
                                    .padding(.vertical, 3)
                                    .padding(.horizontal, 6)
                                    .background(Color(nsColor: .textBackgroundColor))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                            }
                        }
                    }
                    .padding(6)
                }

                Text("拖动滑块或切换字符选项只实时预览，不会刷屏污染历史记录；主动生成或复制时自动保存至本机。使用 SecRandomCopyBytes 加密级随机源。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .onAppear {
            loadHistory()
            if passwords.isEmpty { generate(recordToHistory: false) }
        }
        .onChange(of: length) { _, _ in generate(recordToHistory: false) }
        .onChange(of: useUpper) { _, _ in generate(recordToHistory: false) }
        .onChange(of: useLower) { _, _ in generate(recordToHistory: false) }
        .onChange(of: useDigits) { _, _ in generate(recordToHistory: false) }
        .onChange(of: useSymbols) { _, _ in generate(recordToHistory: false) }
        .onChange(of: excludeAmbiguous) { _, _ in generate(recordToHistory: false) }
        .onChange(of: count) { _, _ in generate(recordToHistory: false) }
    }

    // MARK: - 历史记录持久化

    private func loadHistory() {
        guard let data = UserDefaults.standard.data(forKey: Self.historyKey),
              let saved = try? JSONDecoder().decode([PasswordRecord].self, from: data) else {
            return
        }
        history = saved
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: Self.historyKey)
        }
    }

    private func recordPasswords(_ list: [String]) {
        guard !list.isEmpty else { return }
        let now = Date()
        let ent = entropy
        var newEntries: [PasswordRecord] = []
        for pw in list {
            if let top = history.first, top.value == pw, newEntries.isEmpty {
                continue
            }
            if newEntries.contains(where: { $0.value == pw }) {
                continue
            }
            newEntries.append(PasswordRecord(value: pw, createdAt: now, length: pw.count, entropy: ent))
        }
        guard !newEntries.isEmpty else { return }
        history.insert(contentsOf: newEntries, at: 0)
        if history.count > Self.maxHistoryCount {
            history = Array(history.prefix(Self.maxHistoryCount))
        }
        saveHistory()
    }

    private func deleteRecord(_ item: PasswordRecord) {
        history.removeAll { $0.id == item.id }
        saveHistory()
    }

    private func clearHistory() {
        history = []
        UserDefaults.standard.removeObject(forKey: Self.historyKey)
    }

    // MARK: - 生成逻辑

    private var selectedClasses: [String] {
        var classes: [String] = []
        if useUpper { classes.append(upperSet) }
        if useLower { classes.append(lowerSet) }
        if useDigits { classes.append(digitSet) }
        if useSymbols { classes.append(symbolSet) }
        if excludeAmbiguous {
            classes = classes.map { String($0.filter { !ambiguous.contains($0) }) }
        }
        return classes.filter { !$0.isEmpty }
    }

    private var entropy: Double {
        let pool = selectedClasses.joined().count
        guard pool > 1 else { return 0 }
        return length * log2(Double(pool))
    }

    private var strength: (label: String, color: Color) {
        switch entropy {
        case ..<45:  return ("弱", .red)
        case ..<65:  return ("中", .orange)
        case ..<90:  return ("强", .green)
        default:     return ("极强", .teal)
        }
    }

    private func generate(recordToHistory: Bool) {
        let classes = selectedClasses
        guard !classes.isEmpty else {
            error = "请至少勾选一种字符类型"
            passwords = []
            return
        }
        error = ""
        let pool = Array(classes.joined())
        let len = Int(length)
        var result: [String] = []
        for _ in 0..<count {
            var chars: [Character] = []
            for cls in classes.prefix(len) {
                let arr = Array(cls)
                chars.append(arr[secureRandomInt(below: arr.count)])
            }
            while chars.count < len {
                chars.append(pool[secureRandomInt(below: pool.count)])
            }
            if chars.count > 1 {
                for i in stride(from: chars.count - 1, to: 0, by: -1) {
                    chars.swapAt(i, secureRandomInt(below: i + 1))
                }
            }
            result.append(String(chars))
        }
        passwords = result
        if recordToHistory {
            recordPasswords(result)
        }
    }
}
