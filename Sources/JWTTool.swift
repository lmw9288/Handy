import SwiftUI

struct JWTToolView: View {
    struct StatusBadge: Identifiable {
        let id = UUID()
        let text: String
        let color: Color
    }

    @EnvironmentObject private var appState: AppState
    @State private var token = ""
    @State private var headerText = ""
    @State private var payloadText = ""
    @State private var headerPills: [(String, String)] = []
    @State private var signatureInfo = ""
    @State private var claims: [(String, String)] = []
    @State private var error = ""
    @State private var notices: [StatusBadge] = []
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
                PasteButton { s in
                    token = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    parse()
                }
                Button("清空") { token = ""; parse() }
                Spacer()
                Text("自动去除 Bearer / Authorization / 引号前缀 · 仅本地解码")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.bordered)

            MonoEditor(text: $token, placeholder: "粘贴 JWT（支持带 Bearer 前缀），形如 eyJhbGci….eyJzdWIi….签名")
                .frame(height: 86)

            if !error.isEmpty {
                Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            }

            if !headerPills.isEmpty || !notices.isEmpty || !signatureInfo.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(headerPills.enumerated()), id: \.offset) { _, pill in
                        Text("\(pill.0): \(pill.1)")
                            .font(.caption.monospaced())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.12))
                            .foregroundStyle(Color.accentColor)
                            .clipShape(Capsule())
                    }
                    if !signatureInfo.isEmpty {
                        Text(signatureInfo)
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color(nsColor: .controlBackgroundColor))
                            .foregroundStyle(.secondary)
                            .clipShape(Capsule())
                    }
                    ForEach(notices) { n in
                        Text(n.text)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(n.color)
                    }
                    Spacer()
                }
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
                        SendToMenu(text: payloadText, exclude: .jwt)
                            .font(.caption)
                        CopyButton(text: payloadText).buttonStyle(.borderless).font(.caption)
                    }
                    MonoEditor(text: $payloadText, placeholder: "解码后的 payload", readOnly: true)
                }
            }

            if !claims.isEmpty {
                GroupBox("关键声明") {
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(Array(claims.enumerated()), id: \.offset) { _, c in
                                ResultRow(label: c.0, value: c.1)
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 200)
                }
            }
        }
        .padding(16)
        .onChange(of: token) { _, _ in debouncer.run(after: 0.12) { parse() } }
        .onToolInput(.jwt, appState: appState) { text in
            token = text.trimmingCharacters(in: .whitespacesAndNewlines)
            parse()
        }
    }

    private func cleanToken(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.lowercased().hasPrefix("authorization:") {
            t = String(t.dropFirst("authorization:".count)).trimmingCharacters(in: .whitespaces)
        }
        if t.lowercased().hasPrefix("bearer ") {
            t = String(t.dropFirst(7)).trimmingCharacters(in: .whitespaces)
        }
        if (t.hasPrefix("\"") && t.hasSuffix("\"")) || (t.hasPrefix("'") && t.hasSuffix("'")) {
            t = String(t.dropFirst().dropLast())
        }
        return t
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

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let mins = (total % 3_600) / 60
        let secs = total % 60
        var parts: [String] = []
        if days > 0 { parts.append("\(days) 天") }
        if hours > 0 { parts.append("\(hours) 小时") }
        if mins > 0 { parts.append("\(mins) 分钟") }
        if days == 0 && hours == 0 { parts.append("\(secs) 秒") }
        return parts.joined(separator: " ")
    }

    private func parse() {
        headerText = ""; payloadText = ""; claims = []; error = ""
        headerPills = []; signatureInfo = ""; notices = []

        let t = cleanToken(token)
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

        if let hObj = try? JSONSerialization.jsonObject(with: hData) as? [String: Any] {
            for key in ["alg", "typ", "kid"] {
                if let val = hObj[key] { headerPills.append((key, "\(val)")) }
            }
        }
        if parts.count >= 3, !parts[2].isEmpty, let sigData = base64URLDecode(parts[2]) {
            signatureInfo = "签名段 \(sigData.count) 字节（未验签）"
        } else {
            signatureInfo = "无签名段"
        }

        guard let obj = try? JSONSerialization.jsonObject(with: pData) as? [String: Any] else {
            error = "payload 不是 JSON 对象"
            return
        }

        let now = Date()
        var rows: [(String, String)] = []
        let known = ["iss", "sub", "aud", "exp", "nbf", "iat", "jti", "scope"]
        for key in known where obj[key] != nil {
            if ["exp", "nbf", "iat"].contains(key), let ts = (obj[key] as? NSNumber)?.doubleValue {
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

        var statusList: [StatusBadge] = []
        if let nbf = (obj["nbf"] as? NSNumber)?.doubleValue {
            let nbfDate = Date(timeIntervalSince1970: nbf)
            if nbfDate > now {
                statusList.append(StatusBadge(
                    text: "⚠ 尚未生效（\(formatDuration(nbfDate.timeIntervalSince(now)))后生效）",
                    color: .orange
                ))
            }
        }
        if let exp = (obj["exp"] as? NSNumber)?.doubleValue {
            let expDate = Date(timeIntervalSince1970: exp)
            if expDate < now {
                statusList.append(StatusBadge(
                    text: "✗ 已过期 \(formatDuration(now.timeIntervalSince(expDate)))",
                    color: .red
                ))
            } else {
                statusList.append(StatusBadge(
                    text: "✓ 剩余 \(formatDuration(expDate.timeIntervalSince(now)))",
                    color: .green
                ))
            }
        }
        notices = statusList
    }
}
