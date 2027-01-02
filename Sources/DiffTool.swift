import SwiftUI

struct DiffToolView: View {
    enum Kind { case same, added, removed, separator }

    struct Row: Identifiable {
        let id: Int
        let kind: Kind
        let leftNo: Int?
        let rightNo: Int?
        let text: String
        let attributed: AttributedString?
    }

    @EnvironmentObject private var appState: AppState
    @State private var left = ""
    @State private var right = ""
    @State private var allRows: [Row] = []
    @State private var ignoreWhitespace = false
    @State private var ignoreCase = false
    @State private var onlyChanges = false
    @State private var editorsCollapsed = false
    @State private var summary = ""
    @State private var truncated = false
    @State private var eolNormalized = false
    @State private var debouncer = Debouncer()
    @State private var requestID = 0
    @State private var isComputing = false

    private let lineLimit = 2000
    private let contextLines = 2

    private var displayedRows: [Row] {
        guard onlyChanges, !allRows.isEmpty else { return allRows }
        var keep = [Bool](repeating: false, count: allRows.count)
        for (idx, row) in allRows.enumerated() where row.kind != .same {
            let lo = max(0, idx - contextLines)
            let hi = min(allRows.count - 1, idx + contextLines)
            for k in lo...hi { keep[k] = true }
        }
        if !keep.contains(true) { return allRows }
        var result: [Row] = []
        var i = 0
        var sepID = -1
        while i < allRows.count {
            if keep[i] {
                result.append(allRows[i])
                i += 1
            } else {
                var j = i
                while j < allRows.count && !keep[j] { j += 1 }
                result.append(Row(
                    id: sepID,
                    kind: .separator,
                    leftNo: nil,
                    rightNo: nil,
                    text: "⋯ 省略 \(j - i) 行相同内容 ⋯",
                    attributed: nil
                ))
                sepID -= 1
                i = j
            }
        }
        return result
    }

