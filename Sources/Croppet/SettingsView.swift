import ServiceManagement
import SwiftUI

/// The dropdown under the menu bar icon.
struct SettingsView: View {
    let hotKey: HotKey
    let capture: () -> Void

    @State private var shortcuts = Dictionary(uniqueKeysWithValues: Command.allCases.map { ($0, $0.shortcut) })
    @State private var recording: Command?
    @State private var held: [String] = []
    @State private var monitor: Any?
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var problem: String?
    @AppStorage(GifLibrary.enabledSetting) private var hasGifs = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: capture) {
                Label("Capture Area", systemImage: "viewfinder").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Shortcuts").font(.headline)
                    Spacer()
                    if Command.allCases.contains(where: { shortcuts[$0] != $0.standard }) {
                        Button("Reset all", action: reset).buttonStyle(.link).font(.caption)
                    }
                }
                Text(recording == nil ? "Click one to change it." : "Press the new keys, or Esc to keep the old ones. If nothing happens, macOS is using those keys.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 4)
                ForEach(Command.allCases, id: \.self, content: row)
            }
            if let problem {
                Text(problem).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            HStack {
                Text("Open at login")
                Spacer()
                Toggle("Open at login", isOn: $openAtLogin)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .onChange(of: openAtLogin) { _, on in setOpenAtLogin(on) }
            }
            gifs
            Button("Quit Croppet") { NSApp.terminate(nil) }.buttonStyle(.plain)
        }
        .padding(14)
        .frame(width: 280)
        .onAppear { if !hotKey.isRegistered { problem = Self.taken(Command.capture.shortcut) } }
        .onDisappear(perform: stopRecording)
    }

    // MARK: GIFs

    private var gifs: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("GIFs and stickers")
                Spacer()
                Toggle("GIFs and stickers", isOn: $hasGifs)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            Text("From KLIPY, over the internet. Turn this off to stay offline.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Shortcuts

    private func row(_ command: Command) -> some View {
        let isRecording = recording == command
        let shortcut = shortcuts[command] ?? command.standard
        return Button { isRecording ? stopRecording() : startRecording(command) } label: {
            HStack(spacing: 3) {
                Text(command.name)
                Spacer()
                if isRecording {
                    ForEach(held, id: \.self, content: keycap)
                    Text(held.isEmpty ? "Press keys…" : "…").foregroundStyle(Color.accentColor)
                } else {
                    ForEach(shortcut.keys, id: \.self, content: keycap)
                }
            }
            .frame(height: 28)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowStyle(isOn: isRecording))
        .padding(.horizontal, -8)
        .accessibilityLabel("\(command.name) shortcut, \(isRecording ? "press the new keys" : shortcut.label)")
        .accessibilityHint("Changes the shortcut")
    }

    private func keycap(_ key: String) -> some View {
        Text(key)
            .font(.system(size: 12, weight: .medium))
            .frame(minWidth: 12)
            .padding(.horizontal, 4)
            .frame(height: 20)
            .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.15)))
    }

    private func startRecording(_ command: Command) {
        stopRecording()
        problem = nil
        recording = command
        hotKey.unregister()  // So its own keys can be pressed here.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            if event.type == .flagsChanged {
                held = Shortcut.symbols(event.modifierFlags)
                return event
            }
            if event.keyCode == 53 {
                stopRecording()
            } else {
                problem = Self.assign(event, to: command, hotKey: hotKey)
                if problem == nil {
                    shortcuts[command] = command.shortcut
                    stopRecording()
                }
            }
            return nil
        }
    }

    private func stopRecording() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        recording = nil
        held = []
        problem = hotKey.register(Command.capture.shortcut) ? nil : Self.taken(Command.capture.shortcut)
    }

    /// Saves the pressed keys for the command, or returns why they can't be used.
    static func assign(_ event: NSEvent, to command: Command, hotKey: HotKey) -> String? {
        guard let new = Shortcut(event: event) else { return "Hold ⌘, ⌥ or ⌃ as well, or use a function key." }
        if let other = Command.using(new), other != command { return "\(new.label) is already used for \(other.name)." }
        if command == .capture {
            defer { hotKey.unregister() }
            guard hotKey.register(new) else { return taken(new) }
        }
        command.shortcut = new
        return nil
    }

    private static func taken(_ shortcut: Shortcut) -> String {
        "Another app is using \(shortcut.label). Pick different keys for Capture area."
    }

    private func reset() {
        stopRecording()
        for command in Command.allCases {
            UserDefaults.standard.removeObject(forKey: command.rawValue)
            shortcuts[command] = command.standard
        }
        problem = hotKey.register(Command.capture.shortcut) ? nil : Self.taken(Command.capture.shortcut)
    }

    private func setOpenAtLogin(_ on: Bool) {
        guard on != (SMAppService.mainApp.status == .enabled) else { return }
        do {
            try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        } catch {
            problem = error.localizedDescription
            openAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

/// Highlights a row under the pointer, so it reads as something to click.
private struct RowStyle: ButtonStyle {
    let isOn: Bool
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        configuration.label
            .background(.primary.opacity(isHovered || configuration.isPressed ? 0.07 : 0), in: shape)
            .overlay(shape.strokeBorder(Color.accentColor, lineWidth: isOn ? 1.5 : 0))
            .onHover { isHovered = $0 }
    }
}
