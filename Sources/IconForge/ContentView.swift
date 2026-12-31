import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct ContentView: View {
    @EnvironmentObject private var model: IconModel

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
                        .frame(width: 400, height: 400)
                } else {
                    emptyState
                }
            }
            .frame(width: 400, height: 400)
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

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.and.arrow.down")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.secondary)
            Text("把图片拖到这里")
                .font(.title3.weight(.semibold))
            Text("支持 PNG、JPG、HEIC、WebP、TIFF、GIF、BMP")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("选择图片…") { model.openPanel() }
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
                        Text("图片转 macOS 图标")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.bottom, 2)

                section("图标形状") {
                    Picker("", selection: $model.settings.shape) {
                        ForEach(IconShape.allCases) { shape in
                            Text(shape.title).tag(shape)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                }

                section("填充方式") {
                    Picker("", selection: $model.settings.fill) {
                        ForEach(FillMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                }

                section("缩放") {
                    HStack(spacing: 10) {
                        // 不用 step 参数（macOS 上会画出一排刻度线，看起来像一根黑线）；
                        // 改在绑定里取整到 1%，滑块连续顺滑且数值干净
                        Slider(value: Binding(
                            get: { model.settings.zoom },
                            set: { model.settings.zoom = ($0 * 100).rounded() / 100 }
                        ), in: 0.5...2.0)
                        .help("100% 为原始大小，可缩小或放大")
                        Text("\(Int((model.settings.zoom * 100).rounded()))%")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                section("背景") {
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
                        ColorPicker("背景色", selection: colorBinding(\.primary), supportsOpacity: true)
                            .font(.callout)
                    case .gradient:
                        ColorPicker("顶部色", selection: colorBinding(\.primary), supportsOpacity: true)
                            .font(.callout)
                        ColorPicker("底部色", selection: colorBinding(\.secondary), supportsOpacity: true)
                            .font(.callout)
                    }
                }

                Toggle(isOn: $model.settings.gloss) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("玻璃质感")
                        Text("macOS 27 风格高光、边缘与投影")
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
                        Label("导出 .icns", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.source == nil)

                    Button {
                        model.openPanel()
                    } label: {
                        Label("选择图片…", systemImage: "photo")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)

                    if let message = model.message {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(model.isError ? Color.red : Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Text("输出 10 个尺寸：16 / 32 / 64 / 128 / 256 / 512 / 1024 px · Apple Silicon")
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
