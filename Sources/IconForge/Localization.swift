import Foundation

/// 界面语言（仅用于解析环境变量覆盖值；实际语言自动跟随系统首选语言）
enum AppLanguage: String, CaseIterable {
    case system
    case simplifiedChinese = "zh-Hans"
    case english = "en"
}

/// 轻量本地化：以简体中文原文为 key，界面语言自动跟随系统（中文系统显示简体中文，其余显示英文）。
/// 也可通过环境变量 `ICONFORGE_LANG=en` / `zh-Hans` 临时覆盖，便于截图与自动化测试。
final class L10n {
    static let shared = L10n()

    /// 当前实际生效的语言代码：`zh-Hans` 或 `en`
    let resolved: String

    private init() {
        if let override = ProcessInfo.processInfo.environment["ICONFORGE_LANG"],
           let parsed = AppLanguage(rawValue: override) {
            switch parsed {
            case .simplifiedChinese:
                resolved = "zh-Hans"
            case .english:
                resolved = "en"
            case .system:
                resolved = Self.systemLanguage()
            }
        } else {
            resolved = Self.systemLanguage()
        }
    }

    private static func systemLanguage() -> String {
        let first = Locale.preferredLanguages.first?.lowercased() ?? "en"
        return first.hasPrefix("zh") ? "zh-Hans" : "en"
    }

    func s(_ key: String) -> String {
        guard resolved == "en" else { return key }
        return Self.english[key] ?? key
    }

    private static let english: [String: String] = [
        // 形状
        "满版": "Full Bleed",
        "圆形": "Circle",
        "直角": "Square",
        // 填充
        "填充方式": "Content Mode",
        "填充": "Fill",
        "适应": "Fit",
        // 缩放
        "缩放": "Zoom",
        "100% 为原始大小，可缩小或放大": "100% is actual size; drag to shrink or enlarge",
        // 位置
        "位置": "Position",
        "水平": "Horizontal",
        "垂直": "Vertical",
        "重置": "Reset",
        "可直接在预览图上拖动，或用方向键移动（Shift 加速）": "Drag on the preview, or use the arrow keys (hold Shift for larger steps)",
        // 背景与玻璃
        "背景": "Background",
        "透明": "Transparent",
        "纯色": "Solid",
        "渐变": "Gradient",
        "背景色": "Background Color",
        "顶部色": "Top Color",
        "底部色": "Bottom Color",
        "玻璃质感": "Glass Finish",
        "macOS 27 风格高光、边缘与投影": "macOS 27 highlights, edges and shadow",
        // 主区域
        "图片转 macOS 图标": "Turn images into macOS icons",
        "图标形状": "Icon Shape",
        "把图片拖到这里": "Drop an image here",
        "支持 PNG、JPG、HEIC、WebP、TIFF、GIF、BMP": "Supports PNG, JPG, HEIC, WebP, TIFF, GIF, BMP",
        // 按钮与菜单
        "选择图片…": "Choose Image…",
        "选择图片": "Choose an Image",
        "导出 .icns": "Export .icns",
        "导出 .icns…": "Export .icns…",
        "选择图片作为图标来源": "Choose an image to use as the icon source",
        "选择": "Choose",
        "导出": "Export",
        // 状态消息
        "正在导出…": "Exporting…",
        "已导出 %@（10 个尺寸：16 – 1024 px）": "Exported %@ (10 sizes: 16 – 1024 px)",
        "无法读取这张图片：%@": "Couldn’t read this image: %@",
        "导出失败：%@": "Export failed: %@",
        // 页脚
        "输出 10 个尺寸：16 / 32 / 64 / 128 / 256 / 512 / 1024 px · Apple Silicon": "Outputs 10 sizes: 16 / 32 / 64 / 128 / 256 / 512 / 1024 px · Apple Silicon"
    ]
}
