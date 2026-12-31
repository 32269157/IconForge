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
        .defaultSize(width: 980, height: 720)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L10n.shared.s("选择图片…")) { model.openPanel() }
                    .keyboardShortcut("o", modifiers: .command)
                Button(L10n.shared.s("导出 .icns…")) { model.exportICNS() }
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
    @Published var notice: Notice?

    let thumbSizes = [16, 32, 64, 128]
    @Published private(set) var isRendering = false
    private var renderTask: Task<Void, Never>?
    private var renderGeneration = 0
    private var pendingRender = false

    // MARK: - 输入

    func openPanel() {
        let l10n = L10n.shared
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = l10n.s("选择图片")
        panel.prompt = l10n.s("选择")
        panel.message = l10n.s("选择图片作为图标来源")
        if panel.runModal() == .OK, let url = panel.url {
            load(url: url)
        }
    }

    func load(url: URL) {
        guard let image = ImageLoader.load(from: url) else {
            notice = .loadFailed(url.lastPathComponent)
            return
        }
        source = image
        sourceName = url.lastPathComponent
        notice = nil
        render()
    }

    // MARK: - 预览

    private func render() {
        guard source != nil else {
            renderTask?.cancel()
            renderTask = nil
            pendingRender = false
            isRendering = false
            preview = nil
            thumbs = []
            return
        }
        pendingRender = true
        if renderTask == nil {
            startRenderLoop()
        }
    }

    /// 合并连续改动的渲染循环：
    /// - 首次改动后等 80ms 再渲染，避免拖动滑块时每个像素都调用系统引擎；
    /// - 渲染期间到来的新改动只记一个待办，当前渲染结束后自动用最新设置再渲染一轮，
    ///   这样长按方向键 / 持续拖动时画面也会持续更新，而不是一直取消、永远不渲染。
    private func startRenderLoop() {
        renderTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 80_000_000)
            while !Task.isCancelled {
                guard let self, let source = self.source else { break }
                self.pendingRender = false
                let settings = self.settings
                let sizes = self.thumbSizes
                self.renderGeneration += 1
                let generation = self.renderGeneration
                self.isRendering = true
                let master = await Task.detached(priority: .userInitiated) {
                    IconRenderer.renderMaster(image: source, settings: settings)
                }.value
                if Task.isCancelled { return }
                if self.renderGeneration == generation {
                    // 预览直接用 1024 母版（Retina 下 400pt 需要 800px）；缩略图按 2x 像素渲染
                    let previewImage = IconRenderer.makeCGImage(master)
                    let thumbImages = sizes.map { size -> Thumb in
                        Thumb(size: size, image: IconRenderer.makeCGImage(IconRenderer.scaled(master, to: size * 2)))
                    }
                    self.preview = previewImage
                    self.thumbs = thumbImages
                    self.isRendering = false
                }
                if self.pendingRender && !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 40_000_000)
                    continue
                }
                break
            }
            guard let self else { return }
            self.renderTask = nil
            if self.pendingRender, self.source != nil {
                self.startRenderLoop()
            }
        }
    }

    // MARK: - 导出

    func exportICNS() {
        guard let source else { return }
        let l10n = L10n.shared
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "icns") ?? .data]
        let base = (sourceName as NSString).deletingPathExtension
        panel.nameFieldStringValue = (base.isEmpty ? "AppIcon" : base) + ".icns"
        panel.canCreateDirectories = true
        panel.title = l10n.s("导出 .icns")
        panel.prompt = l10n.s("导出")
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let settings = self.settings
        notice = .exporting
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
                notice = .exportFailed(error.localizedDescription)
            } else {
                notice = .exported(url.lastPathComponent)
            }
        }
    }
}
