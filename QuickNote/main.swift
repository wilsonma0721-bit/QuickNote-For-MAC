//
//  main.swift
//  QuickNote
//
//  App 進入點：採純 AppKit 生命週期（不使用 SwiftUI App / Scene），
//  以便完全掌控 NSPanel、Carbon 全局快捷鍵與 Menu Bar 常駐。
//  注意：本檔必須命名為 main.swift，才能使用頂層啟動程式碼。
//

import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate

// Info.plist 的 LSUIElement = true 已隱藏 Dock 圖示；
// 這裡再明確設定為 accessory，確保以「無 Dock、可啟用」的附屬 App 模式執行。
app.setActivationPolicy(.accessory)
app.run()
