import SwiftUI
import AppKit

@main
struct HandyApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup("手边 · Handy", id: "main") {
            ContentView()
                .environmentObject(appState)
        }
        .defaultSize(width: 1120, height: 760)
        .commands {
            CommandMenu("工具") {
                Button("快速切换工具…") {
                    appState.showQuickSwitcher.toggle()
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("智能粘贴并跳转") {
                    appState.smartPasteFromClipboard()
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])

                Divider()

                ForEach(Array(Tool.allCases.prefix(9).enumerated()), id: \.element.id) { idx, tool in
                    Button(tool.title) {
                        appState.select(tool)
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(idx + 1)")), modifiers: .command)
                }

                Divider()

                Button("增大编辑器字号") {
                    appState.adjustEditorFontSize(delta: 1)
                }
                .keyboardShortcut("=", modifiers: .command)

                Button("减小编辑器字号") {
                    appState.adjustEditorFontSize(delta: -1)
                }
                .keyboardShortcut("-", modifiers: .command)

                Button("重置编辑器字号") {
                    appState.resetEditorFontSize()
                }
                .keyboardShortcut("0", modifiers: .command)
            }
        }

        MenuBarExtra("手边", systemImage: "wrench.and.screwdriver") {
            MenuBarContent()
                .environmentObject(appState)
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MenuBarContent: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("打开手边主窗口") {
            activateWindow()
        }
        Button("智能粘贴并跳转 (⌘⇧V)") {
            appState.smartPasteFromClipboard()
            activateWindow()
        }

        Divider()

        Button("快速生成并复制 UUID") {
            copyText(UUID().uuidString.lowercased())
        }
        Button("快速生成并复制强密码 (16位)") {
            copyText(generateQuickPassword(length: 16))
        }

        if !appState.favorites.isEmpty {
            Divider()
            ForEach(appState.favorites) { tool in
                Button {
                    appState.select(tool)
                    activateWindow()
                } label: {
                    Label(tool.title, systemImage: tool.icon)
                }
            }
        }

        Divider()

        Menu("全部工具") {
            ForEach(Tool.allCases) { tool in
                Button {
                    appState.select(tool)
                    activateWindow()
                } label: {
                    Label(tool.title, systemImage: tool.icon)
                }
            }
        }

        Divider()

        Button("退出手边") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }

    private func activateWindow() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }

    private func generateQuickPassword(length: Int) -> String {
        let classes = [
            Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ"),
            Array("abcdefghijklmnopqrstuvwxyz"),
            Array("0123456789"),
            Array("!@#$%^&*()-_=+[]{}<>?/~")
        ]
        let pool = classes.flatMap { $0 }
        var chars: [Character] = classes.map { $0[secureRandomInt(below: $0.count)] }
        while chars.count < length {
            chars.append(pool[secureRandomInt(below: pool.count)])
        }
        for i in stride(from: chars.count - 1, to: 0, by: -1) {
            chars.swapAt(i, secureRandomInt(below: i + 1))
        }
        return String(chars)
    }
}

enum ToolCategory: String, CaseIterable, Identifiable {
    case data = "数据"
    case code = "编码与安全"
    case text = "文本"
    case time = "时间"
    case generate = "生成"
    var id: String { rawValue }
}

