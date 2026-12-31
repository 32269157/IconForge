import Foundation
import CoreGraphics
import ImageIO

/// 调用 Icon Composer 内置的 `ictool`，用 macOS 27 系统引擎（真实 Liquid Glass）渲染图标。
/// 输入是铺满 1024 画布的平面美术稿，输出是系统渲染好的 1024 满幅图标（圆角外透明）。
enum SystemIconRenderer {
    static let ictoolPath: String? = {
        let fm = FileManager.default
        var candidates: [String] = []
        if let override = ProcessInfo.processInfo.environment["ICONFORGE_ICTOOL"], !override.isEmpty {
            candidates.append(override)
        }
        candidates.append("/Applications/Icon Composer.app/Contents/Executables/ictool")
        candidates.append("/System/Applications/Icon Composer.app/Contents/Executables/ictool")
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }()

    static var isAvailable: Bool { ictoolPath != nil }

    static func render(artwork: Bitmap, specular: Bool) -> Bitmap? {
        guard let tool = ictoolPath, artwork.width == 1024, artwork.height == 1024 else { return nil }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("IconForge-\(UUID().uuidString)", isDirectory: true)
        let iconDir = dir.appendingPathComponent("Art.icon", isDirectory: true)
        let assetsDir = iconDir.appendingPathComponent("Assets", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }

        do {
            try fm.createDirectory(at: assetsDir, withIntermediateDirectories: true)
            guard let png = IconRenderer.pngData(IconRenderer.makeCGImage(artwork)) else { return nil }
            try png.write(to: assetsDir.appendingPathComponent("art.png"))
            let doc: [String: Any] = [
                "fill": "none",
                "groups": [[
                    "blur-material": NSNull(),
                    "layers": [[
                        "glass": false,
                        "image-name": "art.png",
                        "name": "artwork",
                        "position": ["scale": 1.0, "translation-in-points": [0, 0]]
                    ]],
                    "lighting": "individual",
                    "shadow": ["kind": "neutral", "opacity": 0.5],
                    "specular": specular,
                    "translucency": ["enabled": false, "value": 0.5]
                ]],
                "supported-platforms": ["circles": ["watchOS"], "squares": "shared"]
            ]
            let json = try JSONSerialization.data(withJSONObject: doc, options: [.prettyPrinted])
            try json.write(to: iconDir.appendingPathComponent("icon.json"))
        } catch {
            return nil
        }

        let outURL = dir.appendingPathComponent("out.png")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: tool)
        proc.arguments = [
            iconDir.path, "--export-image", "--output-file", outURL.path,
            "--platform", "macOS", "--rendition", "Default",
            "--width", "1024", "--height", "1024", "--scale", "1"
        ]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
        } catch {
            return nil
        }
        proc.waitUntilExit()
        guard proc.terminationStatus == 0, fm.fileExists(atPath: outURL.path) else { return nil }
        return loadBitmap(outURL)
    }

    /// 读取 ictool 导出的 16bit Display P3 PNG，转到 8bit sRGB 预乘 RGBA
    private static func loadBitmap(_ url: URL) -> Bitmap? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let size = 1024
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        pixels.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(
                data: raw.baseAddress,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: IconRenderer.colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: size, height: size))
        }
        return Bitmap(width: size, height: size, pixels: pixels)
    }
}
