import SwiftUI
import Security

struct PasswordToolView: View {
    @State private var length: Double = 16
    @State private var useUpper = true
    @State private var useLower = true
    @State private var useDigits = true
    @State private var useSymbols = true
    @State private var excludeAmbiguous = false
    @State private var count = 1
    @State private var passwords: [String] = []
    @State private var error = ""

    private let upperSet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    private let lowerSet = "abcdefghijklmnopqrstuvwxyz"
    private let digitSet = "0123456789"
    private let symbolSet = "!@#$%^&*()-_=+[]{}<>?/~"
    private let ambiguous = Set("Il1O0|")

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ToolHeader(tool: .password)

            GroupBox("选项") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Text("长度：\(Int(length))")
                            .font(.callout.monospacedDigit())
                            .frame(width: 70, alignment: .leading)
                        Slider(value: $length, in: 4...64, step: 1)
                            .frame(maxWidth: 360)
                        Stepper("", value: $length, in: 4...64)
                            .labelsHidden()
                    }
                    HStack(spacing: 18) {
                        Toggle("大写 A-Z", isOn: $useUpper).toggleStyle(.checkbox)
                        Toggle("小写 a-z", isOn: $useLower).toggleStyle(.checkbox)
                        Toggle("数字 0-9", isOn: $useDigits).toggleStyle(.checkbox)
                        Toggle("符号 !@#$…", isOn: $useSymbols).toggleStyle(.checkbox)
                        Toggle("排除易混淆字符 (I l 1 O 0 |)", isOn: $excludeAmbiguous).toggleStyle(.checkbox)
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
                            generate()
                        } label: {
                            Label("生成", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut("g", modifiers: .command)
                        CopyButton(text: passwords.joined(separator: "\n"))
                            .buttonStyle(.bordered)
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
                        ForEach(Array(passwords.enumerated()), id: \.offset) { _, pw in
                            HStack(spacing: 8) {
                                Text(pw)
                                    .font(.system(size: 15, design: .monospaced))
                                    .textSelection(.enabled)
                                Spacer()
                                CopyButton(text: pw, compact: true)
                                    .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 3)
                            .padding(.horizontal, 6)
                            .background(Color(nsColor: .textBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        HStack(spacing: 8) {
                            Text("强度：")
                                .font(.callout)
                                .foregroundStyle(.secondary)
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

            Text("使用 SecRandomCopyBytes（系统加密级随机源）生成，保证每个勾选的字符类至少出现一次；熵按 长度 × log₂(字符池大小) 估算。")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()
        }
        .padding(16)
        .onAppear { if passwords.isEmpty { generate() } }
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

    private func generate() {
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
            // 每个字符类至少一个
            for cls in classes.prefix(len) {
                chars.append(Array(cls)[secureRandom(below: cls.count)])
            }
            while chars.count < len {
                chars.append(pool[secureRandom(below: pool.count)])
            }
            // Fisher–Yates 洗牌（同样使用加密级随机）
            if chars.count > 1 {
                for i in stride(from: chars.count - 1, to: 0, by: -1) {
                    chars.swapAt(i, secureRandom(below: i + 1))
                }
            }
            result.append(String(chars))
        }
        passwords = result
    }

    /// 加密级均匀随机整数 [0, n)，拒绝采样消除取模偏差
    private func secureRandom(below n: Int) -> Int {
        precondition(n > 0)
        let ub = UInt32(n)
        let min = (UInt32(0) &- ub) % ub  // 2^32 mod n
        var r: UInt32 = 0
        repeat {
            _ = withUnsafeMutableBytes(of: &r) {
                SecRandomCopyBytes(kSecRandomDefault, 4, $0.baseAddress!)
            }
        } while r < min
        return Int(r % ub)
    }
}