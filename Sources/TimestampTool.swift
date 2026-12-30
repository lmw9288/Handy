import SwiftUI
import Combine

struct TimestampToolView: View {
    enum Unit: String, CaseIterable, Identifiable {
        case auto = "自动", sec = "秒", ms = "毫秒"
        var id: String { rawValue }
    }

    @State private var now = Date()
    @State private var tsInput = ""
    @State private var unit: Unit = .auto
    @State private var parsedDate: Date? = nil
    @State private var tsError = ""
    @State private var pickedDate = Date()
    @State private var clock = ClockModel()

    private static let localFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = .current
        return f
    }()

    private static let utcFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEEE"
        return f
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ToolHeader(tool: .timestamp)

                // 当前时间
                GroupBox("当前时间") {
                    VStack(spacing: 4) {
                        ResultRow(label: "Unix 秒", value: String(Int(now.timeIntervalSince1970)))
                        ResultRow(label: "Unix 毫秒", value: String(Int(now.timeIntervalSince1970 * 1000)))
                        ResultRow(label: "本地时间", value: Self.localFormatter.string(from: now))
                    }
                    .padding(6)
                }

                // 时间戳 → 日期
                GroupBox("时间戳 → 日期") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            TextField("输入时间戳，如 \(Int(now.timeIntervalSince1970))", text: $tsInput)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.body, design: .monospaced))
                                .frame(maxWidth: 320)
                                .onSubmit(parseTimestamp)
                            Picker("单位", selection: $unit) {
                                ForEach(Unit.allCases) { u in Text(u.rawValue).tag(u) }
                            }
                            .pickerStyle(.segmented)
                            .fixedSize()
                            .labelsHidden()
                            Button("转换") { parseTimestamp() }
                                .buttonStyle(.borderedProminent)
                            Button("填入当前") {
                                tsInput = String(Int(now.timeIntervalSince1970))
                                parseTimestamp()
                            }
                            .buttonStyle(.bordered)
                        }
                        if !tsError.isEmpty {
                            Text(tsError).font(.callout).foregroundStyle(.red)
                        }
                        if let d = parsedDate {
                            VStack(spacing: 4) {
                                ResultRow(label: "本地时间", value: Self.localFormatter.string(from: d) + " " + Self.weekdayFormatter.string(from: d))
                                ResultRow(label: "UTC", value: Self.utcFormatter.string(from: d))
                                ResultRow(label: "ISO 8601", value: ISO8601DateFormatter().string(from: d))
                            }
                        }
                    }
                    .padding(6)
                }

                // 日期 → 时间戳
                GroupBox("日期 → 时间戳") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            DatePicker("", selection: $pickedDate, displayedComponents: [.date, .hourAndMinute])
                                .datePickerStyle(.field)
                                .labelsHidden()
                            Button("设为此刻") { pickedDate = Date() }
                                .buttonStyle(.bordered)
                        }
                        VStack(spacing: 4) {
                            ResultRow(label: "Unix 秒", value: String(Int(pickedDate.timeIntervalSince1970)))
                            ResultRow(label: "Unix 毫秒", value: String(Int(pickedDate.timeIntervalSince1970 * 1000)))
                        }
                    }
                    .padding(6)
                }

                Text("按本机时区（\(TimeZone.current.identifier)）解释与显示；“自动”按数量级识别秒 / 毫秒 / 微秒。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .onReceive(clock.$now) { now = $0 }
        .onChange(of: unit) { _, _ in if !tsInput.isEmpty { parseTimestamp() } }
    }

    private func parseTimestamp() {
        parsedDate = nil
        let s = tsInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { tsError = "请输入时间戳"; return }
        guard let v = Double(s), v.isFinite else {
            tsError = "不是合法数字：\(s)"
            return
        }
        let seconds: Double
        switch unit {
        case .sec: seconds = v
        case .ms:  seconds = v / 1_000
        case .auto:
            if abs(v) >= 1e14 { seconds = v / 1_000_000 }   // 微秒
            else if abs(v) >= 1e11 { seconds = v / 1_000 }  // 毫秒
            else { seconds = v }                            // 秒
        }
        // 限制在合理范围内（约公元 1 年 ~ 9999 年）
        guard abs(seconds) < 2.6e11 else {
            tsError = "数值超出可表示的日期范围，请检查单位"
            return
        }
        tsError = ""
        parsedDate = Date(timeIntervalSince1970: seconds)
    }
}