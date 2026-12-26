import ServiceManagement
import SwiftUI

/// The dropdown under the menu bar icon.
struct SettingsView: View {
    let hotKey: HotKey
    let capture: () -> Void

    @State private var shortcut = Shortcut.saved
    @State private var monitor: Any?
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: capture) {
                Label("Capture Area", systemImage: "viewfinder").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            HStack {
                Text("Shortcut")
                Spacer()
                Button(monitor == nil ? shortcut.label : "Press keys…") {
                    monitor == nil ? startRecording() : stopRecording()
                }
                .accessibilityLabel("Change shortcut, currently \(shortcut.label)")
            }
            HStack {
                Text("Open at login")
                Spacer()
                Toggle("Open at login", isOn: $openAtLogin)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .onChange(of: openAtLogin) { _, on in setOpenAtLogin(on) }
            }

            if let problem {
                Text(problem).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            Button("Quit Marquee") { NSApp.terminate(nil) }.buttonStyle(.plain)
        }
        .padding(14)
        .frame(width: 240)
        .onAppear { if !hotKey.isRegistered { problem = taken } }
        .onDisappear(perform: stopRecording)
    }

    private var taken: String { "\(shortcut.label) isn't available. Pick another shortcut." }

    private func startRecording() {
        problem = nil
        hotKey.unregister()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stopRecording()
            } else if let new = Shortcut(event: event) {
                shortcut = new
                Shortcut.saved = new
                stopRecording()
            } else {
                problem = "Add ⌘, ⌥ or ⌃, or use a function key."
            }
            return nil
        }
    }

    private func stopRecording() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        problem = hotKey.register(shortcut) ? nil : taken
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
