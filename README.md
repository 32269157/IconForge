# IconForge

A lightweight native macOS tool that turns images into app icons, built for Apple Silicon. It focuses on doing the most useful Image2Icon workflow really well: **image → macOS 27 style icon → `.icns`**.

[中文说明](#中文说明) · [English](#english)

## 中文说明

### 功能

- **输入**：拖拽或选择图片，支持 PNG、JPG、HEIC、WebP、TIFF、GIF、BMP 等系统可解码格式。
- **macOS 27 风格**：调用系统自带的 Liquid Glass 渲染引擎生成连续曲率圆角、边缘高光和投影，得到与系统 App 一致的图标质感。
- **形状**：macOS 27 / 满版 / 圆形 / 直角。
- **填充方式**：填充（等比裁切）/ 适应（完整显示）。
- **缩放**：50% – 200%，滑块默认居中在 100%；缩小会在图标内留出圆角画框，放大则居中裁切。
- **位置**：支持上下左右移动图片，可用「位置」里的水平 / 垂直两个滑块调整，也可以直接在预览图上拖动，或用键盘方向键微调（每次 1%，按住 Shift 为 5%），一键重置。
- **背景**：透明 / 纯色 / 渐变（顶部色 + 底部色，可调透明度）。
- **玻璃质感**：可单独关闭高光与投影。
- **实时预览**：1024 主图 + 16 / 32 / 64 / 128 多尺寸预览。
- **导出 `.icns`**：一次性输出完整 10 档尺寸（16 – 1024 px），使用自研 ICNS 打包器，不依赖外部命令。
- **多语言**：自动跟随系统语言，支持简体中文与 English（也可在 macOS 系统设置的「按应用设置语言」中单独指定）。
- 支持深色模式，⌘O 选择图片、⌘E 导出。

### 系统要求

- Apple Silicon Mac（arm64）
- macOS 14 或更高（macOS 27 下可获得完整的系统玻璃渲染；较低版本或无 Icon Composer 时自动回退到内置着色管线）
- 构建需要 Swift 工具链（Xcode 或 Command Line Tools）

### 构建

```bash
cd IconForge
./build.sh
# 产物：dist/IconForge.app（arm64，ad-hoc 签名）
```

安装到应用程序目录：

```bash
ditto dist/IconForge.app /Applications/IconForge.app
```

### 命令行

`IconForge` 二进制同时带有无界面模式，便于脚本批处理：

```bash
# 导出 .icns
dist/IconForge.app/Contents/MacOS/IconForge --export input.png out.icns \
  [--shape mac27|fullBleed|circle|rectangle] \
  [--bg transparent|solid|gradient] \
  [--fill cover|fit] \
  [--zoom 1.2] [--offset-x 0.1] [--offset-y -0.05] [--nogloss]
```

- `--zoom`：缩放系数，范围 `0.5 ... 2.0`，默认 `1.0`（旧参数 `--inset 0.14` 仍兼容，等价于 `zoom = 0.72`）。
- `--offset-x` / `--offset-y`：位置偏移，以图标主体边长的比例表示，范围 `-0.5 ... 0.5`，正 X 向右、正 Y 向下。
- `--nogloss`：关闭玻璃高光。

### 实现说明

- **形状**：1024 画布中居中 824×824 主体，连续圆角（SwiftUI `.continuous`，cornerRadius 214）。
- **系统渲染**：macOS 27 与满版模式下，将背景与图片烘焙成铺满画布的图稿，生成临时 `.icon` 文档并调用 Icon Composer 内置的 `ictool` 渲染，圆角遮罩、玻璃高光与抗锯齿由系统完成；之后缩到 824 居中并补上实测投影参数。
- **回退渲染**：圆形、直角或含透明区域的图稿使用内置的逐像素着色管线（距离场 + 法线高光/暗边 + 模糊投影）。
- **ICNS**：自研容器写入，包含 `icp4`–`icp6`、`ic07`–`ic10`、`ic11`–`ic14` 共 11 个 PNG 编码块。
- **多语言**：以简体中文原文为 key 的轻量文案表，按系统首选语言自动切换；测试时可用环境变量 `ICONFORGE_LANG=en` 或 `zh-Hans` 临时覆盖。

### 项目结构

```
IconForge/
├── Package.swift
├── build.sh                     # 编译 + 打包 .app + 生成图标 + ad-hoc 签名
├── Resources/Info.plist
└── Sources/IconForge/
    ├── IconForgeApp.swift       # App 入口与状态模型
    ├── ContentView.swift        # SwiftUI 界面
    ├── Models.swift             # 设置模型
    ├── Localization.swift       # 中英文文案表与语言解析
    ├── IconRenderer.swift       # 图稿烘焙、回退着色管线、缩放/偏移与投影
    ├── SystemIconRenderer.swift # 调用 Icon Composer 的 ictool 做系统级渲染
    ├── ICNSWriter.swift         # ICNS 打包器与 App 图标图稿
    └── CLI.swift                # 无界面导出与界面离屏截图
```

## English

A lightweight native macOS utility that turns images into app icons, designed for Apple Silicon. It keeps the most common Image2Icon workflow simple and solid: **image → macOS 27 style icon → `.icns`**.

### Features

- **Input**: drag and drop or pick an image — PNG, JPG, HEIC, WebP, TIFF, GIF, BMP and other formats decodable by macOS.
- **macOS 27 style**: uses the system's Liquid Glass rendering engine for continuous-curvature corners, rim highlights and drop shadow, matching the look of built-in apps.
- **Shapes**: macOS 27 / Full Bleed / Circle / Square.
- **Content mode**: Fill (aspect-fill crop) / Fit (show entire image).
- **Zoom**: 50%–200%, with 100% centered on the slider; shrinking adds a rounded inner frame, enlarging crops around the center.
- **Position**: move the image up, down, left and right with the horizontal / vertical sliders, drag directly on the preview, or nudge with the arrow keys (1% per press, hold Shift for 5%); one-click Reset.
- **Background**: Transparent / Solid / Gradient (top and bottom colors with adjustable opacity).
- **Glass finish**: toggle the highlights and shadow on or off.
- **Live preview**: 1024 master preview plus 16 / 32 / 64 / 128 thumbnails.
- **`.icns` export**: writes all 10 sizes (16–1024 px) at once with a built-in ICNS packer, no external tools required.
- **Multilingual**: follows the system language automatically — Simplified Chinese and English (also works with macOS per-app language settings).
- Supports Dark Mode; ⌘O to choose an image, ⌘E to export.

### Requirements

- Apple Silicon Mac (arm64)
- macOS 14 or later (macOS 27 gives the full system glass rendering; on older systems or without Icon Composer it falls back to the built-in shading pipeline)
- Swift toolchain (Xcode or Command Line Tools) to build

### Build

```bash
cd IconForge
./build.sh
# output: dist/IconForge.app (arm64, ad-hoc signed)
```

Install to Applications:

```bash
ditto dist/IconForge.app /Applications/IconForge.app
```

### Command line

The binary also ships a headless mode for scripting:

```bash
dist/IconForge.app/Contents/MacOS/IconForge --export input.png out.icns \
  [--shape mac27|fullBleed|circle|rectangle] \
  [--bg transparent|solid|gradient] \
  [--fill cover|fit] \
  [--zoom 1.2] [--offset-x 0.1] [--offset-y -0.05] [--nogloss]
```

- `--zoom`: scale factor, `0.5 ... 2.0`, default `1.0` (legacy `--inset 0.14` is still accepted and equals `zoom = 0.72`).
- `--offset-x` / `--offset-y`: pan offset as a fraction of the icon body side, `-0.5 ... 0.5`; positive X moves right, positive Y moves down.
- `--nogloss`: disable glass highlights.

### How it works

- **Shape**: an 824×824 body centered in a 1024 canvas with continuous corners (SwiftUI `.continuous`, cornerRadius 214).
- **System rendering**: for macOS 27 and Full Bleed, the background and image are baked into a full-bleed artwork, written into a temporary `.icon` document and rendered by Icon Composer's hidden `ictool`, so masking, glass highlights and antialiasing come from the system. The result is scaled to 824, centered, and given the measured drop shadow.
- **Fallback renderer**: Circle, Square, or artwork containing transparency uses the built-in per-pixel shading pipeline (distance field + normal-driven highlight/bevel + blurred shadow).
- **ICNS**: custom container writer emitting 11 PNG chunks: `icp4`–`icp6`, `ic07`–`ic10`, `ic11`–`ic14`.
- **Localization**: a small key-value table keyed by the Simplified Chinese source strings, resolved automatically from the system preferred language; `ICONFORGE_LANG=en` or `zh-Hans` overrides it for tests.

### Project structure

```
IconForge/
├── Package.swift
├── build.sh                     # build + bundle .app + app icon + ad-hoc signing
├── Resources/Info.plist
└── Sources/IconForge/
    ├── IconForgeApp.swift       # app entry point and state model
    ├── ContentView.swift        # SwiftUI interface
    ├── Models.swift             # settings model
    ├── Localization.swift       # zh/en string table and language resolution
    ├── IconRenderer.swift       # artwork baking, fallback renderer, zoom/pan and shadow
    ├── SystemIconRenderer.swift # system rendering via Icon Composer's ictool
    ├── ICNSWriter.swift         # ICNS packer and app icon artwork
    └── CLI.swift                # headless export and off-screen UI capture
```
