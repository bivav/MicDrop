import Carbon.HIToolbox

/// Where a letter is on the keyboard in use. The A of an American keyboard is the Q of a French one, and ⌘Q quits.
enum KeyLayout {
    /// The key that gives this letter together with ⌘, or nil when there is none.
    @MainActor static func key(for letter: Character) -> CGKeyCode? {
        // The second is what macOS itself uses for shortcuts when the first has no English letters
        for source in [TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource()] {
            if let source = source?.takeRetainedValue(), let layout = layout(of: source), let key = key(for: letter, in: layout) { return key }
        }
        return nil
    }

    static func layout(of source: TISInputSource) -> Data? {
        TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData).map { Unmanaged<CFData>.fromOpaque($0).takeUnretainedValue() as Data }
    }

    static func key(for letter: Character, in layout: Data) -> CGKeyCode? {
        (0..<128).first { Self.letter(on: $0, in: layout) == String(letter) }
    }

    /// Some layouts give other letters while ⌘ is held, such as "Dvorak - QWERTY ⌘" and Hindi.
    static func letter(on key: CGKeyCode, in layout: Data) -> String {
        layout.withUnsafeBytes { bytes in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return "" }
            var dead: UInt32 = 0, count = 0, letters = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, key, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8), UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, letters.count, &count, &letters)
            return status == noErr ? String(utf16CodeUnits: letters, count: count) : ""
        }
    }
}
