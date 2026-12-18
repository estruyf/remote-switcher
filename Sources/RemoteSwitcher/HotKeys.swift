import Carbon.HIToolbox

/// Global ⌃⌥1 … ⌃⌥9 shortcuts, plus ⌃⌥0 for showing all remotes, ⌃⌥Space for the
/// switcher, ⌃⌥B for showing or hiding the bar and ⌃⌥F for focus mode. Carbon hot keys need no permission and fire even
/// while Screen Sharing has the keyboard.
final class HotKeys {
    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private let onPress: (Int) -> Void

    static let modifierSymbol = "⌃⌥"
    /// The id ⌃⌥0 reports; 0 … 8 are ⌃⌥1 … ⌃⌥9.
    static let showAllID = 9
    /// The id ⌃⌥Space reports: the switcher.
    static let switcherID = 10
    /// The id ⌃⌥B reports: show or hide the bar.
    static let barID = 11
    /// The id ⌃⌥F reports: focus mode.
    static let focusID = 12
    private static let keyCodes = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                                   kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0, kVK_Space, kVK_ANSI_B, kVK_ANSI_F]

    init(onPress: @escaping (Int) -> Void) {
        self.onPress = onPress
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, refcon in
            guard let event, let refcon else { return noErr }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let me = Unmanaged<HotKeys>.fromOpaque(refcon).takeUnretainedValue()
            DispatchQueue.main.async { me.onPress(Int(id.id)) }
            return noErr
        }, 1, &spec, refcon, &handler)

        for (index, keyCode) in Self.keyCodes.enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x5253_5754), id: UInt32(index)) // "RSWT"
            RegisterEventHotKey(UInt32(keyCode), UInt32(controlKey | optionKey), id,
                                GetApplicationEventTarget(), 0, &ref)
            if let ref { refs.append(ref) }
        }
    }

    deinit {
        refs.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }
}
