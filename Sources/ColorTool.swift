import SwiftUI
import AppKit

private struct CheckerboardView: View {
    var size: CGFloat = 8
    var body: some View {
        Canvas { ctx, sz in
            let cols = Int(ceil(sz.width / size))
            let rows = Int(ceil(sz.height / size))
            for r in 0..<rows {
                for c in 0..<cols {
                    if (r + c).isMultiple(of: 2) {
                        ctx.fill(Path(CGRect(x: CGFloat(c) * size, y: CGFloat(r) * size, width: size, height: size)),
                                 with: .color(Color.gray.opacity(0.25)))
                    }
                }
            }
        }
        .background(Color.white)
    }
}

struct ColorToolView: View {
    @EnvironmentObject private var appState: AppState
    @State private var colorInput = "#4A90D9"

    struct RGB { let r: Int; let g: Int; let b: Int; let a: Double }

    private var rgb: RGB? { Self.parse(colorInput) }
    private var preview: Color {
        guard let c = rgb else { return Color.gray }
        return Color(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255, opacity: c.a)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ToolHeader(tool: .color)

            HStack(spacing: 14) {
                ZStack {
                    CheckerboardView()
                    RoundedRectangle(cornerRadius: 10).fill(preview)
                }
                .frame(width: 100, height: 100)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: .separatorColor)))
                .shadow(radius: 2, y: 1)

                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 8) {
                        Text("颜色").font(.caption).foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                        TextField("#4A90D9 / rgb(74,144,217) / hsl(211,65%,57%)", text: $colorInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.body, design: .monospaced))
                            .frame(width: 280)
                        PasteButton(compact: true) { s in
                            colorInput = s.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                        .buttonStyle(.bordered)
                        CopyButton(text: colorInput, compact: true).buttonStyle(.borderless)
                    }

                    HStack(spacing: 10) {
                        Text("透明度").font(.caption).foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                        Slider(
                            value: Binding(
                                get: { rgb?.a ?? 1.0 },
                                set: { newA in
                                    if let c = rgb {
                                        colorInput = Self.formatHex(RGB(r: c.r, g: c.g, b: c.b, a: newA))
                                    }
                                }
                            ),
                            in: 0...1
                        )
                        .frame(width: 190)
                        .disabled(rgb == nil)
                        Text("\(Int(((rgb?.a ?? 1) * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 38, alignment: .leading)
                        ColorPicker("", selection: Binding(
                            get: { preview },
                            set: { colorInput = Self.hexString(NSColor($0)) }
                        ), supportsOpacity: true)
                        .labelsHidden()
                    }

                    HStack(spacing: 10) {
                        Text("预设").font(.caption).foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                        ForEach(["#4A90D9", "#FF6B6B", "#2ECC71", "#F1C40F", "#9B59B6", "#2C3E50", "#FFFFFF", "#000000"], id: \.self) { preset in
                            RoundedRectangle(cornerRadius: 5)
                                .fill(Self.color(from: preset))
                                .frame(width: 22, height: 22)
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(nsColor: .separatorColor)))
                                .onTapGesture { colorInput = preset }
                        }
                    }
                }
                Spacer()
            }

            if let c = rgb {
                // WCAG 对比度预览
                HStack(spacing: 12) {
                    contrastCard(bg: c, textRGB: RGB(r: 255, g: 255, b: 255, a: 1), label: "白色文字 #FFFFFF")
                    contrastCard(bg: c, textRGB: RGB(r: 0, g: 0, b: 0, a: 1), label: "黑色文字 #000000")
                }

                GroupBox("转换结果") {
                    VStack(spacing: 2) {
                        let hex6 = String(format: "#%02X%02X%02X", c.r, c.g, c.b)
                        let hex8 = Self.formatHex(c)
                        ResultRow(label: "HEX", value: hex6)
                        ResultRow(label: "HEX (含 Alpha)", value: hex8)
                        ResultRow(label: "RGB", value: "rgb(\(c.r), \(c.g), \(c.b))")
                        ResultRow(label: "RGBA", value: String(format: "rgba(%d, %d, %d, %.2f)", c.r, c.g, c.b, c.a))
                        ResultRow(label: "HSL", value: Self.hslText(c))
                        let swiftUICode = c.a >= 0.999
                            ? String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", Double(c.r)/255, Double(c.g)/255, Double(c.b)/255)
                            : String(format: "Color(red: %.3f, green: %.3f, blue: %.3f).opacity(%.2f)", Double(c.r)/255, Double(c.g)/255, Double(c.b)/255, c.a)
                        ResultRow(label: "SwiftUI", value: swiftUICode)
                        ResultRow(label: "NSColor", value: String(format: "NSColor(srgbRed: %.3f, green: %.3f, blue: %.3f, alpha: %.2f)",
                                                                 Double(c.r) / 255, Double(c.g) / 255, Double(c.b) / 255, c.a))
                        ResultRow(label: "十六进制整数", value: String(format: "0x%02X%02X%02X", c.r, c.g, c.b))
                    }
                    .padding(6)
                }
            } else {
                Text("无法解析该颜色值，支持 #RGB / #RGBA / #RRGGBB / #RRGGBBAA / 0xRRGGBB / rgb() / rgba() / hsl() / hsla()")
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            Spacer()
        }
        .padding(16)
        .onToolInput(.color, appState: appState) { text in
            colorInput = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    @ViewBuilder
    private func contrastCard(bg: RGB, textRGB: RGB, label: String) -> some View {
        // 半透明前景色按叠加在白底上估算对比度
        let cr = Double(bg.r) * bg.a + 255 * (1 - bg.a)
        let cg = Double(bg.g) * bg.a + 255 * (1 - bg.a)
        let cb = Double(bg.b) * bg.a + 255 * (1 - bg.a)
        let effBg = RGB(r: Int(cr.rounded()), g: Int(cg.rounded()), b: Int(cb.rounded()), a: 1)
        let ratio = Self.contrastRatio(effBg, textRGB)
        let grade: (String, Color) = ratio >= 7.0 ? ("AAA", .green) : (ratio >= 4.5 ? ("AA", .teal) : ("偏低", .orange))

        HStack {
            Text("Aa 示例")
                .font(.headline)
                .foregroundStyle(Color(red: Double(textRGB.r)/255, green: Double(textRGB.g)/255, blue: Double(textRGB.b)/255))
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(Color(red: Double(textRGB.r)/255, green: Double(textRGB.g)/255, blue: Double(textRGB.b)/255).opacity(0.85))
                HStack(spacing: 4) {
                    Text(String(format: "%.2f:1", ratio))
                        .font(.caption.monospacedDigit().bold())
                        .foregroundStyle(Color(red: Double(textRGB.r)/255, green: Double(textRGB.g)/255, blue: Double(textRGB.b)/255))
                    Text(grade.0)
                        .font(.caption2.bold())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(grade.1)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            ZStack {
                Color.white
                Color(red: Double(bg.r)/255, green: Double(bg.g)/255, blue: Double(bg.b)/255, opacity: bg.a)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
    }

    // MARK: - 转换与解析

    static func color(from hex: String) -> Color {
        guard let c = parse(hex) else { return .gray }
        return Color(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255, opacity: c.a)
    }

    static func formatHex(_ c: RGB) -> String {
        if c.a >= 0.999 {
            return String(format: "#%02X%02X%02X", c.r, c.g, c.b)
        }
        return String(format: "#%02X%02X%02X%02X", c.r, c.g, c.b, Int((c.a * 255).rounded()))
    }

    static func parse(_ raw: String) -> RGB? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let lower = s.lowercased()

        // rgb() / rgba()
        if lower.hasPrefix("rgb(") || lower.hasPrefix("rgba("), lower.hasSuffix(")") {
            let start = lower.index(lower.firstIndex(of: "(")!, offsetBy: 1)
            let inner = String(lower[start..<lower.index(before: lower.endIndex)])
            let parts = inner.split(whereSeparator: { $0 == "," || $0 == "/" || $0.isWhitespace }).map(String.init)
            guard parts.count == 3 || parts.count == 4,
                  let r = Double(parts[0]), let g = Double(parts[1]), let b = Double(parts[2]) else { return nil }
            let a = parts.count == 4 ? parseAlpha(parts[3]) : 1.0
            guard let a else { return nil }
            return RGB(r: clamp255(r), g: clamp255(g), b: clamp255(b), a: min(max(a, 0), 1))
        }

        // hsl() / hsla()
        if lower.hasPrefix("hsl(") || lower.hasPrefix("hsla("), lower.hasSuffix(")") {
            let start = lower.index(lower.firstIndex(of: "(")!, offsetBy: 1)
            let inner = String(lower[start..<lower.index(before: lower.endIndex)])
            let parts = inner.split(whereSeparator: { $0 == "," || $0 == "/" || $0.isWhitespace }).map(String.init)
            guard parts.count == 3 || parts.count == 4,
                  let h = Double(parts[0].replacingOccurrences(of: "deg", with: "")),
                  let sat = parsePercent(parts[1]),
                  let lig = parsePercent(parts[2]) else { return nil }
            let a = parts.count == 4 ? parseAlpha(parts[3]) : 1.0
            guard let a else { return nil }
            return hslToRGB(h: h, s: sat, l: lig, a: min(max(a, 0), 1))
        }

        // HEX / 0x
        var hex = s
        if hex.hasPrefix("#") { hex.removeFirst() }
        else if hex.lowercased().hasPrefix("0x") { hex = String(hex.dropFirst(2)) }
        hex = hex.uppercased()
        guard hex.allSatisfy({ $0.isHexDigit }) else { return nil }

        switch hex.count {
        case 3, 4:
            let expanded = hex.map { "\($0)\($0)" }.joined()
            return parseHexDigits(expanded)
        case 6, 8:
            return parseHexDigits(hex)
        default:
            return nil
        }
    }

    private static func parseHexDigits(_ hex: String) -> RGB? {
        guard let n = UInt32(hex, radix: 16) else { return nil }
        if hex.count == 6 {
            return RGB(r: Int((n >> 16) & 0xFF), g: Int((n >> 8) & 0xFF), b: Int(n & 0xFF), a: 1)
        }
        return RGB(r: Int((n >> 24) & 0xFF), g: Int((n >> 16) & 0xFF), b: Int((n >> 8) & 0xFF), a: Double(n & 0xFF) / 255)
    }

    private static func parseAlpha(_ s: String) -> Double? {
        if s.hasSuffix("%") {
            return Double(s.dropLast()).map { $0 / 100 }
        }
        return Double(s)
    }

    private static func parsePercent(_ s: String) -> Double? {
        let cleaned = s.hasSuffix("%") ? String(s.dropLast()) : s
        guard let v = Double(cleaned) else { return nil }
        return min(max(v / 100, 0), 1)
    }

    private static func clamp255(_ v: Double) -> Int {
        Int(min(max(v, 0), 255).rounded())
    }

    private static func hslToRGB(h: Double, s: Double, l: Double, a: Double) -> RGB {
        let hn = ((h.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360) / 360
        if s == 0 {
            let v = clamp255(l * 255)
            return RGB(r: v, g: v, b: v, a: a)
        }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        func hue2rgb(_ tRaw: Double) -> Double {
            var t = tRaw
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1/6 { return p + (q - p) * 6 * t }
            if t < 1/2 { return q }
            if t < 2/3 { return p + (q - p) * (2/3 - t) * 6 }
            return p
        }
        return RGB(r: clamp255(hue2rgb(hn + 1/3) * 255),
                   g: clamp255(hue2rgb(hn) * 255),
                   b: clamp255(hue2rgb(hn - 1/3) * 255),
                   a: a)
    }

    static func hexString(_ color: NSColor) -> String {
        guard let c = color.usingColorSpace(.sRGB) else { return "#000000" }
        let r = Int((c.redComponent * 255).rounded())
        let g = Int((c.greenComponent * 255).rounded())
        let b = Int((c.blueComponent * 255).rounded())
        return formatHex(RGB(r: r, g: g, b: b, a: c.alphaComponent))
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

    private static func relativeLuminance(_ c: RGB) -> Double {
        func lin(_ v: Int) -> Double {
            let s = Double(v) / 255
            return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    static func contrastRatio(_ a: RGB, _ b: RGB) -> Double {
        let la = relativeLuminance(a)
        let lb = relativeLuminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}
