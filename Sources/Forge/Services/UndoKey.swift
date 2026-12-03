import AppKit
import Carbon.HIToolbox

/// ⌘Z, taken from the Finder while a card that can be put back is up.
///
/// A rename in the Finder is where a conversion is asked for, and the Finder
/// is where the hands still are when the card comes up. A key registered this
/// way needs no permission, and it is taken whole: for as long as Forge holds
/// it the Finder does not hear it. So it is held only while there is a card
/// to put back, only while the Finder is in front, and let go at once.
@MainActor
final class UndoKey {
  var pressed: @MainActor () -> Void = {}
  private var key: EventHotKeyRef?
  private var handler: EventHandlerRef?

  var isHeld: Bool { key != nil }

  /// Nothing is left pointing at what is no longer there.
  deinit {
    if let key { UnregisterEventHotKey(key) }
    if let handler { RemoveEventHandler(handler) }
  }

  private nonisolated static let finder = "com.apple.finder"
  /// "FrgZ", so that the system can tell whose it is.
  private nonisolated static let signature: OSType = 0x4672_675A

  /// Anywhere but the Finder ⌘Z is somebody's typing, and is never taken.
  nonisolated static func isWanted(cardUp: Bool, front: String?) -> Bool { cardUp && front == finder }

  func hold(_ isWanted: Bool) {
    guard isWanted != isHeld else { return }
    if isWanted { take() } else { letGo() }
  }

  private func take() {
    if handler == nil {
      var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
        guard let context else { return noErr }
        let key = Unmanaged<UndoKey>.fromOpaque(context).takeUnretainedValue()
        // Let go since it was pressed: the press was the Finder's after all.
        Task { @MainActor in if key.isHeld { key.pressed() } }
        return noErr
      }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    // Where z is on this keyboard, or where it is on most.
    let code = Self.keyCode(typing: "z") ?? UInt32(kVK_ANSI_Z)
    let status = RegisterEventHotKey(code, UInt32(cmdKey), EventHotKeyID(signature: Self.signature, id: 1), GetApplicationEventTarget(), 0, &key)
    guard status != noErr else { return }
    // Somebody else has the key. The button on the card is still there, and
    // so is ⌘Z in Forge's own window.
    NSLog("Forge: ⌘Z could not be taken from the Finder (%d)", status)
    letGo()
  }

  private func letGo() {
    if let key { UnregisterEventHotKey(key) }
    key = nil
    // Nothing is left listening for a key that is not held.
    if let handler { RemoveEventHandler(handler) }
    handler = nil
  }

  /// The key that types this on the keyboard in use: z is not in the same
  /// place on a French keyboard as on an Italian one.
  static func keyCode(typing character: String) -> UInt32? {
    guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
          let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
    let layout = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
    return layout.withUnsafeBytes { bytes -> UInt32? in
      guard let keys = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
      for code in UInt16(0)..<128 {
        var dead: UInt32 = 0, length = 0
        var typed = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(
          keys, code, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit),
          &dead, typed.count, &length, &typed
        )
        if status == noErr, String(utf16CodeUnits: typed, count: length) == character { return UInt32(code) }
      }
      return nil
    }
  }
}
