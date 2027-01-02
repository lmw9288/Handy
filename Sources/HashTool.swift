import SwiftUI
import CryptoKit
import UniformTypeIdentifiers

/// IEEE 802.3 CRC32（支持分块流式计算）
private struct CRC32Hasher {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 {
            c = (c & 1) == 1 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    private var crc: UInt32 = 0xFFFFFFFF

    mutating func update(data: Data) {
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = Self.table[idx] ^ (crc >> 8)
        }
    }

    func finalize() -> UInt32 {
        return crc ^ 0xFFFFFFFF
    }
}

struct HashToolView: View {
    struct HashItem: Identifiable {
        let name: String
        let value: String
        var id: String { name }
    }

    @EnvironmentObject private var appState: AppState
    @State private var input = ""
    @State private var hmacKey = ""
    @State private var verifyHash = ""
    @State private var uppercase = false
    @State private var results: [HashItem] = []
    @State private var byteCount = 0
    @State private var fileURL: URL?
    @State private var fileName = ""
    @State private var isComputing = false
    @State private var isTargeted = false
    @State private var showFileImporter = false
    @State private var status = ""
    @State private var requestID = 0
    @State private var debouncer = Debouncer()

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()

    private var normalizedVerify: String {
        verifyHash.lowercased().filter { !$0.isWhitespace }
    }

    private var matchedName: String? {
        guard !normalizedVerify.isEmpty else { return nil }
        return results.first { $0.value.lowercased() == normalizedVerify }?.name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolHeader(tool: .hash)

            HStack(spacing: 10) {
                PasteButton { s in
                    fileURL = nil; fileName = ""
                    input = s
                }
                Button {
                    showFileImporter = true
                } label: {
                    Label("选择文件…", systemImage: "doc")
                }
                if fileURL != nil {
                    Button("切回文本模式") {
                        fileURL = nil; fileName = ""; status = ""
                        computeText()
                    }
                }
                Button("清空") {
                    input = ""; hmacKey = ""; verifyHash = ""
                    fileURL = nil; fileName = ""; status = ""; results = []; byteCount = 0
                }
                Toggle("大写", isOn: $uppercase).toggleStyle(.checkbox)
                Spacer()
                if isComputing {
                    ProgressView().controlSize(.small)
                }
                if fileURL != nil {
                    Text(Self.byteFormatter.string(fromByteCount: Int64(byteCount)))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("\(byteCount) 字节 · \(input.count) 字符")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.bordered)

            // 文本输入区（或当前文件卡片），支持直接拖入文件
            ZStack {
                if let url = fileURL {
                    HStack(spacing: 14) {
                        Image(systemName: "doc.fill")
                            .font(.system(size: 36))
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(fileName).font(.headline)
                            Text(url.path)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .truncationMode(.middle)
                            Text("流式分块计算中/已完成 · 支持直接拖入其他文件替换")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(isTargeted ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: isTargeted ? 2 : 1)
                    )
                } else {
                    MonoEditor(text: $input, placeholder: "输入文本计算摘要，或直接将文件拖入此处…")
                        .frame(height: 140)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.accentColor, lineWidth: isTargeted ? 2 : 0)
                        )
                }
            }

            if fileURL == nil {
                HStack(spacing: 8) {
                    Text("HMAC 密钥")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(width: 78, alignment: .trailing)
                    TextField("可选；填写后额外计算 HMAC-SHA256 / HMAC-SHA512", text: $hmacKey)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                    if !hmacKey.isEmpty {
                        Button("清除") { hmacKey = "" }
                            .buttonStyle(.borderless).font(.caption)
                    }
                }
            }