enum Tool: String, CaseIterable, Identifiable {
    case json, baseConvert, hash, codec, jwt
    case timestamp
    case regex, diff, textProcess
    case qr, color, password, uuid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .json:        return "JSON 工具"
        case .baseConvert: return "进制转换"
        case .hash:        return "哈希摘要"
        case .codec:       return "编码 / 解码"
        case .jwt:         return "JWT 解析"
        case .timestamp:   return "时间戳转换"
        case .regex:       return "正则测试"
        case .diff:        return "文本对比"
        case .textProcess: return "文本处理"
        case .qr:          return "二维码工具"
        case .color:       return "颜色转换"
        case .password:    return "密码生成器"
        case .uuid:        return "UUID / 随机"
        }
    }

    var subtitle: String {
        switch self {
        case .json:        return "实时格式化 · 压缩 · 校验 · 去转义"
        case .baseConvert: return "2 / 8 / 10 / 16 / 36 进制互转（任意长度）"
        case .hash:        return "MD5 · SHA-1 · SHA-256 · SHA-512 · HMAC · 文件与校验"
        case .codec:       return "URL · Base64 · Unicode · HTML · 参数拆解"
        case .jwt:         return "解码 header / payload，自动去 Bearer 与有效期校验"
        case .timestamp:   return "时间戳与日期互转，实时时钟与多时区"
        case .regex:       return "实时匹配高亮 · 常用模板 · 分组 · 替换"
        case .diff:        return "行级与行内差异高亮，支持仅看差异"
        case .textProcess: return "大小写 · 命名转换 · 排序去重 · 前后缀 · 统计"
        case .qr:          return "二维码生成与图片识别"
        case .color:       return "HEX · RGB · HSL 互转，含 Alpha 与对比度预览"
        case .password:    return "加密级随机 · 实时预览 · 强度评估 · 历史记录"
        case .uuid:        return "UUID v4 · 短 ID · 随机整数"
        }
    }

    var icon: String {
        switch self {
        case .json:        return "curlybraces"
        case .baseConvert: return "number"
        case .hash:        return "number.square"
        case .codec:       return "arrow.left.arrow.right"
        case .jwt:         return "lock.doc"
        case .timestamp:   return "clock"
        case .regex:       return "text.magnifyingglass"
        case .diff:        return "arrow.left.and.right.square"
        case .textProcess: return "textformat"
        case .qr:          return "qrcode"
        case .color:       return "paintpalette"
        case .password:    return "key.fill"
        case .uuid:        return "wand.and.stars"
        }
    }

    var category: ToolCategory {
        switch self {
        case .json, .baseConvert:           return .data
        case .hash, .codec, .jwt:           return .code
        case .regex, .diff, .textProcess:   return .text
        case .timestamp:                    return .time
        case .qr, .color, .password, .uuid: return .generate
        }
    }

    var keywords: [String] {
        switch self {
        case .json:        return ["json", "format", "pretty", "minify", "escape", "格式化", "压缩", "校验", "转义", "去转义"]
        case .baseConvert: return ["base", "radix", "hex", "bin", "oct", "dec", "2", "8", "10", "16", "36", "进制", "十六进制", "二进制"]
        case .hash:        return ["hash", "md5", "sha", "sha1", "sha256", "sha512", "hmac", "checksum", "file", "哈希", "摘要", "校验", "文件"]
        case .codec:       return ["codec", "url", "encode", "decode", "base64", "b64", "unicode", "html", "query", "params", "编码", "解码", "参数", "实体"]
        case .jwt:         return ["jwt", "token", "bearer", "auth", "claim", "exp", "令牌", "解析", "有效期"]
        case .timestamp:   return ["timestamp", "ts", "unix", "time", "date", "utc", "iso", "timezone", "时间戳", "日期", "时区"]
        case .regex:       return ["regex", "regexp", "match", "replace", "group", "正则", "匹配", "替换", "分组"]
        case .diff:        return ["diff", "compare", "merge", "patch", "对比", "差异", "比较"]
        case .textProcess: return ["text", "case", "camel", "snake", "kebab", "pascal", "sort", "uniq", "dedup", "prefix", "suffix", "join", "split", "文本", "大小写", "去重", "排序", "命名", "前缀", "后缀", "统计"]
        case .qr:          return ["qr", "qrcode", "scan", "decode", "png", "二维码", "扫码", "识别", "生成"]
        case .color:       return ["color", "hex", "rgb", "rgba", "hsl", "picker", "wcag", "contrast", "颜色", "拾色", "对比度"]
        case .password:    return ["password", "pwd", "pw", "secret", "entropy", "random", "密码", "口令", "随机", "强度"]
        case .uuid:        return ["uuid", "guid", "id", "short", "base62", "random", "int", "随机", "短id", "整数"]
        }
    }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return true }
        let tokens = q.split(separator: " ").map(String.init)
        return tokens.allSatisfy { token in
            title.lowercased().contains(token) ||
            subtitle.lowercased().contains(token) ||
            category.rawValue.lowercased().contains(token) ||
            keywords.contains { $0.lowercased().contains(token) }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var appState: AppState
    @State private var sidebarQuery = ""

    private var selectionBinding: Binding<Tool?> {
        Binding(
            get: { appState.selection },
            set: { if let t = $0 { appState.select(t) } }
        )
    }

    private var filteredTools: [Tool] {
        Tool.allCases.filter { $0.matches(sidebarQuery) }
    }

    var body: some View {
        ZStack {
            NavigationSplitView {
                VStack(spacing: 0) {
                    // 侧边栏搜索框
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                        TextField("筛选工具 (⌘K)", text: $sidebarQuery)
                            .textFieldStyle(.plain)
                            .font(.callout)
                        if !sidebarQuery.isEmpty {
                            Button {
                                sidebarQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.tertiary)
                                    .font(.caption)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor), lineWidth: 0.5))
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                    .padding(.bottom, 6)

                    List(selection: selectionBinding) {
                        if sidebarQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            if !appState.favorites.isEmpty {
                                Section("常用") {
                                    ForEach(appState.favorites) { tool in
                                        sidebarRow(tool, showStar: true)
                                    }
                                }
                            }
                            ForEach(ToolCategory.allCases) { category in
                                Section(category.rawValue) {
                                    ForEach(Tool.allCases.filter { $0.category == category }) { tool in
                                        sidebarRow(tool, showStar: appState.isFavorite(tool))
                                    }
                                }
                            }
                        } else {
                            if filteredTools.isEmpty {
                                Text("没有匹配的工具")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.vertical, 8)
                            } else {
                                ForEach(filteredTools) { tool in
                                    sidebarRow(tool, showStar: appState.isFavorite(tool))
                                }
                            }
                        }
                    }
                }
                .navigationSplitViewColumnWidth(min: 200, ideal: 215, max: 270)
            } detail: {
                VStack(spacing: 0) {
                    if let hint = appState.clipboardHint {
                        clipboardBanner(hint)
                    }

                    // 懒加载 + 保留各工具状态（切换不丢内容）
                    ZStack {
                        ForEach(Tool.allCases) { tool in
                            if appState.visitedTools.contains(tool) {
                                let isSelected = (appState.selection == tool)
                                toolView(for: tool)
                                    .opacity(isSelected ? 1 : 0)
                                    .allowsHitTesting(isSelected)
                                    .accessibilityHidden(!isSelected)
                            }
                        }
                    }
                    .frame(minWidth: 680, minHeight: 520)
                }
            }

            if appState.showQuickSwitcher {
                QuickSwitcherView { appState.showQuickSwitcher = false }
                    .environmentObject(appState)
                    .transition(.opacity)
                    .zIndex(100)
            }
        }
        .onAppear {
            appState.refreshClipboardHint(force: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appState.refreshClipboardHint()
        }
    }

    @ViewBuilder
    private func sidebarRow(_ tool: Tool, showStar: Bool) -> some View {
        HStack {
            Label(tool.title, systemImage: tool.icon)
            Spacer()
            if showStar {
                Image(systemName: "star.fill")
                    .font(.caption2)
                    .foregroundStyle(.yellow)
            }
        }
        .padding(.vertical, 3)
        .tag(tool)
        .contextMenu {
            Button(appState.isFavorite(tool) ? "取消置顶" : "置顶到常用") {
                appState.toggleFavorite(tool)
            }
            Divider()
            Button("从剪贴板智能粘贴") {
                appState.smartPasteFromClipboard()
            }
        }
    }

    @ViewBuilder
    private func clipboardBanner(_ hint: ClipboardHint) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(Color.accentColor)
                .font(.callout)
            Text("剪贴板检测到「\(hint.label)」：")
                .font(.callout.weight(.medium))
            Text(hint.preview)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            Button("用\(hint.tool.title)打开") {
                appState.applyClipboardHint(hint)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            Button {
                appState.dismissClipboardHint()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("忽略此剪贴板提示")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.08))
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundStyle(Color(nsColor: .separatorColor)),
            alignment: .bottom
        )
    }

    @ViewBuilder
    private func toolView(for tool: Tool) -> some View {
        switch tool {
        case .json:        JSONToolView()
        case .baseConvert: BaseConvertToolView()
        case .hash:        HashToolView()
        case .codec:       CodecToolView()
        case .jwt:         JWTToolView()
        case .timestamp:   TimestampToolView(isActive: appState.selection == .timestamp)
        case .regex:       RegexToolView()
        case .diff:        DiffToolView()
        case .textProcess: TextProcessToolView()
        case .qr:          QRCodeToolView()
        case .color:       ColorToolView()
        case .password:    PasswordToolView()
        case .uuid:        UUIDToolView()
        }
    }
}

