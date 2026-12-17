//
//  L10n.swift
//  QuickNote
//
//  純 AppKit 五語即時切換：跟隨系統 / 繁體中文 / 简体中文 / English / 日本語 / 한국어。
//  零第三方依賴、不使用 .lproj / .strings，與純 swiftc + CI 完全相容。
//  品牌名 QuickNote / Quick Note 不翻譯。
//

import Foundation

enum AppLanguage: String, CaseIterable {
    case system
    case zhHant = "zh-Hant"
    case zhHans = "zh-Hans"
    case en = "en"
    case ja = "ja"
    case ko = "ko"
}

enum ResolvedLanguage: String {
    case zhHant = "zh-Hant"
    case zhHans = "zh-Hans"
    case en = "en"
    case ja = "ja"
    case ko = "ko"
}

extension Notification.Name {
    static let quickNoteLanguageDidChange = Notification.Name("QuickNote.languageDidChange")
}

final class L10n {

    static let shared = L10n()

    private enum DefaultsKey {
        static let language = "QuickNote.language"
    }

    /// 型別安全文案鍵：所有五語表都以此列舉為索引，便於完整性測試。
    enum Key: String, CaseIterable {
        case notesMenu
        case noteName
        case newNote
        case closeNote
        case noteHistory
        case noHistory
        case restoreNote
        case clearVersions
        case collectText
        case captureText
        case captureMissing
        case ocrMissing
        case ocrAccess
        case ocrImage
        case ocrEngine
        case ocrSettings
        case ocrClipboard
        case ocrNoClipboard
        case saveError
        case stableTransparency
        case previewVersion
        case backToVersions
        case versionUnavailable
        case shelfTip
        case menuShowPanel
        case menuHidePanel
        case menuResetPosition
        case menuHotKeySettings
        case menuLanguage
        case menuFollowSystem
        case menuChineseTraditional
        case menuChineseSimplified
        case menuEnglish
        case menuCheckUpdates
        case menuQuit
        case menuEdit
        case menuUndo
        case menuRedo
        case menuCut
        case menuCopy
        case menuPaste
        case menuSelectAll
        case menuExportMarkdown
        case menuExportPDF
        case menuFind
        case menuToggleLatex
        case statusTooltip
        case conflictTitle
        case conflictFallbackMessage
        case conflictNoFallbackMessage
        case conflictPurposeToggle
        case conflictOpenSettings
        case conflictGotIt
        case toolbarSettingsTooltip
        case toolbarCopyAllTooltip
        case toolbarClearTooltip
        case shelfPasteTooltip
        case shelfClearTooltip
        case alphaTooltip
        case flashExportedMD
        case flashExportingPDF
        case flashExportedPDF
        case flashPDFExportFailed
        case clearFindResultsTitle
        case clearShelfTitle
        case clearFilteredMessage
        case clearShelfMessage
        case clearButton
        case cancelButton
        case findPlaceholder
        case findPreviousTip
        case findNextTip
        case findCloseTip
        case shelfHeader
        case shelfEmpty
        case shelfNoMatches
        case shelfColumnName
        case shelfColumnSize
        case shelfColumnModified
        case contextOpen
        case contextRename
        case contextReveal
        case contextTrash
        case hotKeyWindowTitle
        case hotKeyRowToggle
        case hotKeyRowFind
        case hotKeyRowExportPDF
        case hotKeyRowExportMD
        case hotKeyRowToggleLatex
        case hotKeyTargetToggle
        case hotKeyTargetFind
        case hotKeyTargetExportPDF
        case hotKeyTargetExportMD
        case hotKeyTargetToggleLatex
        case hotKeyHint
        case hotKeyStatusDefault
        case hotKeyResetButton
        case hotKeyChange
        case hotKeyRecordingButton
        case hotKeyRecordingPrompt
        case hotKeyCancelled
        case hotKeyNeedModifier
        case hotKeyUnsupportedKey
        case hotKeyConflict
        case hotKeyReserved
        case hotKeyApplied
        case hotKeyToggleApplied
        case hotKeyToggleFailed
        case hotKeyResetSuccess
        case hotKeyResetFallback
        case updaterNotConfiguredTitle
        case updaterNotConfiguredMessage
        case updaterCheckFailedTitle
        case updaterParseFailedMessage
        case updaterAlreadyLatestTitle
        case updaterAlreadyLatestMessage
        case updaterNewVersionTitle
        case updaterCurrentVersion
        case updaterReleaseNotes
        case updaterNoZipTitle
        case updaterNoZipMessage
        case updaterOpenReleasePage
        case updaterUpdateNow
        case updaterLater
        case updaterSkipVersion
        case updaterCannotUpdateTitle
        case updaterCannotUpdateMessage
        case updaterDownloadingTitle
        case updaterDownloadingMessage
        case updaterConnecting
        case updaterProgressKnown
        case updaterProgressUnknown
        case updaterStalled
        case updaterTimeout
        case updaterHTTPError
        case updaterVerifyingMessage
        case updaterUnzipFailed
        case updaterValidationFailed
        case updaterVerifyingTitle
        case updaterUpdateFailedTitle
        case updaterDownloadFailedTitle
        case ok
        case clipboardPrefix
        case latexAbstractTitle
        case latexAlgorithmLabel
        case latexTableLabel
        case latexReferencesTitle
        case latexTocTitle
        case latexOfflineBadge
        case latexLoadingPlaceholder
        case latexIdlePlaceholder
    }

