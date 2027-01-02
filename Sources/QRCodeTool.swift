import SwiftUI
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import UniformTypeIdentifiers

struct QRCodeToolView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case generate = "生成二维码"
        case decode = "识别二维码"
        var id: String { rawValue }
    }

    @EnvironmentObject private var appState: AppState
    @State private var tab: Tab = .generate

    // 生成
    @State private var text = ""
    @State private var level = "M"
    @State private var scale: Double = 10
    @State private var ciImage: CIImage?
    @State private var preview: NSImage?
    @State private var modules: CGFloat = 0
    @State private var note = ""
    @State private var debouncer = Debouncer()

    // 识别
    @State private var decodedImage: NSImage?
    @State private var decodedItems: [String] = []
    @State private var decodeNote = ""
    @State private var isDropTargeted = false
    @State private var showImageImporter = false

    private let levels = ["L", "M", "Q", "H"]
    private let quietModules: CGFloat = 2
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ToolHeader(tool: .qr)
                Picker("模式", selection: $tab) {
                    ForEach(Tab.allCases) { t in Text(t.rawValue).tag(t) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .labelsHidden()
            }

            if tab == .generate {
                generateView
            } else {
                decodeView
            }
        }
        .padding(16)
        .fileImporter(isPresented: $showImageImporter, allowedContentTypes: [.image], allowsMultipleSelection: false) { res in
            if case .success(let urls) = res, let url = urls.first {
                decodeImage(from: url)
            }
        }
        .onChange(of: text) { _, _ in debouncer.run(after: 0.18) { generate() } }
        .onChange(of: level) { _, _ in generate() }
        .onToolInput(.qr, appState: appState) { incoming in
            tab = .generate
            text = incoming
            generate()
        }
    }

    private var generateView: some View {
        VStack(alignment: .leading, spacing: 12) {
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
                PasteButton { s in text = s }
                    .buttonStyle(.bordered)
                Button("清空") { text = "" }
                    .buttonStyle(.bordered)
            }

            HStack(spacing: 10) {
                Text("尺寸").font(.caption).foregroundStyle(.secondary)
                Slider(value: $scale, in: 4...20, step: 1)
                    .frame(maxWidth: 220)
                Text("\(Int(scale))x").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Button("复制图片") {
                    if let img = render(multiplier: max(scale, 10)) { copyImage(img) }
                }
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
                    // 始终保留纯白静区底色，深色模式下也方便扫码
                    Image(nsImage: img)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: modules * scale, height: modules * scale)
                        .padding(quietModules * scale)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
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

            Text("已自动附加纯白静区边距（深色模式下亦可稳定识别）；容错等级：L 约 7%、M 约 15%、Q 约 25%、H 约 30%。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var decodeView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    pasteImageAndDecode()
                } label: {
                    Label("粘贴图片", systemImage: "doc.on.clipboard")
                }
                Button {
                    showImageImporter = true
                } label: {
                    Label("选择图片…", systemImage: "photo")
                }
                Button("清空") {
                    decodedImage = nil; decodedItems = []; decodeNote = ""
                }
                Spacer()
                if !decodeNote.isEmpty {
                    Text(decodeNote).font(.caption).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.bordered)

            HStack(spacing: 12) {
                ZStack {
                    if let img = decodedImage {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .padding(12)
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "qrcode.viewfinder")
                                .font(.system(size: 40))
                                .foregroundStyle(.tertiary)
                            Text("拖入包含二维码的图片，或点击上方粘贴 / 选择")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(isDropTargeted ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: isDropTargeted ? 2 : 1)
                )
                .onDrop(of: [.image, .fileURL], isTargeted: $isDropTargeted) { providers in
                    handleImageDrop(providers)
                }

                GroupBox("识别结果（\(decodedItems.count) 个）") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            if decodedItems.isEmpty {
                                Text("暂无结果")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .padding(6)
                            } else {
                                ForEach(Array(decodedItems.enumerated()), id: \.offset) { idx, item in
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("#\(idx + 1)")
                                            .font(.caption.bold())
                                            .foregroundStyle(.secondary)
                                        Text(item)
                                            .font(.system(.body, design: .monospaced))
                                            .textSelection(.enabled)
                                        HStack(spacing: 8) {
                                            CopyButton(text: item)
                                                .buttonStyle(.bordered)
                                                .controlSize(.small)
                                            SendToMenu(text: item, exclude: .qr)
                                                .font(.caption)
                                            if let url = URL(string: item),
                                               let scheme = url.scheme?.lowercased(),
                                               scheme == "http" || scheme == "https" {
                                                Button {
                                                    NSWorkspace.shared.open(url)
                                                } label: {
                                                    Label("打开链接", systemImage: "safari")
                                                }
                                                .buttonStyle(.bordered)
                                                .controlSize(.small)
                                            }
                                        }
                                    }
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color(nsColor: .textBackgroundColor))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                            }
                        }
                        .padding(6)
                    }
                }
                .frame(minWidth: 280, maxWidth: 380)
            }
        }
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
        let outPx = Int((modules + quietModules * 2) * 20)
        note = "\(content.utf8.count) 字节 · \(Int(modules)) 模块 · 导出 \(outPx)×\(outPx) px"
    }

    /// 导出带纯白静区边距的二维码位图
    private func render(multiplier m: Double) -> NSImage? {
        guard let base = ciImage else { return nil }
        let scaled = base.transformed(by: CGAffineTransform(scaleX: m, y: m))
        let pad = quietModules * CGFloat(m)
        let targetRect = CGRect(x: 0, y: 0, width: scaled.extent.width + pad * 2, height: scaled.extent.height + pad * 2)
        let moved = scaled.transformed(by: CGAffineTransform(translationX: pad - scaled.extent.minX, y: pad - scaled.extent.minY))
        let whiteBG = CIImage(color: .white).cropped(to: targetRect)
        let composited = moved.composited(over: whiteBG)
        guard let cg = Self.ciContext.createCGImage(composited, from: targetRect) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: targetRect.width, height: targetRect.height))
    }

    private func copyImage(_ img: NSImage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([img])
        note = "已复制到剪贴板（含白底静区）"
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

    private func pasteImageAndDecode() {
        let pb = NSPasteboard.general
        if let img = NSImage(pasteboard: pb) {
            decode(nsImage: img)
        } else if let urls = pb.readObjects(forClasses: [NSURL.self]) as? [URL], let first = urls.first {
            decodeImage(from: first)
        } else {
            decodeNote = "剪贴板中没有图片"
        }
    }

    private func handleImageDrop(_ providers: [NSItemProvider]) -> Bool {
        if let urlProvider = providers.first(where: { $0.canLoadObject(ofClass: URL.self) }) {
            _ = urlProvider.loadObject(ofClass: URL.self) { url, _ in
                if let url { DispatchQueue.main.async { decodeImage(from: url) } }
            }
            return true
        }
        if let imgProvider = providers.first(where: { $0.canLoadObject(ofClass: NSImage.self) }) {
            _ = imgProvider.loadObject(ofClass: NSImage.self) { obj, _ in
                if let img = obj as? NSImage {
                    DispatchQueue.main.async { decode(nsImage: img) }
                }
            }
            return true
        }
        return false
    }

    private func decodeImage(from url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let img = NSImage(contentsOf: url) else {
            decodeNote = "无法读取该图片"
            return
        }
        decode(nsImage: img)
    }

    private func decode(nsImage: NSImage) {
        decodedImage = nsImage
        decodedItems = []
        guard let tiff = nsImage.tiffRepresentation,
              let ci = CIImage(data: tiff) else {
            decodeNote = "图片格式无法解码"
            return
        }
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: Self.ciContext, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let features = detector?.features(in: ci) as? [CIQRCodeFeature] ?? []
        let msgs = features.compactMap(\.messageString)
        decodedItems = msgs
        decodeNote = msgs.isEmpty ? "未检测到二维码" : "成功识别 \(msgs.count) 个二维码"
    }
}
