import SwiftUI

struct JWTToolView: View {
    @State private var token = ""
    @State private var headerText = ""
    @State private var payloadText = ""
    @State private var claims: [(String, String)] = []
    @State private var error = ""
    @State private var expiryNote = ""
    @State private var expiryColor = Color.secondary
    @State private var debouncer = Debouncer()

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = .current
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolHeader(tool: .jwt)

            HStack(spacing: 10) {
                Button("粘贴") {
                    if let s = NSPasteboard.general.string(forType: .string) {
                        token = s.trimmingCharacters(in: .whitespacesAndNewlines)
                        parse()
                    }
                }
                Button("清空") { token = ""; parse() }
                Spacer()
                Text("仅本地解码，不校验签名")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.bordered)

            MonoEditor(text: $token, placeholder: "粘贴 JWT，形如 eyJhbGci….eyJzdWIi….签名")
                .frame(height: 90)

            if !error.isEmpty {
                Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            }
            if !expiryNote.isEmpty {
                Text(expiryNote).font(.callout).foregroundStyle(expiryColor)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Header").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        CopyButton(text: headerText).buttonStyle(.borderless).font(.caption)
                    }
                    MonoEditor(text: $headerText, placeholder: "解码后的 header", readOnly: true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Payload").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        CopyButton(text: payloadText).buttonStyle(.borderless).font(.caption)
                    }
                    MonoEditor(text: $payloadText, placeholder: "解码后的 payload", readOnly: true)
                }
            }

            if !claims.isEmpty {
                GroupBox("关键声明") {
                    VStack(spacing: 2) {
                        ForEach(Array(claims.enumerated()), id: \.offset) { _, c in
                            ResultRow(label: c.0, value: c.1)
                        }
                    }
                    .padding(6)
                }
            }
            Spacer()
        }
        .padding(16)
        .onChange(of: token) { _, _ in debouncer.run(after: 0.12) { parse() } }
    }

    private func base64URLDecode(_ s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        t = t.filter { !$0.isWhitespace }
        let pad = t.count % 4
        if pad > 0 { t += String(repeating: "=", count: 4 - pad) }
        return Data(base64Encoded: t)
    }

    private func pretty(_ data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data),
              let d = try? JSONSerialization.data(withJSONObject: obj,
                                                  options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys]) else {
            return String(data: data, encoding: .utf8)
        }
        return String(data: d, encoding: .utf8)
    }

    private func parse() {
        headerText = ""; payloadText = ""; claims = []; error = ""; expiryNote = ""

        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let parts = t.components(separatedBy: ".")
        guard parts.count >= 2 else {
            error = "不是合法 JWT：至少需要 header 与 payload 两段（用 . 分隔）"
            return
        }
        guard let hData = base64URLDecode(parts[0]), let pData = base64URLDecode(parts[1]) else {
            error = "Base64URL 解码失败，请检查粘贴是否完整"
            return
        }
        headerText = pretty(hData) ?? ""
        payloadText = pretty(pData) ?? ""

        guard let obj = try? JSONSerialization.jsonObject(with: pData) as? [String: Any] else {
            error = "payload 不是 JSON 对象"
            return
        }

        let now = Date()
        var rows: [(String, String)] = []
        let known = ["iss", "sub", "aud", "exp", "nbf", "iat", "jti", "scope"]
        for key in known where obj[key] != nil {
            if ["exp", "nbf", "iat"].contains(key), let ts = obj[key] as? Double {
                let d = Date(timeIntervalSince1970: ts)
                rows.append((key, "\(Self.dateFormatter.string(from: d))（\(Int(ts))）"))
            } else if let s = obj[key] as? String {
                rows.append((key, s))
            } else if let arr = obj[key] as? [Any] {
                rows.append((key, arr.map { "\($0)" }.joined(separator: ", ")))
            } else {
                rows.append((key, "\(obj[key]!)"))
            }
        }
        let extras = obj.keys.filter { !known.contains($0) }.sorted()
        for key in extras {
            rows.append((key, "\(obj[key]!)"))
        }
        claims = rows

        if let exp = obj["exp"] as? Double {
            let expDate = Date(timeIntervalSince1970: exp)
            if expDate < now {
                expiryColor = .red
                expiryNote = "✗ 已过期（\(Self.dateFormatter.string(from: expDate))）"
            } else {
                let mins = Int(expDate.timeIntervalSince(now) / 60)
                expiryColor = .green
                expiryNote = "✓ 有效，剩余 \(mins) 分钟（至 \(Self.dateFormatter.string(from: expDate))）"
            }
        }
        if let nbf = obj["nbf"] as? Double, Date(timeIntervalSince1970: nbf) > now {
            expiryColor = .orange
            expiryNote = "⚠ 尚未生效（生效于 \(Self.dateFormatter.string(from: Date(timeIntervalSince1970: nbf)))）"
        }
    }
}