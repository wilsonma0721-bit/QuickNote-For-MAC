# QuickNote for Mac

轻量级 macOS 原生悬浮便签与临时文件暂存工具 · A lightweight native macOS floating scratchpad & file shelf.

[**⬇️ 下载最新版 / Download Latest**](https://github.com/wilsonma0721-bit/QuickNote-For-MAC/releases/latest)（解压后拖入「应用程序 / Applications」文件夹）

[**经典版 v1.3.5 · Classic Edition**](https://github.com/wilsonma0721-bit/QuickNote-For-MAC/releases/tag/v1.3.5) · 保留原有单便签体验与原始安装包 / Original single-note release.

---

## 中文 🇨🇳

常驻屏幕顶层的半透明毛玻璃面板：上半部分是实时纯文本笔记编辑器，下半部分是临时文件暂存区（Shelf），全局快捷键秒开秒关。**纯 AppKit 构建，零第三方依赖**，常驻菜单栏、不占 Dock。

### v1.4 使用指南

- **便签与工具**。点击顶部叠页图标新建、切换、关闭或重新打开便签。单张时隐藏标签栏，多张时可在编辑区横滑。每张打开的便签都有自己的光标和撤销记录。关闭保留文件，暂存区由所有便签共用。
- **历史版本**。从叠页菜单选择历史版本，按时间预览、恢复或清空。连续编辑约每 30 秒保留一份旧内容，清空、恢复前会额外保留非空原文。每张最多 30 份，目标上限 64 MiB，至少保留最近一次快照。历史存放在本机，清空正文不会清除历史。
- **选字收集**。在其他应用中选中文字，按 `⌃⌥⌘C` 追加到当前便签，菜单栏打勾反馈。首次使用按 macOS 提示允许辅助功能。部分应用不提供选中文本，可尝试系统「服务 → Collect in QuickNote」。不模拟复制，也不轮询剪贴板。
- **截图识字**。按 `⌃⌥⌘O` 框选区域，按 Esc 取消。首次使用需允许屏幕录制。通过 Apple Vision 在本机识别，临时截图处理后删除。结果追加到发起操作时的便签。两个全局快捷键均可点键盘图标更改。
- **拖放**。拖进正文插入原始路径，多文件一行一个。拖到底部分隔线自动展开暂存区，放入时复制文件。临时展开时，取消拖入、从暂存区拖出、清空或隐藏面板可收起。手动展开的工作区保持展开，双击分隔线切换。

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
| `⌘T` / `⇧⌘T` | 面板内 | 新建 / 重新打开最近关闭的便签 |
| `⌃Tab` / `⌃⇧Tab` | 面板内 | 下一张 / 上一张 |
| `⌃⌥⌘C` / `⌃⌥⌘O` | 全局 | 收集选中文字 / 截图识字 |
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

- 第一张便签沿用 `~/Library/Application Support/QuickNote/note.md`，其他便签在同目录的 `Notes/`。经典版只显示第一张，回退前可单独导出其他便签。
- 历史版本放在主目录的 `History/` 和 `Notes/History/`。备份时请保留整个 QuickNote 目录及偏好设置。
- 暂存文件：`~/Library/Application Support/QuickNote/Shelf/`
- 偏好设置：`UserDefaults`（bundle id `local.quicknote.QuickNote`）

---

## ENGLISH 🇬🇧

An always-on-top translucent frosted-glass panel: a real-time plain-text note editor on top, a temporary file shelf below, toggled instantly via a global hotkey. **Built purely with AppKit, zero third-party dependencies.** Lives in the Menu Bar, never in the Dock.

### New in 1.4

Use the stack icon for notes and version history. The tab strip appears with two or more notes. Swipe horizontally in the editor or use Control-Tab. Close keeps a note available for reopening. The first note remains in `note.md` for compatibility with Classic. Other files live in `Notes/`. Local snapshots in `History/` and `Notes/History/` are limited to 30 per note, targeting 64 MiB and retaining the newest snapshot. Clear history separately from the text.

Collect Selection uses Accessibility on demand. Apps that do not expose selected text may support **Services → Collect in QuickNote**. Capture Text uses the system region picker and local Vision OCR with Screen Recording permission. Esc cancels. Results go to the note active when capture started. Customize both global shortcuts in keyboard settings.

Drop files on the text to insert paths, or over the bottom divider to expand the shared shelf and keep copies. A temporary shelf folds away when the drag is cancelled, files are dragged out, the shelf is emptied or the panel is hidden. Double-click the divider for manual control.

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
| `⌘T` / `⇧⌘T` | Panel | New note / reopen last closed note |
| `⌃Tab` / `⌃⇧Tab` | Panel | Next / previous tab |
| `⌃⌥⌘C` / `⌃⌥⌘O` | Global | Collect Selection / Capture Text |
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

### 回归与压力测试 / Regression and stress tests

在登录的 macOS 桌面运行 `Tests/run.sh`。可附加安装包绝对路径以验证解包与版本检查。测试使用临时数据目录、独立剪贴板和合成图片。它不会代替真实应用的权限授权或多显示器人工检查。

Run `Tests/run.sh` in a macOS desktop session. Pass an absolute release ZIP path to test extraction and version validation. Set `QUICKNOTE_TEST_HOTKEYS=1` with QuickNote closed to briefly register the two new shortcuts. Tests use disposable notes, a private pasteboard and synthetic OCR images. Interactive permissions and cross-app selection still require live verification.
