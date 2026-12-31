import Foundation
import CoreGraphics

/// 自研 ICNS 容器打包器（PNG 编码块，覆盖 16 ~ 1024 全部尺寸）
enum ICNSWriter {
    struct Chunk {
        let type: String
        let pixels: Int
    }

    /// type 与像素尺寸的对应关系（与 Apple 的 icns 规范一致）
    static let chunks: [Chunk] = [
        Chunk(type: "icp4", pixels: 16),
        Chunk(type: "icp5", pixels: 32),
        Chunk(type: "icp6", pixels: 64),
        Chunk(type: "ic07", pixels: 128),
        Chunk(type: "ic08", pixels: 256),
        Chunk(type: "ic09", pixels: 512),
        Chunk(type: "ic10", pixels: 1024),
        Chunk(type: "ic11", pixels: 32),
        Chunk(type: "ic12", pixels: 64),
        Chunk(type: "ic13", pixels: 256),
        Chunk(type: "ic14", pixels: 512)
    ]

    static func build(chunks: [(type: String, data: Data)]) -> Data {
        var body = Data()
        for chunk in chunks {
            precondition(chunk.type.utf8.count == 4, "icns chunk type must be 4 bytes")
            body.append(chunk.type.data(using: .ascii)!)
            var length = UInt32(chunk.data.count + 8).bigEndian
            withUnsafeBytes(of: &length) { body.append(contentsOf: $0) }
            body.append(chunk.data)
        }
        var out = Data("icns".utf8)
        var total = UInt32(body.count + 8).bigEndian
        withUnsafeBytes(of: &total) { out.append(contentsOf: $0) }
        out.append(body)
        return out
    }
}

enum IconExporter {
    /// 生成完整的 .icns 数据
    static func icnsData(image: CGImage, settings: IconSettings) -> Data {
        let master = IconRenderer.renderMaster(image: image, settings: settings)
        let uniqueSizes = Array(Set(ICNSWriter.chunks.map(\.pixels))).sorted()
        var pngs: [Int: Data] = [:]
        for pixels in uniqueSizes {
            let bitmap = IconRenderer.scaled(master, to: pixels)
            let cg = IconRenderer.makeCGImage(bitmap)
            pngs[pixels] = IconRenderer.pngData(cg) ?? Data()
        }
        let payload = ICNSWriter.chunks.map { (type: $0.type, data: pngs[$0.pixels] ?? Data()) }
        return ICNSWriter.build(chunks: payload)
    }

    static func writeICNS(image: CGImage, settings: IconSettings, to url: URL) throws {
        try icnsData(image: image, settings: settings).write(to: url, options: .atomic)
    }

    /// 仅含 ic09(512) + ic10(1024) 的全铺满旧式 icns，供 App 自身图标使用：
    /// macOS 27 会把这类没有留白的图稿自动裁成系统圆角并叠加玻璃质感
    static func legacyCanvasICNS(art: Bitmap) -> Data {
        let png1024 = IconRenderer.pngData(IconRenderer.makeCGImage(art)) ?? Data()
        let png512 = IconRenderer.pngData(IconRenderer.makeCGImage(IconRenderer.scaled(art, to: 512))) ?? Data()
        return ICNSWriter.build(chunks: [
            (type: "ic09", data: png512),
            (type: "ic10", data: png1024)
        ])
    }
}

/// App 自带图标的图稿：1024 全画布不透明渐变 + 白色星芒
enum AppIconArt {
    static func canvasArt() -> Bitmap {
        let size = 1024
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let cs = IconRenderer.colorSpace
        pixels.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(
                data: raw.baseAddress,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }

            let colors = [
                CGColor(srgbRed: 0.23, green: 0.43, blue: 0.98, alpha: 1),
                CGColor(srgbRed: 0.57, green: 0.25, blue: 0.96, alpha: 1)
            ] as CFArray
            if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1]) {
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: 512, y: 1024),
                    end: CGPoint(x: 512, y: 0),
                    options: []
                )
            }

            ctx.setShadow(
                offset: CGSize(width: 0, height: -10),
                blur: 30,
                color: CGColor(srgbRed: 0.10, green: 0.05, blue: 0.35, alpha: 0.35)
            )
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.addPath(sparklePath(center: CGPoint(x: 450, y: 500), radius: 300))
            ctx.fillPath()
            ctx.addPath(sparklePath(center: CGPoint(x: 760, y: 760), radius: 105))
            ctx.fillPath()
        }
        return Bitmap(width: size, height: size, pixels: pixels)
    }

    /// 四角星（内凹曲边）
    private static func sparklePath(center: CGPoint, radius: CGFloat, pinch: CGFloat = 0.14) -> CGPath {
        let path = CGMutablePath()
        let c = center
        let r = radius
        let k = radius * pinch
        path.move(to: CGPoint(x: c.x, y: c.y + r))
        path.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + k, y: c.y + k))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x + k, y: c.y - k))
        path.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - k, y: c.y - k))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x - k, y: c.y + k))
        path.closeSubpath()
        return path
    }
}
