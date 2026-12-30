import SwiftUI
import Security

struct UUIDToolView: View {
    @State private var count = 1
    @State private var uppercase = false
    @State private var stripHyphen = false
    @State private var wrapBraces = false
    @State private var items: [String] = []

    @State private var shortLength: Double = 12
    @State private var shortId = ""

    @State private var minValue = "1"
    @State private var maxValue = "100"
    @State private var randomInt = ""
    @State private var intError = ""

    private let base62 = Array("0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ToolHeader(tool: .uuid)

                GroupBox("UUID v4") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 16) {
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
                                Label("生成", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .buttonStyle(.borderedProminent)
                            CopyButton(text: items.joined(separator: "\n")).buttonStyle(.bordered)
                        }
                        if !items.isEmpty {
                            VStack(spacing: 4) {
                                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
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

                GroupBox("短 ID（Base62）") {
                    HStack(spacing: 12) {
                        Text("长度 \(Int(shortLength))")
                            .font(.callout.monospacedDigit())
                            .frame(width: 74, alignment: .leading)
                        Slider(value: $shortLength, in: 4...40, step: 1)
                            .frame(maxWidth: 260)
                        Button("生成") {
                            shortId = (0..<Int(shortLength))
                                .map { _ in String(base62[secureRandom(below: base62.count)]) }
                                .joined()
                        }
                        .buttonStyle(.bordered)
                        if !shortId.isEmpty {
                            Text(shortId)
                                .font(.system(size: 15, design: .monospaced))
                                .textSelection(.enabled)
                            CopyButton(text: shortId, compact: true).buttonStyle(.borderless)
                        }
                        Spacer()
                    }
                    .padding(6)
                }

                GroupBox("随机整数") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Text("范围").font(.callout).foregroundStyle(.secondary)
                            TextField("最小", text: $minValue)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 110)
                            Text("~").foregroundStyle(.secondary)
                            TextField("最大", text: $maxValue)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 110)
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
                        if !intError.isEmpty {
                            Text(intError).font(.caption).foregroundStyle(.red)
                        }
                    }
                    .padding(6)
                }

                Text("UUID 使用系统 `UUID()`（RFC 4122 v4，基于系统随机源）；短 ID 与随机整数使用 SecRandomCopyBytes 拒绝采样，避免取模偏差。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .onAppear { if items.isEmpty { generateUUIDs() } }
    }

    private func generateUUIDs() {
        items = (0..<count).map { _ in
            var s = UUID().uuidString
            if stripHyphen { s = s.replacingOccurrences(of: "-", with: "") }
            if uppercase { s = s.uppercased() }
            if wrapBraces { s = "{" + s + "}" }
            return s
        }
    }

    private func generateInt() {
        intError = ""
        randomInt = ""
        guard let lo = Int64(minValue), let hi = Int64(maxValue) else {
            intError = "请输入整数"
            return
        }
        guard lo <= hi else {
            intError = "最小值不能大于最大值"
            return
        }
        let span = UInt64(hi - lo) + 1
        guard span > 0 else {
            intError = "区间过大，无法精确取值"
            return
        }
        let v = lo + Int64(secureRandomU64(below: span))
        randomInt = String(v)
    }

    private func secureRandomU64(below n: UInt64) -> UInt64 {
        guard n > 1 else { return 0 }
        var buf = [UInt8](repeating: 0, count: 8)
        var r: UInt64 = 0
        let limit = (UInt64.max &- (n - 1)) % n   // 比该值小的需丢弃
        repeat {
            _ = SecRandomCopyBytes(kSecRandomDefault, 8, &buf)
            r = buf.withUnsafeBytes { $0.load(as: UInt64.self) }
        } while r < limit
        return r % n
    }

    private func secureRandom(below n: Int) -> Int {
        guard n > 1 else { return 0 }
        let ub = UInt32(n)
        let limit = (UInt32(0) &- ub) % ub
        var r: UInt32 = 0
        repeat {
            _ = withUnsafeMutableBytes(of: &r) {
                SecRandomCopyBytes(kSecRandomDefault, 4, $0.baseAddress!)
            }
        } while r < limit
        return Int(r % ub)
    }
}