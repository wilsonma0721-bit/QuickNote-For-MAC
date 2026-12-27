# QuickNote for Mac

轻量级 macOS 原生悬浮便签与临时文件暂存工具 · A lightweight native macOS floating scratchpad & file shelf.

[**⬇️ 下载最新版 / Download Latest**](https://github.com/wilsonma0721-bit/QuickNote-For-MAC/releases/latest)（解压后拖入「应用程序 / Applications」文件夹）

[**经典版 v1.3.5 · Classic Edition**](https://github.com/wilsonma0721-bit/QuickNote-For-MAC/releases/tag/v1.3.5) · 保留原有单便签体验与原始安装包 / Original single-note release.

---

## 中文 🇨🇳

常驻屏幕顶层的半透明毛玻璃面板：上半部分是实时纯文本笔记编辑器，下半部分是临时文件暂存区（Shelf），全局快捷键秒开秒关。**原生 AppKit 界面**，常驻菜单栏、不占 Dock。

### v1.5 使用指南

顶部叠页图标集中放置新工具，编辑区默认保持单栏。

- **编辑与预览** 支持实时分屏 Markdown 和 LaTeX，含表格、任务列表、标题、代码块。右键单个公式，选「复制公式为透明 PNG」。Markdown 和行内公式预览使用在线排版资源，离线时可能显示原文和 Unicode 符号。
- **完整文档排版** 从 v1.5.3 起，含有 `\documentclass` 和完整 document 环境的单文件笔记，在已安装 MacTeX 的 Mac 上可按 ⌘⇧L 在面板内预览，按 ⌘⇧E 导出相同排版的 PDF。QuickNote 自动调用本机的 XeLaTeX 和 xdvipdfmx，支持中文排版、TikZ、自定义命令和交叉引用。排版在隔离目录中运行，不读取用户的外部图片或其他文件。缺少环境、编译失败或文档超过 4 MiB 时改用简化排版。需要右键复制单个公式时，在「编辑与预览」关闭「完整文档排版」。
- **输入辅助** 在行末输入 `/frac`、`/sqrt`、`/sum`、`/int`、`/lim` 或 `/vec`，按 Tab 插入模板。单独一行输入 `128*36=`，看到 4608 后按 Tab 接受。计算使用浮点数，支持四则运算和括号。代码高亮自动匹配 Swift、Python、JavaScript 常用语法和围栏代码块。为保持速度，长度达到 20 万 UTF-16 单元时跳过高亮，每次最多标记 5,000 处。三项辅助均可关闭。
- **字号与字数** 在编辑区双指捏合或用「编辑与预览」菜单调节 9–40 pt 字号。原窗口缩放键不变。字数统计按当前便签显示汉字、英文单词、字符和行数。
- **工作区** 支持文件、图片、PDF、网页链接和文字。拖到正文保留原路径，拖到工作区保存副本，网址存为 .webloc，文字存为 .txt。可新建独立工作区、另存全部或选中项，重启后保留。右键选中项打包，ZIP 内含当前便签 Note.md 和选中资料。打包整个工作区要单独选择，输出到「下载」。
- **窗口与隐私** 在叠页和菜单栏都能找到。可选贴边吸附、离开后隐藏、呼出时跟随鼠标所在显示器。移到边缘把手可展开。鼠标穿透后按一次呼出快捷键（默认 ⌘N）即可恢复。面板内按 ⇧⌘P 模糊或显示内容。隐私模式仅遮挡画面，不加密文件。
- **剪贴板历史** 每次启动默认关闭，手动打开后仅在内存中保留后续复制的文字、图片、文件引用，最多 20 条、合计 24 MiB。选择一条重新复制。隐私模式暂停记录，关闭历史或退出即清空。会跳过常见隐私标记，处理敏感内容时建议关闭。
- **历史与外观** 历史改为单列，选中后按空格切换全文，上下键切换版本。标签底色跟随透明度，四角缩放区域扩大。切换桌面时若仍有闪白，可在叠页菜单启用「稳定透明（关闭模糊）」。空白页也能导出 Markdown 和单页 PDF。

### 便签与收集

- **便签与工具**。点击顶部叠页图标新建、切换或关闭便签。单张时隐藏标签栏，多张时可在编辑区横滑。每张打开的便签都有自己的光标和撤销记录。关闭便签后，Markdown 文件仍保存在本机。暂存区由所有便签共用。
- **历史版本**。从叠页菜单选择历史版本，按时间预览、恢复或清空。连续编辑约每 30 秒保留一份旧内容，清空、恢复前会额外保留非空原文。每张最多 30 份，目标上限 64 MiB，至少保留最近一次快照。历史存放在本机，清空正文不会清除历史。
- **选字收集**。在其他应用中选中文字，按 `⌃⌥⌘C` 追加到当前便签，菜单栏打勾反馈。首次使用按 macOS 提示允许辅助功能。部分应用不提供选中文本，可尝试系统「服务 → Collect in QuickNote」。不模拟复制，也不轮询剪贴板。
- **截图识字**。按 `⌃⌥⌘O` 框选区域，按 Esc 取消。请在框选前松开快捷键。macOS 可能要求允许屏幕录制，授权后请完全退出并重启应用。另一种方式是先按 ⌃⇧⌘4 框选，再按住 ⌥ 打开叠页菜单，选择「识别剪贴板图片」。通过 Apple Vision 在本机识别，临时截图处理后删除。结果追加到发起操作时的便签。两个全局快捷键均可点键盘图标更改。
- **拖放**。拖进正文插入原始路径，多文件一行一个。拖到底部分隔线自动展开暂存区，放入时复制文件。临时展开时，取消拖入、从暂存区拖出、清空或隐藏面板可收起。手动展开的工作区保持展开，双击分隔线切换。

### 核心特性

- **即时纯文本笔记**：打开即聚焦，输入自动原子落盘（`~/Library/Application Support/QuickNote/note.md`），完整撤销/重做。
- **查找**（`⌘F`）：笔记区 Chrome 式高亮跳转 + 暂存区 Finder 式实时过滤。
- **一键导出**：`⌘↩` 导出 Markdown、`⌘⇧E` 导出排版级 PDF（支持完整 LaTeX 文档：章节/定理/三线表/公式编号/交叉引用）到「下载」文件夹，不弹窗。
- **LaTeX 公式预览**（`⌘⇧L`）：面板内一键把 `$...$`、`$$...$$`、`\[...\]`、align/矩阵等渲染为数学排版，再按一次切回源码；源码与存档零改动；离线自动降级 Unicode 符号。
- **临时文件暂存区**：拖入 / `⌘V` 粘贴收纳文件、图片、PDF；复制机制原文件不动；拖出同为复制；`Space` Quick Look 预览、`Delete` 移入废纸篓可救回；`⌘C`/`⌘V` 文件级复制粘贴。
- **自由窗口**：标题栏跨多显示器拖拽、八方向边角缩放、可拖动分隔线调上下比例、毛玻璃透明度 20%–100% 独立调节（文字始终清晰）。
- **自动更新**：启动、唤醒和运行期间约每两分钟检查一次。每个新版本每天最多自动提醒一次，也可手动检查或跳过。旧版请先在菜单栏点击「检查更新…」。确认安装后，校验 ZIP 大小、SHA-256、版本、应用标识和签名完整性，原路径替换并重启。

### 常用快捷键

| 快捷键 | 作用域 | 功能 |
|---|---|---|
| `⌘T` | 面板内 | 新建便签 |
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

推送 vX.Y.Z 标签后，GitHub 托管的 macOS 构建机编译并测试，将版本化 ZIP 和 [latest.json](https://github.com/wilsonma0721-bit/QuickNote-For-MAC/releases/latest/download/latest.json) 一起发布。旧版及新版备用接口继续使用 GitHub Releases API。发布后不覆盖已有安装包。

### 数据存储

- 第一张便签沿用 `~/Library/Application Support/QuickNote/note.md`，其他便签在同目录的 `Notes/`。经典版只显示第一张，回退前可单独导出其他便签。
- 历史版本放在主目录的 `History/` 和 `Notes/History/`。备份时请保留整个 QuickNote 目录及偏好设置。
- 暂存文件：`~/Library/Application Support/QuickNote/Shelf/`, `~/Library/Application Support/QuickNote/Workspaces/`
- 偏好设置：`UserDefaults`（bundle id `local.quicknote.QuickNote`）

---

## ENGLISH 🇬🇧

An always-on-top translucent frosted-glass panel: a real-time plain-text note editor on top, a temporary file shelf below, toggled instantly via a global hotkey. **Native AppKit interface.** Lives in the Menu Bar, never in the Dock.

### New in 1.5

Open the stack menu for the new tools. The editor starts in single-column mode.

- **Editing & Preview** offers live split Markdown and LaTeX, including tables, tasks, headings and fenced code. Right-click a formula to copy a transparent PNG. Markdown and inline math use online rendering resources. Offline preview may fall back to plain text and Unicode.
- **Full documents** Starting with v1.5.3, press ⌘⇧L to preview a standalone LaTeX document in QuickNote and ⌘⇧E to export the same pages. On Macs with MacTeX, QuickNote runs XeLaTeX and xdvipdfmx locally for Chinese typesetting, TikZ, custom commands and cross-references. Processing is confined to a temporary folder and system resources. External project files are unavailable. If the tools are missing, compilation fails or the note exceeds 4 MiB, QuickNote falls back to lightweight rendering. Turn off “Use XeLaTeX for Documents” in Editing & Preview to copy individual formulas.
- **Typing** supports Tab to accept math templates (`/frac`, `/sqrt`, `/sum`, `/int`, `/lim`, `/vec`) and arithmetic suggestions such as `128*36=` on a line by itself. Calculations use floating-point arithmetic. Automatic syntax coloring recognizes common Swift, Python and JavaScript patterns and fenced blocks. Highlighting runs below 200,000 UTF-16 units, up to 5,000 tokens per pass. These features are individually switchable.
- **Text size** is adjustable from 9 to 40 pt in the menu or with a pinch. Existing window zoom shortcuts still work. Statistics count Han characters, English words, characters and lines.
- **Workspaces** store independent sets of copied files, images, PDFs, web links (.webloc) and text (.txt). Drop files on the editor to insert original paths. Save the whole shelf or just a selection as another workspace. Right-click selected items to ZIP them with the current Note.md in Downloads. A separate command includes the entire workspace.
- **Window & Privacy** is also available from the menu bar. Enable snapping, auto-hide or following the pointer’s display on summon. Hover the edge handle to reopen. Press the panel shortcut (default ⌘N) to exit click-through. ⇧⌘P blurs or reveals the panel. This visual cover does not encrypt data.
- **Clipboard History** starts off each launch. Enable it to keep up to 20 subsequent copies of text, images and file references in memory (24 MiB total). Pick an item to copy it again. Recording pauses in privacy mode. Turning history off or quitting clears it. Common concealed items are skipped. Turn it off for sensitive work.
- **History** opens as a list. Space toggles full text and arrow keys move between versions. Tabs respect opacity and corner hit areas are larger. Try stable transparency without blur if switching Spaces still flashes. Blank notes export to Markdown and one-page PDF.

### Notes and capture

Use the stack icon for notes and version history. The tab strip appears with two or more notes. Swipe horizontally in the editor or use Control-Tab. Closing a tab keeps its Markdown file on disk. The first note remains in `note.md` for compatibility with Classic. Other files live in `Notes/`. Local snapshots in `History/` and `Notes/History/` are limited to 30 per note, targeting 64 MiB and retaining the newest snapshot. Clear history separately from the text.

Collect Selection uses Accessibility on demand. Apps that do not expose selected text may support **Services → Collect in QuickNote**. Capture Text uses the system region picker and local Vision OCR with Screen Recording permission. Release the hotkey before dragging. Restart after granting access if needed. Alternatively, copy a region with ⌃⇧⌘4, then hold Option in the stack menu to recognize the clipboard image. Esc cancels. Results go to the note active when capture started. Customize both global shortcuts in keyboard settings.

Drop files on the text to insert paths, or over the bottom divider to expand the shared shelf and keep copies. A temporary shelf folds away when the drag is cancelled, files are dragged out, the shelf is emptied or the panel is hidden. Double-click the divider for manual control.

### Key Features

- **Instant notes** with atomic auto-save (`~/Library/Application Support/QuickNote/note.md`) and full Undo/Redo.
- **Find** (`⌘F`): Chrome-style highlight & jump in notes + Finder-style live filtering in the shelf.
- **One-key export**: `⌘↩` Markdown, `⌘⇧E` publication-grade PDF (full LaTeX documents: sections, theorems, booktabs tables, equation numbering, cross-references) — straight to Downloads, no dialogs.
- **LaTeX preview** (`⌘⇧L`): render `$...$`, `$$...$$`, `\[...\]`, align/matrices inline in the panel; press again to return to source. Source & saved file are never modified. Offline Unicode fallback included.
- **File shelf**: drag in or paste (`⌘V`) files/images/PDFs; copy-in/copy-out keeps originals untouched; `Space` for Quick Look, `Delete` to Trash (recoverable); file-level `⌘C`/`⌘V`.
- **Free-form window**: multi-display title-bar dragging, 8-direction edge/corner resize, draggable split divider, 20–100% background opacity (text stays crisp).
- **Auto-update** via GitHub Releases: checks on launch, wake and about every two minutes while running. Each version prompts at most once per day and can be skipped. Use “Check for Updates…” on older versions. Installation checks size, SHA-256, version, bundle ID and signature integrity before swapping in place and relaunching.

### Shortcuts

| Shortcut | Scope | Action |
|---|---|---|
| `⌘T` | Panel | New note |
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

Push a vX.Y.Z tag to build and test on a GitHub-hosted Mac. Each release publishes a versioned ZIP and latest.json together. The existing GitHub Releases API remains available to older clients and as a fallback. Published builds are left unchanged.

### Data Locations

- Notes: `~/Library/Application Support/QuickNote/note.md`
- Shelf files: `~/Library/Application Support/QuickNote/Shelf/`, `~/Library/Application Support/QuickNote/Workspaces/`
- Preferences: `UserDefaults` (bundle id `local.quicknote.QuickNote`)

---

## License

Personal project. All rights reserved by the author unless stated otherwise.

### 回归与压力测试 / Regression and stress tests

在登录的 macOS 桌面运行 `Tests/run.sh`。可附加安装包绝对路径以验证解包与版本检查。测试使用临时数据目录、独立剪贴板和合成图片。它不会代替真实应用的权限授权或多显示器人工检查。

Run `Tests/run.sh` in a macOS desktop session. Pass an absolute release ZIP path to test extraction and version validation. Set `QUICKNOTE_TEST_HOTKEYS=1` with QuickNote closed to briefly register the two new shortcuts. Tests use disposable notes, a private pasteboard and synthetic OCR images. Interactive permissions and cross-app selection still require live verification.
