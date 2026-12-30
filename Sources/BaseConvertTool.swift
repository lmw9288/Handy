import SwiftUI

// MARK: - 任意精度进制换算（内部以 2^32 为基的小端数组）

private func digitValue(_ c: Character) -> Int? {
    if let v = c.wholeNumberValue, (0...9).contains(v) { return v }
    if let ascii = c.asciiValue, ascii >= 97, ascii <= 122 { return Int(ascii - 97) + 10 }
    return nil
}

private func digitChar(_ v: Int) -> Character {
    v < 10 ? Character(UnicodeScalar(UInt8(48 + v))) : Character(UnicodeScalar(UInt8(97 + v - 10)))
}

private func parseBig(_ raw: String, base: Int) -> (negative: Bool, digits: [UInt32])? {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: " ", with: "")
        .replacingOccurrences(of: "_", with: "")
        .replacingOccurrences(of: ",", with: "")
    guard !s.isEmpty else { return nil }
    var negative = false
    if s.hasPrefix("-") { negative = true; s.removeFirst() }
    else if s.hasPrefix("+") { s.removeFirst() }
    guard !s.isEmpty else { return nil }

    var num: [UInt32] = []
    for ch in s {
        guard let d = digitValue(Character(ch.lowercased())), d < base else { return nil }
        var carry = UInt64(d)
        var i = 0
        while i < num.count {
            let v = UInt64(num[i]) * UInt64(base) + carry
            num[i] = UInt32(truncatingIfNeeded: v)
            carry = v >> 32
            i += 1
        }
        while carry > 0 {
            num.append(UInt32(truncatingIfNeeded: carry))
            carry >>= 32
        }
    }
    return (negative, num)
}

private func bigToString(_ num: [UInt32], base: Int) -> String {
    if num.isEmpty { return "0" }
    var work = num
    var out: [Character] = []
    let b = UInt64(base)
    while !work.isEmpty {
        var rem: UInt64 = 0
        var i = work.count - 1
        while i >= 0 {
            let v = (rem << 32) | UInt64(work[i])
            work[i] = UInt32(truncatingIfNeeded: v / b)
            rem = v % b
            i -= 1
        }
        out.append(digitChar(Int(rem)))
        while let last = work.last, last == 0 { work.removeLast() }
    }
    return String(out.reversed())
}

private func groupFromRight(_ s: String, size: Int, separator: Character) -> String {
    guard s.count > size else { return s }
    var out: [Character] = []
    for (idx, ch) in s.reversed().enumerated() {
        if idx > 0 && idx % size == 0 { out.append(separator) }
        out.append(ch)
    }
    return String(out.reversed())
}

// MARK: - 视图

struct BaseConvertToolView: View {
    private let bases = [2, 8, 10, 16, 36]

    struct BaseRow: Identifiable {
        let base: Int
        let raw: String
        let display: String
        var id: Int { base }
    }

    @EnvironmentObject private var appState: AppState
    @State private var input = ""
    @State private var inputBase = 0          // 0 = 自动识别
    @State private var uppercase = true
    @State private var grouped = true
    @State private var error = ""
    @State private var results: [BaseRow] = []
    @State private var detectedNote = ""
    @State private var bitWidth = 0
    @State private var rawLiterals: (hex: String, bin: String, oct: String)?
    @State private var debouncer = Debouncer()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolHeader(tool: .baseConvert)

