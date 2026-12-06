import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// ⌘Z, taken from the Finder while a card that can be put back is up.
///
/// A rename in the Finder is where a conversion is asked for, and the Finder
/// is where the hands still are when the card comes up. A key registered this
/// way needs no permission, and it is taken whole: for as long as Forge holds
/// it the Finder does not hear it. So it is held only while there is a card
/// to put back, only while the Finder is in front, and let go at once. While
/// a name is being typed in the Finder the key is the name's: that is known
/// where Accessibility is allowed, and there it is never taken.
@MainActor
final class UndoKey {
  var pressed: @MainActor () -> Void = {}
  /// The Finder began or stopped typing a name: whether to hold the key is
  /// to be asked again.
  var changed: @MainActor () -> Void = {} {
    didSet { focus.changed = changed }
  }
  private var key: EventHotKeyRef?
  private var handler: EventHandlerRef?
  private let focus = FinderFocus()

  var isHeld: Bool { key != nil }

  /// Nothing is left pointing at what is no longer there.
  deinit {
    if let key { UnregisterEventHotKey(key) }
    if let handler { RemoveEventHandler(handler) }
  }

  nonisolated static let finder = "com.apple.finder"
  /// "FrgZ", so that the system can tell whose it is.
  private nonisolated static let signature: OSType = 0x4672_675A

  /// Anywhere but the Finder ⌘Z is somebody's typing, and is never taken;
  /// in the Finder too while a name is being typed there.
  nonisolated static func isWanted(cardUp: Bool, front: String?, isEditingName: Bool = false) -> Bool {
    cardUp && front == finder && !isEditingName
  }

  /// Held where it is wanted: the Finder's typing is watched only while the
  /// key could be.
  func follow(cardUp: Bool, front: String?) {
    let couldBe = Self.isWanted(cardUp: cardUp, front: front)
    focus.watch(couldBe)
    hold(couldBe && !focus.isEditingName)
  }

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
        Task { @MainActor in
          guard key.isHeld else { return }
          // Typing a name, and the change of focus not yet heard: the press
          // is the name's.
          key.focus.isEditingName ? key.giveBack() : key.pressed()
        }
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

  /// The press goes to the Finder, where it was meant: the key is let go and
  /// pressed again for it.
  private func giveBack() {
    letGo()
    let code = CGKeyCode(Self.keyCode(typing: "z") ?? UInt32(kVK_ANSI_Z))
    for isDown in [true, false] {
      let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown)
      event?.flags = .maskCommand
      event?.post(tap: .cghidEventTap)
    }
    // Asked again only once the Finder has had its press: taken back sooner,
    // and the question about its typing slow to answer, the key would catch
    // its own press.
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.giveBackDelay) { [weak self] in self?.changed() }
  }

  private nonisolated static let giveBackDelay: TimeInterval = 0.3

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

/// What has the keyboard in the Finder. Asked of Accessibility, and only where
/// it is allowed: without it nothing is known, and nothing is assumed.
@MainActor
final class FinderFocus {
  var changed: @MainActor () -> Void = {}
  private var observer: AXObserver?
  private var pid: pid_t = 0
  /// An answer from a Finder that is busy is not waited for.
  private static let patience: Float = 0.25

  /// Nothing is left calling back into what is no longer there.
  deinit {
    if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode) }
  }

  /// Whether a name, or anything else, is being typed in the Finder.
  var isEditingName: Bool {
    guard AXIsProcessTrusted(), let finder = Self.finder else { return false }
    let app = AXUIElementCreateApplication(finder.processIdentifier)
    AXUIElementSetMessagingTimeout(app, Self.patience)
    var focused: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
          let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
    var role: CFTypeRef?
    // swiftlint:disable:next force_cast
    guard AXUIElementCopyAttributeValue(focused as! AXUIElement, kAXRoleAttribute as CFString, &role) == .success else { return false }
    return Self.isTyping(role: role as? String)
  }

  /// A name being edited is a text field; a comment, a text area.
  nonisolated static func isTyping(role: String?) -> Bool {
    guard let role else { return false }
    return [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role)
  }

  /// Told when what has the keyboard in the Finder changes, for as long as
  /// it matters.
  func watch(_ isWanted: Bool) {
    guard isWanted, AXIsProcessTrusted(), let finder = Self.finder else { return stop() }
    guard observer == nil || pid != finder.processIdentifier else { return }
    stop()
    var made: AXObserver?
    let heard: AXObserverCallback = { _, _, _, context in
      guard let context else { return }
      let focus = Unmanaged<FinderFocus>.fromOpaque(context).takeUnretainedValue()
      Task { @MainActor in focus.changed() }
    }
    guard AXObserverCreate(finder.processIdentifier, heard, &made) == .success, let made else { return }
    let app = AXUIElementCreateApplication(finder.processIdentifier)
    guard AXObserverAddNotification(made, app, kAXFocusedUIElementChangedNotification as CFString, Unmanaged.passUnretained(self).toOpaque()) == .success
    else { return }
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .defaultMode)
    observer = made
    pid = finder.processIdentifier
  }

  private func stop() {
    if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode) }
    observer = nil
    pid = 0
  }

  private static var finder: NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: UndoKey.finder).first
  }
}
