import AppKit
import Carbon.HIToolbox

struct KeyCombo: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let label: String

    /// Nil unless the keys include Command, Control or Option, so normal typing can't be captured.
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags
        guard !flags.isDisjoint(with: [.command, .control, .option]),
              let key = Self.names[Int(event.keyCode)] ?? event.charactersIgnoringModifiers?.uppercased(), !key.isEmpty else { return nil }
        let used = Self.symbols.filter { flags.contains($0.flag) }
        keyCode = UInt32(event.keyCode)
        modifiers = used.reduce(0) { $0 | UInt32($1.carbon) }
        label = used.map(\.symbol).joined() + key
    }

    private static let symbols: [(flag: NSEvent.ModifierFlags, carbon: Int, symbol: String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
    ]
    private static let names = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_Escape: "⎋",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]
}

/// Shortcuts that work in every app. Carbon's API is still the only one that needs no Accessibility permission.
enum HotKeys {
    private static var registered: [EventHotKeyRef] = []
    private static var actions: [UInt32: () -> Void] = [:]
    private static var installed = false

    /// Returns the shortcuts macOS refused, usually because another app owns them.
    static func register(_ keys: [(KeyCombo?, () -> Void)]) -> [KeyCombo] {
        install()
        registered.forEach { UnregisterEventHotKey($0) }
        registered = []
        actions = [:]
        var refused: [KeyCombo] = []
        for (index, (combo, action)) in keys.enumerated() {
            guard let combo else { continue }
            let id = EventHotKeyID(signature: 0x4E555253, id: UInt32(index)) // "NURS"
            var reference: EventHotKeyRef?
            let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, id, GetApplicationEventTarget(), 0, &reference)
            guard status == noErr, let reference else {
                refused.append(combo)
                continue
            }
            registered.append(reference)
            actions[id.id] = action
        }
        return refused
    }

    private static func install() {
        guard !installed else { return }
        installed = true
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            HotKeys.actions[id.id]?()
            return noErr
        }, 1, &pressed, nil, nil)
    }
}
