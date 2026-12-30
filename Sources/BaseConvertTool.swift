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

// MARK: - 视图

struct BaseConvertToolView: View {
    private let bases = [2, 8, 10, 16, 36]

    @State private var input = ""
    @State private var inputBase = 0          // 0 = 自动识别
    @State private var error = ""
    @State private var results: [(Int, String)] = []
    @State private var detectedNote = ""
    @State private var debouncer = Debouncer()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolHeader(tool: .baseConvert)

            HStack(spacing: 10) {
                TextField("输入数字，如 255 / 0xFF / 0b1010 / 1a", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .onSubmit { convert() }
                Picker("输入进制", selection: $inputBase) {
                    Text("自动").tag(0)
                    ForEach(bases, id: \.self) { b in Text("\(b)").tag(b) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .labelsHidden()
                Button("清空") { input = ""; results = []; error = "" }
                    .buttonStyle(.bordered)
            }

            if !error.isEmpty {
                Text(error).font(.callout).foregroundStyle(.red)
            }
            if !detectedNote.isEmpty {
                Text(detectedNote).font(.caption).foregroundStyle(.secondary)
            }

            GroupBox("换算结果") {
                VStack(spacing: 2) {
                    if results.isEmpty {
                        Text("输入后自动换算")
                            .font(.callout).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                    } else {
                        ForEach(Array(results.enumerated()), id: \.offset) { _, item in
                            ResultRow(label: "\(item.0) 进制", value: item.1)
                        }
                    }
                }
                .padding(6)
            }

            Text("支持任意长度整数（不做 64 位截断）；前缀 0x / 0b / 0o 与下划线分隔可自动识别，也支持负数。")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()
        }
        .padding(16)
        .onChange(of: input) { _, _ in debouncer.run(after: 0.12) { convert() } }
        .onChange(of: inputBase) { _, _ in convert() }
    }

    private func convert() {
        results = []
        error = ""
        detectedNote = ""

        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        var base = inputBase
        let signed = text.hasPrefix("-") ? "-" : ""
        if !signed.isEmpty { text.removeFirst() }

        if base == 0 {
            let lower = text.lowercased()
            if lower.hasPrefix("0x") { base = 16; text = String(text.dropFirst(2)) }
            else if lower.hasPrefix("0b") { base = 2; text = String(text.dropFirst(2)) }
            else if lower.hasPrefix("0o") { base = 8; text = String(text.dropFirst(2)) }
            else {
                // 含字母按 16 进制，纯数字按 10 进制
                let hasLetter = text.rangeOfCharacter(from: CharacterSet.letters) != nil
                base = hasLetter ? 16 : 10
            }
            detectedNote = "自动识别为 \(base) 进制"
        }

        guard let parsed = parseBig(signed + text, base: base) else {
            error = "「\(input)」不是合法的 \(base) 进制整数"
            return
        }
        let sign = parsed.negative && !parsed.digits.isEmpty ? "-" : ""
        results = bases.map { b in (b, sign + bigToString(parsed.digits, base: b)) }
    }
}