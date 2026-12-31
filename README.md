# IconForge

把图片转换成 macOS 图标的轻量原生工具，专为 Apple Silicon 打造。目标是把 Image2Icon 最常用的那条链路做扎实：**图片 → macOS 27 风格图标 → `.icns`**。

## 功能

- **输入**：拖拽或选择图片，支持 PNG、JPG、HEIC、WebP、TIFF、GIF、BMP 等系统可解码格式。
- **macOS 27 风格**：调用系统自带的 Liquid Glass 渲染引擎生成连续曲率圆角、边缘高光和投影，得到与系统 App 一致的图标质感。
- **形状**：macOS 27 / 满版 / 圆形 / 直角。
- **填充方式**：填充（等比裁切）/ 适应（完整显示）。
- **缩放**：50% – 200%，100% 为原始大小；缩小会在图标内留出圆角画框，放大则居中裁切。
- **背景**：透明 / 纯色 / 渐变（顶部色 + 底部色，可调透明度）。
- **玻璃质感**：可单独关闭高光与投影。
- **实时预览**：1024 主图 + 16 / 32 / 64 / 128 多尺寸预览。
- **导出 `.icns`**：一次性输出完整 10 档尺寸（16 – 1024 px），使用自研 ICNS 打包器，不依赖外部命令。
- **中文界面**，支持深色模式，⌘O 选择图片、⌘E 导出。

## 系统要求

- Apple Silicon Mac（arm64）
- macOS 14 或更高（macOS 27 下可获得完整的系统玻璃渲染；较低版本或无 Icon Composer 时自动回退到内置着色管线）
- 构建需要 Swift 工具链（Xcode 或 Command Line Tools）

## 构建

```bash
cd IconForge
./build.sh
# 产物：dist/IconForge.app（arm64，ad-hoc 签名）
```

安装到应用程序目录：

```bash
ditto dist/IconForge.app /Applications/IconForge.app
```

## 命令行

`IconForge` 二进制同时带有无界面模式，便于脚本批处理：

```bash
# 导出 .icns
dist/IconForge.app/Contents/MacOS/IconForge --export input.png out.icns \
  [--shape mac27|fullBleed|circle|rectangle] \
  [--bg transparent|solid|gradient] \
  [--fill cover|fit] \
  [--zoom 1.2] [--nogloss]
```

- `--zoom`：缩放系数，范围 `0.5 ... 2.0`，默认 `1.0`（旧参数 `--inset 0.14` 仍兼容，等价于 `zoom = 0.72`）。
- `--nogloss`：关闭玻璃高光。

## 实现说明

- **形状**：1024 画布中居中 824×824 主体，连续圆角（SwiftUI `.continuous`，cornerRadius 214）。
- **系统渲染**：macOS 27 与满版模式下，将背景与图片烘焙成铺满画布的图稿，生成临时 `.icon` 文档并调用 Icon Composer 内置的 `ictool` 渲染，圆角遮罩、玻璃高光与抗锯齿由系统完成；之后缩到 824 居中并补上实测投影参数。
- **回退渲染**：圆形、直角或含透明区域的图稿使用内置的逐像素着色管线（距离场 + 法线高光/暗边 + 模糊投影）。
- **ICNS**：自研容器写入，包含 `icp4`–`icp6`、`ic07`–`ic10`、`ic11`–`ic14` 共 11 个 PNG 编码块。

## 项目结构

```
IconForge/
├── Package.swift
├── build.sh                     # 编译 + 打包 .app + 生成图标 + ad-hoc 签名
├── Resources/Info.plist
└── Sources/IconForge/
    ├── IconForgeApp.swift       # App 入口与状态模型
    ├── ContentView.swift        # SwiftUI 界面
    ├── Models.swift             # 设置模型
    ├── IconRenderer.swift       # 图稿烘焙、回退着色管线、缩放与投影
    ├── SystemIconRenderer.swift # 调用 Icon Composer 的 ictool 做系统级渲染
    ├── ICNSWriter.swift         # ICNS 打包器与 App 图标图稿
    └── CLI.swift                # 无界面导出与界面离屏截图
```
