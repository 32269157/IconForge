import Foundation
import CoreGraphics
import ImageIO
import Accelerate
import SwiftUI

/// 一块 RGBA8888（预乘 alpha、sRGB）的位图
struct Bitmap {
    let width: Int
    let height: Int
    var pixels: [UInt8]
}

enum IconGeometry {
    static let canvas: CGFloat = 1024
    /// macOS 27 图标主体：1024 画布中居中 824×824，四周留 100px
    static let bodySide: CGFloat = 824
    static let bodyInset: CGFloat = 100
    /// 连续圆角：SwiftUI `.continuous` 语义下 cornerRadius = 214（可见半径≈185.4，占主体 22.5%）
    static let cornerRadiusRatio: CGFloat = 214.0 / 824.0
    static let fullBleedInset: CGFloat = 12

    /// 缩放范围：50% ~ 200%
    static let zoomRange: ClosedRange<Double> = 0.5...2.0
    /// 位置偏移范围：-50% ~ +50%（以图标主体边长为基准）
    static let panRange: ClosedRange<Double> = -0.5...0.5

    static func clampedZoom(_ zoom: Double) -> CGFloat {
        CGFloat(min(max(zoom, zoomRange.lowerBound), zoomRange.upperBound))
    }

    static func clampedPan(_ value: Double) -> Double {
        min(max(value, panRange.lowerBound), panRange.upperBound)
    }

    /// 以容器中心为基准，按缩放系数得到图片的基准区域
    static func zoomedRect(in container: CGRect, zoom: CGFloat) -> CGRect {
        let side = container.width * zoom
        return CGRect(x: container.midX - side / 2, y: container.midY - side / 2, width: side, height: side)
    }

    /// 图片实际绘制区域：先按缩放得到基准区域，再按位置偏移平移（CG 坐标 y 向上，offsetY 正值表示向下）
    static func imageRect(in container: CGRect, zoom: CGFloat, offsetX: Double, offsetY: Double) -> CGRect {
        let base = zoomedRect(in: container, zoom: zoom)
        let dx = CGFloat(clampedPan(offsetX)) * container.width
        let dy = -CGFloat(clampedPan(offsetY)) * container.height
        // 取整到整像素，保证落在像素网格上减少插值误差
        let snappedX = (base.origin.x + dx).rounded(.toNearestOrEven)
        let snappedY = (base.origin.y + dy).rounded(.toNearestOrEven)
        return CGRect(x: snappedX, y: snappedY, width: base.width, height: base.height)
    }

    static func bodyRect(for shape: IconShape) -> CGRect {
        switch shape {
        case .mac27, .circle, .rectangle:
            return CGRect(x: bodyInset, y: bodyInset, width: bodySide, height: bodySide)
        case .fullBleed:
            return CGRect(x: fullBleedInset, y: fullBleedInset, width: canvas - fullBleedInset * 2, height: canvas - fullBleedInset * 2)
        }
    }

    /// 形状路径（y 向上坐标系；形状上下对称，可直接使用 SwiftUI 生成的路径）
    static func path(in rect: CGRect, shape: IconShape) -> CGPath {
        switch shape {
        case .mac27, .fullBleed:
            let radius = min(rect.width, rect.height) * cornerRadiusRatio
            return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath
        case .circle:
            return CGPath(ellipseIn: rect, transform: nil)
        case .rectangle:
            return CGPath(rect: rect, transform: nil)
        }
    }
}