    private static let table: [ResolvedLanguage: [Key: String]] = [
        .zhHant: [
            .notesMenu: "便箋與工具",
            .noteName: "便箋",
            .newNote: "新增便箋",
            .closeNote: "關閉此便箋",
            .noteHistory: "版本記錄",
            .noHistory: "尚無歷史版本。編輯後會自動保留舊內容。",
            .restoreNote: "還原此版本",
            .clearVersions: "清除此便箋的所有歷史版本？",
            .collectText: "收集選取文字",
            .captureText: "截圖識字",
            .captureMissing: "無法讀取選取文字。請選取文字後重試，或使用「服務」選單。",
            .ocrMissing: "未辨識到文字，請框選更清晰的文字區域。",
            .ocrAccess: "未能取得截圖。若已允許螢幕錄製，請先完全退出並重開 QuickNote。也可按 ⌃⇧⌘4 框選複製圖片，再使用剪貼簿辨識。",
            .ocrImage: "無法讀取截圖，請重新框選。",
            .ocrEngine: "文字辨識失敗，請稍後再試。",
            .ocrSettings: "開啟螢幕錄製設定",
            .ocrClipboard: "辨識剪貼簿圖片",
            .ocrNoClipboard: "剪貼簿裡沒有圖片。請先按 ⌃⇧⌘4 框選。",
            .saveError: "未能儲存便箋，請檢查可用空間與權限。",
            .stableTransparency: "穩定透明（關閉模糊）",
            .previewVersion: "空白鍵預覽",
            .backToVersions: "空白鍵返回列表",
            .versionUnavailable: "此版本已無法讀取。",
            .shelfTip: "將檔案拖到此處收納，拖到正文插入路徑。雙擊收合或展開。",
            .menuShowPanel: "顯示面板（%@）", .menuHidePanel: "隱藏面板（%@）",
            .menuResetPosition: "重設位置", .menuHotKeySettings: "快捷鍵設定…",
            .menuLanguage: "語言", .menuFollowSystem: "跟隨系統",
            .menuChineseTraditional: "繁體中文", .menuChineseSimplified: "简体中文",
            .menuEnglish: "English", .menuCheckUpdates: "檢查更新…",
            .menuQuit: "結束 QuickNote", .menuEdit: "編輯",
            .menuUndo: "復原", .menuRedo: "重做", .menuCut: "剪下",
            .menuCopy: "複製", .menuPaste: "貼上", .menuSelectAll: "全選",
            .menuExportMarkdown: "匯出 Markdown 到下載資料夾",
            .menuExportPDF: "匯出 PDF 到下載資料夾", .menuFind: "查找…",
            .menuToggleLatex: "切換 LaTeX 公式顯示",
            .statusTooltip: "QuickNote — 懸浮文字筆記",
            .conflictTitle: "快捷鍵 %@ 已被其他 App 佔用",
            .conflictFallbackMessage: "「%1$@」已改用 %2$@。可到選單列「快捷鍵設定…」換一組。",
            .conflictNoFallbackMessage: "「%1$@」的預設 %2$@ 也被佔用，請到選單列「快捷鍵設定…」手動指定一組。",
            .conflictPurposeToggle: "顯示 / 隱藏面板",
            .conflictOpenSettings: "打開快捷鍵設定", .conflictGotIt: "知道了",
            .toolbarSettingsTooltip: "快捷鍵設定（按快捷鍵顯示 / 隱藏懸浮面板）",
            .toolbarCopyAllTooltip: "一鍵複製全部", .toolbarClearTooltip: "清空（可 Cmd+Z 復原）",
            .shelfPasteTooltip: "把剪貼板的檔案 / PDF / 圖片收進工作區（Cmd+V 亦可）",
            .shelfClearTooltip: "一鍵清空工作區（暫存副本移入廢紙簍，可救回）",
            .alphaTooltip: "背景透明度 %ld%%（雙擊恢復預設）",
            .flashExportedMD: "已匯出 MD ✓", .flashExportingPDF: "匯出 PDF…",
            .flashExportedPDF: "已匯出 PDF ✓", .flashPDFExportFailed: "PDF 匯出失敗",
            .clearFindResultsTitle: "清空查找結果？", .clearShelfTitle: "清空臨時工作區？",
            .clearFilteredMessage: "%ld 個符合查找的暫存檔案將移入廢紙簍（可救回）；其餘被隱藏的檔案不受影響。",
            .clearShelfMessage: "%ld 個暫存檔案將移入廢紙簍（可救回）；你的原始檔案不受影響。",
            .clearButton: "清空", .cancelButton: "取消",
            .findPlaceholder: "查找", .findPreviousTip: "上一個（⇧↩）",
            .findNextTip: "下一個（↩）", .findCloseTip: "關閉（⎋）",
            .shelfHeader: "檔案架", .shelfEmpty: "把圖片、PDF 或任何檔案拖進來暫存",
            .shelfNoMatches: "沒有符合「%@」的檔案", .shelfColumnName: "名稱",
            .shelfColumnSize: "大小", .shelfColumnModified: "修改時間",
            .contextOpen: "開啟", .contextRename: "重新命名",
            .contextReveal: "在 Finder 中顯示", .contextTrash: "移到廢紙簍",
            .hotKeyWindowTitle: "快捷鍵設定", .hotKeyRowToggle: "顯示 / 隱藏面板",
            .hotKeyRowFind: "查找", .hotKeyRowExportPDF: "匯出 PDF",
            .hotKeyRowExportMD: "匯出 Markdown", .hotKeyRowToggleLatex: "LaTeX 公式切換",
            .hotKeyTargetToggle: "顯示/隱藏", .hotKeyTargetFind: "查找",
            .hotKeyTargetExportPDF: "匯出 PDF", .hotKeyTargetExportMD: "匯出 Markdown",
            .hotKeyTargetToggleLatex: "LaTeX 公式切換",
            .hotKeyHint: "按快捷鍵顯示懸浮面板並聚焦輸入框，再按一次隱藏。查找、匯出 Markdown / PDF 與 LaTeX 公式切換快捷鍵於面板內生效。注意：全局鍵若用單 ⌘+字母（如 ⌘N）會覆蓋其他 App 的同名快捷鍵，建議搭配 ⌥ 或 ⌃。",
            .hotKeyStatusDefault: "點「變更…」後按下新組合鍵（需含 ⌘ ⌥ ⌃ 至少一個；F1–F12 可單獨使用）",
            .hotKeyResetButton: "回復預設", .hotKeyChange: "變更…", .hotKeyRecordingButton: "按新組合鍵…",
            .hotKeyRecordingPrompt: "請直接按下新的快捷鍵組合；Esc 取消",
            .hotKeyCancelled: "已取消", .hotKeyNeedModifier: "需搭配 ⌘ / ⌥ / ⌃ 至少一個（F1–F12 可單獨使用）",
            .hotKeyUnsupportedKey: "此按鍵不支持作為快捷鍵，請換一組",
            .hotKeyConflict: "與「%@」快捷鍵重複，請換一組",
            .hotKeyReserved: "%@ 已被系統編輯/面板內建功能佔用，請換一組",
            .hotKeyApplied: "已生效：%1$@（%2$@）", .hotKeyToggleApplied: "已生效：%@",
            .hotKeyToggleFailed: "「%1$@」註冊失敗（可能被其他 App 佔用），已保留 %2$@",
            .hotKeyResetSuccess: "已回復預設：%1$@（顯示/隱藏）、%2$@（查找）、%3$@（匯出 MD）、%4$@（匯出 PDF）、%5$@（LaTeX）",
            .hotKeyResetFallback: "面板快捷鍵已回復預設；顯示/隱藏預設鍵被佔用，保留原鍵",
            .updaterNotConfiguredTitle: "尚未設定更新來源",
            .updaterNotConfiguredMessage: "AppUpdater.Config 中的 OWNER / REPO 仍是佔位符，請先填入 GitHub 倉庫。",
            .updaterCheckFailedTitle: "檢查更新失敗",
            .updaterParseFailedMessage: "GitHub 回應格式無法解析（倉庫可能尚無 Release）。",
            .updaterAlreadyLatestTitle: "已是最新版本",
            .updaterAlreadyLatestMessage: "目前版本 %1$@，GitHub 最新為 %2$@。",
            .updaterNewVersionTitle: "發現新版本 %@", .updaterCurrentVersion: "目前版本：%@\n",
            .updaterReleaseNotes: "\n更新內容：\n", .updaterNoZipTitle: "發現新版本 %@",
            .updaterNoZipMessage: "該 Release 沒有 .zip 附件，請到發布頁下載。",
            .updaterOpenReleasePage: "打開發布頁", .updaterUpdateNow: "立即更新",
            .updaterLater: "稍後", .updaterSkipVersion: "跳過此版本",
            .updaterCannotUpdateTitle: "無法自動更新",
            .updaterCannotUpdateMessage: "App 目前位於唯讀位置或 macOS 隔離暫存路徑（App Translation）。\n請先把 QuickNote 拖到「應用程式（Applications）」資料夾後再試。",
            .updaterDownloadingTitle: "正在下載更新 %@…",
            .updaterDownloadingMessage: "下載完成後將自動校驗並替換，App 會短暫重啟。",
            .updaterConnecting: "正在連線到 GitHub，等待下載資料…",
            .updaterProgressKnown: "%1$@ / %2$@（%3$@%） · %4$@/s",
            .updaterProgressUnknown: "已下載 %1$@ · %2$@/s（總大小未知）",
            .updaterStalled: "連線暫時沒有傳送資料；30 秒無回應後可重新嘗試。",
            .updaterTimeout: "下載連線超時或持續沒有資料。請重新檢查更新，或打開發布頁下載；亦可檢查網絡代理設定。",
            .updaterHTTPError: "GitHub 下載服務回傳 HTTP %@；請稍後重試或打開發布頁。",
            .updaterVerifyingMessage: "正在解壓、校驗並安裝；請等待完成，勿退出 QuickNote。",
            .updaterUnzipFailed: "解壓縮失敗（ditto 退出碼 %ld）",
            .updaterValidationFailed: "更新包校驗失敗：Bundle ID 或版本號與預期不符，已中止安裝。",
            .updaterVerifyingTitle: "正在校驗與安裝…", .updaterUpdateFailedTitle: "更新失敗",
            .updaterDownloadFailedTitle: "下載更新失敗", .ok: "好",
            .clipboardPrefix: "剪貼板_", .latexAbstractTitle: "摘要",
            .latexAlgorithmLabel: "演算法", .latexTableLabel: "表",
            .latexReferencesTitle: "參考文獻", .latexTocTitle: "目錄",
            .latexOfflineBadge: "離線模式", .latexLoadingPlaceholder: "正在載入排版引擎…",
            .latexIdlePlaceholder: "按快捷鍵切換渲染筆記",
        ],
        .zhHans: [
            .notesMenu: "便签与工具",
            .noteName: "便签",
            .newNote: "新建便签",
            .closeNote: "关闭此便签",
            .noteHistory: "历史版本",
            .noHistory: "暂无历史版本。编辑后会自动保留旧内容。",
            .restoreNote: "恢复此版本",
            .clearVersions: "清除此便签的所有历史版本？",
            .collectText: "收集选中文字",
            .captureText: "截图识字",
            .captureMissing: "无法读取选中文字。请选中文字后重试，或使用“服务”菜单。",
            .ocrMissing: "未识别到文字，请框选更清晰的文字区域。",
            .ocrAccess: "未能取得截图。如果已允许屏幕录制，请先完全退出并重启 QuickNote。也可按 ⌃⇧⌘4 框选复制图片，再使用剪贴板识别。",
            .ocrImage: "无法读取截图，请重新框选。",
            .ocrEngine: "文字识别失败，请稍后重试。",
            .ocrSettings: "打开屏幕录制设置",
            .ocrClipboard: "识别剪贴板图片",
            .ocrNoClipboard: "剪贴板里没有图片。请先按 ⌃⇧⌘4 框选。",
            .saveError: "无法保存便签，请检查可用空间和权限。",
            .stableTransparency: "稳定透明（关闭模糊）",
            .previewVersion: "空格预览",
            .backToVersions: "空格返回列表",
            .versionUnavailable: "无法读取此版本。",
            .shelfTip: "将文件拖到这里收纳，拖到正文插入路径。双击收起或展开。",
            .menuShowPanel: "显示面板（%@）", .menuHidePanel: "隐藏面板（%@）",
            .menuResetPosition: "重置位置", .menuHotKeySettings: "快捷键设置…",
            .menuLanguage: "语言", .menuFollowSystem: "跟随系统",
            .menuChineseTraditional: "繁體中文", .menuChineseSimplified: "简体中文",
            .menuEnglish: "English", .menuCheckUpdates: "检查更新…",
            .menuQuit: "退出 QuickNote", .menuEdit: "编辑",
            .menuUndo: "撤销", .menuRedo: "重做", .menuCut: "剪切",
            .menuCopy: "复制", .menuPaste: "粘贴", .menuSelectAll: "全选",
            .menuExportMarkdown: "导出 Markdown 到下载文件夹",
            .menuExportPDF: "导出 PDF 到下载文件夹", .menuFind: "查找…",
            .menuToggleLatex: "切换 LaTeX 公式显示",
            .statusTooltip: "QuickNote — 悬浮笔记",
            .conflictTitle: "快捷键 %@ 已被其他 App 占用",
            .conflictFallbackMessage: "「%1$@」已改用 %2$@。可到菜单栏「快捷键设置…」换一组。",
            .conflictNoFallbackMessage: "「%1$@」的默认 %2$@ 也被占用，请到菜单栏「快捷键设置…」手动指定一组。",
            .conflictPurposeToggle: "显示 / 隐藏面板",
            .conflictOpenSettings: "打开快捷键设置", .conflictGotIt: "知道了",
            .toolbarSettingsTooltip: "快捷键设置（按快捷键显示 / 隐藏悬浮面板）",
            .toolbarCopyAllTooltip: "一键复制全部", .toolbarClearTooltip: "清空（可 Cmd+Z 撤销）",
            .shelfPasteTooltip: "把剪贴板的文件 / PDF / 图片收进工作区（Cmd+V 亦可）",
            .shelfClearTooltip: "一键清空工作区（暂存副本移入废纸篓，可恢复）",
            .alphaTooltip: "背景透明度 %ld%%（双击恢复默认）",
            .flashExportedMD: "已导出 MD ✓", .flashExportingPDF: "导出 PDF…",
            .flashExportedPDF: "已导出 PDF ✓", .flashPDFExportFailed: "PDF 导出失败",
            .clearFindResultsTitle: "清空查找结果？", .clearShelfTitle: "清空临时工作区？",
            .clearFilteredMessage: "%ld 个符合查找的暂存文件将移入废纸篓（可恢复）；其余被隐藏的文件不受影响。",
            .clearShelfMessage: "%ld 个暂存文件将移入废纸篓（可恢复）；你的原始文件不受影响。",
            .clearButton: "清空", .cancelButton: "取消",
            .findPlaceholder: "查找", .findPreviousTip: "上一个（⇧↩）",
            .findNextTip: "下一个（↩）", .findCloseTip: "关闭（⎋）",
            .shelfHeader: "文件暂存", .shelfEmpty: "把图片、PDF 或任何文件拖进来暂存",
            .shelfNoMatches: "没有符合「%@」的文件", .shelfColumnName: "名称",
            .shelfColumnSize: "大小", .shelfColumnModified: "修改时间",
            .contextOpen: "打开", .contextRename: "重命名",
            .contextReveal: "在 Finder 中显示", .contextTrash: "移到废纸篓",
            .hotKeyWindowTitle: "快捷键设置", .hotKeyRowToggle: "显示 / 隐藏面板",
            .hotKeyRowFind: "查找", .hotKeyRowExportPDF: "导出 PDF",
            .hotKeyRowExportMD: "导出 Markdown", .hotKeyRowToggleLatex: "LaTeX 公式切换",
            .hotKeyTargetToggle: "显示/隐藏", .hotKeyTargetFind: "查找",
            .hotKeyTargetExportPDF: "导出 PDF", .hotKeyTargetExportMD: "导出 Markdown",
            .hotKeyTargetToggleLatex: "LaTeX 公式切换",
            .hotKeyHint: "按快捷键显示悬浮面板并聚焦输入框，再按一次隐藏。查找、导出 Markdown / PDF 与 LaTeX 公式切换快捷键于面板内生效。注意：全局键若用单 ⌘+字母（如 ⌘N）会覆盖其他 App 的同名快捷键，建议搭配 ⌥ 或 ⌃。",
            .hotKeyStatusDefault: "点「更改…」后按下新组合键（需含 ⌘ ⌥ ⌃ 至少一个；F1–F12 可单独使用）",
            .hotKeyResetButton: "恢复默认", .hotKeyChange: "更改…", .hotKeyRecordingButton: "按新组合键…",
            .hotKeyRecordingPrompt: "请直接按下新的快捷键组合；Esc 取消",
            .hotKeyCancelled: "已取消", .hotKeyNeedModifier: "需搭配 ⌘ / ⌥ / ⌃ 至少一个（F1–F12 可单独使用）",
            .hotKeyUnsupportedKey: "此按键不支持作为快捷键，请换一组",
            .hotKeyConflict: "与「%@」快捷键重复，请换一组",
            .hotKeyReserved: "%@ 已被系统编辑/面板内建功能占用，请换一组",
            .hotKeyApplied: "已生效：%1$@（%2$@）", .hotKeyToggleApplied: "已生效：%@",
            .hotKeyToggleFailed: "「%1$@」注册失败（可能被其他 App 占用），已保留 %2$@",
            .hotKeyResetSuccess: "已恢复默认：%1$@（显示/隐藏）、%2$@（查找）、%3$@（导出 MD）、%4$@（导出 PDF）、%5$@（LaTeX）",
            .hotKeyResetFallback: "面板快捷键已恢复默认；显示/隐藏默认键被占用，保留原键",
            .updaterNotConfiguredTitle: "尚未设置更新来源",
            .updaterNotConfiguredMessage: "AppUpdater.Config 中的 OWNER / REPO 仍是占位符，请先填入 GitHub 仓库。",
            .updaterCheckFailedTitle: "检查更新失败",
            .updaterParseFailedMessage: "GitHub 响应格式无法解析（仓库可能尚无 Release）。",
            .updaterAlreadyLatestTitle: "已是最新版本",
            .updaterAlreadyLatestMessage: "当前版本 %1$@，GitHub 最新为 %2$@。",
            .updaterNewVersionTitle: "发现新版本 %@", .updaterCurrentVersion: "当前版本：%@\n",
            .updaterReleaseNotes: "\n更新内容：\n", .updaterNoZipTitle: "发现新版本 %@",
            .updaterNoZipMessage: "该 Release 没有 .zip 附件，请到发布页下载。",
            .updaterOpenReleasePage: "打开发布页", .updaterUpdateNow: "立即更新",
            .updaterLater: "稍后", .updaterSkipVersion: "跳过此版本",
            .updaterCannotUpdateTitle: "无法自动更新",
            .updaterCannotUpdateMessage: "App 当前位于只读位置或 macOS 隔离暂存路径（App Translocation）。\n请先把 QuickNote 拖到「应用程序（Applications）」文件夹后再试。",
            .updaterDownloadingTitle: "正在下载更新 %@…",
            .updaterDownloadingMessage: "下载完成后将自动校验并替换，App 会短暂重启。",
            .updaterConnecting: "正在连接 GitHub，等待下载数据…",
            .updaterProgressKnown: "%1$@ / %2$@（%3$@%） · %4$@/s",
            .updaterProgressUnknown: "已下载 %1$@ · %2$@/s（总大小未知）",
            .updaterStalled: "连接暂时没有传输数据；30 秒无响应后可重新尝试。",
            .updaterTimeout: "下载连接超时或持续没有数据。请重新检查更新，或打开发布页下载；也可检查网络代理设置。",
            .updaterHTTPError: "GitHub 下载服务返回 HTTP %@；请稍后重试或打开发布页。",
            .updaterVerifyingMessage: "正在解压、校验并安装；请等待完成，勿退出 QuickNote。",
            .updaterUnzipFailed: "解压失败（ditto 退出码 %ld）",
            .updaterValidationFailed: "更新包校验失败：Bundle ID 或版本号与预期不符，已中止安装。",
            .updaterVerifyingTitle: "正在校验与安装…", .updaterUpdateFailedTitle: "更新失败",
            .updaterDownloadFailedTitle: "下载更新失败", .ok: "好",
            .clipboardPrefix: "剪贴板_", .latexAbstractTitle: "摘要",
            .latexAlgorithmLabel: "算法", .latexTableLabel: "表",
            .latexReferencesTitle: "参考文献", .latexTocTitle: "目录",
            .latexOfflineBadge: "离线模式", .latexLoadingPlaceholder: "正在加载排版引擎…",
            .latexIdlePlaceholder: "按快捷键切换渲染笔记",
        ],
        .en: [
            .notesMenu: "Notes & Tools",
            .noteName: "Note",
            .newNote: "New Note",
            .closeNote: "Close Note",
            .noteHistory: "Version History",
            .noHistory: "No versions yet. Previous text is saved as you edit.",
            .restoreNote: "Restore Version",
            .clearVersions: "Clear all versions of this note?",
            .collectText: "Collect Selection",
            .captureText: "Capture Text (OCR)",
            .captureMissing: "Select text and try again, or use the Services menu.",
            .ocrMissing: "No text found. Select a clearer area of text.",
            .ocrAccess: "Screen capture is unavailable. If Screen Recording is already enabled, quit and restart QuickNote. You can also copy a region with ⌃⇧⌘4 and recognize the clipboard image.",
            .ocrImage: "Cannot read the screenshot. Select a region again.",
            .ocrEngine: "Text recognition failed. Try again later.",
            .ocrSettings: "Open Screen Recording Settings",
            .ocrClipboard: "Recognize Clipboard Image",
            .ocrNoClipboard: "No clipboard image. Copy a region first with ⌃⇧⌘4.",
            .saveError: "Could not save this note. Check storage and permissions.",
            .stableTransparency: "Stable Transparency (No Blur)",
            .previewVersion: "Space to preview",
            .backToVersions: "Space to return",
            .versionUnavailable: "This version is no longer available.",
            .shelfTip: "Drop here to keep a copy, or onto the note to insert the path. Double-click to toggle.",
            .menuShowPanel: "Show Panel (%@)", .menuHidePanel: "Hide Panel (%@)",
            .menuResetPosition: "Reset Position", .menuHotKeySettings: "Hot Key Settings…",
            .menuLanguage: "Language", .menuFollowSystem: "Follow System",
            .menuChineseTraditional: "Traditional Chinese", .menuChineseSimplified: "Simplified Chinese",
            .menuEnglish: "English", .menuCheckUpdates: "Check for Updates…",
            .menuQuit: "Quit QuickNote", .menuEdit: "Edit",
            .menuUndo: "Undo", .menuRedo: "Redo", .menuCut: "Cut",
            .menuCopy: "Copy", .menuPaste: "Paste", .menuSelectAll: "Select All",
            .menuExportMarkdown: "Export Markdown to Downloads",
            .menuExportPDF: "Export PDF to Downloads", .menuFind: "Find…",
            .menuToggleLatex: "Toggle LaTeX Rendering",
            .statusTooltip: "QuickNote — floating note",
            .conflictTitle: "Shortcut %@ is already used by another app",
            .conflictFallbackMessage: "%1$@ has been changed to %2$@. Open the menu bar「Hot Key Settings…」to choose another.",
            .conflictNoFallbackMessage: "The default %2$@ for %1$@ is also used. Open the menu bar「Hot Key Settings…」to choose one manually.",
            .conflictPurposeToggle: "Show / Hide Panel",
            .conflictOpenSettings: "Open Hot Key Settings", .conflictGotIt: "Got It",
            .toolbarSettingsTooltip: "Hot key settings (show / hide the floating panel)",
            .toolbarCopyAllTooltip: "Copy all text", .toolbarClearTooltip: "Clear (Cmd+Z to undo)",
            .shelfPasteTooltip: "Add clipboard files / PDF / images to the shelf (Cmd+V also works)",
            .shelfClearTooltip: "Clear the shelf (copies move to Trash and can be restored)",
            .alphaTooltip: "Background opacity %ld%% (double-click to reset)",
            .flashExportedMD: "Exported MD ✓", .flashExportingPDF: "Exporting PDF…",
            .flashExportedPDF: "Exported PDF ✓", .flashPDFExportFailed: "PDF export failed",
            .clearFindResultsTitle: "Clear find results?", .clearShelfTitle: "Clear the shelf?",
            .clearFilteredMessage: "%ld matching temporary files will move to Trash (recoverable); hidden files are unaffected.",
            .clearShelfMessage: "%ld temporary files will move to Trash (recoverable); your original files are unaffected.",
            .clearButton: "Clear", .cancelButton: "Cancel",
            .findPlaceholder: "Find", .findPreviousTip: "Previous (⇧↩)",
            .findNextTip: "Next (↩)", .findCloseTip: "Close (⎋)",
            .shelfHeader: "File Shelf", .shelfEmpty: "Drop images, PDFs or any files here to stage them",
            .shelfNoMatches: "No files match「%@」", .shelfColumnName: "Name",
            .shelfColumnSize: "Size", .shelfColumnModified: "Modified",
            .contextOpen: "Open", .contextRename: "Rename",
            .contextReveal: "Reveal in Finder", .contextTrash: "Move to Trash",
            .hotKeyWindowTitle: "Hot Key Settings", .hotKeyRowToggle: "Show / Hide Panel",
            .hotKeyRowFind: "Find", .hotKeyRowExportPDF: "Export PDF",
            .hotKeyRowExportMD: "Export Markdown", .hotKeyRowToggleLatex: "Toggle LaTeX Rendering",
            .hotKeyTargetToggle: "Show/Hide", .hotKeyTargetFind: "Find",
            .hotKeyTargetExportPDF: "Export PDF", .hotKeyTargetExportMD: "Export Markdown",
            .hotKeyTargetToggleLatex: "LaTeX Rendering",
            .hotKeyHint: "Use the shortcut to show the floating panel and focus the editor; press it again to hide. Find, Export Markdown / PDF and LaTeX toggling work inside the panel. Note: a global single ⌘+letter shortcut (such as ⌘N) may override the same shortcut in other apps; prefer ⌥ or ⌃.",
            .hotKeyStatusDefault: "Click Change… and press a new combination (include ⌘, ⌥ or ⌃; F1–F12 work alone)",
            .hotKeyResetButton: "Reset Defaults", .hotKeyChange: "Change…", .hotKeyRecordingButton: "Press new keys…",
            .hotKeyRecordingPrompt: "Press the new shortcut combination; Esc to cancel",
            .hotKeyCancelled: "Cancelled", .hotKeyNeedModifier: "Include at least one of ⌘ / ⌥ / ⌃ (F1–F12 work alone)",
            .hotKeyUnsupportedKey: "This key cannot be used as a shortcut; choose another",
            .hotKeyConflict: "Conflicts with the shortcut for「%@」; choose another",
            .hotKeyReserved: "%@ is reserved by system editing / built-in panel actions; choose another",
            .hotKeyApplied: "Applied: %1$@ (%2$@)", .hotKeyToggleApplied: "Applied: %@",
            .hotKeyToggleFailed: "Failed to register「%1$@」(possibly used by another app); kept %2$@",
            .hotKeyResetSuccess: "Restored defaults: %1$@ (Show/Hide), %2$@ (Find), %3$@ (Export MD), %4$@ (Export PDF), %5$@ (LaTeX)",
            .hotKeyResetFallback: "Panel shortcuts restored to defaults; the default Show/Hide key is used, so the previous key was kept",
            .updaterNotConfiguredTitle: "Update source not configured",
            .updaterNotConfiguredMessage: "OWNER / REPO in AppUpdater.Config are still placeholders. Fill in the GitHub repository first.",
            .updaterCheckFailedTitle: "Update check failed",
            .updaterParseFailedMessage: "Could not parse the GitHub response (the repository may not have a Release yet).",
            .updaterAlreadyLatestTitle: "You are up to date",
            .updaterAlreadyLatestMessage: "Current version %1$@; latest on GitHub is %2$@.",
            .updaterNewVersionTitle: "Version %@ available", .updaterCurrentVersion: "Current version: %@\n",
            .updaterReleaseNotes: "\nWhat's new:\n", .updaterNoZipTitle: "Version %@ available",
            .updaterNoZipMessage: "This Release has no .zip asset. Open the releases page to download it.",
            .updaterOpenReleasePage: "Open Releases Page", .updaterUpdateNow: "Update Now",
            .updaterLater: "Later", .updaterSkipVersion: "Skip This Version",
            .updaterCannotUpdateTitle: "Automatic update unavailable",
            .updaterCannotUpdateMessage: "QuickNote is in a read-only location or macOS App Translocation.\nMove QuickNote to Applications and try again.",
            .updaterDownloadingTitle: "Downloading update %@…",
            .updaterDownloadingMessage: "The update will be verified and installed automatically. QuickNote will restart briefly.",
            .updaterConnecting: "Connecting to GitHub, waiting for download data…",
            .updaterProgressKnown: "%1$@ / %2$@ (%3$@%) · %4$@/s",
            .updaterProgressUnknown: "%1$@ downloaded · %2$@/s (total size unknown)",
            .updaterStalled: "No data received recently; after 30 seconds without a response you can retry.",
            .updaterTimeout: "The download timed out or stopped receiving data. Check for updates again or download from the releases page. Also check your network proxy settings.",
            .updaterHTTPError: "GitHub download service returned HTTP %@. Retry later or open the releases page.",
            .updaterVerifyingMessage: "Extracting, verifying and installing. Please wait and do not quit QuickNote.",
            .updaterUnzipFailed: "Extraction failed (ditto exit code %ld)",
            .updaterValidationFailed: "Update package validation failed: bundle ID or version did not match; installation aborted.",
            .updaterVerifyingTitle: "Verifying and installing…", .updaterUpdateFailedTitle: "Update Failed",
            .updaterDownloadFailedTitle: "Download Failed", .ok: "OK",
            .clipboardPrefix: "Clipboard_", .latexAbstractTitle: "Abstract",
            .latexAlgorithmLabel: "Algorithm", .latexTableLabel: "Table",
            .latexReferencesTitle: "References", .latexTocTitle: "Contents",
            .latexOfflineBadge: "Offline Mode", .latexLoadingPlaceholder: "Loading typesetter…",
            .latexIdlePlaceholder: "Press shortcut to render note",
        ],
        .ja: [
            .notesMenu: "メモとツール",
            .noteName: "メモ",
            .newNote: "新規メモ",
            .closeNote: "メモを閉じる",
            .noteHistory: "変更履歴",
            .noHistory: "編集すると以前の内容が保存されます。",
            .restoreNote: "この版を復元",
            .clearVersions: "このメモの履歴をすべて消去しますか？",
            .collectText: "選択した文字を収集",
            .captureText: "画面の文字を認識",
            .captureMissing: "文字を選択して再試行するか、サービスメニューをご利用ください。",
            .ocrMissing: "文字が見つかりません。鮮明な文字を選択してください。",
            .ocrAccess: "画面を取得できません。画面収録を許可済みの場合は QuickNote を再起動してください。⌃⇧⌘4 で画像をコピーして認識することもできます。",
            .ocrImage: "画像を読み込めません。選択し直してください。",
            .ocrEngine: "文字認識に失敗しました。",
            .ocrSettings: "画面収録設定を開く",
            .ocrClipboard: "クリップボード画像を認識",
            .ocrNoClipboard: "画像がありません。先に ⌃⇧⌘4 でコピーしてください。",
            .saveError: "保存できません。空き容量と権限をご確認ください。",
            .stableTransparency: "透明表示を安定化（ぼかしなし）",
            .previewVersion: "スペースでプレビュー",
            .backToVersions: "スペースで一覧に戻る",
            .versionUnavailable: "このバージョンを読み込めません。",
            .shelfTip: "ここにドロップして保管。本文にドロップするとパスを挿入。ダブルクリックで開閉。",
            .menuShowPanel: "パネルを表示（%@）",
            .menuHidePanel: "パネルを非表示（%@）",
            .menuResetPosition: "位置をリセット",
            .menuHotKeySettings: "キーボードショートカット設定…",
            .menuLanguage: "言語",
            .menuFollowSystem: "システム設定に従う",
            .menuChineseTraditional: "繁體中文",
            .menuChineseSimplified: "简体中文",
            .menuEnglish: "English",
            .menuCheckUpdates: "更新を確認…",
            .menuQuit: "QuickNote を終了",
            .menuEdit: "編集",
            .menuUndo: "元に戻す",
            .menuRedo: "やり直す",
            .menuCut: "カット",
            .menuCopy: "コピー",
            .menuPaste: "貼り付け",
            .menuSelectAll: "すべて選択",
            .menuExportMarkdown: "Markdown をダウンロードフォルダに書き出す",
            .menuExportPDF: "PDF をダウンロードフォルダに書き出す",
            .menuFind: "検索…",
            .menuToggleLatex: "LaTeX 数式の表示を切り替え",
            .statusTooltip: "QuickNote — フローティングメモ",
            .conflictTitle: "ショートカット %@ は別のアプリで使用されています",
            .conflictFallbackMessage: "「%1$@」は %2$@ に変更されました。メニューバーの「キーボードショートカット設定…」で変更できます。",
            .conflictNoFallbackMessage: "「%1$@」の既定の %2$@ も使用されています。メニューバーの「キーボードショートカット設定…」で手動で指定してください。",
            .conflictPurposeToggle: "パネルの表示 / 非表示",
            .conflictOpenSettings: "ショートカット設定を開く",
            .conflictGotIt: "了解",
            .toolbarSettingsTooltip: "キーボードショートカット設定（ショートカットでフローティングパネルを表示 / 非表示）",
            .toolbarCopyAllTooltip: "すべてコピー",
            .toolbarClearTooltip: "クリア（Cmd+Z で取り消し）",
            .shelfPasteTooltip: "クリップボードのファイル / PDF / 画像をワークスペースに追加（Cmd+V も可）",
            .shelfClearTooltip: "ワークスペースをすべてクリア（一時コピーはゴミ箱へ移動、復元可）",
            .alphaTooltip: "背景の不透明度 %ld%%（ダブルクリックで既定に戻す）",
            .flashExportedMD: "MD を書き出しました ✓",
            .flashExportingPDF: "PDF を書き出し中…",
            .flashExportedPDF: "PDF を書き出しました ✓",
            .flashPDFExportFailed: "PDF の書き出しに失敗",
            .clearFindResultsTitle: "検索結果をクリアしますか？",
            .clearShelfTitle: "ワークスペースをクリアしますか？",
            .clearFilteredMessage: "%ld 件の一致した一時ファイルをゴミ箱へ移動します（復元可）。他の非表示ファイルには影響しません。",
            .clearShelfMessage: "%ld 件の一時ファイルをゴミ箱へ移動します（復元可）。元のファイルには影響しません。",
            .clearButton: "クリア",
            .cancelButton: "キャンセル",
            .findPlaceholder: "検索",
            .findPreviousTip: "前へ（⇧↩）",
            .findNextTip: "次へ（↩）",
            .findCloseTip: "閉じる（⎋）",
            .shelfHeader: "ファイルシェルフ",
            .shelfEmpty: "画像、PDF、または任意のファイルをドロップして一時保存",
            .shelfNoMatches: "「%@」に一致するファイルはありません",
            .shelfColumnName: "名前",
            .shelfColumnSize: "サイズ",
            .shelfColumnModified: "変更日時",
            .contextOpen: "開く",
            .contextRename: "名前を変更",
            .contextReveal: "Finder で表示",
            .contextTrash: "ゴミ箱へ移動",
            .hotKeyWindowTitle: "キーボードショートカット設定",
            .hotKeyRowToggle: "パネルの表示 / 非表示",
            .hotKeyRowFind: "検索",
            .hotKeyRowExportPDF: "PDF を書き出す",
            .hotKeyRowExportMD: "Markdown を書き出す",
            .hotKeyRowToggleLatex: "LaTeX 数式の表示を切り替え",
            .hotKeyTargetToggle: "表示 / 非表示",
            .hotKeyTargetFind: "検索",
            .hotKeyTargetExportPDF: "PDF 書き出し",
            .hotKeyTargetExportMD: "Markdown 書き出し",
            .hotKeyTargetToggleLatex: "LaTeX 数式切り替え",
            .hotKeyHint: "ショートカットでフローティングパネルを表示して入力欄にフォーカスし、もう一度押すと非表示にします。検索、Markdown / PDF の書き出し、LaTeX 数式切り替えはパネル内で有効です。なお、単独の ⌘+字母（例：⌘N）は他のアプリと競合することがあります。⌥ または ⌃ の併用をお勧めします。",
            .hotKeyStatusDefault: "「変更…」をクリックして新しい組み合わせを押してください（⌘ ⌥ ⌃ のいずれかを含む必要があります。F1–F12 は単独使用可）",
            .hotKeyResetButton: "既定に戻す", .hotKeyChange: "変更…",
            .hotKeyRecordingButton: "新しいキーを押してください…",
            .hotKeyRecordingPrompt: "新しいショートカットを直接お願いします。Esc でキャンセル",
            .hotKeyCancelled: "キャンセルしました",
            .hotKeyNeedModifier: "⌘ / ⌥ / ⌃ のいずれかを含めてください（F1–F12 は単独使用可）",
            .hotKeyUnsupportedKey: "このキーはショートカットに使用できません。別のキーを選んでください",
            .hotKeyConflict: "「%@」のショートカットと重複しています。別の組み合わせを選んでください",
            .hotKeyReserved: "%@ はシステム編集 / パネル内蔵機能で使用されています。別の組み合わせを選んでください",
            .hotKeyApplied: "適用しました：%1$@（%2$@）",
            .hotKeyToggleApplied: "適用しました：%@",
            .hotKeyToggleFailed: "「%1$@」を登録できませんでした（他のアプリが使用している可能性があります）。%2$@ を保持しました",
            .hotKeyResetSuccess: "既定に戻しました：%1$@（表示 / 非表示）、%2$@（検索）、%3$@（MD 書き出し）、%4$@（PDF 書き出し）、%5$@（LaTeX）",
            .hotKeyResetFallback: "パネルショートカットを既定に戻しました。表示 / 非表示の既定キーが使用中のため、元のキーを保持しました",
            .updaterNotConfiguredTitle: "更新元が未設定です",
            .updaterNotConfiguredMessage: "AppUpdater.Config の OWNER / REPO がまだプレースホルダーです。GitHub リポジトリを設定してください。",
            .updaterCheckFailedTitle: "更新の確認に失敗しました",
            .updaterParseFailedMessage: "GitHub の応答を解析できませんでした（Release がまだない可能性があります）。",
            .updaterAlreadyLatestTitle: "最新バージョンです",
            .updaterAlreadyLatestMessage: "現在のバージョン %1$@、GitHub の最新は %2$@ です。",
            .updaterNewVersionTitle: "バージョン %@ が利用可能です",
            .updaterCurrentVersion: "現在のバージョン：%@\n",
            .updaterReleaseNotes: "\n更新内容：\n",
            .updaterNoZipTitle: "バージョン %@ が利用可能です",
            .updaterNoZipMessage: "この Release には .zip 添付ファイルがありません。リリースページからダウンロードしてください。",
            .updaterOpenReleasePage: "リリースページを開く",
            .updaterUpdateNow: "今すぐ更新",
            .updaterLater: "後で",
            .updaterSkipVersion: "このバージョンをスキップ",
            .updaterCannotUpdateTitle: "自動更新できません",
            .updaterCannotUpdateMessage: "QuickNote が読み取り専用の場所、または macOS の隔離フォルダ（App Translocation）にあります。\nQuickNote を「アプリケーション」フォルダに移動してからもう一度お試しください。",
            .updaterDownloadingTitle: "更新 %@ をダウンロード中…",
            .updaterDownloadingMessage: "ダウンロード後に自動で検証・置換します。App は一時的に再起動します。",
            .updaterConnecting: "GitHub に接続中、ダウンロードデータを待っています…",
            .updaterProgressKnown: "%1$@ / %2$@（%3$@%） · %4$@/s",
            .updaterProgressUnknown: "%1$@ ダウンロード済み · %2$@/s（合計サイズ不明）",
            .updaterStalled: "しばらくデータを受信していません。30 秒応答がない場合は再試行できます。",
            .updaterTimeout: "ダウンロードがタイムアウトしたか、データの受信が停止しました。更新を再確認するかリリースページから取得してください。ネットワークのプロキシ設定も確認してください。",
            .updaterHTTPError: "GitHub のダウンロードサービスが HTTP %@ を返しました。後で再試行するかリリースページを開いてください。",
            .updaterVerifyingMessage: "展開、検証、インストール中です。完了まで QuickNote を終了しないでください。",
            .updaterUnzipFailed: "展開に失敗しました（ditto 終了コード %ld）",
            .updaterValidationFailed: "更新パッケージの検証に失敗しました：Bundle ID またはバージョンが一致しません。インストールを中止しました。",
            .updaterVerifyingTitle: "検証とインストール中…",
            .updaterUpdateFailedTitle: "更新に失敗しました",
            .updaterDownloadFailedTitle: "ダウンロードに失敗しました",
            .ok: "OK",
            .clipboardPrefix: "クリップボード_",
            .latexAbstractTitle: "概要",
            .latexAlgorithmLabel: "アルゴリズム",
            .latexTableLabel: "表",
            .latexReferencesTitle: "参考文献",
            .latexTocTitle: "目次",
            .latexOfflineBadge: "オフラインモード",
            .latexLoadingPlaceholder: "組版エンジンを読み込み中…",
            .latexIdlePlaceholder: "ショートカットでノートをレンダリング",
        ],
        .ko: [
            .notesMenu: "메모 및 도구",
            .noteName: "메모",
            .newNote: "새 메모",
            .closeNote: "메모 닫기",
            .noteHistory: "버전 기록",
            .noHistory: "편집하면 이전 내용이 저장됩니다.",
            .restoreNote: "이 버전 복원",
            .clearVersions: "이 메모의 기록을 모두 지울까요?",
            .collectText: "선택한 텍스트 수집",
            .captureText: "화면 글자 인식",
            .captureMissing: "텍스트를 선택하고 재시도하거나 서비스 메뉴를 사용하세요.",
            .ocrMissing: "읽을 수 있는 텍스트가 없습니다. 선명한 영역을 선택하세요.",
            .ocrAccess: "화면을 캡처할 수 없습니다. 이미 허용했다면 QuickNote를 재시작하세요. ⌃⇧⌘4로 복사한 이미지도 인식할 수 있습니다.",
            .ocrImage: "화면 캡처를 읽지 못했습니다. 다시 선택하세요.",
            .ocrEngine: "텍스트 인식에 실패했습니다.",
            .ocrSettings: "화면 기록 설정 열기",
            .ocrClipboard: "클립보드 이미지 인식",
            .ocrNoClipboard: "이미지가 없습니다. 먼저 ⌃⇧⌘4로 복사하세요.",
            .saveError: "저장할 수 없습니다. 공간과 권한을 확인하세요.",
            .stableTransparency: "투명도 안정화 (흐림 끄기)",
            .previewVersion: "스페이스로 미리보기",
            .backToVersions: "스페이스로 목록 보기",
            .versionUnavailable: "이 버전을 읽을 수 없습니다.",
            .shelfTip: "여기에 놓으면 보관하고 본문에 놓으면 경로가 삽입됩니다. 두 번 클릭해 열거나 닫으세요.",
            .menuShowPanel: "패널 표시(%@)",
            .menuHidePanel: "패널 숨기기(%@)",
            .menuResetPosition: "위치 초기화",
            .menuHotKeySettings: "단축키 설정…",
            .menuLanguage: "언어",
            .menuFollowSystem: "시스템 설정 따르기",
            .menuChineseTraditional: "번체 중국어",
            .menuChineseSimplified: "간체 중국어",
            .menuEnglish: "English",
            .menuCheckUpdates: "업데이트 확인…",
            .menuQuit: "QuickNote 종료",
            .menuEdit: "편집",
            .menuUndo: "실행 취소",
            .menuRedo: "다시 실행",
            .menuCut: "잘라내기",
            .menuCopy: "복사",
            .menuPaste: "붙여넣기",
            .menuSelectAll: "모두 선택",
            .menuExportMarkdown: "Markdown을 다운로드 폴더로 내보내기",
            .menuExportPDF: "PDF를 다운로드 폴더로 내보내기",
            .menuFind: "찾기…",
            .menuToggleLatex: "LaTeX 수식 표시 전환",
            .statusTooltip: "QuickNote — 플로팅 노트",
            .conflictTitle: "단축키 %@가 다른 앱에서 사용 중입니다",
            .conflictFallbackMessage: "%1$@을(를) %2$@(으)로 변경했습니다. 메뉴 막대의 「단축키 설정…」에서 바꿀 수 있습니다.",
            .conflictNoFallbackMessage: "%1$@의 기본값 %2$@도 사용 중입니다. 메뉴 막대의 「단축키 설정…」에서 직접 지정하세요.",
            .conflictPurposeToggle: "패널 표시 / 숨기기",
            .conflictOpenSettings: "단축키 설정 열기",
            .conflictGotIt: "확인",
            .toolbarSettingsTooltip: "단축키 설정(단축키로 플로팅 패널 표시 / 숨기기)",
            .toolbarCopyAllTooltip: "모두 복사",
            .toolbarClearTooltip: "지우기(Cmd+Z로 실행 취소)",
            .shelfPasteTooltip: "클립보드의 파일 / PDF / 이미지를 작업 공간에 추가(Cmd+V도 가능)",
            .shelfClearTooltip: "작업 공간을 모두 지우기(임시 복사본은 휴지통으로 이동, 복구 가능)",
            .alphaTooltip: "배경 불투명도 %ld%%(더블클릭으로 기본값 복원)",
            .flashExportedMD: "MD 내보내기 완료 ✓",
            .flashExportingPDF: "PDF 내보내는 중…",
            .flashExportedPDF: "PDF 내보내기 완료 ✓",
            .flashPDFExportFailed: "PDF 내보내기 실패",
            .clearFindResultsTitle: "검색 결과를 지울까요?",
            .clearShelfTitle: "작업 공간을 지울까요?",
            .clearFilteredMessage: "일치하는 임시 파일 %ld개를 휴지통으로 이동합니다(복구 가능). 숨겨진 다른 파일은 영향받지 않습니다.",
            .clearShelfMessage: "임시 파일 %ld개를 휴지통으로 이동합니다(복구 가능). 원본 파일은 영향받지 않습니다.",
            .clearButton: "지우기",
            .cancelButton: "취소",
            .findPlaceholder: "찾기",
            .findPreviousTip: "이전(⇧↩)",
            .findNextTip: "다음(↩)",
            .findCloseTip: "닫기(⎋)",
            .shelfHeader: "파일 보관함",
            .shelfEmpty: "이미지, PDF 또는 모든 파일을 끌어다 임시 저장",
            .shelfNoMatches: "「%@」와 일치하는 파일이 없습니다",
            .shelfColumnName: "이름",
            .shelfColumnSize: "크기",
            .shelfColumnModified: "수정 날짜",
            .contextOpen: "열기",
            .contextRename: "이름 바꾸기",
            .contextReveal: "Finder에서 보기",
            .contextTrash: "휴지통으로 이동",
            .hotKeyWindowTitle: "단축키 설정",
            .hotKeyRowToggle: "패널 표시 / 숨기기",
            .hotKeyRowFind: "찾기",
            .hotKeyRowExportPDF: "PDF 내보내기",
            .hotKeyRowExportMD: "Markdown 내보내기",
            .hotKeyRowToggleLatex: "LaTeX 수식 표시 전환",
            .hotKeyTargetToggle: "표시 / 숨기기",
            .hotKeyTargetFind: "찾기",
            .hotKeyTargetExportPDF: "PDF 내보내기",
            .hotKeyTargetExportMD: "Markdown 내보내기",
            .hotKeyTargetToggleLatex: "LaTeX 수식 전환",
            .hotKeyHint: "단축키로 플로팅 패널을 표시하고 입력란에 포커스하며, 다시 누르면 숨깁니다. 찾기, Markdown / PDF 내보내기, LaTeX 수식 전환은 패널 안에서 동작합니다. 단독 ⌘+문자(예: ⌘N)는 다른 앱의 단축키와 충돌할 수 있으므로 ⌥ 또는 ⌃ 조합을 권장합니다.",
            .hotKeyStatusDefault: "「변경…」을 클릭한 뒤 새 조합을 누르세요(⌘, ⌥, ⌃ 중 하나 포함 필요. F1–F12는 단독 사용 가능)",
            .hotKeyResetButton: "기본값 복원", .hotKeyChange: "변경…",
            .hotKeyRecordingButton: "새 단축키를 누르세요…",
            .hotKeyRecordingPrompt: "새 단축키 조합을 누르세요. Esc로 취소",
            .hotKeyCancelled: "취소됨",
            .hotKeyNeedModifier: "⌘ / ⌥ / ⌃ 중 하나를 포함하세요(F1–F12는 단독 사용 가능)",
            .hotKeyUnsupportedKey: "이 키는 단축키로 사용할 수 없습니다. 다른 키를 선택하세요",
            .hotKeyConflict: "%@의 단축키와 중복됩니다. 다른 조합을 선택하세요",
            .hotKeyReserved: "%@는 시스템 편집 / 패널 기본 기능에 사용됩니다. 다른 조합을 선택하세요",
            .hotKeyApplied: "적용됨: %1$@(%2$@)",
            .hotKeyToggleApplied: "적용됨: %@",
            .hotKeyToggleFailed: "%1$@ 등록에 실패했습니다(다른 앱 사용 중일 수 있음). %2$@를 유지했습니다",
            .hotKeyResetSuccess: "기본값으로 복원됨: %1$@(표시 / 숨기기), %2$@(찾기), %3$@(MD 내보내기), %4$@(PDF 내보내기), %5$@(LaTeX)",
            .hotKeyResetFallback: "패널 단축키를 기본값으로 복원했습니다. 표시 / 숨기기 기본 키가 사용 중이어서 기존 키를 유지했습니다",
            .updaterNotConfiguredTitle: "업데이트 소스가 설정되지 않았습니다",
            .updaterNotConfiguredMessage: "AppUpdater.Config의 OWNER / REPO가 아직 자리표시자입니다. GitHub 저장소를 설정하세요.",
            .updaterCheckFailedTitle: "업데이트 확인 실패",
            .updaterParseFailedMessage: "GitHub 응답을 구문 분석할 수 없습니다(아직 Release가 없을 수 있음).",
            .updaterAlreadyLatestTitle: "최신 버전입니다",
            .updaterAlreadyLatestMessage: "현재 버전 %1$@, GitHub 최신 버전은 %2$@입니다.",
            .updaterNewVersionTitle: "버전 %@ 사용 가능",
            .updaterCurrentVersion: "현재 버전: %@\n",
            .updaterReleaseNotes: "\n업데이트 내용:\n",
            .updaterNoZipTitle: "버전 %@ 사용 가능",
            .updaterNoZipMessage: "이 Release에 .zip 첨부 파일이 없습니다. 릴리스 페이지에서 다운로드하세요.",
            .updaterOpenReleasePage: "릴리스 페이지 열기",
            .updaterUpdateNow: "지금 업데이트",
            .updaterLater: "나중에",
            .updaterSkipVersion: "이 버전 건너뛰기",
            .updaterCannotUpdateTitle: "자동 업데이트할 수 없습니다",
            .updaterCannotUpdateMessage: "QuickNote가 읽기 전용 위치 또는 macOS 격리 폴더(App Translocation)에 있습니다.\nQuickNote를 「응용 프로그램」 폴더로 이동한 뒤 다시 시도하세요.",
            .updaterDownloadingTitle: "업데이트 %@ 다운로드 중…",
            .updaterDownloadingMessage: "다운로드 후 자동으로 검증하고 교체합니다. 앱이 잠시 다시 시작됩니다.",
            .updaterConnecting: "GitHub에 연결하여 다운로드 데이터를 기다리는 중…",
            .updaterProgressKnown: "%1$@ / %2$@(%3$@%) · %4$@/s",
            .updaterProgressUnknown: "%1$@ 다운로드됨 · %2$@/s(전체 크기 알 수 없음)",
            .updaterStalled: "최근 데이터를 받지 못했습니다. 30초 동안 응답이 없으면 다시 시도할 수 있습니다.",
            .updaterTimeout: "다운로드 시간이 초과되었거나 데이터 수신이 중단되었습니다. 업데이트를 다시 확인하거나 릴리스 페이지에서 다운로드하세요. 네트워크 프록시 설정도 확인하세요.",
            .updaterHTTPError: "GitHub 다운로드 서비스가 HTTP %@를 반환했습니다. 나중에 다시 시도하거나 릴리스 페이지를 여세요.",
            .updaterVerifyingMessage: "압축 해제, 검증 및 설치 중입니다. 완료될 때까지 QuickNote를 종료하지 마세요.",
            .updaterUnzipFailed: "압축 해제 실패(ditto 종료 코드 %ld)",
            .updaterValidationFailed: "업데이트 패키지 검증 실패: Bundle ID 또는 버전이 일치하지 않아 설치를 중단했습니다.",
            .updaterVerifyingTitle: "검증 및 설치 중…",
            .updaterUpdateFailedTitle: "업데이트 실패",
            .updaterDownloadFailedTitle: "다운로드 실패",
            .ok: "확인",
            .clipboardPrefix: "클립보드_",
            .latexAbstractTitle: "요약",
            .latexAlgorithmLabel: "알고리즘",
            .latexTableLabel: "표",
            .latexReferencesTitle: "참고 문헌",
            .latexTocTitle: "목차",
            .latexOfflineBadge: "오프라인 모드",
            .latexLoadingPlaceholder: "조판 엔진을 불러오는 중…",
            .latexIdlePlaceholder: "단축키로 노트 렌더링",
        ],
    ]

