import Carbon
import Foundation

/// Register a single chord. No input monitoring or keyboard event tap.
final class InboxShortcut {
  private var hotKey: EventHotKeyRef?
  private var handler: EventHandlerRef?
  static let pressed = Notification.Name("CheersShortcutPressed")

  init() {
    var type = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, _ in
        var id = EventHotKeyID()
        guard
          GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
          id.signature == 0x4348_5253
        else { return OSStatus(eventNotHandledErr) }
        NotificationCenter.default.post(name: InboxShortcut.pressed, object: nil)
        return noErr
      }, 1, &type, nil, &handler)
  }
  func apply(_ choice: String) -> Bool {
    if let hotKey {
      UnregisterEventHotKey(hotKey)
      self.hotKey = nil
    }
    guard choice != "Off" else { return true }
    let keys = choice == "⌃⌥I" ? controlKey | optionKey : shiftKey | cmdKey
    return handler != nil
      && RegisterEventHotKey(
        UInt32(kVK_ANSI_I), UInt32(keys),
        EventHotKeyID(signature: 0x4348_5253, id: 1), GetApplicationEventTarget(), 0, &hotKey)
        == noErr
  }
  deinit {
    if let hotKey { UnregisterEventHotKey(hotKey) }
    if let handler { RemoveEventHandler(handler) }
  }
}
