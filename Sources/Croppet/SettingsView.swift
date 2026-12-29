import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// The dropdown under the menu bar icon.
struct SettingsView: View {
    let hotKey: HotKey
    @ObservedObject var updates: Updates
    var howToUse: () -> Void = {}
    var update: () -> Void = {}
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
            if let version = updates.newVersion {
                Button { updates.hasFailed ? _ = NSWorkspace.shared.open(Updates.page) : update() } label: {
                    HStack(spacing: 6) {
                        if updates.isInstalling { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.down.circle") }
                        Text(updates.isInstalling ? "Updating to \(version)…" : updates.hasFailed ? "Download \(version)" : "Update to \(version)")
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .disabled(updates.isInstalling)
                .accessibilityHint(updates.hasFailed ? "Opens the download page" : "Installs it and reopens Croppet")
                if updates.hasFailed {
                    Text("Croppet could not update itself. Download the new version and install it like the first time.")
                        .font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Shortcuts").font(.headline)
                    Spacer()
                    if Command.allCases.contains(where: { shortcuts[$0] != $0.standard }) {
                        Button("Reset all", action: reset).buttonStyle(.link).font(.caption)
                    }
                }
                Text(hint)
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 4)
                ForEach(Command.allCases, id: \.self, content: row)
            }
            if let problem {
                Text(problem).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            HStack {
                Text("Open on startup")
                Spacer()
                Toggle("Open on startup", isOn: $openAtLogin)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .onChange(of: openAtLogin) { _, on in setOpenAtLogin(on) }
            }
            gifs
            Button(action: howToUse) {
                Label("How to use Croppet", systemImage: "questionmark.circle").contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack {
                Button("Quit Croppet") { NSApp.terminate(nil) }.buttonStyle(.plain)
                Spacer()
                Text("Made by PURDUEJA").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .frame(width: 280)
        .onAppear { problem = blocked }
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
            Text("From KLIPY, over the internet.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Shortcuts

    private var hint: String {
        recording == nil ? "Click one to change it."
            : "Press the new keys, or Esc for none. Click it again to keep the old ones. If nothing happens, macOS is using those keys."
    }

    private func row(_ command: Command) -> some View {
        let isRecording = recording == command
        let shortcut = shortcuts[command] ?? nil
        return Button { isRecording ? stopRecording() : startRecording(command) } label: {
            HStack(spacing: 3) {
                Text(command.name)
                Spacer()
                if isRecording {
                    ForEach(held, id: \.self, content: keycap)
                    Text(held.isEmpty ? "Press keys…" : "…").foregroundStyle(Color.accentColor)
                } else if let shortcut {
                    ForEach(shortcut.keys, id: \.self, content: keycap)
                } else {
                    Text("Not set").foregroundStyle(.secondary)
                }
            }
            .frame(height: 28)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowStyle(isOn: isRecording))
        .padding(.horizontal, -8)
        .accessibilityLabel("\(command.name) shortcut, \(isRecording ? "press the new keys" : shortcut?.label ?? "not set")")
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
            problem = Self.assign(event, to: command)
            if problem == nil {
                shortcuts[command] = command.shortcut
                stopRecording()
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
        hotKey.register()
        problem = blocked
    }

    /// Saves the pressed keys for the command, or returns why they can't be used. Esc leaves it without any.
    static func assign(_ event: NSEvent, to command: Command) -> String? {
        if Int(event.keyCode) == kVK_Escape {
            command.shortcut = nil
            return nil
        }
        guard let new = Shortcut(event: event) else { return "Hold ⌘, ⌥ or ⌃ as well, or use a function key." }
        if let other = Command.using(new), other != command { return "\(new.label) is already used for \(other.name)." }
        if Command.everywhere.contains(command), !HotKey.isFree(new) { return taken(new, for: command) }
        command.shortcut = new
        return nil
    }

    private static func taken(_ shortcut: Shortcut, for command: Command) -> String {
        "Another app is using \(shortcut.label). Pick different keys for \(command.name)."
    }

    private var blocked: String? {
        hotKey.blocked.flatMap { command in command.shortcut.map { Self.taken($0, for: command) } }
    }

    private func reset() {
        stopRecording()
        for command in Command.allCases {
            UserDefaults.standard.removeObject(forKey: command.rawValue)
            shortcuts[command] = command.standard
        }
        hotKey.register()
        problem = blocked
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