    private init() {}

    var selection: AppLanguage {
        get {
            guard let raw = UserDefaults.standard.string(forKey: DefaultsKey.language),
                  let value = AppLanguage(rawValue: raw) else { return .system }
            return value
        }
        set {
            let old = selection
            guard old != newValue else { return }
            UserDefaults.standard.set(newValue.rawValue, forKey: DefaultsKey.language)
            postLanguageDidChange()
        }
    }

    var current: ResolvedLanguage {
        switch selection {
        case .zhHant: return .zhHant
        case .zhHans: return .zhHans
        case .en: return .en
        case .ja: return .ja
        case .ko: return .ko
        case .system: return Self.resolveSystemLanguage()
        }
    }

    private static func resolveSystemLanguage() -> ResolvedLanguage {
        let raw = (Locale.preferredLanguages.first ?? "")
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
        if raw.hasPrefix("zh-hans") || raw.hasPrefix("zh-cn") || raw.hasPrefix("zh-sg") {
            return .zhHans
        }
        if raw.hasPrefix("zh-hant") || raw.hasPrefix("zh-tw") || raw.hasPrefix("zh-hk") || raw.hasPrefix("zh-mo") {
            return .zhHant
        }
        if raw.hasPrefix("ja") { return .ja }
        if raw.hasPrefix("ko") { return .ko }
        return .en
    }

