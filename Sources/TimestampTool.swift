import SwiftUI
import Combine

struct TimestampToolView: View {
    enum Unit: String, CaseIterable, Identifiable {
        case auto = "自动", sec = "秒", ms = "毫秒", us = "微秒", ns = "纳秒"
        var id: String { rawValue }
    }

    enum TZOption: String, CaseIterable, Identifiable {
        case local = "本机"
        case utc = "UTC"
        case beijing = "北京 +8"
        case tokyo = "东京 +9"
        case newYork = "纽约"
        case london = "伦敦"
        var id: String { rawValue }

        var timeZone: TimeZone {
            switch self {
            case .local:   return .current
            case .utc:     return TimeZone(identifier: "UTC") ?? .gmt
            case .beijing: return TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600)!
            case .tokyo:   return TimeZone(identifier: "Asia/Tokyo") ?? TimeZone(secondsFromGMT: 9 * 3600)!
            case .newYork: return TimeZone(identifier: "America/New_York") ?? .gmt
            case .london:  return TimeZone(identifier: "Europe/London") ?? .gmt
            }
        }
    }

    @EnvironmentObject private var appState: AppState
    var isActive: Bool = true

    @State private var now = Date()
    @State private var tz: TZOption = .local
    @State private var tsInput = ""
    @State private var unit: Unit = .auto
    @State private var detectedUnit = ""
    @State private var parsedDate: Date?
    @State private var parsedHasFrac = false
    @State private var tsError = ""

    @State private var dateInput = ""
    @State private var dateError = ""
    @State private var pickedDate = Date()
    @State private var isSyncingDate = false
    @State private var clock = ClockModel()
    @State private var debouncer = Debouncer()
    @State private var dateDebouncer = Debouncer()

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEEE"
        return f
    }()

    private func formatDate(_ d: Date, timeZone: TimeZone, includeMs: Bool = false) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = includeMs ? "yyyy-MM-dd HH:mm:ss.SSS" : "yyyy-MM-dd HH:mm:ss"
        f.timeZone = timeZone
        return f.string(from: d)
    }

    private func formatISO(_ d: Date, timeZone: TimeZone, includeMs: Bool = false) -> String {
        let f = ISO8601DateFormatter()
        f.timeZone = timeZone
        f.formatOptions = includeMs ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
        return f.string(from: d)
    }

    private func relativeText(_ target: Date, from ref: Date) -> String {
        let delta = target.timeIntervalSince(ref)
        let absDelta = abs(delta)
        if absDelta < 1 { return "就是此刻" }
        let total = Int(absDelta.rounded())
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let mins = (total % 3_600) / 60
        let secs = total % 60
        var parts: [String] = []
        if days > 0 { parts.append("\(days) 天") }
        if hours > 0 { parts.append("\(hours) 小时") }
        if mins > 0 { parts.append("\(mins) 分钟") }
        if days == 0 && hours == 0 && secs > 0 { parts.append("\(secs) 秒") }
        let body = parts.isEmpty ? "不到 1 秒" : parts.joined(separator: " ")
        return delta < 0 ? "\(body)前" : "\(body)后"
    }

    private func nsString(_ d: Date) -> String {
        let secs = d.timeIntervalSince1970
        if abs(secs) > 9_000_000_000 { return "超出 Int64 范围" }
        return String(Int64((secs * 1_000_000_000).rounded()))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ToolHeader(tool: .timestamp)

                HStack(spacing: 10) {
                    Text("显示与解析时区").font(.caption).foregroundStyle(.secondary)
                    Picker("时区", selection: $tz) {
                        ForEach(TZOption.allCases) { opt in Text(opt.rawValue).tag(opt) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .labelsHidden()
                    Spacer()
                    Text(tz.timeZone.identifier).font(.caption.monospaced()).foregroundStyle(.tertiary)
                }

                // 当前时间
                GroupBox("当前时间") {
                    VStack(spacing: 4) {
                        ResultRow(label: "Unix 秒", value: String(Int64(now.timeIntervalSince1970)))
                        ResultRow(label: "Unix 毫秒", value: String(Int64(now.timeIntervalSince1970 * 1000)))
                        ResultRow(label: "\(tz.rawValue)时间", value: formatDate(now, timeZone: tz.timeZone))
                        ResultRow(label: "ISO 8601", value: formatISO(now, timeZone: tz.timeZone))
                    }
                    .padding(6)
                }

                // 时间戳 → 日期
                GroupBox("时间戳 → 日期") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            TextField("输入秒 / 毫秒 / 微秒 / 纳秒时间戳（自动转换）", text: $tsInput)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.body, design: .monospaced))
                                .frame(maxWidth: 340)
                            PasteButton(compact: true) { s in
                                tsInput = s.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                            .buttonStyle(.bordered)
                            Picker("单位", selection: $unit) {
                                ForEach(Unit.allCases) { u in Text(u.rawValue).tag(u) }
                            }
                            .pickerStyle(.segmented)
                            .fixedSize()
                            .labelsHidden()
                            Button("当前秒") {
                                tsInput = String(Int64(now.timeIntervalSince1970))
                            }
                            .buttonStyle(.bordered)
                            Button("当前毫秒") {
                                tsInput = String(Int64(now.timeIntervalSince1970 * 1000))
                            }
                            .buttonStyle(.bordered)
                        }
                        if !detectedUnit.isEmpty && unit == .auto {
                            Text(detectedUnit).font(.caption).foregroundStyle(.secondary)
                        }
                        if !tsError.isEmpty {
                            Text(tsError).font(.callout).foregroundStyle(.red)
                        }
                        if let d = parsedDate {
                            let wk: String = {
                                Self.weekdayFormatter.timeZone = tz.timeZone
                                return Self.weekdayFormatter.string(from: d)
                            }()
                            VStack(spacing: 4) {
                                ResultRow(label: "\(tz.rawValue)时间", value: formatDate(d, timeZone: tz.timeZone, includeMs: parsedHasFrac) + " " + wk)
                                ResultRow(label: "UTC", value: formatDate(d, timeZone: TZOption.utc.timeZone, includeMs: parsedHasFrac))
                                ResultRow(label: "ISO 8601", value: formatISO(d, timeZone: tz.timeZone, includeMs: parsedHasFrac))
                                ResultRow(label: "相对现在", value: relativeText(d, from: now))
                            }
                        }
                    }
                    .padding(6)
                }

                // 日期 → 时间戳
                GroupBox("日期 → 时间戳") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            TextField("输入日期，如 2026-12-30 10:30:00 或 ISO 8601", text: $dateInput)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.body, design: .monospaced))
                                .frame(maxWidth: 340)
                            PasteButton(compact: true) { s in
                                dateInput = s.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                            .buttonStyle(.bordered)
                            DatePicker("", selection: $pickedDate, displayedComponents: [.date, .hourAndMinute])
                                .datePickerStyle(.field)
                                .labelsHidden()
                            Button("设为此刻") {
                                syncFromPicker(Date())
                            }
                            .buttonStyle(.bordered)
                        }
                        HStack(spacing: 6) {
                            Text("快捷偏移").font(.caption).foregroundStyle(.secondary)
                            Button("今天 00:00") { syncFromPicker(startOfDay(pickedDate)) }
                            Button("今天 23:59") { syncFromPicker(endOfDay(pickedDate)) }
                            Button("−7 天") { syncFromPicker(pickedDate.addingTimeInterval(-7 * 86_400)) }
                            Button("−1 天") { syncFromPicker(pickedDate.addingTimeInterval(-86_400)) }
                            Button("+1 小时") { syncFromPicker(pickedDate.addingTimeInterval(3_600)) }
                            Button("+1 天") { syncFromPicker(pickedDate.addingTimeInterval(86_400)) }
                            Button("+7 天") { syncFromPicker(pickedDate.addingTimeInterval(7 * 86_400)) }
                            Spacer()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        if !dateError.isEmpty {
                            Text(dateError).font(.callout).foregroundStyle(.red)
                        }
                        VStack(spacing: 4) {
                            ResultRow(label: "Unix 秒", value: String(Int64(pickedDate.timeIntervalSince1970)))
                            ResultRow(label: "Unix 毫秒", value: String(Int64((pickedDate.timeIntervalSince1970 * 1000).rounded())))
                            ResultRow(label: "Unix 纳秒", value: nsString(pickedDate))
                            ResultRow(label: "ISO 8601", value: formatISO(pickedDate, timeZone: tz.timeZone))
                        }
                    }
                    .padding(6)
                }

                Text("“自动”按数量级识别秒 / 毫秒 / 微秒 / 纳秒；日期文本支持 yyyy-MM-dd、yyyy/MM/dd 与 ISO 8601。切换离开本页时时钟自动暂停以节省 CPU。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .onAppear {
            clock.isPaused = !isActive
            if dateInput.isEmpty {
                syncFromPicker(pickedDate)
            }
        }
        .onChange(of: isActive) { _, active in
            clock.isPaused = !active
            if active { now = Date() }
        }
        .onReceive(clock.$now) { now = $0 }
        .onChange(of: tsInput) { _, _ in debouncer.run(after: 0.1) { parseTimestamp() } }
        .onChange(of: unit) { _, _ in if !tsInput.isEmpty { parseTimestamp() } }
        .onChange(of: tz) { _, _ in
            if !dateInput.isEmpty && dateError.isEmpty { parseDateString() }
        }
        .onChange(of: dateInput) { _, _ in
            guard !isSyncingDate else { return }
            dateDebouncer.run(after: 0.12) { parseDateString() }
        }
        .onChange(of: pickedDate) { _, newDate in
            guard !isSyncingDate else { return }
            isSyncingDate = true
            dateInput = formatDate(newDate, timeZone: tz.timeZone)
            dateError = ""
            isSyncingDate = false
        }
        .onToolInput(.timestamp, appState: appState) { text in
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let body = t.hasPrefix("-") ? String(t.dropFirst()) : t
            if !body.isEmpty && body.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) {
                tsInput = t
                parseTimestamp()
            } else {
                dateInput = t
                parseDateString()
            }
        }
    }

    private func startOfDay(_ d: Date) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz.timeZone
        return cal.startOfDay(for: d)
    }

    private func endOfDay(_ d: Date) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz.timeZone
        let start = cal.startOfDay(for: d)
        return start.addingTimeInterval(86_399)
    }

    private func syncFromPicker(_ d: Date) {
        isSyncingDate = true
        pickedDate = d
        dateInput = formatDate(d, timeZone: tz.timeZone)
        dateError = ""
        isSyncingDate = false
    }

    private func parseTimestamp() {
        parsedDate = nil
        detectedUnit = ""
        parsedHasFrac = false
        let s = tsInput.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "_", with: "")
        guard !s.isEmpty else { tsError = ""; return }
        guard let v = Double(s), v.isFinite else {
            tsError = "不是合法数字：\(s)"
            return
        }
        let seconds: Double
        switch unit {
        case .sec:
            seconds = v
        case .ms:
            seconds = v / 1_000
        case .us:
            seconds = v / 1_000_000
        case .ns:
            seconds = v / 1_000_000_000
        case .auto:
            let av = abs(v)
            if av >= 1e17 { seconds = v / 1_000_000_000; detectedUnit = "自动识别：纳秒" }
            else if av >= 1e14 { seconds = v / 1_000_000; detectedUnit = "自动识别：微秒" }
            else if av >= 1e11 { seconds = v / 1_000; detectedUnit = "自动识别：毫秒" }
            else { seconds = v; detectedUnit = "自动识别：秒" }
        }
        guard abs(seconds) < 2.6e11 else {
            tsError = "数值超出可表示的日期范围，请检查单位"
            return
        }
        tsError = ""
        parsedHasFrac = abs(seconds.truncatingRemainder(dividingBy: 1)) > 0.0001
        parsedDate = Date(timeIntervalSince1970: seconds)
    }

    private func parseDateString() {
        let s = dateInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { dateError = ""; return }

        // 先尝试 ISO 8601（带/不带毫秒）
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoFrac.date(from: s) {
            applyParsedDate(d)
            return
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) {
            applyParsedDate(d)
            return
        }

        let formats = [
            "yyyy-MM-dd HH:mm:ss.SSS",
            "yyyy-MM-dd'T'HH:mm:ss.SSS",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd'T'HH:mm",
            "yyyy-MM-dd",
            "yyyy/MM/dd HH:mm:ss.SSS",
            "yyyy/MM/dd HH:mm:ss",
            "yyyy/MM/dd HH:mm",
            "yyyy/MM/dd"
        ]
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz.timeZone
        for fmt in formats {
            f.dateFormat = fmt
            if let d = f.date(from: s) {
                applyParsedDate(d)
                return
            }
        }
        dateError = "无法识别日期格式，示例：2026-12-30 10:30:00 或 2026-12-30T10:30:00Z"
    }

    private func applyParsedDate(_ d: Date) {
        isSyncingDate = true
        pickedDate = d
        dateError = ""
        isSyncingDate = false
    }
}
