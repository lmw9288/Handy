import SwiftUI

struct DiffToolView: View {
    enum Kind { case same, added, removed }

    struct Row: Identifiable {
        let id: Int
        let kind: Kind
        let leftNo: Int?
        let rightNo: Int?
        let text: String
    }

    @State private var left = ""
    @State private var right = ""
    @State private var rows: [Row] = []
    @State private var ignoreWhitespace = true
    @State private var ignoreCase = false
    @State private var summary = ""
    @State private var truncated = false
    @State private var debouncer = Debouncer()
    @State private var requestID = 0
    @State private var isComputing = false

    private let lineLimit = 2000

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolHeader(tool: .diff)

            HStack(spacing: 10) {
                Toggle("忽略首尾空白", isOn: $ignoreWhitespace)
                    .toggleStyle(.checkbox)
                Toggle("忽略大小写", isOn: $ignoreCase)
                    .toggleStyle(.checkbox)
                Divider().frame(height: 16)
                Button("交换左右") { let t = left; left = right; right = t }
                Button("清空") { left = ""; right = "" }
                Spacer()
                if isComputing {
                    ProgressView().controlSize(.small)
                }
                if !summary.isEmpty {
                    Text(summary).font(.callout).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.bordered)

            HStack(spacing: 12) {
                MonoEditor(text: $left, placeholder: "原始文本…")
                MonoEditor(text: $right, placeholder: "对比文本…")
            }
            .frame(height: 190)

            HStack {
                Text("差异结果").font(.caption).foregroundStyle(.secondary)
                if truncated {
                    Text("（内容过长，仅比对前 \(lineLimit) 行）")
                        .font(.caption).foregroundStyle(.orange)
                }
                Spacer()
                CopyButton(text: plainTextResult()).buttonStyle(.borderless).font(.caption)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if rows.isEmpty {
                        Text("在两侧输入文本后自动对比")
                            .font(.callout).foregroundStyle(.secondary)
                            .padding(8)
                    }
                    ForEach(rows) { row in
                        HStack(spacing: 8) {
                            Text(row.leftNo.map { "\($0)" } ?? "")
                                .foregroundStyle(.tertiary)
                                .frame(width: 38, alignment: .trailing)
                            Text(row.rightNo.map { "\($0)" } ?? "")
                                .foregroundStyle(.tertiary)
                                .frame(width: 38, alignment: .trailing)
                            Text(symbol(row.kind))
                                .foregroundStyle(color(row.kind))
                                .frame(width: 14)
                            Text(row.text.isEmpty ? " " : row.text)
                                .font(.system(size: 12.5, design: .monospaced))
                                .textSelection(.enabled)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 1)
                        .background(background(row.kind))
                    }
                }
                .padding(.vertical, 4)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
        }
        .padding(16)
        .onChange(of: left) { _, _ in compute() }
        .onChange(of: right) { _, _ in compute() }
        .onChange(of: ignoreWhitespace) { _, _ in compute() }
        .onChange(of: ignoreCase) { _, _ in compute() }
    }

    private func symbol(_ k: Kind) -> String {
        switch k {
        case .same: return " "
        case .added: return "+"
        case .removed: return "−"
        }
    }

    private func color(_ k: Kind) -> Color {
        switch k {
        case .same: return .secondary
        case .added: return .green
        case .removed: return .red
        }
    }

    private func background(_ k: Kind) -> Color {
        switch k {
        case .same: return .clear
        case .added: return Color.green.opacity(0.12)
        case .removed: return Color.red.opacity(0.12)
        }
    }

    private func compute() { schedule() }

    /// 防抖后在后台线程算差异，主线程只负责贴结果
    private func schedule() {
        requestID += 1
        let myID = requestID
        debouncer.run(after: 0.12) { [self] in
            let a = left, b = right
            let iw = ignoreWhitespace, ic = ignoreCase
            guard !(a.isEmpty && b.isEmpty) else {
                rows = []; summary = ""; truncated = false
                return
            }
            isComputing = true
            var payload: (rows: [Row], summary: String, truncated: Bool)? = nil
            computeInBackground({
                payload = Self.diff(a: a, b: b, ignoreWhitespace: iw, ignoreCase: ic, limit: self.lineLimit)
            }, completion: {
                guard myID == requestID, let p = payload else { isComputing = false; return }
                rows = p.rows
                summary = p.summary
                truncated = p.truncated
                isComputing = false
            })
        }
    }

    /// 纯函数：公共前后缀先剪掉，中段用单块扁平缓冲跑 LCS，
    /// 相比二维数组少一次堆分配、缓存更友好，长文本差异可快数倍。
    static func diff(a: String, b: String, ignoreWhitespace: Bool, ignoreCase: Bool, limit: Int)
        -> (rows: [Row], summary: String, truncated: Bool) {

        var aLines = a.components(separatedBy: "\n")
        var bLines = b.components(separatedBy: "\n")
        var truncated = false
        if aLines.count > limit { aLines = Array(aLines.prefix(limit)); truncated = true }
        if bLines.count > limit { bLines = Array(bLines.prefix(limit)); truncated = true }

        func norm(_ s: String) -> String {
            var t = s
            if ignoreWhitespace { t = t.trimmingCharacters(in: .whitespaces) }
            if ignoreCase { t = t.lowercased() }
            return t
        }
        let ka = aLines.map(norm)
        let kb = bLines.map(norm)

        var prefix = 0
        while prefix < ka.count, prefix < kb.count, ka[prefix] == kb[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < ka.count - prefix, suffix < kb.count - prefix,
              ka[ka.count - 1 - suffix] == kb[kb.count - 1 - suffix] { suffix += 1 }

        var out: [Row] = []
        var id = 0
        for i in 0..<prefix {
            out.append(Row(id: id, kind: .same, leftNo: i + 1, rightNo: i + 1, text: aLines[i]))
            id += 1
        }

        let aMid = Array(ka[prefix..<(ka.count - suffix)])
        let bMid = Array(kb[prefix..<(kb.count - suffix)])
        let n = aMid.count, m = bMid.count
        var added = 0, removed = 0

        if n > 0 || m > 0 {
            var dp = [Int32](repeating: 0, count: (n + 1) * (m + 1))
            if n > 0 && m > 0 {
                dp.withUnsafeMutableBufferPointer { buf in
                    var i = n - 1
                    while i >= 0 {
                        let row = i * (m + 1), next = (i + 1) * (m + 1)
                        var j = m - 1
                        while j >= 0 {
                            buf[row + j] = aMid[i] == bMid[j]
                                ? buf[next + j + 1] + 1
                                : max(buf[next + j], buf[row + j + 1])
                            j -= 1
                        }
                        i -= 1
                    }
                }
            }
            var i = 0, j = 0
            while i < n && j < m {
                if aMid[i] == bMid[j] {
                    out.append(Row(id: id, kind: .same, leftNo: prefix + i + 1, rightNo: prefix + j + 1,
                                   text: aLines[prefix + i]))
                    i += 1; j += 1
                } else if dp[(i + 1) * (m + 1) + j] >= dp[i * (m + 1) + j + 1] {
                    out.append(Row(id: id, kind: .removed, leftNo: prefix + i + 1, rightNo: nil,
                                   text: aLines[prefix + i]))
                    i += 1; removed += 1
                } else {
                    out.append(Row(id: id, kind: .added, leftNo: nil, rightNo: prefix + j + 1,
                                   text: bLines[prefix + j]))
                    j += 1; added += 1
                }
                id += 1
            }
            while i < n {
                out.append(Row(id: id, kind: .removed, leftNo: prefix + i + 1, rightNo: nil,
                               text: aLines[prefix + i]))
                i += 1; removed += 1; id += 1
            }
            while j < m {
                out.append(Row(id: id, kind: .added, leftNo: nil, rightNo: prefix + j + 1,
                               text: bLines[prefix + j]))
                j += 1; added += 1; id += 1
            }
        }

        for k in 0..<suffix {
            out.append(Row(id: id,
                           kind: .same,
                           leftNo: prefix + n + k + 1,
                           rightNo: prefix + m + k + 1,
                           text: aLines[ka.count - suffix + k]))
            id += 1
        }

        return (out, added == 0 && removed == 0 ? "两侧一致" : "+\(added)  −\(removed)", truncated)
    }

    private func plainTextResult() -> String {
        rows.compactMap { row -> String? in
            switch row.kind {
            case .same:    return "  " + row.text
            case .added:   return "+ " + row.text
            case .removed: return "- " + row.text
            }
        }.joined(separator: "\n")
    }
}