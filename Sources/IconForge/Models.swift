import SwiftUI
import AppKit

enum IconShape: String, CaseIterable, Identifiable {
    case mac27, fullBleed, circle, rectangle
    var id: String { rawValue }
    var title: String {
        switch self {
        case .mac27: return "macOS 27"
        case .fullBleed: return L10n.shared.s("满版")
        case .circle: return L10n.shared.s("圆形")
        case .rectangle: return L10n.shared.s("直角")
        }
    }
}

enum FillMode: String, CaseIterable, Identifiable {
    case cover, fit
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cover: return L10n.shared.s("填充")
        case .fit: return L10n.shared.s("适应")
        }
    }
}

enum BackgroundMode: String, CaseIterable, Identifiable {
    case transparent, solid, gradient
    var id: String { rawValue }
    var title: String {
        switch self {
        case .transparent: return L10n.shared.s("透明")
        case .solid: return L10n.shared.s("纯色")
        case .gradient: return L10n.shared.s("渐变")
        }
    }
}

struct RGBAColor: Equatable, Hashable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double

    init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .black
        self.init(Double(ns.redComponent), Double(ns.greenComponent), Double(ns.blueComponent), Double(ns.alphaComponent))
    }

    var color: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    var cgColor: CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }
}

struct IconSettings: Equatable {
    var shape: IconShape = .mac27
    var fill: FillMode = .cover
    var background: BackgroundMode = .transparent
    var primary: RGBAColor = RGBAColor(0.25, 0.39, 0.98)
    var secondary: RGBAColor = RGBAColor(0.56, 0.27, 0.95)
    /// 图片缩放：1.0 为铺满主体；< 1 缩小并在四周留白；> 1 放大居中裁切（范围 0.5 ~ 2.0）
    var zoom: Double = 1.0
    /// 图片位置偏移，以图标主体边长的比例表示（范围 -0.5 ~ 0.5，正 X 向右、正 Y 向下）
    var offsetX: Double = 0
    var offsetY: Double = 0
    /// 玻璃高光、玻璃边缘与投影
    var gloss: Bool = true
}

/// 界面底部显示的状态提示（存枚举而不是成品字符串，切换语言时可即时重新渲染）
enum Notice: Equatable {
    case exporting
    case exported(String)
    case loadFailed(String)
    case exportFailed(String)

    var isError: Bool {
        switch self {
        case .loadFailed, .exportFailed: return true
        case .exporting, .exported: return false
        }
    }

    func text(_ l10n: L10n) -> String {
        switch self {
        case .exporting:
            return l10n.s("正在导出…")
        case .exported(let name):
            return String(format: l10n.s("已导出 %@（10 个尺寸：16 – 1024 px）"), name)
        case .loadFailed(let name):
            return String(format: l10n.s("无法读取这张图片：%@"), name)
        case .exportFailed(let reason):
            return String(format: l10n.s("导出失败：%@"), reason)
        }
    }
}
