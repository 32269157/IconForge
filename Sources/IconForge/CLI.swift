import Foundation
import SwiftUI
import AppKit

/// 无界面模式：用于构建脚本生成 App 图标与命令行自测
///   IconForge --make-appicon <out.icns>
///   IconForge --export <input-image> <out.icns> [--shape mac27|fullBleed|circle|rectangle] [--bg transparent|solid|gradient] [--fill cover|fit] [--zoom 1.2] [--offset-x 0.1] [--offset-y -0.05] [--nogloss]
///   （--inset 为旧参数，仍兼容：zoom = 1 - 2 × inset）
enum CLI {
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard args.count >= 2, args[1].hasPrefix("--") else { return false }
        switch args[1] {
        case "--make-appicon":
            guard args.count >= 3 else { fail("usage: --make-appicon <out.icns>") }
            do {
                try IconExporter.legacyCanvasICNS(art: AppIconArt.canvasArt())
                    .write(to: URL(fileURLWithPath: args[2]), options: .atomic)
                print("app icon written: \(args[2])")
                return true
            } catch {
                fail("failed to write app icon: \(error)")
            }

        case "--export":
            guard args.count >= 4 else { fail("usage: --export <input> <out.icns>") }
            let input = URL(fileURLWithPath: args[2])
            let output = URL(fileURLWithPath: args[3])
            guard let image = ImageLoader.load(from: input) else { fail("cannot read image: \(input.path)") }

            var settings = IconSettings()
            if let shape = value(of: "--shape", in: args), let parsed = IconShape(rawValue: shape) {
                settings.shape = parsed
            }
            if let bg = value(of: "--bg", in: args), let parsed = BackgroundMode(rawValue: bg) {
                settings.background = parsed
            }
            if let fill = value(of: "--fill", in: args), let parsed = FillMode(rawValue: fill) {
                settings.fill = parsed
            }
            if let zoom = value(of: "--zoom", in: args), let parsed = Double(zoom) {
                settings.zoom = parsed
            } else if let inset = value(of: "--inset", in: args), let parsed = Double(inset) {
                settings.zoom = 1 - 2 * parsed
            }
            if let ox = value(of: "--offset-x", in: args), let parsed = Double(ox) {
                settings.offsetX = IconGeometry.clampedPan(parsed)
            }
            if let oy = value(of: "--offset-y", in: args), let parsed = Double(oy) {
                settings.offsetY = IconGeometry.clampedPan(parsed)
            }
            if args.contains("--nogloss") { settings.gloss = false }

            do {
                try IconExporter.writeICNS(image: image, settings: settings, to: output)
                print("icns written: \(output.path)")
                return true
            } catch {
                fail("failed to write icns: \(error)")
            }

        case "--render-ui":
            guard args.count >= 3 else { fail("usage: --render-ui <out.png> [input-image]") }
            let outURL = URL(fileURLWithPath: args[2])
            let inputURL: URL? = args.count >= 4 ? URL(fileURLWithPath: args[3]) : nil
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            Task { @MainActor in
                let model = IconModel()
                if let inputURL { model.load(url: inputURL) }
                if let shape = value(of: "--shape", in: args), let parsed = IconShape(rawValue: shape) {
                    model.settings.shape = parsed
                }
                if let zoom = value(of: "--zoom", in: args), let parsed = Double(zoom) {
                    model.settings.zoom = parsed
                }
                if let ox = value(of: "--offset-x", in: args), let parsed = Double(ox) {
                    model.settings.offsetX = parsed
                }
                if let oy = value(of: "--offset-y", in: args), let parsed = Double(oy) {
                    model.settings.offsetY = parsed
                }
                let view = ContentView()
                    .environmentObject(model)
                    .frame(width: 980, height: 720)
                let hosting = NSHostingView(rootView: view)
                hosting.frame = NSRect(x: 0, y: 0, width: 980, height: 720)
                let window = NSWindow(
                    contentRect: hosting.frame,
                    styleMask: [.borderless],
                    backing: .buffered,
                    defer: false
                )
                window.contentView = hosting
                app.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
                hosting.layoutSubtreeIfNeeded()
                // 等异步预览渲染完成（系统引擎一次约 0.6s）
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                    hosting.layoutSubtreeIfNeeded()
                    hosting.displayIfNeeded()
                    guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { exit(1) }
                    hosting.cacheDisplay(in: hosting.bounds, to: rep)
                    guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
                    do {
                        try png.write(to: outURL)
                    } catch {
                        exit(1)
                    }
                    print("ui written: \(outURL.path)")
                    exit(0)
                }
            }
            app.run()
            return true

        default:
            return false
        }
    }

    private static func value(of flag: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}
