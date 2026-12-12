import Carbon.HIToolbox

/// A system-wide keyboard shortcut that works even when another app is in front.
/// Uses the old Carbon API because it needs no special permissions.
/// Several hotkeys can exist (⌃⌥T checklist, ⌃⌥C courses): each gets its own id.
final class HotKey {
    private var ref: EventHotKeyRef?
    private static var actions: [UInt32: () -> Void] = [:]
    private static var handlerInstalled = false

    init(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        let id = UInt32(HotKey.actions.count + 1)
        HotKey.actions[id] = action

        // 1. Once: tell macOS to call us when any of our hotkeys is pressed, and look up which one.
        if !HotKey.handlerInstalled {
            HotKey.handlerInstalled = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                     eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var pressed = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
                DispatchQueue.main.async { HotKey.actions[pressed.id]?() }
                return noErr
            }, 1, &spec, nil, nil)
        }

        // 2. Register the actual key combination.
        let hotKeyID = EventHotKeyID(signature: OSType(0x5354_4459), id: id)   // "STDY"
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status != noErr {
            NSLog("StudyIsland: hotkey is already used by another app (status \(status))")
        }
    }
}
