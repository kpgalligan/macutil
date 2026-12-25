import Carbon.HIToolbox
import Foundation

/// Reads what the active keyboard layout types.
@MainActor
public enum KeyboardLayout {
    /// The unmodified character a key types; nil when the layout can't be read or the key types nothing.
    public static func character(for keyCode: UInt32) -> String? {
        character(for: keyCode, modifiers: 0)
    }

    static func commandCharacter(for keyCode: UInt32) -> String? {
        character(for: keyCode, modifiers: UInt32(cmdKey) >> 8)
    }

    private static func character(for keyCode: UInt32, modifiers: UInt32) -> String? {
        guard let code = UInt16(exactly: keyCode),
              let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { buffer -> String? in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeys: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(
                layout,
                code,
                UInt16(kUCKeyActionDisplay),
                modifiers,
                UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &deadKeys,
                characters.count,
                &length,
                &characters
            )
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: characters, count: length)
        }
    }
}
