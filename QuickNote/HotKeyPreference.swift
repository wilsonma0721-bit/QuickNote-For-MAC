//
//  HotKeyPreference.swift
//  QuickNote
//
//  快捷鍵組合的持久化（UserDefaults）與人類可讀顯示（如 ⌥Space）。
//

import AppKit
import Carbon.HIToolbox

struct HotKeyCombo: Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    /// 預設：Cmd+N（按快捷鍵顯示懸浮面板，再按隱藏）
    static let defaultCombo = HotKeyCombo(keyCode: UInt32(kVK_ANSI_N),
                                          carbonModifiers: UInt32(cmdKey))

    /// V2 儲存前綴：預設鍵改為 Cmd+N，不沿用舊版 ⌥Space 的存檔
    static let togglePrefix = "QuickNote.hotKeyV2"

    /// 查找（面板內快捷鍵，非全局註冊）：預設 ⌘F
    static let findPrefix = "QuickNote.hotKeyFind"
    static let defaultFindCombo = HotKeyCombo(keyCode: UInt32(kVK_ANSI_F),
                                              carbonModifiers: UInt32(cmdKey))

    /// 匯出 PDF（面板內快捷鍵，非全局註冊）：預設 ⌘⇧E
    static let exportPDFPrefix = "QuickNote.hotKeyExportPDF"
    static let defaultExportPDFCombo = HotKeyCombo(keyCode: UInt32(kVK_ANSI_E),
                                                   carbonModifiers: UInt32(cmdKey | shiftKey))

    /// 匯出 Markdown（面板內快捷鍵，非全局註冊）：預設 ⌘↩
    static let exportMDPrefix = "QuickNote.hotKeyExportMD"
    static let defaultExportMDCombo = HotKeyCombo(keyCode: UInt32(kVK_Return),
                                                  carbonModifiers: UInt32(cmdKey))

    /// LaTeX 公式切換（面板內快捷鍵，非全局註冊）：預設 ⌘⇧L
    static let toggleLatexPrefix = "QuickNote.hotKeyToggleLatex"
    static let defaultToggleLatexCombo = HotKeyCombo(keyCode: UInt32(kVK_ANSI_L),
                                                     carbonModifiers: UInt32(cmdKey | shiftKey))

    static func loadFind() -> HotKeyCombo {
        load(prefix: findPrefix, default: .defaultFindCombo)
    }

    static func loadExportPDF() -> HotKeyCombo {
        load(prefix: exportPDFPrefix, default: .defaultExportPDFCombo)
    }

    static func loadToggleLatex() -> HotKeyCombo {
        load(prefix: toggleLatexPrefix, default: .defaultToggleLatexCombo)
    }

    static func loadExportMD() -> HotKeyCombo {
        load(prefix: exportMDPrefix, default: .defaultExportMDCombo)
    }

    /// Carbon 修飾鍵 → AppKit NSMenuItem 修飾遮罩（多組選單項共用換算來源）
    var cocoaModifiers: NSEvent.ModifierFlags {
        var mask: NSEvent.ModifierFlags = []
        if carbonModifiers & UInt32(cmdKey) != 0 { mask.insert(.command) }
        if carbonModifiers & UInt32(optionKey) != 0 { mask.insert(.option) }
        if carbonModifiers & UInt32(controlKey) != 0 { mask.insert(.control) }
        if carbonModifiers & UInt32(shiftKey) != 0 { mask.insert(.shift) }
        return mask
    }

    static func load(prefix: String = HotKeyCombo.togglePrefix,
                     default fallback: HotKeyCombo = .defaultCombo) -> HotKeyCombo {
        let d = UserDefaults.standard
        guard let code = d.object(forKey: prefix + "Code") as? Int,
              let mods = d.object(forKey: prefix + "Modifiers") as? Int,
              let uCode = UInt32(exactly: code), let uMods = UInt32(exactly: mods) else {
            return fallback
        }
        return HotKeyCombo(keyCode: uCode, carbonModifiers: uMods)
    }

    func save(prefix: String = HotKeyCombo.togglePrefix) {
        UserDefaults.standard.set(Int(keyCode), forKey: prefix + "Code")
        UserDefaults.standard.set(Int(carbonModifiers), forKey: prefix + "Modifiers")
    }

    /// 例如 ⌃⌥⇧⌘Space（順序遵循 macOS 慣例）
    var displayString: String {
        var s = ""
        if carbonModifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + Self.keyName(keyCode)
    }

    /// NSEvent 修飾鍵 → Carbon 修飾鍵
    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.option)  { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.shift)   { m |= UInt32(shiftKey) }
        return m
    }

    static func keyName(_ code: UInt32) -> String {
        keyNames[Int(code)] ?? "Key\(code)"
    }

    /// 主選單 key equivalent 字元（唯一映射來源；空字串 = 此鍵不可用作選單快捷鍵）
    var menuKeyEquivalent: String {
        let letters: [Int: String] = [
            kVK_ANSI_A: "a", kVK_ANSI_B: "b", kVK_ANSI_C: "c", kVK_ANSI_D: "d",
            kVK_ANSI_E: "e", kVK_ANSI_F: "f", kVK_ANSI_G: "g", kVK_ANSI_H: "h",
            kVK_ANSI_I: "i", kVK_ANSI_J: "j", kVK_ANSI_K: "k", kVK_ANSI_L: "l",
            kVK_ANSI_M: "m", kVK_ANSI_N: "n", kVK_ANSI_O: "o", kVK_ANSI_P: "p",
            kVK_ANSI_Q: "q", kVK_ANSI_R: "r", kVK_ANSI_S: "s", kVK_ANSI_T: "t",
            kVK_ANSI_U: "u", kVK_ANSI_V: "v", kVK_ANSI_W: "w", kVK_ANSI_X: "x",
            kVK_ANSI_Y: "y", kVK_ANSI_Z: "z",
            kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
            kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
            kVK_ANSI_8: "8", kVK_ANSI_9: "9",
            kVK_Space: " ", kVK_Return: "\r", kVK_Tab: "\t",
            kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=",
            kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
            kVK_ANSI_Backslash: "\\", kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'",
            kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/",
            kVK_ANSI_Grave: "`",
            kVK_LeftArrow: "\u{F702}", kVK_RightArrow: "\u{F703}",
            kVK_UpArrow: "\u{F700}", kVK_DownArrow: "\u{F701}",
            kVK_Home: "\u{F729}", kVK_End: "\u{F72B}",
            kVK_PageUp: "\u{F72C}", kVK_PageDown: "\u{F72D}",
            kVK_Delete: "\u{8}", kVK_ForwardDelete: "\u{F728}",
        ]
        if let s = letters[Int(keyCode)] { return s }
        // F1–F12 鍵碼不連續（kVK_F1=0x7A > kVK_F12=0x6F），顯式映射，嚴禁區間運算
        let fKeyScalars: [Int: Int] = [
            kVK_F1: NSF1FunctionKey,  kVK_F2: NSF2FunctionKey,  kVK_F3: NSF3FunctionKey,
            kVK_F4: NSF4FunctionKey,  kVK_F5: NSF5FunctionKey,  kVK_F6: NSF6FunctionKey,
            kVK_F7: NSF7FunctionKey,  kVK_F8: NSF8FunctionKey,  kVK_F9: NSF9FunctionKey,
            kVK_F10: NSF10FunctionKey, kVK_F11: NSF11FunctionKey, kVK_F12: NSF12FunctionKey,
        ]
        if let code = fKeyScalars[Int(keyCode)], let scalar = Unicode.Scalar(code) {
            return String(Character(scalar))
        }
        return ""
    }

    /// 是否為 F1–F12（允許不帶 ⌘⌥⌃ 錄製）
    var isFunctionKey: Bool {
        [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6,
         kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12].contains(Int(keyCode))
    }

    private static let keyNames: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
        kVK_Escape: "⎋", kVK_ForwardDelete: "⌦",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
        kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
        kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
        kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
        kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
        kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
        kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=",
        kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
        kVK_ANSI_Backslash: "\\", kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'",
        kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/",
        kVK_ANSI_Grave: "`",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4",
        kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]
}

extension HotKeyCombo {
    static let collectPrefix = "QuickNote.hotKeyCollect"
    static let ocrPrefix = "QuickNote.hotKeyOCR"
    static var collect: HotKeyCombo { load(prefix: collectPrefix, default: defaultCollect) }
    static var ocr: HotKeyCombo { load(prefix: ocrPrefix, default: defaultOCR) }
    static let defaultCollect = HotKeyCombo(keyCode: UInt32(kVK_ANSI_C),
                                     carbonModifiers: UInt32(cmdKey | controlKey | optionKey))
    static let defaultOCR = HotKeyCombo(keyCode: UInt32(kVK_ANSI_O),
                                 carbonModifiers: UInt32(cmdKey | controlKey | optionKey))
}
