# 手边 · Handy

一个原生 macOS SwiftUI 工具箱，参考 FeHelper 的思路，把日常最高频的开发小工具收在一处随手可取。13 个工具，全部本地运行、不联网。

## 功能

**数据**

| 工具 | 说明 |
| --- | --- |
| JSON 工具 | 格式化（2 空格 / 4 空格 / Tab 缩进、键名排序）、压缩、校验、转义为 JSON 字符串、去除转义 |
| 进制转换 | 2 / 8 / 10 / 16 / 36 进制互转，任意长度整数（不截断 64 位），自动识别 `0x` `0b` `0o` 与下划线分隔，支持负数 |

**编码与安全**

| 工具 | 说明 |
| --- | --- |
| 哈希摘要 | 一次算出 MD5 / SHA-1 / SHA-256 / SHA-512，可切大写，实时计算并显示字节数 |
| 编码 / 解码 | URL（RFC 3986，同 encodeURIComponent）、Base64（兼容 URL-safe 与缺失填充）、Unicode `\uXXXX`（含代理对） |
| JWT 解析 | 解码 header / payload 并美化，汇总 iss/sub/aud/exp/nbf/iat 等声明，校验是否过期、是否尚未生效 |

**文本**

| 工具 | 说明 |
| --- | --- |
| 正则测试 | 实时匹配高亮、i / s / m 选项、捕获分组与命名分组明细、替换预览（支持 `$1`、`${name}`） |
| 文本对比 | 按行 LCS 对比，左右行号对齐、红绿高亮增删，可忽略首尾空白与大小写，结果可一键复制为 `+/-` 文本 |
| 文本处理 | 大小写、反转字符 / 行序、去空行、保序去重、排序、去行首尾空白、按分隔符合并成一行，附行数/字符/词数/字节统计 |

**时间**

| 工具 | 说明 |
| --- | --- |
| 时间戳转换 | 实时当前时间（秒 / 毫秒）、时间戳 → 日期（自动识别秒 / 毫秒 / 微秒，本地 + UTC + ISO 8601）、日期 → 时间戳 |

**生成**

| 工具 | 说明 |
| --- | --- |
| 二维码生成 | 文本转二维码，L/M/Q/H 容错可选、尺寸可调，可复制图片或保存 PNG |
| 颜色转换 | HEX ↔ RGB(A) ↔ HSL，含 SwiftUI / NSColor 代码片段，系统拾色器反填 HEX，带预设色块 |
| 密码生成器 | SecRandomCopyBytes 加密级随机、长度 4–64、四类字符开关、排除易混淆字符、批量生成、熵强度评估 |
| UUID / 随机 | UUID v4（可大写 / 去连字符 / 加花括号）、Base62 短 ID、区间随机整数，均为加密级随机且拒绝采样 |

## 运行

双击 `Handy.app` 即可（已 ad-hoc 签名，本机编译产物无隔离属性）。
安装版位于 `/Applications/Handy.app`，可在启动台 / Spotlight 搜「手边」或「Handy」打开。

## 从源码构建

```bash
bash build.sh
```

要求：安装 Xcode（含 Swift 工具链），macOS 14+。
若目录下存在 `icon.png`（1024×1024 以上），构建时会自动生成应用图标。

更新已安装版本：

```bash
ditto Handy.app /Applications/Handy.app
```

## 目录结构

```
Handy/
├── Sources/
│   ├── App.swift              # 入口 + 分类侧边栏导航
│   ├── Shared.swift           # 复制按钮 / 等宽编辑器 / 结果行等公共组件
│   ├── JSONTool.swift
│   ├── BaseConvertTool.swift  # 任意精度进制换算
│   ├── HashTool.swift
│   ├── CodecTool.swift
│   ├── JWTTool.swift
│   ├── RegexTool.swift
│   ├── DiffTool.swift         # LCS 行级差异
│   ├── TextProcessTool.swift
│   ├── TimestampTool.swift
│   ├── QRCodeTool.swift
│   ├── ColorTool.swift
│   ├── PasswordTool.swift
│   └── UUIDTool.swift
├── build.sh                   # 编译 + 打包 + 签名脚本
├── icon.png                   # 图标源图
└── Handy.app                  # 构建产物
```

## 实现备注

- 全部工具本地计算，不发起任何网络请求，不保存用户输入。
- 哈希用 CryptoKit，二维码用 CoreImage `CIQRCodeGenerator`，随机数用 `SecRandomCopyBytes` 拒绝采样。
- 分段选择器只加 `.fixedSize()`，不叠加 `.frame(width:)`，避免 macOS 单元格宽度取整导致标签错位。

## 性能设计

输入卡顿的根源通常不是算法，而是「每敲一个字符 → 整页视图重建 → 主线程同步做重活」。本项目的处理：

1. **编辑器用原生 `NSTextView`**（`MonoTextView` / `NSViewRepresentable`）。SwiftUI 的 `TextEditor` 每次输入都会重建并重排整块文本，长文本时明显掉帧；原生视图只把文字写回绑定，编辑器自身不重建，光标与输入法组字也不被打断。
2. **所有实时计算加防抖**（`Debouncer`，120–200ms），连续输入只在停顿后算一次。
3. **文本对比放到后台线程**，主线程只贴结果；同时用「先剪公共前后缀 + 单块扁平 DP 缓冲」，典型改几行的大文件只会算很小一段矩阵。
4. **二维码只生成一次**（每内容/容错等级），尺寸滑块由 SwiftUI 最近邻放大，不再每次拖动都跑 CoreImage。
5. **`CIContext` 复用**为静态实例，避免每次渲染都新建（这一步单独就省几十毫秒）。
6. **时钟用常驻 `Timer` + tolerance**（`ClockModel`），不再随视图重建反复新建 publisher 并重复订阅。
7. 后台计算带请求序号（`requestID`），旧结果回来时会丢弃，不会覆盖新结果。

实测：空转 CPU 0%，内存约 145MB；`255→11111111`、`ff→255`、36 进制 `zzz→46655`、2¹²⁸−1 往返无损等算法自检全部通过。

