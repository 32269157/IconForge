import SwiftUI
import AppKit
import UniformTypeIdentifiers

@main
enum Entry {
    static func main() {
        if CLI.runIfRequested() { return }
        IconForgeApp.main()
    }
}

struct IconForgeApp: App {
    @StateObject private var model = IconModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
        }
        .defaultSize(width: 980, height: 700)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("选择图片…") { model.openPanel() }
                    .keyboardShortcut("o", modifiers: .command)
                Button("导出 .icns…") { model.exportICNS() }
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(model.source == nil)
            }
        }
    }
}

@MainActor
final class IconModel: ObservableObject {
    struct Thumb: Identifiable {
        let size: Int
        let image: CGImage
        var id: Int { size }
    }

    @Published var settings = IconSettings() {
        didSet { if settings != oldValue { render() } }
    }
    @Published private(set) var source: CGImage?
    @Published private(set) var sourceName: String = ""
    @Published private(set) var preview: CGImage?
    @Published private(set) var thumbs: [Thumb] = []
    @Published var isTargeted = false
    @Published var message: String?
    @Published var isError = false

    let thumbSizes = [16, 32, 64, 128]
    @Published private(set) var isRendering = false
    private var renderTask: Task<Void, Never>?
    private var renderGeneration = 0

    // MARK: - 输入

    func openPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "选择"
        panel.message = "选择一张图片作为图标来源"
        if panel.runModal() == .OK, let url = panel.url {
            load(url: url)
        }
    }

    func load(url: URL) {
        guard let image = ImageLoader.load(from: url) else {
            message = "无法读取这张图片：\(url.lastPathComponent)"
            isError = true
            return
        }
        source = image
        sourceName = url.lastPathComponent
        message = nil
        isError = false
        render()
    }

    // MARK: - 预览

    private func render() {
        guard let source else {
            renderTask?.cancel()
            renderTask = nil
            isRendering = false
            preview = nil
            thumbs = []
            return
        }
        renderGeneration += 1
        let generation = renderGeneration
        let settings = self.settings
        let sizes = thumbSizes
        renderTask?.cancel()
        isRendering = true
        renderTask = Task { [weak self] in
            // 合并连续改动：稍等片刻再渲染，期间如有新改动，本任务会在等待中被取消
            try? await Task.sleep(nanoseconds: 120_000_000)
            if Task.isCancelled { return }
            let master = await Task.detached(priority: .userInitiated) {
                IconRenderer.renderMaster(image: source, settings: settings)
            }.value
            if Task.isCancelled { return }
            // 预览直接用 1024 母版（Retina 下 400pt 需要 800px）；缩略图按 2x 像素渲染
            let previewImage = IconRenderer.makeCGImage(master)
            let thumbImages = sizes.map { size -> Thumb in
                Thumb(size: size, image: IconRenderer.makeCGImage(IconRenderer.scaled(master, to: size * 2)))
            }
            guard let self, self.renderGeneration == generation else { return }
            self.preview = previewImage
            self.thumbs = thumbImages
            self.isRendering = false
        }
    }

    // MARK: - 导出

    func exportICNS() {
        guard let source else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "icns") ?? .data]
        let base = (sourceName as NSString).deletingPathExtension
        panel.nameFieldStringValue = (base.isEmpty ? "AppIcon" : base) + ".icns"
        panel.canCreateDirectories = true
        panel.prompt = "导出"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let settings = self.settings
        message = "正在导出…"
        isError = false
        Task {
            let error: Error? = await Task.detached(priority: .userInitiated) {
                do {
                    try IconExporter.writeICNS(image: source, settings: settings, to: url)
                    return nil
                } catch {
                    return error
                }
            }.value
            if let error {
                isError = true
                message = "导出失败：\(error.localizedDescription)"
            } else {
                isError = false
                message = "已导出 \(url.lastPathComponent)（10 个尺寸：16 – 1024 px）"
            }
        }
    }
}
