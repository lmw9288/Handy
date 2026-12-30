import SwiftUI
import AppKit

struct ColorToolView: View {
    @State private var hex = "#4A90D9"

    struct RGB { let r: Int; let g: Int; let b: Int; let a: Double }

    private var rgb: RGB? { Self.parse(hex) }
    private var preview: Color {
        guard let c = rgb else { return Color.gray }
        return Color(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255, opacity: c.a)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ToolHeader(tool: .color)

            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(preview)
                    .frame(width: 96, height: 96)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: .separatorColor)))
                    .shadow(radius: 2, y: 1)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Text("HEX").font(.caption).foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                        TextField("#RRGGBB 或 #RRGGBBAA", text: $hex)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.body, design: .monospaced))
                            .frame(width: 200)
                        CopyButton(text: hex, compact: true).buttonStyle(.borderless)
                    }
                    HStack(spacing: 10) {
                        Text("拾色").font(.caption).foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                        ColorPicker("", selection: Binding(
                            get: { preview },
                            set: { hex = Self.hexString(NSColor($0)) }
                        ), supportsOpacity: true)
                        .labelsHidden()
                        Text("拖动取色会反填 HEX")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        Text("预设").font(.caption).foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                        ForEach(["#4A90D9", "#FF6B6B", "#2ECC71", "#F1C40F", "#9B59B6", "#2C3E50"], id: \.self) { preset in
                            RoundedRectangle(cornerRadius: 5)
                                .fill(Self.color(from: preset))
                                .frame(width: 22, height: 22)
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(nsColor: .separatorColor)))
                                .onTapGesture { hex = preset }
                        }
                    }
                }
                Spacer()
            }

            if let c = rgb {
                GroupBox("转换结果") {
                    VStack(spacing: 2) {
                        ResultRow(label: "HEX", value: String(format: "#%02X%02X%02X", c.r, c.g, c.b))
                        ResultRow(label: "HEX (含 Alpha)", value: c.a >= 1
                                  ? String(format: "#%02X%02X%02X", c.r, c.g, c.b)
                                  : String(format: "#%02X%02X%02X%02X", c.r, c.g, c.b, Int((c.a * 255).rounded())))
                        ResultRow(label: "RGB", value: "rgb(\(c.r), \(c.g), \(c.b))")
                        ResultRow(label: "RGBA", value: String(format: "rgba(%d, %d, %d, %.2f)", c.r, c.g, c.b, c.a))
                        ResultRow(label: "HSL", value: Self.hslText(c))
                        ResultRow(label: "SwiftUI", value: String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)",
                                                                  Double(c.r) / 255, Double(c.g) / 255, Double(c.b) / 255))
                        ResultRow(label: "Swift (NSColor)", value: String(format: "NSColor(srgbRed: %.3f, green: %.3f, blue: %.3f, alpha: %.2f)",
                                                                         Double(c.r) / 255, Double(c.g) / 255, Double(c.b) / 255, c.a))
                        ResultRow(label: "十六进制整数", value: String(format: "0x%02X%02X%02X", c.r, c.g, c.b))
                    }
                    .padding(6)
                }
            } else {
                Text("无法解析这个颜色值，支持 #RGB、#RRGGBB、#RRGGBBAA")
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            Spacer()
        }
        .padding(16)
    }

    // MARK: - 转换

    static func color(from hex: String) -> Color {
        guard let c = parse(hex) else { return .gray }
        return Color(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255, opacity: c.a)
    }

    static func parse(_ raw: String) -> RGB? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        s = s.uppercased()
        guard s.allSatisfy({ $0.isHexDigit }) else { return nil }
        func v(_ t: String) -> Int? { Int(t, radix: 16) }

        switch s.count {
        case 3:
            var expanded = ""
            for ch in s { expanded += String(repeating: String(ch), count: 2) }
            guard let n = v(expanded) else { return nil }
            return RGB(r: (n >> 16) & 0xFF, g: (n >> 8) & 0xFF, b: n & 0xFF, a: 1)
        case 6:
            guard let n = v(s) else { return nil }
            return RGB(r: (n >> 16) & 0xFF, g: (n >> 8) & 0xFF, b: n & 0xFF, a: 1)
        case 8:
            guard let n = UInt32(s, radix: 16) else { return nil }
            return RGB(r: Int((n >> 24) & 0xFF), g: Int((n >> 16) & 0xFF), b: Int((n >> 8) & 0xFF),
                       a: Double(n & 0xFF) / 255)
        default:
            return nil
        }
    }

    static func hexString(_ color: NSColor) -> String {
        guard let c = color.usingColorSpace(.sRGB) else { return "#000000" }
        let r = Int((c.redComponent * 255).rounded())
        let g = Int((c.greenComponent * 255).rounded())
        let b = Int((c.blueComponent * 255).rounded())
        let a = c.alphaComponent
        if a >= 0.999 {
            return String(format: "#%02X%02X%02X", r, g, b)
        }
        return String(format: "#%02X%02X%02X%02X", r, g, b, Int((a * 255).rounded()))
    }

    static func hslText(_ c: RGB) -> String {
        let r = Double(c.r) / 255, g = Double(c.g) / 255, b = Double(c.b) / 255
        let mx = max(r, g, b), mn = min(r, g, b)
        let l = (mx + mn) / 2
        var h = 0.0, s = 0.0
        if mx != mn {
            let d = mx - mn
            s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
            switch mx {
            case r: h = (g - b) / d + (g < b ? 6 : 0)
            case g: h = (b - r) / d + 2
            default: h = (r - g) / d + 4
            }
            h *= 60
        }
        return String(format: "hsl(%.0f, %.0f%%, %.0f%%)", h, s * 100, l * 100)
    }
}