    private func postLanguageDidChange() {
        if Thread.isMainThread {
            NotificationCenter.default.post(name: .quickNoteLanguageDidChange, object: self)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .quickNoteLanguageDidChange, object: self)
            }
        }
    }

    static func string(_ key: Key) -> String {
        string(key, in: shared.current)
    }

    /// 指定語言取值（供 LaTeX JS 字典一次注入五語使用）
    static func string(_ key: Key, in language: ResolvedLanguage) -> String {
        table[language]?[key] ?? table[.zhHant]?[key] ?? ""
    }

    // MARK: - 選單／提示

    static func menuTogglePanel(visible: Bool, combo: String) -> String {
        let key: Key = visible ? .menuHidePanel : .menuShowPanel
        return format(string(key), combo)
    }
    static var menuResetPosition: String { string(.menuResetPosition) }
    static var menuHotKeySettings: String { string(.menuHotKeySettings) }
    static var menuLanguage: String { string(.menuLanguage) }
    static var menuFollowSystem: String { string(.menuFollowSystem) }
    static var menuChineseTraditional: String { string(.menuChineseTraditional) }
    static var menuChineseSimplified: String { string(.menuChineseSimplified) }
    static var menuEnglish: String { string(.menuEnglish) }
    static var menuCheckUpdates: String { string(.menuCheckUpdates) }
    static var menuQuit: String { string(.menuQuit) }
    static var menuEdit: String { string(.menuEdit) }
    static var menuUndo: String { string(.menuUndo) }
    static var menuRedo: String { string(.menuRedo) }
    static var menuCut: String { string(.menuCut) }
    static var menuCopy: String { string(.menuCopy) }
    static var menuPaste: String { string(.menuPaste) }
    static var menuSelectAll: String { string(.menuSelectAll) }
    static var menuExportMarkdown: String { string(.menuExportMarkdown) }
    static var menuExportPDF: String { string(.menuExportPDF) }
    static var menuFind: String { string(.menuFind) }
    static var menuToggleLatex: String { string(.menuToggleLatex) }
    static var statusTooltip: String { string(.statusTooltip) }

    static func conflictTitle(failed: String) -> String { format(string(.conflictTitle), failed) }
    static func conflictFallbackMessage(purpose: String, fallback: String) -> String {
        format(string(.conflictFallbackMessage), purpose, fallback)
    }
    static func conflictNoFallbackMessage(purpose: String, fallback: String) -> String {
        format(string(.conflictNoFallbackMessage), purpose, fallback)
    }
    static var conflictPurposeToggle: String { string(.conflictPurposeToggle) }
    static var conflictOpenSettings: String { string(.conflictOpenSettings) }
    static var conflictGotIt: String { string(.conflictGotIt) }

    // MARK: - 面板工具列／工作區

    static var toolbarSettingsTooltip: String { string(.toolbarSettingsTooltip) }
    static var toolbarCopyAllTooltip: String { string(.toolbarCopyAllTooltip) }
    static var toolbarClearTooltip: String { string(.toolbarClearTooltip) }
    static var shelfPasteTooltip: String { string(.shelfPasteTooltip) }
    static var shelfClearTooltip: String { string(.shelfClearTooltip) }
    static func alphaTooltip(percent: Int) -> String {
        String(format: string(.alphaTooltip), percent)
    }
    static var flashExportedMD: String { string(.flashExportedMD) }
    static var flashExportingPDF: String { string(.flashExportingPDF) }
    static var flashExportedPDF: String { string(.flashExportedPDF) }
    static var flashPDFExportFailed: String { string(.flashPDFExportFailed) }

    static var clearFindResultsTitle: String { string(.clearFindResultsTitle) }
    static var clearShelfTitle: String { string(.clearShelfTitle) }
    static func clearFilteredMessage(count: Int) -> String {
        String(format: string(.clearFilteredMessage), count)
    }
    static func clearShelfMessage(count: Int) -> String {
        String(format: string(.clearShelfMessage), count)
    }
    static var clearButton: String { string(.clearButton) }
    static var notesMenu: String { string(.notesMenu) }
    static var noteName: String { string(.noteName) }
    static var newNote: String { string(.newNote) }
    static var closeNote: String { string(.closeNote) }
    static var noteHistory: String { string(.noteHistory) }
    static var noHistory: String { string(.noHistory) }
    static var restoreNote: String { string(.restoreNote) }
    static var clearVersions: String { string(.clearVersions) }
    static var collectText: String { string(.collectText) }
    static var captureText: String { string(.captureText) }
    static var captureMissing: String { string(.captureMissing) }
    static var ocrMissing: String { string(.ocrMissing) }
    static var ocrAccess: String { string(.ocrAccess) }
    static var ocrImage: String { string(.ocrImage) }
    static var ocrEngine: String { string(.ocrEngine) }
    static var ocrSettings: String { string(.ocrSettings) }
    static var ocrClipboard: String { string(.ocrClipboard) }
    static var ocrNoClipboard: String { string(.ocrNoClipboard) }
    static var saveError: String { string(.saveError) }
    static var stableTransparency: String { string(.stableTransparency) }
    static var previewVersion: String { string(.previewVersion) }
    static var backToVersions: String { string(.backToVersions) }
    static var versionUnavailable: String { string(.versionUnavailable) }
    static var shelfTip: String { string(.shelfTip) }
    static var cancelButton: String { string(.cancelButton) }

    static var findPlaceholder: String { string(.findPlaceholder) }
    static var findPreviousTip: String { string(.findPreviousTip) }
    static var findNextTip: String { string(.findNextTip) }
    static var findCloseTip: String { string(.findCloseTip) }

    static var shelfHeader: String { string(.shelfHeader) }
    static var shelfEmpty: String { string(.shelfEmpty) }
    static func shelfNoMatches(keyword: String) -> String { format(string(.shelfNoMatches), keyword) }
    static var shelfColumnName: String { string(.shelfColumnName) }
    static var shelfColumnSize: String { string(.shelfColumnSize) }
    static var shelfColumnModified: String { string(.shelfColumnModified) }
    static var contextOpen: String { string(.contextOpen) }
    static var contextRename: String { string(.contextRename) }
    static var contextReveal: String { string(.contextReveal) }
    static var contextTrash: String { string(.contextTrash) }
    static var clipboardPrefix: String { string(.clipboardPrefix) }

    // MARK: - 快捷鍵設定窗

    static var hotKeyWindowTitle: String { string(.hotKeyWindowTitle) }
    static var hotKeyRowToggle: String { string(.hotKeyRowToggle) }
    static var hotKeyRowFind: String { string(.hotKeyRowFind) }
    static var hotKeyRowExportPDF: String { string(.hotKeyRowExportPDF) }
    static var hotKeyRowExportMD: String { string(.hotKeyRowExportMD) }
    static var hotKeyRowToggleLatex: String { string(.hotKeyRowToggleLatex) }
    static func hotKeyTarget(_ key: String) -> String {
        let map: [String: Key] = [
            "toggle": .hotKeyTargetToggle, "find": .hotKeyTargetFind,
            "exportPDF": .hotKeyTargetExportPDF, "exportMD": .hotKeyTargetExportMD,
            "toggleLatex": .hotKeyTargetToggleLatex,
        ]
        return string(map[key] ?? .hotKeyTargetToggle)
    }
    static var hotKeyHint: String { string(.hotKeyHint) }
    static var hotKeyStatusDefault: String { string(.hotKeyStatusDefault) }
    static var hotKeyResetButton: String { string(.hotKeyResetButton) }
    static var hotKeyChange: String { string(.hotKeyChange) }
    static var hotKeyRecordingButton: String { string(.hotKeyRecordingButton) }
    static var hotKeyRecordingPrompt: String { string(.hotKeyRecordingPrompt) }
    static var hotKeyCancelled: String { string(.hotKeyCancelled) }
    static var hotKeyNeedModifier: String { string(.hotKeyNeedModifier) }
    static var hotKeyUnsupportedKey: String { string(.hotKeyUnsupportedKey) }
    static func hotKeyConflict(with name: String) -> String { format(string(.hotKeyConflict), name) }
    static func hotKeyReserved(combo: String) -> String { format(string(.hotKeyReserved), combo) }
    static func hotKeyApplied(combo: String, target: String) -> String {
        format(string(.hotKeyApplied), combo, target)
    }
    static func hotKeyToggleApplied(combo: String) -> String { format(string(.hotKeyToggleApplied), combo) }
    static func hotKeyToggleFailed(requested: String, kept: String) -> String {
        format(string(.hotKeyToggleFailed), requested, kept)
    }
    static func hotKeyResetSuccess(toggle: String, find: String, md: String, pdf: String, latex: String) -> String {
        format(string(.hotKeyResetSuccess), toggle, find, md, pdf, latex)
    }
    static var hotKeyResetFallback: String { string(.hotKeyResetFallback) }

    // MARK: - 自動更新

    static var updaterNotConfiguredTitle: String { string(.updaterNotConfiguredTitle) }
    static var updaterNotConfiguredMessage: String { string(.updaterNotConfiguredMessage) }
    static var updaterCheckFailedTitle: String { string(.updaterCheckFailedTitle) }
    static var updaterParseFailedMessage: String { string(.updaterParseFailedMessage) }
    static var updaterAlreadyLatestTitle: String { string(.updaterAlreadyLatestTitle) }
    static func updaterAlreadyLatestMessage(current: String, remote: String) -> String {
        format(string(.updaterAlreadyLatestMessage), current, remote)
    }
    static func updaterNewVersionTitle(_ version: String) -> String {
        format(string(.updaterNewVersionTitle), version)
    }
    static func updaterCurrentVersion(_ version: String) -> String {
        format(string(.updaterCurrentVersion), version)
    }
    static var updaterReleaseNotes: String { string(.updaterReleaseNotes) }
    static func updaterNoZipTitle(_ version: String) -> String {
        format(string(.updaterNoZipTitle), version)
    }
    static var updaterNoZipMessage: String { string(.updaterNoZipMessage) }
    static var updaterOpenReleasePage: String { string(.updaterOpenReleasePage) }
    static var updaterUpdateNow: String { string(.updaterUpdateNow) }
    static var updaterLater: String { string(.updaterLater) }
    static var updaterSkipVersion: String { string(.updaterSkipVersion) }
    static var updaterCannotUpdateTitle: String { string(.updaterCannotUpdateTitle) }
    static var updaterCannotUpdateMessage: String { string(.updaterCannotUpdateMessage) }
    static func updaterDownloadingTitle(_ version: String) -> String {
        format(string(.updaterDownloadingTitle), version)
    }
    static var updaterDownloadingMessage: String { string(.updaterDownloadingMessage) }
    static var updaterConnecting: String { string(.updaterConnecting) }
    static func updaterProgressKnown(written: String, total: String, percent: Int, speed: String) -> String {
        format(string(.updaterProgressKnown), written, total, String(percent), speed)
    }
    static func updaterProgressUnknown(written: String, speed: String) -> String {
        format(string(.updaterProgressUnknown), written, speed)
    }
    static var updaterStalled: String { string(.updaterStalled) }
    static var updaterTimeout: String { string(.updaterTimeout) }
    static func updaterHTTPError(_ code: Int) -> String { format(string(.updaterHTTPError), String(code)) }
    static var updaterVerifyingMessage: String { string(.updaterVerifyingMessage) }
    static func updaterUnzipFailed(code: Int32) -> String {
        String(format: string(.updaterUnzipFailed), code)
    }
    static var updaterValidationFailed: String { string(.updaterValidationFailed) }
    static var updaterVerifyingTitle: String { string(.updaterVerifyingTitle) }
    static var updaterUpdateFailedTitle: String { string(.updaterUpdateFailedTitle) }
    static var updaterDownloadFailedTitle: String { string(.updaterDownloadFailedTitle) }
    static var ok: String { string(.ok) }

    // MARK: - LaTeX 文案（Swift 端與 JS 端字典保持一致）

    static var latexAbstractTitle: String { string(.latexAbstractTitle) }
    static var latexAlgorithmLabel: String { string(.latexAlgorithmLabel) }
    static var latexTableLabel: String { string(.latexTableLabel) }
    static var latexReferencesTitle: String { string(.latexReferencesTitle) }
    static var latexTocTitle: String { string(.latexTocTitle) }
    static var latexOfflineBadge: String { string(.latexOfflineBadge) }
    static var latexLoadingPlaceholder: String { string(.latexLoadingPlaceholder) }
    static var latexIdlePlaceholder: String { string(.latexIdlePlaceholder) }

    /// Foundation 格式：%1$@ / %2$@ -positioned，避免 Swift 交錯參數。
    private static func format(_ template: String, _ args: String...) -> String {
        var result = template
        for (index, arg) in args.enumerated() {
            result = result.replacingOccurrences(of: "%\(index + 1)$@", with: arg)
        }
        return result.replacingOccurrences(of: "%@", with: args.first ?? "")
    }
}
