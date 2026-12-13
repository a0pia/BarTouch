import Carbon.HIToolbox

/// İzin gerektirmeyen genel kısayollar (Carbon `RegisterEventHotKey`).
/// ⌃⌥V: pano sekmesi, ⌃⌥N: paneli aç/kapat. ⌥⌘V gibi sistem kısayollarıyla çakışmayan birleşimler seçildi.
@MainActor
final class GlobalHotKeys {
    enum Action: UInt32 { case clipboard = 1, toggle = 2 }

    static let shared = GlobalHotKeys()
    var onAction: ((Action) -> Void)?
    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?

    func register() {
        guard refs.isEmpty else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            if let action = Action(rawValue: id.id) {
                DispatchQueue.main.async { MainActor.assumeIsolated { GlobalHotKeys.shared.onAction?(action) } }
            }
            return noErr
        }, 1, &spec, nil, &handler)
        for (action, key) in [(Action.clipboard, kVK_ANSI_V), (.toggle, kVK_ANSI_N)] {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey),
                                EventHotKeyID(signature: OSType(0x4254_4348), id: action.rawValue),
                                GetApplicationEventTarget(), 0, &ref)
            if let ref { refs.append(ref) }
        }
    }

    func unregister() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
    }
}
