import SwiftUI

struct CodecToolView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case url = "URL"
        case base64 = "Base64"
        case unicode = "Unicode"
        case html = "HTML 实体"
        case urlQuery = "URL 参数"
        var id: String { rawValue }
    }

    enum Direction: String, CaseIterable, Identifiable {
        case encode = "编码"
        case decode = "解码"
        var id: String { rawValue }
    }

    struct QueryParam: Identifiable {
        let id: Int
        let key: String
        let value: String
    }

    @EnvironmentObject private var appState: AppState
    @State private var mode: Mode = .url
    @State private var direction: Direction = .encode
    @State private var plusAsSpace = true
    @State private var base64URLSafe = false
    @State private var input = ""
    @State private var output = ""
    @State private var queryBaseURL = ""
    @State private var queryParams: [QueryParam] = []
    @State private var status = ""
    @State private var statusIsError = false
    @State private var debouncer = Debouncer()

    private static let namedEntities: [(String, String)] = [
        ("&amp;", "&"),
        ("&lt;", "<"),
        ("&gt;", ">"),
        ("&quot;", "\""),
        ("&#39;", "'"),
        ("&apos;", "'"),
        ("&nbsp;", "\u{00A0}"),
        ("&copy;", "©"),
        ("&reg;", "®"),
        ("&trade;", "™")
    ]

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

                if mode != .urlQuery {
                    Picker("方向", selection: $direction) {
                        ForEach(Direction.allCases) { d in Text(d.rawValue).tag(d) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .labelsHidden()

                    Button("交换") {
                        let tmp = input
                        input = output
                        output = tmp
                        direction = (direction == .encode ? .decode : .encode)
                    }
                    .disabled(output.isEmpty)
                }

                Spacer()
                Button("清空") {
                    input = ""; output = ""; status = ""; queryParams = []; queryBaseURL = ""
                }
            }
            .buttonStyle(.bordered)

            // 模式专属选项
            if mode == .url {
                Toggle("+ 号视为空格（application/x-www-form-urlencoded）", isOn: $plusAsSpace)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            } else if mode == .base64 {
                Toggle("URL-safe（- _ 替换 + /，省略 = 填充）", isOn: $base64URLSafe)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

            if mode == .urlQuery {
                urlQueryView
            } else {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("输入").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            PasteButton { s in input = s }
                                .buttonStyle(.borderless).font(.caption)
                        }
                        MonoEditor(text: $input, placeholder: "输入待处理的文本（自动实时转换）…")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("结果").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            SendToMenu(text: output, exclude: .codec)
                                .font(.caption)
                            CopyButton(text: output).buttonStyle(.borderless).font(.caption)
                        }
                        MonoEditor(text: $output, placeholder: "处理结果", readOnly: true)
                    }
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
        .onChange(of: input) { _, _ in debouncer.run(after: 0.12) { run() } }
        .onChange(of: mode) { _, _ in run() }
        .onChange(of: direction) { _, _ in run() }
        .onChange(of: plusAsSpace) { _, _ in run() }
        .onChange(of: base64URLSafe) { _, _ in run() }
        .onToolInput(.codec, appState: appState) { text in
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = t.lowercased()
            if (lower.hasPrefix("http://") || lower.hasPrefix("https://")), t.contains("?"), t.contains("=") {
                mode = .urlQuery
            } else if t.range(of: #"%[0-9A-Fa-f]{2}"#, options: .regularExpression) != nil {
                mode = .url
                direction = .decode
            }
            input = text
            run()
        }
    }

    private var urlQueryView: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("URL 或查询字符串").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    PasteButton { s in input = s.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .buttonStyle(.borderless).font(.caption)
                }
                MonoEditor(text: $input, placeholder: "https://example.com/search?q=%E6%89%8B%E8%BE%B9&page=1 或 a=1&b=2")
                    .frame(height: 84)
            }

            if !queryBaseURL.isEmpty {
                ResultRow(label: "基础地址", value: queryBaseURL)
            }

            HStack(spacing: 12) {
                GroupBox("参数列表（\(queryParams.count) 项）") {
                    ScrollView {
                        VStack(spacing: 3) {
                            if queryParams.isEmpty {
                                Text("暂无参数")
                                    .font(.callout).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(6)
                            } else {
                                ForEach(queryParams) { p in
                                    ResultRow(label: p.key, value: p.value)
                                }
                            }
                        }
                        .padding(6)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("JSON 视图").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        SendToMenu(text: output, exclude: .codec)
                            .font(.caption)
                        CopyButton(text: output).buttonStyle(.borderless).font(.caption)
                    }
                    MonoEditor(text: $output, placeholder: "参数 JSON", readOnly: true)
                }
                .frame(maxWidth: 320)
            }
        }
    }

    private var modeHint: String {
        switch mode {
        case .url:      return "URL 编码遵循 RFC 3986（同 encodeURIComponent），仅保留 A-Z a-z 0-9 - _ . ~"
        case .base64:   return "Base64 按 UTF-8 编码；解码自动兼容 URL-safe 变体（- _）与缺失的 = 填充"
        case .unicode:  return "Unicode 编码把非 ASCII 字符转为 \\uXXXX（含代理对）；解码还原 \\uXXXX 序列"
        case .html:     return "HTML 实体编码转义 & < > \" '；解码支持常见命名实体与 &#DDD; / &#xHHH; 数字实体"
        case .urlQuery: return "自动拆解完整 URL 或查询串，支持同名多值参数并生成 JSON 视图"
        }
    }

    private func run() {
        guard !input.isEmpty else {
            output = ""; status = ""; queryParams = []; queryBaseURL = ""; return
        }
        let encode = (direction == .encode)
        switch mode {
        case .url:
            if encode {
                var allowed = CharacterSet.alphanumerics
                allowed.insert(charactersIn: "-_.~")
                var encoded = input.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
                if plusAsSpace { encoded = encoded.replacingOccurrences(of: "%20", with: "+") }
                output = encoded
                ok("已按 RFC 3986 编码")
            } else {
                let prepared = plusAsSpace ? input.replacingOccurrences(of: "+", with: " ") : input
                if let s = prepared.removingPercentEncoding {
                    output = s
                    ok("已解码")
                } else {
                    output = ""
                    fail("URL 解码失败：存在非法的 % 转义序列")
                }
            }
        case .base64:
            if encode {
                var s = Data(input.utf8).base64EncodedString()
                if base64URLSafe {
                    s = s.replacingOccurrences(of: "+", with: "-")
                        .replacingOccurrences(of: "/", with: "_")
                        .replacingOccurrences(of: "=", with: "")
                }
                output = s
                ok(base64URLSafe ? "已编码为 Base64URL" : "已编码为 Base64")
            } else {
                var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "-", with: "+")
                    .replacingOccurrences(of: "_", with: "/")
                s = s.filter { !$0.isWhitespace }
                let pad = s.count % 4
                if pad > 0 { s += String(repeating: "=", count: 4 - pad) }
                if let d = Data(base64Encoded: s), let t = String(data: d, encoding: .utf8) {
                    output = t
                    ok("已解码（UTF-8，\(d.count) 字节）")
                } else {
                    output = ""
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
        case .html:
            if encode {
                var out = ""
                out.reserveCapacity(input.count)
                for ch in input {
                    switch ch {
                    case "&":  out += "&amp;"
                    case "<":  out += "&lt;"
                    case ">":  out += "&gt;"
                    case "\"": out += "&quot;"
                    case "'":  out += "&#39;"
                    default:   out.append(ch)
                    }
                }
                output = out
                ok("已转义为 HTML 实体")
            } else {
                output = decodeHTML(input)
                ok("已解码 HTML 实体")
            }
        case .urlQuery:
            parseURLQuery(input)
        }
    }

    private func decodeHTML(_ s: String) -> String {
        var out = s
        // 先替换数字实体（&#xHHH; 与 &#DDD;）
        if let re = try? NSRegularExpression(pattern: #"&#(x[0-9A-Fa-f]+|\d+);"#) {
            let ns = out as NSString
            let matches = re.matches(in: out, range: NSRange(location: 0, length: ns.length))
            var mutable = out
            for m in matches.reversed() {
                let code = ns.substring(with: m.range(at: 1))
                let val: UInt32? = code.hasPrefix("x") || code.hasPrefix("X")
                    ? UInt32(code.dropFirst(), radix: 16)
                    : UInt32(code, radix: 10)
                if let val, let scalar = Unicode.Scalar(val), let range = Range(m.range, in: mutable) {
                    mutable.replaceSubrange(range, with: String(scalar))
                }
            }
            out = mutable
        }
        // 最后替换命名实体（&amp; 放到最后避免二次解码）
        for (entity, ch) in Self.namedEntities where entity != "&amp;" {
            out = out.replacingOccurrences(of: entity, with: ch)
        }
        out = out.replacingOccurrences(of: "&amp;", with: "&")
        return out
    }

    private func parseURLQuery(_ raw: String) {
        queryParams = []
        queryBaseURL = ""
        output = ""
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var queryString = trimmed
        if let qIdx = trimmed.firstIndex(of: "?") {
            queryBaseURL = String(trimmed[..<qIdx])
            let afterQ = trimmed[trimmed.index(after: qIdx)...]
            if let hashIdx = afterQ.firstIndex(of: "#") {
                queryString = String(afterQ[..<hashIdx])
            } else {
                queryString = String(afterQ)
            }
        } else if trimmed.hasPrefix("?") {
            queryString = String(trimmed.dropFirst())
        }

        let pairs = queryString.components(separatedBy: "&").filter { !$0.isEmpty }
        var dict: [String: Any] = [:]
        var rows: [QueryParam] = []

        func decodePart(_ p: String) -> String {
            let plus = p.replacingOccurrences(of: "+", with: " ")
            return plus.removingPercentEncoding ?? plus
        }

        for (idx, pair) in pairs.enumerated() {
            let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let k = decodePart(String(kv[0]))
            let v = kv.count > 1 ? decodePart(String(kv[1])) : ""
            rows.append(QueryParam(id: idx, key: k, value: v))
            if let existing = dict[k] {
                if var arr = existing as? [String] {
                    arr.append(v)
                    dict[k] = arr
                } else {
                    dict[k] = ["\(existing)", v]
                }
            } else {
                dict[k] = v
            }
        }
        queryParams = rows
        if let d = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
           let json = String(data: d, encoding: .utf8) {
            output = json
        }
        ok("已解析 \(rows.count) 个参数")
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
                                continue
                            }
                        } else if (0xD800...0xDBFF).contains(v) {
                            pendingHigh = v
                        } else if (0xDC00...0xDFFF).contains(v) {
                            result += "\\u\(hex)"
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
            output = ""
            fail("未找到合法的 \\uXXXX 序列")
        } else {
            output = result
            ok("已解码 \(converted) 个转义序列")
        }
    }

    private func ok(_ msg: String) { statusIsError = false; status = "✓ " + msg }
    private func fail(_ msg: String) { statusIsError = true; status = "✗ " + msg }
}
