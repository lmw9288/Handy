import SwiftUI
import AppKit

@main
struct HandyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .defaultSize(width: 1080, height: 740)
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
        case .qr:          return "二维码生成"
        case .color:       return "颜色转换"
        case .password:    return "密码生成器"
        case .uuid:        return "UUID / 随机"
        }
    }

    var subtitle: String {
        switch self {
        case .json:        return "格式化 · 压缩 · 校验 · 转义"
        case .baseConvert: return "2 / 8 / 10 / 16 / 36 进制互转（任意长度）"
        case .hash:        return "MD5 · SHA-1 · SHA-256 · SHA-512"
        case .codec:       return "URL · Base64 · Unicode"
        case .jwt:         return "解码 header / payload，检查有效期"
        case .timestamp:   return "时间戳与日期互转，实时当前时间"
        case .regex:       return "实时匹配高亮 · 分组 · 替换"
        case .diff:        return "按行对比差异，高亮增删"
        case .textProcess: return "大小写 · 排序去重 · 去空行 · 字数统计"
        case .qr:          return "文本转二维码，可保存 PNG"
        case .color:       return "HEX · RGB · HSL 互转，带色块预览"
        case .password:    return "加密级随机 · 可定制字符集"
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
}

struct ContentView: View {
    @State private var selection: Tool? = .json

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(ToolCategory.allCases) { category in
                    Section {
                        ForEach(Tool.allCases.filter { $0.category == category }) { tool in
                            Label(tool.title, systemImage: tool.icon)
                                .padding(.vertical, 3)
                                .tag(tool)
                        }
                    } header: {
                        Text(category.rawValue)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 205, max: 260)
        } detail: {
            Group {
                if let tool = selection {
                    switch tool {
                    case .json:        JSONToolView()
                    case .baseConvert: BaseConvertToolView()
                    case .hash:        HashToolView()
                    case .codec:       CodecToolView()
                    case .jwt:         JWTToolView()
                    case .timestamp:   TimestampToolView()
                    case .regex:       RegexToolView()
                    case .diff:        DiffToolView()
                    case .textProcess: TextProcessToolView()
                    case .qr:          QRCodeToolView()
                    case .color:       ColorToolView()
                    case .password:    PasswordToolView()
                    case .uuid:        UUIDToolView()
                    }
                } else {
                    Text("在左侧选择一个工具")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: 680, minHeight: 520)
        }
    }
}