import SwiftUI
import AppKit

enum IconShape: String, CaseIterable, Identifiable {
    case mac27, fullBleed, circle, rectangle
    var id: String { rawValue }
    var title: String {
        switch self {
        case .mac27: return "macOS 27"
        case .fullBleed: return "满版"
        case .circle: return "圆形"
        case .rectangle: return "直角"
        }
    }
}

enum FillMode: String, CaseIterable, Identifiable {
    case cover, fit
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cover: return "填充"
        case .fit: return "适应"
        }
    }
}

enum BackgroundMode: String, CaseIterable, Identifiable {
    case transparent, solid, gradient
    var id: String { rawValue }
    var title: String {
        switch self {
        case .transparent: return "透明"
        case .solid: return "纯色"
        case .gradient: return "渐变"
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
    /// 玻璃高光、玻璃边缘与投影
    var gloss: Bool = true
}
