import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct ContentView: View {
    @EnvironmentObject private var model: IconModel
    private let l10n = L10n.shared
    @State private var panBase: (x: Double, y: Double)?
    @State private var keyMonitor: Any?

    /// 预览区边长（pt），与下方缩略图网格同宽
    private let previewSize: CGFloat = 400

    /// 预览中图标主体的显示边长：用于把拖动距离换算成偏移比例
    private var previewBodySide: CGFloat {
        previewSize * IconGeometry.bodySide / IconGeometry.canvas
    }

    private var hasOffset: Bool {
        model.settings.offsetX != 0 || model.settings.offsetY != 0
    }

    var body: some View {
        HStack(spacing: 0) {
            previewPane
            Divider()
            controlPane
        }
        .frame(minWidth: 940, minHeight: 640)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay {
            if model.isTargeted {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [9, 7]))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $model.isTargeted) { providers in
            handleDrop(providers)
        }
        .onAppear { installKeyMonitor() }
        .onDisappear { removeKeyMonitor() }
    }

    // MARK: - 左侧预览

    private var previewPane: some View {
        VStack(spacing: 14) {
            ZStack {
                CheckerboardView()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                if let preview = model.preview {
                    Image(decorative: preview, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: previewSize, height: previewSize)
                        .gesture(panGesture)
                        .help(l10n.s("可直接在预览图上拖动，或用方向键移动（Shift 加速）"))
                } else {
                    emptyState
                }
            }
            .frame(width: previewSize, height: previewSize)
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            }
            .onTapGesture {
                if model.source == nil { model.openPanel() }
            }

            if !model.thumbs.isEmpty {
                HStack(alignment: .bottom, spacing: 26) {
                    ForEach(model.thumbs) { thumb in
                        VStack(spacing: 5) {
                            Image(decorative: thumb.image, scale: 1)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: CGFloat(thumb.size), height: CGFloat(thumb.size))
                            Text("\(thumb.size)")
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(height: 152, alignment: .bottom)
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 24)
        .padding(.horizontal, 28)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 在预览图上直接拖动来移动图片（上下左右均可）
    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .local)
            .onChanged { value in
                guard model.source != nil else { return }
                let base: (x: Double, y: Double)
                if let panBase {
                    base = panBase
                } else {
                    base = (model.settings.offsetX, model.settings.offsetY)
                    panBase = base
                }
                // 预览里图标主体边长为 previewBodySide 点，对应偏移比例 1.0
                let nx = base.x + Double(value.translation.width / previewBodySide)
                let ny = base.y + Double(value.translation.height / previewBodySide)
                model.settings.offsetX = IconGeometry.clampedPan((nx * 1000).rounded() / 1000)
                model.settings.offsetY = IconGeometry.clampedPan((ny * 1000).rounded() / 1000)
            }
            .onEnded { _ in
                panBase = nil
            }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.and.arrow.down")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.secondary)
            Text(l10n.s("把图片拖到这里"))
                .font(.title3.weight(.semibold))
            Text(l10n.s("支持 PNG、JPG、HEIC、WebP、TIFF、GIF、BMP"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Button(l10n.s("选择图片…")) { model.openPanel() }
                .padding(.top, 4)
        }
    }

    // MARK: - 右侧参数面板

    private var controlPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("IconForge")
                        .font(.title2.weight(.semibold))
                    if model.source != nil {
                        Text("\(model.sourceName) · \(model.source?.width ?? 0) × \(model.source?.height ?? 0)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text(l10n.s("图片转 macOS 图标"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.bottom, 2)

                section(l10n.s("图标形状")) {
                    Picker("", selection: $model.settings.shape) {
                        ForEach(IconShape.allCases) { shape in
                            Text(shape.title).tag(shape)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                }

                section(l10n.s("填充方式")) {
                    Picker("", selection: $model.settings.fill) {
                        ForEach(FillMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                }

                section(l10n.s("缩放")) {
                    HStack(spacing: 10) {
                        // 不用 step 参数（macOS 上会画出一排刻度线，看起来像一根黑线）；
                        // 滑块位置 -1...1 采用分段线性映射：0 居中对应 100%，左端 50%，右端 200%
                        Slider(value: Binding(
                            get: { zoomToSlider(model.settings.zoom) },
                            set: { model.settings.zoom = sliderToZoom($0) }
                        ), in: -1...1)
                        .help(l10n.s("100% 为原始大小，可缩小或放大"))
                        Text("\(Int((model.settings.zoom * 100).rounded()))%")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 46, alignment: .trailing)
                    }
                }

                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(l10n.s("位置"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(l10n.s("重置")) {
                            model.settings.offsetX = 0
                            model.settings.offsetY = 0
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                        .disabled(!hasOffset)
                        .opacity(hasOffset ? 1 : 0.35)
                    }
                    VStack(spacing: 8) {
                        offsetRow(
                            icon: "arrow.left.and.right",
                            help: l10n.s("水平"),
                            value: Binding(
                                get: { model.settings.offsetX },
                                set: { model.settings.offsetX = IconGeometry.clampedPan(($0 * 100).rounded() / 100) }
                            )
                        )
                        offsetRow(
                            icon: "arrow.up.and.down",
                            help: l10n.s("垂直"),
                            value: Binding(
                                get: { model.settings.offsetY },
                                set: { model.settings.offsetY = IconGeometry.clampedPan(($0 * 100).rounded() / 100) }
                            )
                        )
                    }
                    Text(l10n.s("可直接在预览图上拖动，或用方向键移动（Shift 加速）"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                section(l10n.s("背景")) {
                    Picker("", selection: $model.settings.background) {
                        ForEach(BackgroundMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)

                    switch model.settings.background {
                    case .transparent:
                        EmptyView()
                    case .solid:
                        ColorPicker(l10n.s("背景色"), selection: colorBinding(\.primary), supportsOpacity: true)
                            .font(.callout)
                    case .gradient:
                        ColorPicker(l10n.s("顶部色"), selection: colorBinding(\.primary), supportsOpacity: true)
                            .font(.callout)
                        ColorPicker(l10n.s("底部色"), selection: colorBinding(\.secondary), supportsOpacity: true)
                            .font(.callout)
                    }
                }

                Toggle(isOn: $model.settings.gloss) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.s("玻璃质感"))
                        Text(l10n.s("macOS 27 风格高光、边缘与投影"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        model.exportICNS()
                    } label: {
                        Label(l10n.s("导出 .icns"), systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.source == nil)

                    Button {
                        model.openPanel()
                    } label: {
                        Label(l10n.s("选择图片…"), systemImage: "photo")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)

                    if let notice = model.notice {
                        Text(notice.text(l10n))
                            .font(.caption)
                            .foregroundStyle(notice.isError ? Color.red : Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Text(l10n.s("输出 10 个尺寸：16 / 32 / 64 / 128 / 256 / 512 / 1024 px · Apple Silicon"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(20)
        }
        .frame(width: 340)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func offsetRow(icon: String, help: String, value: Binding<Double>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .help(help)
            Slider(value: value, in: -0.5...0.5)
                .help(help)
            Text(signedPercent(value.wrappedValue))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 46, alignment: .trailing)
        }
    }

    // MARK: - 键盘方向键移动

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        let currentModel = model
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak currentModel] event in
            // 先取出纯值，避免把 NSEvent 带进主线程隔离闭包
            let keyCode = event.keyCode
            let shift = event.modifierFlags.contains(.shift)
            let blocked = !event.modifierFlags.intersection([.command, .control, .option]).isEmpty
            let windowNumber = event.window?.windowNumber ?? -1
            let windowIsMain = event.window?.isMainWindow ?? false
            let isEditing = event.window?.firstResponder is NSTextView
            let handled = MainActor.assumeIsolated {
                guard let currentModel,
                      currentModel.source != nil,
                      !blocked, !isEditing, windowIsMain,
                      let keyWindow = NSApp.keyWindow,
                      keyWindow.windowNumber == windowNumber else { return false }
                let step: Double = shift ? 0.05 : 0.01
                var dx = 0.0, dy = 0.0
                switch keyCode {
                case 123: dx = -step   // ← 左移
                case 124: dx = step    // → 右移
                case 125: dy = step    // ↓ 下移
                case 126: dy = -step   // ↑ 上移
                default: return false
                }
                // 一次赋值同时更新两个轴，界面百分比 / 滑块 / 预览保持同步
                var updated = currentModel.settings
                updated.offsetX = (IconGeometry.clampedPan(updated.offsetX + dx) * 1000).rounded() / 1000
                updated.offsetY = (IconGeometry.clampedPan(updated.offsetY + dy) * 1000).rounded() / 1000
                currentModel.settings = updated
                return true
            }
            return handled ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    /// 缩放值 → 滑块位置（-1...1）：100% 对应 0（正中），50% 对应 -1，200% 对应 +1
    private func zoomToSlider(_ zoom: Double) -> Double {
        let z = Double(IconGeometry.clampedZoom(zoom))
        return z >= 1 ? (z - 1) : (z - 1) * 2
    }

    /// 滑块位置 → 缩放值：左半段 50%–100% 线性，右半段 100%–200% 线性，取整到 1%
    private func sliderToZoom(_ position: Double) -> Double {
        let t = min(max(position, -1), 1)
        let z = t >= 0 ? (1 + t) : (1 + t * 0.5)
        return (z * 100).rounded() / 100
    }

    private func signedPercent(_ value: Double) -> String {
        let p = Int((value * 100).rounded())
        return p == 0 ? "0%" : String(format: "%+d%%", p)
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func colorBinding(_ keyPath: WritableKeyPath<IconSettings, RGBAColor>) -> Binding<Color> {
        Binding(
            get: { model.settings[keyPath: keyPath].color },
            set: { model.settings[keyPath: keyPath] = RGBAColor($0) }
        )
    }

    // MARK: - 拖拽

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    model.load(url: url)
                }
            }
            return true
        }
        return false
    }
}

struct CheckerboardView: View {
    var body: some View {
        Canvas { context, size in
            let square: CGFloat = 14
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .color(Color(nsColor: .controlBackgroundColor))
            )
            let cols = Int(ceil(size.width / square))
            let rows = Int(ceil(size.height / square))
            for row in 0..<rows {
                for col in 0..<cols where (row + col) % 2 == 0 {
                    let rect = CGRect(x: CGFloat(col) * square, y: CGFloat(row) * square, width: square, height: square)
                    context.fill(Path(rect), with: .color(Color.primary.opacity(0.055)))
                }
            }
        }
    }
}
