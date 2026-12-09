//
//  HotKeyManager.swift
//  QuickNote
//
//  Carbon RegisterEventHotKey 全局快捷鍵封裝（零第三方依賴）。
//  不需「輔助使用」權限；修飾鍵 + 非文字鍵（如 Option+Space）也不會觸發
//  「輸入監控」提示。
//

import AppKit
import Carbon.HIToolbox

final class HotKeyManager {

    var onPressed: (() -> Void)?

    private let keyCode: UInt32
    private let modifiers: UInt32
    private var hotKeyRef: EventHotKeyRef?

    /// Carbon 要求 four-char-code 簽名與唯一 id
    fileprivate static let signature: OSType = {
        let chars = Array("QNOT".utf8)
        return OSType(chars[0]) << 24 | OSType(chars[1]) << 16
             | OSType(chars[2]) << 8 | OSType(chars[3])
    }()
    /// 每組快捷鍵的唯一 id（自動遞增）
    private let hotKeyID: UInt32
    private static var nextID: UInt32 = 0

    /// 弱引用註冊表：不強持有實例，未顯式 unregister 也能正常釋放
    private struct WeakBox { weak var manager: HotKeyManager? }
    private static var registry: [UInt32: WeakBox] = [:]

    /// 進程級單一事件處理器：只安裝一次，不隨實例反覆安裝/卸載
    private static var sharedHandler: EventHandlerRef?

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        Self.nextID += 1
        self.hotKeyID = Self.nextID
    }

    deinit { unregister() }

    @discardableResult
    func register() -> Bool {
        // 進程級 handler 只安裝一次（Hot Key 事件派發給本 App 的 handler）
        if Self.sharedHandler == nil {
            var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                          eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(),
                                             hotKeyEventHandler,
                                             1, &eventType, nil, &Self.sharedHandler)
            guard status == noErr else {
                NSLog("QuickNote: InstallEventHandler 失敗（\(status)）")
                return false
            }
        }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: self.hotKeyID)
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID,
                                         GetApplicationEventTarget(), 0, &hotKeyRef)
        guard status == noErr else {
            NSLog("QuickNote: RegisterEventHotKey 失敗（\(status)），快捷鍵可能已被其他 App 佔用")
            return false   // handler 為進程級共享，註冊失敗不需移除
        }
        Self.registry[self.hotKeyID] = WeakBox(manager: self)
        return true
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        Self.registry.removeValue(forKey: hotKeyID)
    }

    fileprivate static func handlePressed(id: UInt32) {
        registry[id]?.manager?.onPressed?()
    }
}

/// C 函式指標 callback：不可捕獲 context，經 registry 派發回實例
private func hotKeyEventHandler(nextHandler: EventHandlerCallRef?,
                                event: EventRef?,
                                userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(event,
                                   EventParamName(kEventParamDirectObject),
                                   EventParamType(typeEventHotKeyID),
                                   nil,
                                   MemoryLayout<EventHotKeyID>.size,
                                   nil,
                                   &hotKeyID)
    guard status == noErr else { return status }
    guard hotKeyID.signature == HotKeyManager.signature else {
        return OSStatus(eventNotHandledErr)   // 非本 App 簽名：不誤觸發
    }
    DispatchQueue.main.async {
        HotKeyManager.handlePressed(id: hotKeyID.id)
    }
    return noErr
}