            HStack(spacing: 8) {
                Text("校验比对")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(width: 78, alignment: .trailing)
                TextField("粘贴期望的 MD5 / SHA 摘要进行比对…", text: $verifyHash)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                PasteButton(compact: true) { s in verifyHash = s.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .buttonStyle(.bordered)
                if !verifyHash.isEmpty {
                    Button("清除") { verifyHash = "" }
                        .buttonStyle(.borderless).font(.caption)
                }
            }

            if !normalizedVerify.isEmpty && !results.isEmpty {
                if let name = matchedName {
                    Text("✓ 校验通过：与 \(name) 完全一致")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.green)
                } else {
                    Text("✗ 与当前计算的所有摘要均不匹配")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            }

            GroupBox {
                VStack(spacing: 4) {
                    HStack {
                        Text("摘要结果")
                            .font(.callout.weight(.medium))
                        Spacer()
                        if !results.isEmpty {
                            CopyButton(
                                text: results.map { "\($0.name): \($0.value)" }.joined(separator: "\n"),
                                label: "复制全部"
                            )
                            .buttonStyle(.borderless)
                            .font(.caption)
                        }
                    }
                    if results.isEmpty {
                        Text(isComputing ? "正在计算文件摘要…" : "输入文本或拖入文件后自动计算")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                    } else {
                        ForEach(results) { item in
                            let isMatch = (!normalizedVerify.isEmpty && item.value.lowercased() == normalizedVerify)
                            ResultRow(
                                label: item.name,
                                value: item.value,
                                badge: isMatch ? "✓ 匹配" : nil,
                                badgeColor: .green,
                                highlighted: isMatch
                            )
                        }
                    }
                }
                .padding(6)
            }

            if !status.isEmpty {
                Text(status).font(.callout).foregroundStyle(.red)
            }

            Spacer()
        }
        .padding(16)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.accentColor, lineWidth: isTargeted ? 2 : 0)
                .padding(4)
        )
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            handleDrop(providers)
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.data], allowsMultipleSelection: false) { res in
            if case .success(let urls) = res, let url = urls.first {
                loadFile(url)
            }
        }
        .onChange(of: input) { _, _ in
            guard fileURL == nil else { return }
            debouncer.run(after: 0.12) { computeText() }
        }
        .onChange(of: hmacKey) { _, _ in
            guard fileURL == nil else { return }
            debouncer.run(after: 0.12) { computeText() }
        }
        .onChange(of: uppercase) { _, _ in
            results = results.map { HashItem(name: $0.name, value: uppercase ? $0.value.uppercased() : $0.value.lowercased()) }
        }
        .onAppear {
            if fileURL == nil { computeText() }
        }
        .onToolInput(.hash, appState: appState) { text in
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if [32, 40, 64, 128].contains(t.count), t.allSatisfy({ $0.isHexDigit }) {
                verifyHash = t
            } else {
                fileURL = nil; fileName = ""
                input = text
                computeText()
            }
        }
    }

    private func formatDigest<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
        let s = digest.map { String(format: "%02x", $0) }.joined()
        return uppercase ? s.uppercased() : s
    }

    private func computeText() {
        status = ""
        byteCount = input.utf8.count
        guard !input.isEmpty else { results = []; return }
        let data = Data(input.utf8)

        var crc = CRC32Hasher()
        crc.update(data: data)
        let crcHex = String(format: "%08x", crc.finalize())

        var items: [HashItem] = [
            HashItem(name: "CRC32", value: uppercase ? crcHex.uppercased() : crcHex),
            HashItem(name: "MD5", value: formatDigest(Insecure.MD5.hash(data: data))),
            HashItem(name: "SHA-1", value: formatDigest(Insecure.SHA1.hash(data: data))),
            HashItem(name: "SHA-256", value: formatDigest(SHA256.hash(data: data))),
            HashItem(name: "SHA-512", value: formatDigest(SHA512.hash(data: data)))
        ]
        if !hmacKey.isEmpty {
            let key = SymmetricKey(data: Data(hmacKey.utf8))
            items.append(HashItem(name: "HMAC-SHA256", value: formatDigest(HMAC<SHA256>.authenticationCode(for: data, using: key))))
            items.append(HashItem(name: "HMAC-SHA512", value: formatDigest(HMAC<SHA512>.authenticationCode(for: data, using: key))))
        }
        results = items
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: URL.self) }) else {
            return false
        }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            if let url {
                DispatchQueue.main.async { loadFile(url) }
            }
        }
        return true
    }

    private func loadFile(_ url: URL) {
        requestID += 1
        let myID = requestID
        fileURL = url
        fileName = url.lastPathComponent
        status = ""
        results = []
        isComputing = true

        let upper = uppercase
        var computedItems: [HashItem] = []
        var computedSize = 0
        var computedError = ""

        computeInBackground({
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                var crc = CRC32Hasher()
                var md5 = Insecure.MD5()
                var sha1 = Insecure.SHA1()
                var sha256 = SHA256()
                var sha512 = SHA512()
                let chunkSize = 1024 * 1024
                var total = 0
                while let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty {
                    crc.update(data: chunk)
                    md5.update(data: chunk)
                    sha1.update(data: chunk)
                    sha256.update(data: chunk)
                    sha512.update(data: chunk)
                    total += chunk.count
                }
                func fmt<D: Sequence>(_ d: D) -> String where D.Element == UInt8 {
                    let s = d.map { String(format: "%02x", $0) }.joined()
                    return upper ? s.uppercased() : s
                }
                let crcHex = String(format: "%08x", crc.finalize())
                computedSize = total
                computedItems = [
                    HashItem(name: "CRC32", value: upper ? crcHex.uppercased() : crcHex),
                    HashItem(name: "MD5", value: fmt(md5.finalize())),
                    HashItem(name: "SHA-1", value: fmt(sha1.finalize())),
                    HashItem(name: "SHA-256", value: fmt(sha256.finalize())),
                    HashItem(name: "SHA-512", value: fmt(sha512.finalize()))
                ]
            } catch {
                computedError = "读取文件失败：\(error.localizedDescription)"
            }
        }, completion: {
            guard myID == requestID else { return }
            isComputing = false
            if !computedError.isEmpty {
                status = computedError
            } else {
                byteCount = computedSize
                results = computedItems
            }
        })
    }
}
