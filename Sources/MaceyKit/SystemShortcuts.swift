import Carbon.HIToolbox
import Foundation

/// Reads the keyboard shortcuts macOS itself holds.
@MainActor
public protocol SystemShortcutReading: AnyObject {
    /// macOS's enabled symbolic hotkeys.
    func enabledShortcuts() -> Set<WindowHotKeyBinding>
}

/// Reads `CopySymbolicHotKeys`. Never changes a system setting.
@MainActor
public final class SystemShortcutReader: SystemShortcutReading {
    /// Keys whose entries carry the function-key modifier bit without it being pressed.
    private nonisolated static let functionKeys: Set<Int> = [
        kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow,
        kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete, kVK_Help,
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    public init() {}

    public func enabledShortcuts() -> Set<WindowHotKeyBinding> {
        var copied: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&copied) == noErr,
              let entries = copied?.takeRetainedValue() as? [[String: Any]]
        else { return [] }
        var shortcuts: Set<WindowHotKeyBinding> = []
        for entry in entries {
            guard entry[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                  let keyCode = entry[kHISymbolicHotKeyCode as String] as? Int,
                  let modifiers = entry[kHISymbolicHotKeyModifiers as String] as? Int,
                  let binding = Self.binding(keyCode: keyCode, modifiers: modifiers)
            else { continue }
            shortcuts.insert(binding)
        }
        return shortcuts
    }

    /// The binding of one raw entry. nil without a key, and for a Globe shortcut on an ordinary key,
    /// which is a different combination from the plain one.
    public nonisolated static func binding(keyCode: Int, modifiers: Int) -> WindowHotKeyBinding? {
        let four = cmdKey | shiftKey | optionKey | controlKey
        guard let code = UInt32(exactly: keyCode) else { return nil }
        guard modifiers & ~four == 0 || functionKeys.contains(keyCode) else { return nil }
        return WindowHotKeyBinding(keyCode: code, modifiers: UInt32(modifiers & four))
    }
}
