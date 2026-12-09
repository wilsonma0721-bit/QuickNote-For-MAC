# QuickNote for Mac

轻量级 macOS 原生悬浮便签与临时文件暂存工具 · A lightweight native macOS floating scratchpad & file shelf.

[**⬇️ 下载最新版 / Download Latest**](https://github.com/wilsonma0721-bit/QuickNote-For-MAC/releases/latest)（解压后拖入「应用程序 / Applications」文件夹）

---

## 中文 🇨🇳

常驻屏幕顶层的半透明毛玻璃面板：上半部分是实时纯文本笔记编辑器，下半部分是临时文件暂存区（Shelf），全局快捷键秒开秒关。**纯 AppKit 构建，零第三方依赖**，常驻菜单栏、不占 Dock。

### 核心特性

- **即时纯文本笔记**：打开即聚焦，输入自动原子落盘（`~/Library/Application Support/QuickNote/note.md`），完整撤销/重做。
- **查找**（`⌘F`）：笔记区 Chrome 式高亮跳转 + 暂存区 Finder 式实时过滤。
- **一键导出**：`⌘↩` 导出 Markdown、`⌘⇧E` 导出排版级 PDF（支持完整 LaTeX 文档：章节/定理/三线表/公式编号/交叉引用）到「下载」文件夹，不弹窗。
- **LaTeX 公式预览**（`⌘⇧L`）：面板内一键把 `$...$`、`$$...$$`、`\[...\]`、align/矩阵等渲染为数学排版，再按一次切回源码；源码与存档零改动；离线自动降级 Unicode 符号。
- **临时文件暂存区**：拖入 / `⌘V` 粘贴收纳文件、图片、PDF；复制机制原文件不动；拖出同为复制；`Space` Quick Look 预览、`Delete` 移入废纸篓可救回；`⌘C`/`⌘V` 文件级复制粘贴。
- **自由窗口**：标题栏跨多显示器拖拽、八方向边角缩放、可拖动分隔线调上下比例、毛玻璃透明度 20%–100% 独立调节（文字始终清晰）。
- **自动更新**：菜单栏「检查更新…」直连 GitHub Releases；每日静默检查、可跳过版本；下载校验后原子替换自动重启。

### 常用快捷键

| 快捷键 | 作用域 | 功能 |
|---|---|---|
| `⌘N` | 全局 | 显示 / 隐藏面板（可自定义） |
| `⌘F` | 面板内 | 查找笔记与暂存文件（可自定义） |
| `⌘↩` | 面板内 | 导出 Markdown 到下载文件夹 |
| `⌘⇧E` | 面板内 | 导出 PDF 到下载文件夹（可自定义） |
| `⌘⇧L` | 面板内 | LaTeX 公式渲染 ⇄ 源码切换（可自定义） |
| `⌘+` / `⌘-` / `⌘0` | 面板内 | 放大 / 缩小 / 重置窗口 |
| `⌘V` | 面板内 | 剪贴板文件/图片收入暂存区，纯文本正常粘贴 |
| `Space` / `Delete` / `Return` | 暂存区 | 预览 / 移入废纸篓 / 打开 |

### 安装与构建

- **安装**：从 [Releases](https://github.com/wilsonma0721-bit/QuickNote-For-MAC/releases/latest) 下载 zip → 解压 → **拖入「应用程序」文件夹**再运行（避免 macOS 隔离机制阻止自动更新）。未签名应用首次打开：右键 →「打开」。
- **系统要求**：macOS 13.0+（Apple Silicon）。
- **从源码构建**（无需 Xcode 工程，纯 swiftc）：

```bash
cd QuickNote
mkdir -p QuickNote.app/Contents/MacOS QuickNote.app/Contents/Resources
cp Info.plist QuickNote.app/Contents/Info.plist
cp AppIcon.icns QuickNote.app/Contents/Resources/
xcrun swiftc -O -target arm64-apple-macos13.0 \
  -framework AppKit -framework Carbon -framework QuickLookThumbnailing \
  -framework Quartz -framework WebKit \
  -o QuickNote.app/Contents/MacOS/QuickNote *.swift
codesign --force --sign - QuickNote.app
open QuickNote.app
```

### 自动发版

推送 `v*` 标签（如 `git tag v1.3.0 && git push origin v1.3.0`）即触发 GitHub Actions：同步版本号 → 编译 → 打包 zip → 自动创建 Release 并生成更新日志。客户端「检查更新」即可收到。

### 数据存储

- 笔记：`~/Library/Application Support/QuickNote/note.md`
- 暂存文件：`~/Library/Application Support/QuickNote/Shelf/`
- 偏好设置：`UserDefaults`（bundle id `local.quicknote.QuickNote`）

---

## ENGLISH 🇬🇧

An always-on-top translucent frosted-glass panel: a real-time plain-text note editor on top, a temporary file shelf below, toggled instantly via a global hotkey. **Built purely with AppKit, zero third-party dependencies.** Lives in the Menu Bar, never in the Dock.

### Key Features

- **Instant notes** with atomic auto-save (`~/Library/Application Support/QuickNote/note.md`) and full Undo/Redo.
- **Find** (`⌘F`): Chrome-style highlight & jump in notes + Finder-style live filtering in the shelf.
- **One-key export**: `⌘↩` Markdown, `⌘⇧E` publication-grade PDF (full LaTeX documents: sections, theorems, booktabs tables, equation numbering, cross-references) — straight to Downloads, no dialogs.
- **LaTeX preview** (`⌘⇧L`): render `$...$`, `$$...$$`, `\[...\]`, align/matrices inline in the panel; press again to return to source. Source & saved file are never modified. Offline Unicode fallback included.
- **File shelf**: drag in or paste (`⌘V`) files/images/PDFs; copy-in/copy-out keeps originals untouched; `Space` for Quick Look, `Delete` to Trash (recoverable); file-level `⌘C`/`⌘V`.
- **Free-form window**: multi-display title-bar dragging, 8-direction edge/corner resize, draggable split divider, 20–100% background opacity (text stays crisp).
- **Auto-update** via GitHub Releases: menu-bar "Check for Updates…", daily silent check, skip-version support, verified atomic self-replacement & relaunch.

### Shortcuts

| Shortcut | Scope | Action |
|---|---|---|
| `⌘N` | Global | Show / hide panel (customizable) |
| `⌘F` | Panel | Find in notes & shelf (customizable) |
| `⌘↩` | Panel | Export Markdown to Downloads |
| `⌘⇧E` | Panel | Export PDF to Downloads (customizable) |
| `⌘⇧L` | Panel | Toggle LaTeX rendering ⇄ source (customizable) |
| `⌘+` / `⌘-` / `⌘0` | Panel | Zoom in / out / reset window |
| `⌘V` | Panel | Clipboard files/images → shelf; plain text → editor |
| `Space` / `Delete` / `Return` | Shelf | Preview / Trash / Open |

### Install & Build

- **Install**: download the zip from [Releases](https://github.com/wilsonma0721-bit/QuickNote-For-MAC/releases/latest), unzip, and **move into /Applications** before running (so auto-update can replace the bundle). Unsigned app first launch: right-click → Open.
- **Requires**: macOS 13.0+ (Apple Silicon).
- **Build from source** (no Xcode project needed — plain `swiftc`; see the Chinese section above for the exact command).

### Release Automation

Push a `v*` tag → GitHub Actions syncs the version, builds, packages the zip, and publishes a Release with auto-generated notes. The in-app updater picks it up automatically.

### Data Locations

- Notes: `~/Library/Application Support/QuickNote/note.md`
- Shelf files: `~/Library/Application Support/QuickNote/Shelf/`
- Preferences: `UserDefaults` (bundle id `local.quicknote.QuickNote`)

---

## License

Personal project. All rights reserved by the author unless stated otherwise.