            HStack(spacing: 10) {
                TextField("输入数字，如 255 / 0xFF / 0b1010 / 1a", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .onSubmit { convert() }
                PasteButton { s in input = s.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .buttonStyle(.bordered)
                Picker("输入进制", selection: $inputBase) {
                    Text("自动").tag(0)
                    ForEach(bases, id: \.self) { b in Text("\(b)").tag(b) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .labelsHidden()
                Button("清空") {
                    input = ""; results = []; error = ""; detectedNote = ""; rawLiterals = nil
                }
                .buttonStyle(.bordered)
            }

            HStack(spacing: 16) {
                Toggle("大写字母", isOn: $uppercase).toggleStyle(.checkbox)
                Toggle("分组显示（复制仍为纯值）", isOn: $grouped).toggleStyle(.checkbox)
                if !detectedNote.isEmpty {
                    Text(detectedNote).font(.caption).foregroundStyle(.secondary)
                }
                if bitWidth > 0 {
                    Text("· 位宽 \(bitWidth) bit").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }

            if !error.isEmpty {
                Text(error).font(.callout).foregroundStyle(.red)
            }

            GroupBox("换算结果") {
                VStack(spacing: 4) {
                    if results.isEmpty {
                        Text("输入后自动换算")
                            .font(.callout).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                    } else {
                        ForEach(results) { item in
                            ResultRow(label: "\(item.base) 进制", value: item.display, copyValue: item.raw)
                        }
                        if let lit = rawLiterals {
                            Divider().padding(.vertical, 4)
                            HStack(spacing: 8) {
                                Text("快捷复制字面量")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                CopyButton(text: lit.hex, label: "0x 十六进制")
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                CopyButton(text: lit.bin, label: "0b 二进制")
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                CopyButton(text: lit.oct, label: "0o 八进制")
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                Spacer()
                            }
                        }
                    }
                }
                .padding(6)
            }

            Text("支持任意长度整数（不做 64 位截断）；自动识别 0x / 0b / 0o 前缀与下划线分隔，支持负数。")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()
        }
        .padding(16)
        .onChange(of: input) { _, _ in debouncer.run(after: 0.12) { convert() } }
        .onChange(of: inputBase) { _, _ in convert() }
        .onChange(of: uppercase) { _, _ in convert() }
        .onChange(of: grouped) { _, _ in convert() }
        .onToolInput(.baseConvert, appState: appState) { text in
            input = text.trimmingCharacters(in: .whitespacesAndNewlines)
            convert()
        }
    }

    private func convert() {
        results = []
        error = ""
        detectedNote = ""
        bitWidth = 0
        rawLiterals = nil

        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        var base = inputBase
        let signed = text.hasPrefix("-") ? "-" : ""
        if !signed.isEmpty { text.removeFirst() }
        else if text.hasPrefix("+") { text.removeFirst() }

        let lower = text.lowercased()
        if base == 0 {
            if lower.hasPrefix("0x") { base = 16; text = String(text.dropFirst(2)) }
            else if lower.hasPrefix("0b") { base = 2; text = String(text.dropFirst(2)) }
            else if lower.hasPrefix("0o") { base = 8; text = String(text.dropFirst(2)) }
            else {
                let hasLetter = text.rangeOfCharacter(from: .letters) != nil
                base = hasLetter ? 16 : 10
            }
            detectedNote = "自动识别为 \(base) 进制"
        } else {
            // 手动选了进制时，也容忍带对应前缀的粘贴
            if base == 16 && lower.hasPrefix("0x") { text = String(text.dropFirst(2)) }
            else if base == 2 && lower.hasPrefix("0b") { text = String(text.dropFirst(2)) }
            else if base == 8 && lower.hasPrefix("0o") { text = String(text.dropFirst(2)) }
        }

        guard let parsed = parseBig(signed + text, base: base) else {
            error = "「\(input)」不是合法的 \(base) 进制整数"
            return
        }
        let isNeg = parsed.negative && !parsed.digits.isEmpty
        let sign = isNeg ? "-" : ""

        let binBody = bigToString(parsed.digits, base: 2)
        bitWidth = parsed.digits.isEmpty ? 1 : binBody.count

        results = bases.map { b in
            var body = bigToString(parsed.digits, base: b)
            if uppercase && b > 10 { body = body.uppercased() }
            let raw = sign + body
            let display: String
            if grouped {
                switch b {
                case 2, 16: display = sign + groupFromRight(body, size: 4, separator: " ")
                case 10:    display = sign + groupFromRight(body, size: 3, separator: ",")
                default:    display = raw
                }
            } else {
                display = raw
            }
            return BaseRow(base: b, raw: raw, display: display)
        }

        let hexBody = uppercase ? bigToString(parsed.digits, base: 16).uppercased() : bigToString(parsed.digits, base: 16)
        let octBody = bigToString(parsed.digits, base: 8)
        rawLiterals = (
            hex: "\(sign)0x\(hexBody)",
            bin: "\(sign)0b\(binBody)",
            oct: "\(sign)0o\(octBody)"
        )
    }
}
