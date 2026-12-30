import SwiftUI

struct CodecToolView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case url = "URL"
        case base64 = "Base64"
        case unicode = "Unicode (\\uXXXX)"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .url
    @State private var input = ""
    @State private var output = ""
    @State private var status = ""
    @State private var statusIsError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolHeader(tool: .codec)

            HStack(spacing: 10) {
                Picker("类型", selection: $mode) {
                    ForEach(Mode.allCases) { m in Text(m.rawValue).tag(m) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .labelsHidden()

                Button("编码 →") { run(encode: true) }
                Button("← 解码") { run(encode: false) }
                Button("交换") { swap(&input, &output); status = "" }
                    .disabled(output.isEmpty)
                Spacer()
                Button("清空") { input = ""; output = ""; status = "" }
            }
            .buttonStyle(.bordered)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("输入").font(.caption).foregroundStyle(.secondary)
                    MonoEditor(text: $input, placeholder: "输入待处理的文本…")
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

            Text(modeHint)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
    }

    private var modeHint: String {
        switch mode {
        case .url:     return "URL 编码遵循 RFC 3986（同 encodeURIComponent），仅保留 A-Z a-z 0-9 - _ . ~"
        case .base64:  return "Base64 按 UTF-8 编码；解码自动兼容 URL-safe 变体（- _）与缺失的 = 填充"
        case .unicode: return "Unicode 编码把非 ASCII 字符转为 \\uXXXX（含代理对）；解码还原 \\uXXXX 序列"
        }
    }

    private func run(encode: Bool) {
        guard !input.isEmpty else {
            statusIsError = true; status = "请输入内容"; return
        }
        switch mode {
        case .url:
            if encode {
                var allowed = CharacterSet.alphanumerics
                allowed.insert(charactersIn: "-_.~")
                output = input.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
                ok("已按 RFC 3986 编码")
            } else if let s = input.removingPercentEncoding {
                output = s
                ok("已解码")
            } else {
                fail("URL 解码失败：存在非法的 % 转义序列")
            }
        case .base64:
            if encode {
                output = Data(input.utf8).base64EncodedString()
                ok("已编码为 Base64")
            } else {
                var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "-", with: "+")
                    .replacingOccurrences(of: "_", with: "/")
                s = s.filter { !$0.isWhitespace }
                let pad = s.count % 4
                if pad > 0 { s += String(repeating: "=", count: 4 - pad) }
                if let d = Data(base64Encoded: s), let t = String(data: d, encoding: .utf8) {
                    output = t
                    ok("已解码（UTF-8）")
                } else {
                    fail("Base64 解码失败：输入不是合法的 Base64，或结果不是 UTF-8 文本")
                }
            }
        case .unicode:
            if encode {
                var out = ""
                for scalar in input.unicodeScalars {
                    if scalar.value < 128 {
                        out.unicodeScalars.append(scalar)
                    } else if scalar.value <= 0xFFFF {
                        out += String(format: "\\u%04X", scalar.value)
                    } else {
                        let v = scalar.value - 0x10000
                        let hi = 0xD800 + (v >> 10)
                        let lo = 0xDC00 + (v & 0x3FF)
                        out += String(format: "\\u%04X\\u%04X", hi, lo)
                    }
                }
                output = out
                ok("已编码（非 ASCII → \\uXXXX）")
            } else {
                decodeUnicode(input)
            }
        }
    }

    private func decodeUnicode(_ s: String) {
        var result = ""
        var pendingHigh: UInt32? = nil
        var i = s.startIndex
        var converted = 0
        while i < s.endIndex {
            if s[i] == "\\", let u = s.index(i, offsetBy: 1, limitedBy: s.endIndex), u < s.endIndex, s[u] == "u" {
                let hexStart = s.index(u, offsetBy: 1)
                if let hexEnd = s.index(hexStart, offsetBy: 4, limitedBy: s.endIndex) {
                    let hex = String(s[hexStart..<hexEnd])
                    if let v = UInt32(hex, radix: 16) {
                        if let hi = pendingHigh {
                            if (0xDC00...0xDFFF).contains(v) {
                                let cp = 0x10000 + ((hi - 0xD800) << 10) + (v - 0xDC00)
                                if let sc = Unicode.Scalar(cp) { result.unicodeScalars.append(sc) }
                                pendingHigh = nil
                            } else {
                                result += "\\u\(String(format: "%04X", hi))"
                                pendingHigh = nil
                                continue // 当前 \u 序列重新处理
                            }
                        } else if (0xD800...0xDBFF).contains(v) {
                            pendingHigh = v
                        } else if (0xDC00...0xDFFF).contains(v) {
                            result += "\\u\(hex)" // 孤立低位代理，原样保留
                        } else if let sc = Unicode.Scalar(v) {
                            result.unicodeScalars.append(sc)
                        }
                        converted += 1
                        i = hexEnd
                        continue
                    }
                }
            }
            result.append(s[i])
            i = s.index(after: i)
        }
        if let hi = pendingHigh { result += "\\u\(String(format: "%04X", hi))" }
        if converted == 0 {
            fail("未找到合法的 \\uXXXX 序列")
        } else {
            output = result
            ok("已解码 \(converted) 个转义序列")
        }
    }

    private func ok(_ msg: String) { statusIsError = false; status = "✓ " + msg }
    private func fail(_ msg: String) { statusIsError = true; status = "✗ " + msg }
}