// MARK: - ⌘K 快速切换浮层

struct QuickSwitcherView: View {
    @EnvironmentObject private var appState: AppState
    let onDismiss: () -> Void

    @State private var query = ""
    @State private var activeIndex = 0
    @FocusState private var searchFocused: Bool

    private var matches: [Tool] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty {
            // 常用工具排在前面，其余按默认顺序
            let rest = Tool.allCases.filter { !appState.favorites.contains($0) }
            return appState.favorites + rest
        }
        return Tool.allCases.filter { $0.matches(q) }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.25)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    TextField("输入工具名或关键词（如 json、ts、b64、qr）…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.title3)
                        .focused($searchFocused)
                        .onSubmit { selectCurrent() }
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    Text("ESC")
                        .font(.caption2.monospaced())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .foregroundStyle(.secondary)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider()

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            if matches.isEmpty {
                                Text("没有找到匹配的工具")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .padding(24)
                            } else {
                                ForEach(Array(matches.enumerated()), id: \.element.id) { idx, tool in
                                    Button {
                                        appState.select(tool)
                                        onDismiss()
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: tool.icon)
                                                .frame(width: 22)
                                                .foregroundStyle(idx == activeIndex ? Color.white : Color.accentColor)
                                            VStack(alignment: .leading, spacing: 1) {
                                                HStack(spacing: 6) {
                                                    Text(tool.title)
                                                        .font(.body.weight(.medium))
                                                    if appState.isFavorite(tool) {
                                                        Image(systemName: "star.fill")
                                                            .font(.caption2)
                                                            .foregroundStyle(idx == activeIndex ? .white.opacity(0.9) : .yellow)
                                                    }
                                                }
                                                Text(tool.subtitle)
                                                    .font(.caption)
                                                    .foregroundStyle(idx == activeIndex ? .white.opacity(0.85) : .secondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Text(tool.category.rawValue)
                                                .font(.caption2)
                                                .foregroundStyle(idx == activeIndex ? .white.opacity(0.8) : .secondary)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8)
                                                .fill(idx == activeIndex ? Color.accentColor : Color.clear)
                                        )
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .id(tool.id)
                                    .onHover { hovering in
                                        if hovering { activeIndex = idx }
                                    }
                                }
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 340)
                    .onChange(of: activeIndex) { _, newIdx in
                        if matches.indices.contains(newIdx) {
                            withAnimation(.easeOut(duration: 0.1)) {
                                proxy.scrollTo(matches[newIdx].id, anchor: .center)
                            }
                        }
                    }
                }
            }
            .frame(width: 500)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 24, y: 12)
            .offset(y: -70)
        }
        .onAppear {
            activeIndex = 0
            searchFocused = true
        }
        .onChange(of: query) { _, _ in
            activeIndex = 0
        }
        .onKeyPress(.upArrow) {
            if !matches.isEmpty {
                activeIndex = (activeIndex - 1 + matches.count) % matches.count
            }
            return .handled
        }
        .onKeyPress(.downArrow) {
            if !matches.isEmpty {
                activeIndex = (activeIndex + 1) % matches.count
            }
            return .handled
        }
        .onKeyPress(.escape) {
            onDismiss()
            return .handled
        }
    }

    private func selectCurrent() {
        guard matches.indices.contains(activeIndex) else { return }
        appState.select(matches[activeIndex])
        onDismiss()
    }
}