    private func lineCount(_ s: String) -> Int {
        s.isEmpty ? 0 : s.components(separatedBy: "\n").count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ToolHeader(tool: .diff)

            HStack(spacing: 10) {
                Toggle("忽略首尾空白", isOn: $ignoreWhitespace).toggleStyle(.checkbox)
                Toggle("忽略大小写", isOn: $ignoreCase).toggleStyle(.checkbox)
                Toggle("仅看差异", isOn: $onlyChanges).toggleStyle(.checkbox)
                Divider().frame(height: 16)
                Button(editorsCollapsed ? "展开输入" : "收起输入") {
                    editorsCollapsed.toggle()
                }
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

            if !editorsCollapsed {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("原始文本（\(lineCount(left)) 行）").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            PasteButton { s in left = s }.buttonStyle(.borderless).font(.caption)
                        }
                        MonoEditor(text: $left, placeholder: "原始文本…")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("对比文本（\(lineCount(right)) 行）").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            PasteButton { s in right = s }.buttonStyle(.borderless).font(.caption)
                        }
                        MonoEditor(text: $right, placeholder: "对比文本…")
                    }
                }
                .frame(height: 190)
            }

            HStack {
                Text("差异结果").font(.caption).foregroundStyle(.secondary)
                if eolNormalized {
                    Text("（已自动统一 CRLF / LF 行尾）")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if truncated {
                    Text("（内容过长，仅比对前 \(lineLimit) 行）")
                        .font(.caption).foregroundStyle(.orange)
                }
                Spacer()
                CopyButton(text: plainTextResult(), label: "复制差异").buttonStyle(.borderless).font(.caption)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if allRows.isEmpty {
                        Text("在两侧输入文本后自动对比")
                            .font(.callout).foregroundStyle(.secondary)
                            .padding(8)
                    }
                    ForEach(displayedRows) { row in
                        if row.kind == .separator {
                            Text(row.text)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 4)
                                .background(Color(nsColor: .controlBackgroundColor))
                        } else {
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
                                if let attr = row.attributed {
                                    Text(attr)
                                        .font(.system(size: appState.editorFontSize, design: .monospaced))
                                        .textSelection(.enabled)
                                } else {
                                    Text(row.text.isEmpty ? " " : row.text)
                                        .font(.system(size: appState.editorFontSize, design: .monospaced))
                                        .textSelection(.enabled)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 1)
                            .background(background(row.kind))
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
        }
        .padding(16)
        .onChange(of: left) { _, _ in schedule() }
        .onChange(of: right) { _, _ in schedule() }
        .onChange(of: ignoreWhitespace) { _, _ in schedule() }
        .onChange(of: ignoreCase) { _, _ in schedule() }
        .onToolInput(.diff, appState: appState) { text in
            left = text
            schedule()
        }
    }

    private func symbol(_ k: Kind) -> String {
        switch k {
        case .same: return " "
        case .added: return "+"
        case .removed: return "−"
        case .separator: return "⋯"
        }
    }

    private func color(_ k: Kind) -> Color {
        switch k {
        case .same, .separator: return .secondary
        case .added: return .green
        case .removed: return .red
        }
    }

    private func background(_ k: Kind) -> Color {
        switch k {
        case .same, .separator: return .clear
        case .added: return Color.green.opacity(0.11)
        case .removed: return Color.red.opacity(0.11)
        }
    }

    private func schedule() {
        requestID += 1
        let myID = requestID
        debouncer.run(after: 0.12) { [self] in
            let a = left, b = right
            let iw = ignoreWhitespace, ic = ignoreCase
            guard !(a.isEmpty && b.isEmpty) else {
                allRows = []; summary = ""; truncated = false; eolNormalized = false
                return
            }
            isComputing = true
            var payload: (rows: [Row], summary: String, truncated: Bool, eolNormalized: Bool)? = nil
            computeInBackground({
                payload = Self.diff(a: a, b: b, ignoreWhitespace: iw, ignoreCase: ic, limit: self.lineLimit)
            }, completion: {
                guard myID == requestID, let p = payload else { isComputing = false; return }
                allRows = p.rows
                summary = p.summary
                truncated = p.truncated
                eolNormalized = p.eolNormalized
                isComputing = false
            })
        }
    }

    /// 为成对的删除/新增行生成行内字符级差异高亮
    private static func inlineHighlight(old: String, new: String) -> (AttributedString, AttributedString) {
        let oldChars = Array(old)
        let newChars = Array(new)
        var prefix = 0
        while prefix < oldChars.count && prefix < newChars.count && oldChars[prefix] == newChars[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < oldChars.count - prefix && suffix < newChars.count - prefix &&
                oldChars[oldChars.count - 1 - suffix] == newChars[newChars.count - 1 - suffix] {
            suffix += 1
        }

        func makeAttr(_ chars: [Character], color: Color) -> AttributedString {
            var attr = AttributedString(String(chars))
            let midEnd = chars.count - suffix
            if midEnd > prefix {
                let start = attr.index(attr.startIndex, offsetByCharacters: prefix)
                let end = attr.index(attr.startIndex, offsetByCharacters: midEnd)
                attr[start..<end].backgroundColor = color
            }
            return attr
        }

        return (
            makeAttr(oldChars, color: Color.red.opacity(0.32)),
            makeAttr(newChars, color: Color.green.opacity(0.32))
        )
    }

    static func diff(a: String, b: String, ignoreWhitespace: Bool, ignoreCase: Bool, limit: Int)
        -> (rows: [Row], summary: String, truncated: Bool, eolNormalized: Bool) {

        let aHasCRLF = a.contains("\r")
        let bHasCRLF = b.contains("\r")
        let eolNormalized = aHasCRLF != bHasCRLF
        let aClean = aHasCRLF ? a.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") : a
        let bClean = bHasCRLF ? b.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") : b

        var aLines = aClean.components(separatedBy: "\n")
        var bLines = bClean.components(separatedBy: "\n")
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

        var rawRows: [(kind: Kind, leftNo: Int?, rightNo: Int?, text: String)] = []
        for i in 0..<prefix {
            rawRows.append((.same, i + 1, i + 1, aLines[i]))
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
                    rawRows.append((.same, prefix + i + 1, prefix + j + 1, aLines[prefix + i]))
                    i += 1; j += 1
                } else if dp[(i + 1) * (m + 1) + j] >= dp[i * (m + 1) + j + 1] {
                    rawRows.append((.removed, prefix + i + 1, nil, aLines[prefix + i]))
                    i += 1; removed += 1
                } else {
                    rawRows.append((.added, nil, prefix + j + 1, bLines[prefix + j]))
                    j += 1; added += 1
                }
            }
            while i < n {
                rawRows.append((.removed, prefix + i + 1, nil, aLines[prefix + i]))
                i += 1; removed += 1
            }
            while j < m {
                rawRows.append((.added, nil, prefix + j + 1, bLines[prefix + j]))
                j += 1; added += 1
            }
        }

        for k in 0..<suffix {
            rawRows.append((.same, prefix + n + k + 1, prefix + m + k + 1, aLines[ka.count - suffix + k]))
        }

        // 成对的删除/新增行做行内字符级差异高亮
        var out: [Row] = []
        out.reserveCapacity(rawRows.count)
        var idx = 0
        while idx < rawRows.count {
            if rawRows[idx].kind == .removed {
                let remStart = idx
                while idx < rawRows.count && rawRows[idx].kind == .removed { idx += 1 }
                let addStart = idx
                while idx < rawRows.count && rawRows[idx].kind == .added { idx += 1 }
                let remCount = addStart - remStart
                let addCount = idx - addStart
                let pairCount = min(remCount, addCount)

                var remAttrs = [AttributedString?](repeating: nil, count: remCount)
                var addAttrs = [AttributedString?](repeating: nil, count: addCount)
                for p in 0..<pairCount {
                    let (ra, aa) = inlineHighlight(old: rawRows[remStart + p].text, new: rawRows[addStart + p].text)
                    remAttrs[p] = ra
                    addAttrs[p] = aa
                }
                for p in 0..<remCount {
                    let r = rawRows[remStart + p]
                    out.append(Row(id: remStart + p, kind: r.kind, leftNo: r.leftNo, rightNo: r.rightNo, text: r.text, attributed: remAttrs[p]))
                }
                for p in 0..<addCount {
                    let r = rawRows[addStart + p]
                    out.append(Row(id: addStart + p, kind: r.kind, leftNo: r.leftNo, rightNo: r.rightNo, text: r.text, attributed: addAttrs[p]))
                }
            } else {
                let r = rawRows[idx]
                out.append(Row(id: idx, kind: r.kind, leftNo: r.leftNo, rightNo: r.rightNo, text: r.text, attributed: nil))
                idx += 1
            }
        }

        return (out, added == 0 && removed == 0 ? "两侧一致" : "+\(added)  −\(removed)", truncated, eolNormalized)
    }

    private func plainTextResult() -> String {
        allRows.compactMap { row -> String? in
            switch row.kind {
            case .same:      return "  " + row.text
            case .added:     return "+ " + row.text
            case .removed:   return "- " + row.text
            case .separator: return nil
            }
        }.joined(separator: "\n")
    }
}
