import SwiftUI
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import UniformTypeIdentifiers

struct QRCodeToolView: View {
    @State private var text = ""
    @State private var level = "M"
    @State private var scale: Double = 10
    @State private var ciImage: CIImage?
    @State private var preview: NSImage?
    @State private var modules: CGFloat = 0
    @State private var note = ""
    @State private var debouncer = Debouncer()

    private let levels = ["L", "M", "Q", "H"]
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolHeader(tool: .qr)

            HStack(spacing: 10) {
                TextField("输入要编码的文本或网址…", text: $text, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...3)
                Picker("容错", selection: $level) {
                    ForEach(levels, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .labelsHidden()
                Button("粘贴") {
                    if let s = NSPasteboard.general.string(forType: .string) { text = s }
                }
                .buttonStyle(.bordered)
            }

            HStack(spacing: 10) {
                Text("尺寸").font(.caption).foregroundStyle(.secondary)
                Slider(value: $scale, in: 4...20, step: 1)
                    .frame(maxWidth: 220)
                Text("\(Int(scale))x").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Button("复制图片") { if let img = render(multiplier: max(scale, 10)) { copyImage(img) } }
                    .buttonStyle(.bordered)
                    .disabled(ciImage == nil)
                Button("保存 PNG…") { savePNG() }
                    .buttonStyle(.bordered)
                    .disabled(ciImage == nil)
                Spacer()
                Text(note).font(.caption).foregroundStyle(.secondary)
            }

            ScrollView([.horizontal, .vertical]) {
                if let img = preview {
                    // 只用 SwiftUI 缩放，不再为每次改动重新渲染二维码
                    Image(nsImage: img)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: modules * scale, height: modules * scale)
                        .padding(16)
                } else {
                    Text("输入内容后自动生成二维码")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(24)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 1))

            Text("容错等级越高，码越密但越耐污损；L 约 7%、M 约 15%、Q 约 25%、H 约 30%。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .onChange(of: text) { _, _ in debouncer.run(after: 0.2) { generate() } }
        .onChange(of: level) { _, _ in generate() }
    }

    private func generate() {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else {
            ciImage = nil; preview = nil; modules = 0; note = ""
            return
        }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(content.utf8)
        filter.correctionLevel = level
        guard let base = filter.outputImage else {
            ciImage = nil; preview = nil; modules = 0
            note = "内容过长，无法编码"
            return
        }
        ciImage = base
        modules = base.extent.width
        if let cg = Self.ciContext.createCGImage(base, from: base.extent) {
            preview = NSImage(cgImage: cg, size: NSSize(width: base.extent.width, height: base.extent.height))
        }
        note = "\(content.utf8.count) 字节 · \(Int(modules)) 模块"
    }

    /// 按指定倍率渲染一份位图，用于复制 / 导出
    private func render(multiplier m: Double) -> NSImage? {
        guard let base = ciImage else { return nil }
        let scaled = base.transformed(by: CGAffineTransform(scaleX: m, y: m))
        guard let cg = Self.ciContext.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: scaled.extent.width, height: scaled.extent.height))
    }

    private func copyImage(_ img: NSImage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([img])
        note = "已复制到剪贴板"
    }

    private func savePNG() {
        guard let img = render(multiplier: 20),
              let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let data = rep.representation(using: .png, properties: [:]) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "qrcode.png"
        panel.allowedContentTypes = [UTType.png]
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url)
            note = "已保存：\(url.lastPathComponent)"
        }
    }
}