enum IconRenderer {
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    // 玻璃打光参数（由 macOS 27 系统图标实测反推）
    private static let crispTop: Float = 0.60          // 顶部锐边高光峰值不透明度
    private static let crispBottomRatio: Float = 0.72  // 底部相对顶部（光从上方来）
    private static let crispDecay: Float = 4.2         // 锐边衰减长度（px，1024 画布）
    private static let glowTop: Float = 0.065          // 顶部柔光峰值
    private static let glowBottomRatio: Float = 0.70
    private static let glowDecay: Float = 11.5
    private static let bevelAmp: Float = 19.0          // 左右侧内倒角暗边：边缘处减去的亮度（0...255 单位，实测各图标一致约 19）
    private static let bevelWidth: Float = 8.6         // 暗边宽度（px）
    // 投影参数（实测：σ≈16.5、下移 9px、整体不透明度 0.24）
    private static let shadowOffsetY = 9
    private static let shadowBlurRadius = 16
    private static let shadowOpacity: Float = 0.24

    // MARK: - 母版渲染（1024）

    /// macOS 27 风格 / 满版：优先交给系统引擎（Icon Composer 的 ictool）渲染遮罩、玻璃光效与抗锯齿；
    /// 其他形状或含透明区域的美术稿，回退到手写的高光着色管线。
    static func renderMaster(image: CGImage, settings: IconSettings) -> Bitmap {
        if settings.shape == .mac27 || settings.shape == .fullBleed,
           let art = bakeArtwork(image: image, settings: settings),
           let systemArt = systemArtwork(art, settings: settings),
           let systemIcon = SystemIconRenderer.render(artwork: systemArt, specular: settings.gloss) {
            return settings.shape == .fullBleed ? systemIcon : placeInMacGrid(systemIcon)
        }
        return renderProcedural(image: image, settings: settings)
    }

    /// 系统引擎要求美术稿铺满 1024 画布。
    /// 素材本身带透明像素（例如自带透明圆角的 PNG）且背景为透明时，用最近的不透明像素颜色向四周补齐，
    /// 这样仍走系统引擎，不会退回手写着色管线（旧管线的高光呈珠串状、边缘有台阶感）。
    /// 透明背景 + 缩小（缩放 < 100%）保留“透明画框”语义，继续走手写管线。
    private static func systemArtwork(_ art: Bitmap, settings: IconSettings) -> Bitmap? {
        if isFullyOpaque(art) { return art }
        guard settings.background == .transparent, settings.zoom >= 0.999 else { return nil }
        return fillTransparentPixels(art)
    }

    /// 把 bbox 内透明的像素用最近的不透明像素颜色补齐成完全不透明（先横向、再纵向扫描）
    private static func fillTransparentPixels(_ art: Bitmap) -> Bitmap? {
        let w = art.width, h = art.height
        var pixels = art.pixels
        let opaqueThreshold: UInt8 = 250
        var known = [Bool](repeating: false, count: w * h)
        var any = false
        for i in 0..<(w * h) where pixels[i * 4 + 3] >= opaqueThreshold {
            known[i] = true
            any = true
        }
        guard any else { return nil }

        @inline(__always)
        func spread(from src: Int, to dst: Int) {
            let s = src * 4, d = dst * 4
            pixels[d] = pixels[s]
            pixels[d + 1] = pixels[s + 1]
            pixels[d + 2] = pixels[s + 2]
            pixels[d + 3] = 255
        }

        // 横向：每行从左、右两侧向透明区域延伸
        for y in 0..<h {
            let row = y * w
            var last = -1
            for x in 0..<w {
                let idx = row + x
                if known[idx] { last = idx }
                else if last >= 0 { spread(from: last, to: idx); known[idx] = true }
            }
            last = -1
            for x in stride(from: w - 1, through: 0, by: -1) {
                let idx = row + x
                if known[idx] { last = idx }
                else if last >= 0 { spread(from: last, to: idx); known[idx] = true }
            }
        }
        // 纵向：处理整行透明的区域
        for x in 0..<w {
            var last = -1
            for y in 0..<h {
                let idx = y * w + x
                if known[idx] { last = idx }
                else if last >= 0 { spread(from: last, to: idx); known[idx] = true }
            }
            last = -1
            for y in stride(from: h - 1, through: 0, by: -1) {
                let idx = y * w + x
                if known[idx] { last = idx }
                else if last >= 0 { spread(from: last, to: idx); known[idx] = true }
            }
        }
        for i in 0..<(w * h) { pixels[i * 4 + 3] = 255 }
        return Bitmap(width: w, height: h, pixels: pixels)
    }

