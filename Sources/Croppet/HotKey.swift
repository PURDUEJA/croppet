import AppKit
import Carbon.HIToolbox

/// Everything the user can put on a shortcut. Raw values are the settings keys.
enum Command: String, CaseIterable {
    case capture = "shortcut", copyArea = "shortcut.copyArea", copyScreen = "shortcut.copyScreen"
    case copy = "shortcut.copy", save = "shortcut.save", undo = "shortcut.undo", selectAll = "shortcut.selectAll"

    var name: String {
        switch self {
        case .capture: "Capture area"
        case .copyArea: "Copy area instantly"
        case .copyScreen: "Copy screen instantly"
        case .copy: "Copy"
        case .save: "Save"
        case .undo: "Undo"
        case .selectAll: "Select whole screen"
        }
    }

    /// These work in every app. The rest work only while an area is being selected or marked up.
    static let everywhere: [Command] = [.capture, .copyArea, .copyScreen]

    /// Nil for the ones that have no keys until the user picks some.
    var standard: Shortcut? {
        switch self {
        case .copyArea, .copyScreen: nil
        case .capture: Shortcut(keyCode: UInt32(kVK_ANSI_9), modifiers: UInt32(cmdKey | shiftKey), label: "⇧⌘9")
        case .copy: Shortcut(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(cmdKey), label: "⌘C")
        case .save: Shortcut(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(cmdKey), label: "⌘S")
        case .undo: Shortcut(keyCode: UInt32(kVK_ANSI_Z), modifiers: UInt32(cmdKey), label: "⌘Z")
        case .selectAll: Shortcut(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(cmdKey), label: "⌘A")
        }
    }

    /// The name with its keys, for a tooltip.
    var tip: String { shortcut.map { "\(name) (\($0.label))" } ?? name }

    /// Nil when it has no keys. That is stored as empty data, so that the standard keys do not come back.
    var shortcut: Shortcut? {
        get {
            guard let saved = UserDefaults.standard.data(forKey: rawValue) else { return standard }
            return saved.isEmpty ? nil : (try? JSONDecoder().decode(Shortcut.self, from: saved)) ?? standard
        }
        nonmutating set {
            UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: rawValue)
        }
    }

    /// The command already using these keys. Labels are compared because key codes move between keyboard layouts.
    static func using(_ shortcut: Shortcut) -> Command? {
        allCases.first { $0.shortcut?.label == shortcut.label }
    }
}

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var label: String

    init(keyCode: UInt32, modifiers: UInt32, label: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.label = label
    }

    /// Nil when the key would get in the way of typing: only function keys work without ⌘, ⌥ or ⌃.
    init?(event: NSEvent) {
        let code = Int(event.keyCode)
        let flags = event.modifierFlags
        guard Self.functionKeys[code] != nil || !flags.isDisjoint(with: [.command, .option, .control]) else { return nil }
        guard let key = Self.functionKeys[code] ?? Self.namedKeys[code]?.label
            ?? event.characters(byApplyingModifiers: [])?.uppercased(), !key.isEmpty else { return nil }

        let held = Self.modifierKeys.filter { flags.contains($0.flag) }
        self.init(keyCode: UInt32(code), modifiers: UInt32(held.reduce(0) { $0 | $1.carbon }),
                  label: Self.symbols(flags).joined() + key)
    }

    /// One entry per key, in the order macOS shows them.
    var keys: [String] {
        let symbols = Self.modifierKeys.filter { Int(modifiers) & $0.carbon != 0 }.map(\.symbol)
        return symbols + [String(label.dropFirst(symbols.count))]
    }

    /// The keys in words, for people who do not know the symbols.
    var spoken: String {
        let names = ["⌃": "Control", "⌥": "Option", "⇧": "Shift", "⌘": "Command"]
        return keys.map { names[$0] ?? $0 }.joined(separator: " + ")
    }

    static func symbols(_ flags: NSEvent.ModifierFlags) -> [String] {
        modifierKeys.filter { flags.contains($0.flag) }.map(\.symbol)
    }

    /// Shows the shortcut beside a menu item.
    func apply(to item: NSMenuItem) {
        let key = keys.last ?? "", code = Int(keyCode)
        if Self.functionKeys[code] != nil, let number = Int(key.dropFirst()) {
            item.keyEquivalent = String(UnicodeScalar(NSF1FunctionKey + number - 1)!)
        } else {
            item.keyEquivalent = Self.namedKeys[code].map { String(UnicodeScalar($0.menu)!) } ?? key.lowercased()
        }
        item.keyEquivalentModifierMask = Self.modifierKeys.reduce(into: []) {
            if Int(modifiers) & $1.carbon != 0 { $0.insert($1.flag) }
        }
    }

    private static let modifierKeys: [(flag: NSEvent.ModifierFlags, carbon: Int, symbol: String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
    ]

    private static let functionKeys = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]
    private static let namedKeys: [Int: (label: String, menu: Int)] = [
        kVK_Space: ("Space", 0x20), kVK_Return: ("↩", NSCarriageReturnCharacter), kVK_Tab: ("⇥", NSTabCharacter),
        kVK_Delete: ("⌫", NSBackspaceCharacter), kVK_ForwardDelete: ("⌦", NSDeleteFunctionKey),
        kVK_LeftArrow: ("←", NSLeftArrowFunctionKey), kVK_RightArrow: ("→", NSRightArrowFunctionKey),
        kVK_UpArrow: ("↑", NSUpArrowFunctionKey), kVK_DownArrow: ("↓", NSDownArrowFunctionKey),
        kVK_Home: ("↖", NSHomeFunctionKey), kVK_End: ("↘", NSEndFunctionKey),
        kVK_PageUp: ("⇞", NSPageUpFunctionKey), kVK_PageDown: ("⇟", NSPageDownFunctionKey),
    ]
}

/// The system-wide hotkeys. Carbon's API is old but needs no Accessibility permission.
final class HotKey {
    private var refs: [EventHotKeyRef] = []
    private let action: (Command) -> Void
    /// A command that another app keeps from working by using its keys.
    private(set) var blocked: Command?

    init(action: @escaping (Command) -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard Command.everywhere.indices.contains(Int(id.id)) else { return OSStatus(eventNotHandledErr) }
            Unmanaged<HotKey>.fromOpaque(me!).takeUnretainedValue().action(Command.everywhere[Int(id.id)])
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    /// Turns on every system-wide command that has keys.
    func register() {
        unregister()
        for (index, command) in Command.everywhere.enumerated() {
            guard let shortcut = command.shortcut else { continue }
            if let ref = Self.claim(shortcut, UInt32(index)) { refs.append(ref) } else { blocked = blocked ?? command }
        }
    }

    func unregister() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        blocked = nil
    }

    /// Whether no other app is using these keys. Ask while Croppet's own are off.
    static func isFree(_ shortcut: Shortcut) -> Bool {
        guard let ref = claim(shortcut, UInt32(Command.everywhere.count)) else { return false }
        UnregisterEventHotKey(ref)
        return true
    }

    private static func claim(_ shortcut: Shortcut, _ id: UInt32) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        let result = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, EventHotKeyID(signature: 0x4352_5054, id: id),
                                         GetApplicationEventTarget(), 0, &ref)
        return result == noErr ? ref : nil
    }
}