    /// 烘焙铺满 1024 画布的平面美术稿（背景 + 图片，不含圆角遮罩 / 高光 / 投影）
    static func bakeArtwork(image: CGImage, settings: IconSettings) -> Bitmap? {
        let size = Int(IconGeometry.canvas)
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        pixels.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(
                data: raw.baseAddress,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            ctx.interpolationQuality = .high
            let canvas = CGRect(x: 0, y: 0, width: IconGeometry.canvas, height: IconGeometry.canvas)

            switch settings.background {
            case .transparent:
                break
            case .solid:
                ctx.setFillColor(settings.primary.cgColor)
                ctx.fill(canvas)
            case .gradient:
                let colors = [settings.primary.cgColor, settings.secondary.cgColor] as CFArray
                if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
                    ctx.drawLinearGradient(
                        grad,
                        start: CGPoint(x: canvas.midX, y: canvas.maxY),
                        end: CGPoint(x: canvas.midX, y: canvas.minY),
                        options: []
                    )
                }
            }

            let zoom = IconGeometry.clampedZoom(settings.zoom)
            let imageRect = IconGeometry.imageRect(
                in: canvas,
                zoom: zoom,
                offsetX: settings.offsetX,
                offsetY: settings.offsetY
            )
            if zoom < 0.999 {
                let radius = imageRect.width * IconGeometry.cornerRadiusRatio
                let clip = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: imageRect).cgPath
                ctx.saveGState()
                ctx.addPath(clip)
                ctx.clip()
                drawImage(image, in: imageRect, mode: settings.fill, ctx: ctx)
                ctx.restoreGState()
            } else {
                drawImage(image, in: imageRect, mode: settings.fill, ctx: ctx)
            }
        }
        return Bitmap(width: size, height: size, pixels: pixels)
    }

    static func isFullyOpaque(_ bitmap: Bitmap) -> Bool {
        var i = 3
        let n = bitmap.pixels.count
        while i < n {
            if bitmap.pixels[i] != 255 { return false }
            i += 4
        }
        return true
    }

    /// 把系统引擎渲染的 1024 满幅图标缩到 824，居中放进 1024 画布，并补上实测投影
    static func placeInMacGrid(_ icon: Bitmap) -> Bitmap {
        let side = Int(IconGeometry.bodySide)
        let inset = Int(IconGeometry.bodyInset)
        let size = Int(IconGeometry.canvas)
        let scaledIcon = scaled(icon, to: side)
        var out = [UInt8](repeating: 0, count: size * size * 4)
        var mask = [Float](repeating: 0, count: size * size)
        for y in 0..<side {
            let dstRow = (y + inset) * size + inset
            let srcRow = y * side
            for x in 0..<side {
                let s = (srcRow + x) * 4
                let d = (dstRow + x) * 4
                out[d] = scaledIcon.pixels[s]
                out[d + 1] = scaledIcon.pixels[s + 1]
                out[d + 2] = scaledIcon.pixels[s + 2]
                out[d + 3] = scaledIcon.pixels[s + 3]
                mask[dstRow + x] = Float(scaledIcon.pixels[s + 3]) / 255.0
            }
        }
        applyShadow(pixels: &out, mask: mask, size: size)
        return Bitmap(width: size, height: size, pixels: out)
    }

    /// 手写着色管线：连续圆角 + 逐像素高光/暗边 + 投影
    private static func renderProcedural(image: CGImage, settings: IconSettings) -> Bitmap {
        let size = Int(IconGeometry.canvas)
        let count = size * size

        // 1) 主体内容：背景 + 图片（裁剪到图标形状）
        var pixels = [UInt8](repeating: 0, count: count * 4)
        pixels.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(
                data: raw.baseAddress,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            drawBody(image: image, settings: settings, in: ctx)
        }

        // 2) 形状抗锯齿遮罩
        let mask = rasterizeMask(settings: settings, size: size)

        // 3) 玻璃材质：按到边界距离与法线逐像素叠加高光 / 暗边
        if settings.gloss {
            applyGlass(pixels: &pixels, mask: mask, size: size)
        }

        // 4) 投影：模糊遮罩下移后垫在主体下方（不透明黑影不再垫底，避免边缘发脏）
        if settings.shape == .mac27 {
            applyShadow(pixels: &pixels, mask: mask, size: size)
        }

        return Bitmap(width: size, height: size, pixels: pixels)
    }

    private static func drawBody(image: CGImage, settings: IconSettings, in ctx: CGContext) {
        let canvas = IconGeometry.canvas
        let body = IconGeometry.bodyRect(for: settings.shape)
        let bodyPath = IconGeometry.path(in: body, shape: settings.shape)

        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high
        ctx.clear(CGRect(x: 0, y: 0, width: canvas, height: canvas))

        ctx.saveGState()
        ctx.addPath(bodyPath)
        ctx.clip()

        // 背景
        switch settings.background {
        case .transparent:
            break
        case .solid:
            ctx.setFillColor(settings.primary.cgColor)
            ctx.fill(body)
        case .gradient:
            let colors = [settings.primary.cgColor, settings.secondary.cgColor] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: body.midX, y: body.maxY),
                    end: CGPoint(x: body.midX, y: body.minY),
                    options: []
                )
            }
        }

        // 图片（缩小时按内缩形状裁成圆角窗；放大时由主体形状裁剪；可再叠加位置偏移）
        let zoom = IconGeometry.clampedZoom(settings.zoom)
        let imageRect = IconGeometry.imageRect(
            in: body,
            zoom: zoom,
            offsetX: settings.offsetX,
            offsetY: settings.offsetY
        )
        if zoom < 0.999 {
            let clipPath = IconGeometry.path(in: imageRect, shape: settings.shape)
            ctx.saveGState()
            ctx.addPath(clipPath)
            ctx.clip()
            drawImage(image, in: imageRect, mode: settings.fill, ctx: ctx)
            ctx.restoreGState()
        } else {
            drawImage(image, in: imageRect, mode: settings.fill, ctx: ctx)
        }
        ctx.restoreGState()
    }

    private static func drawImage(_ image: CGImage, in rect: CGRect, mode: FillMode, ctx: CGContext) {
        let iw = CGFloat(image.width)
        let ih = CGFloat(image.height)
        guard iw > 0, ih > 0 else { return }
        let scaleX = rect.width / iw
        let scaleY = rect.height / ih
        let scale = (mode == .cover) ? max(scaleX, scaleY) : min(scaleX, scaleY)
        let w = iw * scale
        let h = ih * scale
        ctx.draw(image, in: CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
    }

    /// 抗锯齿的形状遮罩：0...1，行序与像素缓冲区一致（第 0 行 = 顶部）
    private static func rasterizeMask(settings: IconSettings, size: Int) -> [Float] {
        var bytes = [UInt8](repeating: 0, count: size * size)
        let body = IconGeometry.bodyRect(for: settings.shape)
        let path = IconGeometry.path(in: body, shape: settings.shape)
        bytes.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(
                data: raw.baseAddress,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.addPath(path)
            ctx.fillPath()
        }
        return bytes.map { Float($0) / 255.0 }
    }

    // MARK: - 玻璃材质（逐像素）

    private static func applyGlass(pixels: inout [UInt8], mask: [Float], size: Int) {
        let count = size * size

        // 1) 到边界的精确欧氏距离（EDT）
        let inf = 1e12
        var grid = [Double](repeating: 0, count: count)
        for i in 0..<count { grid[i] = mask[i] >= 0.5 ? inf : 0 }
        edt2D(&grid, width: size, height: size)
        var dist = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let d = sqrt(grid[i]) - 0.5
            dist[i] = d > 0 ? Float(d) : 0
        }
        // 2) 平滑距离场 → 梯度即向内法线
        var smooth = dist
        boxBlur(&smooth, width: size, height: size, radius: 2, passes: 2)

        // 查表加速
        let maxD: Float = 56
        let dStep: Float = 0.25
        let dCount = Int(maxD / dStep) + 1
        var crispLUT = [Float](repeating: 0, count: dCount)
        var glowLUT = [Float](repeating: 0, count: dCount)
        for i in 0..<dCount {
            let d = Double(Float(i) * dStep)
            crispLUT[i] = Float(exp(-d / Double(crispDecay)))
            glowLUT[i] = Float(exp(-d / Double(glowDecay)))
        }
        var pow12LUT = [Float](repeating: 0, count: 257)
        for i in 0...256 { pow12LUT[i] = Float(pow(Double(i) / 256.0, 1.2)) }

        pixels.withUnsafeMutableBufferPointer { buf in
            let p = buf.baseAddress!
            mask.withUnsafeBufferPointer { maskBuf in
                let mP = maskBuf.baseAddress!
                dist.withUnsafeBufferPointer { distBuf in
                    let dP = distBuf.baseAddress!
                    smooth.withUnsafeBufferPointer { smBuf in
                        let sP = smBuf.baseAddress!
                        crispLUT.withUnsafeBufferPointer { cBuf in
                            glowLUT.withUnsafeBufferPointer { gBuf in
                                pow12LUT.withUnsafeBufferPointer { powBuf in
                                    let cTop = crispTop
                                    let gTop = glowTop
                                    let cRatio = crispBottomRatio
                                    let gRatio = glowBottomRatio
                                    let bevAmp = bevelAmp
                                    let bevW = bevelWidth

                                    for y in 0..<size {
                                        let row = y * size
                                        for x in 0..<size {
                                            let idx = row + x
                                            let d = dP[idx]
                                            if d >= maxD { continue }
                                            let coverage = mP[idx]
                                            let base = idx * 4
                                            let pixelAlpha = Float(p[base + 3]) / 255.0
                                            if coverage <= 0.002 && pixelAlpha <= 0.002 { continue }

                                            // 向内法线的 y 分量（图像坐标，向下为正；顶部 +1，底部 -1）
                                            let ym = y > 0 ? sP[idx - size] : sP[idx]
                                            let yp = y < size - 1 ? sP[idx + size] : sP[idx]
                                            let xm = x > 0 ? sP[idx - 1] : sP[idx]
                                            let xp = x < size - 1 ? sP[idx + 1] : sP[idx]
                                            let gy = (yp - ym) * 0.5
                                            let gx = (xp - xm) * 0.5
                                            let gl = sqrt(gx * gx + gy * gy)
                                            if gl < 1e-4 { continue }
                                            var ny = gy / gl
                                            if ny > 1 { ny = 1 } else if ny < -1 { ny = -1 }
                                            let a = abs(ny)

                                            // 左右侧内倒角暗边（只在边界法线接近水平时出现）
                                            let side = max(0, 1 - a / 0.27)
                                            let bev = bevAmp * max(0, 1 - d / bevW) * side * side

                                            // 锐边高光（沿边界方向：顶/底强、侧面为零）+ 柔光
                                            let di = min(dCount - 1, Int(d / dStep))
                                            let bottomMix: Float = ny < 0 ? min(1, -ny) : 0
                                            let cAmp = cTop * (1 - (1 - cRatio) * bottomMix)
                                            let gAmp = gTop * (1 - (1 - gRatio) * bottomMix)
                                            let pi = min(256, Int(a * 256))
                                            let h = cAmp * cBuf[di] * (a * a * a) + gAmp * gBuf[di] * powBuf[pi]
                                            if h < 0.0008 && bev < 0.05 { continue }
                                            let hc = min(h, 0.92)

                                            if pixelAlpha > 0.002 {
                                                // 反预乘 → 先压暗（倒角）→ 再叠加白色高光 → 重新预乘
                                                let inv = 1 / pixelAlpha
                                                var r = Float(p[base]) * inv
                                                var g = Float(p[base + 1]) * inv
                                                var b = Float(p[base + 2]) * inv
                                                r = max(0, r - bev)
                                                g = max(0, g - bev)
                                                b = max(0, b - bev)
                                                r += (255 - r) * hc
                                                g += (255 - g) * hc
                                                b += (255 - b) * hc
                                                p[base] = UInt8(max(0, min(255, r * pixelAlpha)))
                                                p[base + 1] = UInt8(max(0, min(255, g * pixelAlpha)))
                                                p[base + 2] = UInt8(max(0, min(255, b * pixelAlpha)))
                                            } else if coverage > 0.002 {
                                                // 主体内的全透明区域（如透明背景 + 适应模式）：只留玻璃边缘高光
                                                let al = hc * coverage
                                                let v = UInt8(max(0, min(255, 255 * al)))
                                                p[base] = v
                                                p[base + 1] = v
                                                p[base + 2] = v
                                                p[base + 3] = v
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 投影

    private static func applyShadow(pixels: inout [UInt8], mask: [Float], size: Int) {
        let count = size * size
        var shifted = [Float](repeating: 0, count: count)
        for y in shadowOffsetY..<size {
            let src = (y - shadowOffsetY) * size
            let dst = y * size
            for x in 0..<size { shifted[dst + x] = mask[src + x] }
        }
        boxBlur(&shifted, width: size, height: size, radius: shadowBlurRadius, passes: 3)

        pixels.withUnsafeMutableBufferPointer { buf in
            let p = buf.baseAddress!
            shifted.withUnsafeBufferPointer { sh in
                let sP = sh.baseAddress!
                mask.withUnsafeBufferPointer { mk in
                    let mP = mk.baseAddress!
                    for i in 0..<count {
                        let cov = mP[i]
                        if cov >= 0.999 { continue }
                        let s = min(1, sP[i] * shadowOpacity)
                        if s <= 0.0008 { continue }
                        // 垫在主体下方：主体 alpha = cov（抗锯齿），阴影只透出 (1 - cov) 的部分
                        let outA = cov + (1 - cov) * s
                        p[i * 4 + 3] = UInt8(max(0, min(255, outA * 255)))
                    }
                }
            }
        }
    }

    // MARK: - 图像工具

    /// 一维欧氏距离变换（Felzenszwalb–Huttenlocher）
    private static func edt1D(_ f: inout [Double], _ d: inout [Double], _ v: inout [Int], _ z: inout [Double], _ n: Int) {
        var k = 0
        v[0] = 0
        z[0] = -1e20
        z[1] = 1e20
        for q in 1..<n {
            var s = 0.0
            while true {
                let p = v[k]
                s = ((f[q] + Double(q * q)) - (f[p] + Double(p * p))) / Double(2 * q - 2 * p)
                if s <= z[k] && k > 0 {
                    k -= 1
                } else {
                    break
                }
            }
            if s <= z[k] {
                v[0] = q
                z[0] = -1e20
                z[1] = 1e20
            } else {
                k += 1
                v[k] = q
                z[k] = s
                z[k + 1] = 1e20
            }
        }
        k = 0
        for q in 0..<n {
            while z[k + 1] < Double(q) { k += 1 }
            let p = v[k]
            d[q] = Double((q - p) * (q - p)) + f[p]
        }
    }

    private static func edt2D(_ grid: inout [Double], width: Int, height: Int) {
        let m = max(width, height)
        var f = [Double](repeating: 0, count: m)
        var d = [Double](repeating: 0, count: m)
        var v = [Int](repeating: 0, count: m)
        var z = [Double](repeating: 0, count: m + 2)
        grid.withUnsafeMutableBufferPointer { g in
            let gp = g.baseAddress!
            // 列
            for x in 0..<width {
                for y in 0..<height { f[y] = gp[y * width + x] }
                edt1D(&f, &d, &v, &z, height)
                for y in 0..<height { gp[y * width + x] = d[y] }
            }
            // 行
            for y in 0..<height {
                let row = y * width
                for x in 0..<width { f[x] = gp[row + x] }
                edt1D(&f, &d, &v, &z, width)
                for x in 0..<width { gp[row + x] = d[x] }
            }
        }
    }

    /// 可分离盒式模糊（乒乓实现，边界复制填充）
    private static func boxBlur(_ arr: inout [Float], width: Int, height: Int, radius: Int, passes: Int) {
        guard radius > 0, passes > 0 else { return }
        let count = width * height
        var tmp = [Float](repeating: 0, count: count)
        let window = Float(2 * radius + 1)
        arr.withUnsafeMutableBufferPointer { aBuf in
            tmp.withUnsafeMutableBufferPointer { tBuf in
                let a = aBuf.baseAddress!
                let t = tBuf.baseAddress!
                for _ in 0..<passes {
                    // 横向 a → t
                    for y in 0..<height {
                        let row = y * width
                        var sum: Float = 0
                        for k in -radius...radius {
                            let xx = k < 0 ? 0 : (k >= width ? width - 1 : k)
                            sum += a[row + xx]
                        }
                        for x in 0..<width {
                            t[row + x] = sum / window
                            let addX = x + radius + 1
                            let subX = x - radius
                            sum += a[row + (addX >= width ? width - 1 : addX)]
                            sum -= a[row + (subX < 0 ? 0 : subX)]
                        }
                    }
                    // 纵向 t → a
                    for x in 0..<width {
                        var sum: Float = 0
                        for k in -radius...radius {
                            let yy = k < 0 ? 0 : (k >= height ? height - 1 : k)
                            sum += t[yy * width + x]
                        }
                        for y in 0..<height {
                            a[y * width + x] = sum / window
                            let addY = y + radius + 1
                            let subY = y - radius
                            sum += t[(addY >= height ? height - 1 : addY) * width + x]
                            sum -= t[(subY < 0 ? 0 : subY) * width + x]
                        }
                    }
                }
            }
        }
    }

    // MARK: - 缩放与转换

    /// 高质量（Lanczos）下采样
    static func scaled(_ bitmap: Bitmap, to n: Int) -> Bitmap {
        if n == bitmap.width && n == bitmap.height { return bitmap }
        var out = [UInt8](repeating: 0, count: n * n * 4)
        var srcPixels = bitmap.pixels
        srcPixels.withUnsafeMutableBytes { srcRaw in
            out.withUnsafeMutableBytes { dstRaw in
                var src = vImage_Buffer(
                    data: srcRaw.baseAddress,
                    height: vImagePixelCount(bitmap.height),
                    width: vImagePixelCount(bitmap.width),
                    rowBytes: bitmap.width * 4
                )
                var dst = vImage_Buffer(
                    data: dstRaw.baseAddress,
                    height: vImagePixelCount(n),
                    width: vImagePixelCount(n),
                    rowBytes: n * 4
                )
                let flags = vImage_Flags(kvImageHighQualityResampling)
                _ = vImageScale_ARGB8888(&src, &dst, nil, flags)
            }
        }
        return Bitmap(width: n, height: n, pixels: out)
    }

    static func makeCGImage(_ bitmap: Bitmap) -> CGImage {
        let data = Data(bitmap.pixels)
        let provider = CGDataProvider(data: data as CFData)!
        return CGImage(
            width: bitmap.width,
            height: bitmap.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bitmap.width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )!
    }

    static func pngData(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}

enum ImageLoader {
    /// 读取图片并按 EXIF 方向摆正；超大图先限制到 4096px
    static func load(from url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4096,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
            return thumb
        }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }
}
