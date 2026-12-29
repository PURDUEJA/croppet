import AppKit
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers

@main
enum Main {
    static func main() {
        let delegate = AppDelegate()
        NSApplication.shared.delegate = delegate
        NSApp.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { NSApp.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var dropdown: DropdownPanel?
    private var howToUse: HowToUseWindow?
    private let state = ToolState()
    private let updates = Updates()
    private var hotKey: HotKey!
    private var panels: [OverlayPanel] = []
    private var isCapturing = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        CopiedGif.clear()
        UserDefaults.standard.removeObject(forKey: "gifs.key")  // Test versions kept a KLIPY key here.
        hotKey = HotKey { [weak self] command in MainActor.assumeIsolated { self?.capture(command) } }
        hotKey.register()  // The dropdown says so if this failed.

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "Croppet")
        statusItem.button?.target = self
        statusItem.button?.action = #selector(toggleDropdown)
        statusItem.button?.sendAction(on: .leftMouseDown)

        // The frozen pictures no longer match once screens are added, removed or resized.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.closeOverlay() } }

        if CommandLine.arguments.contains(Updates.updated) { finishUpdate() }
    }

    @objc private func toggleDropdown() {
        // Clicking the icon while the dropdown is open has already closed it by the time we get here.
        if let dropdown, dropdown.isVisible || dropdown.closedAt.timeIntervalSinceNow > -0.3 { return dropdown.close() }
        openDropdown(at: NSEvent.mouseLocation)
    }

    /// Opening the app again shows the dropdown, in case macOS or a crowded menu bar hides the icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if let screen = NSScreen.main?.frame, panels.isEmpty {
            dropdown?.close()
            openDropdown(at: CGPoint(x: screen.maxX - 1, y: screen.maxY - 1))
        }
        return false
    }

    private func openDropdown(at click: CGPoint) {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(click, $0.frame, false) }) ?? .main else { return }
        let dropdown = DropdownPanel(content: SettingsView(
            hotKey: hotKey, updates: updates, howToUse: { [weak self] in self?.openHowToUse() },
            update: { [weak self] in self?.update() }, capture: { [weak self] in self?.capture(.capture) }))
        self.dropdown = dropdown
        Task { await updates.check() }
        dropdown.open(at: click, screen: screen.frame, menuBarBottom: min(
            screen.visibleFrame.maxY, screen.frame.maxY - NSStatusBar.system.thickness))
    }

    private func update() {
        Task { await updates.install(unlessBusy: { isCapturing || !panels.isEmpty }) }
    }

    /// Says that the update worked, and deals with the permission now rather than at the next screenshot.
    private func finishUpdate() {
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, let screen = NSScreen.main {
            CopiedNote.show("Updated to \(version)", on: screen)
        }
        if !CGPreflightScreenCaptureAccess() { askForPermission() }
    }

    /// Made afresh each time, because it names the current shortcuts.
    private func openHowToUse() {
        dropdown?.close()
        howToUse?.close()
        let window = HowToUseWindow()
        howToUse = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: Capture

    /// The command says what happens to the picture: marked up, or copied at once.
    private func capture(_ command: Command) {
        guard !isCapturing, panels.isEmpty else { return }
        dropdown?.close()
        guard CGPreflightScreenCaptureAccess() else { return askForPermission() }
        isCapturing = true
        Task {
            defer { isCapturing = false }
            do {
                if command == .copyScreen {
                    try await copyScreen()
                } else {
                    show(try await Self.pictures(of: NSScreen.screens), copyingAtOnce: command == .copyArea)
                }
            } catch let error as SCStreamError where error.code == .userDeclined {
                askForPermission()
            } catch {
                NSApp.activate()
                NSAlert(error: error).runModal()
            }
        }
    }

    /// Copies the whole of the screen the pointer is on.
    private func copyScreen() async throws {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? .main,
              let image = try await Self.pictures(of: [screen]).first?.1 else { return NSSound.beep() }
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = screen.frame.size
        if Canvas.copy(rep) { CopiedNote.show(on: screen) } else { NSSound.beep() }
    }

    private static func pictures(of screens: [NSScreen]) async throws -> [(NSScreen, CGImage)] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let ourselves = content.applications.filter { $0.processID == getpid() }
        var result: [(NSScreen, CGImage)] = []
        for screen in screens {
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            guard let display = content.displays.first(where: { $0.displayID == id }) else { continue }
            let filter = SCContentFilter(display: display, excludingApplications: ourselves, exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.width = Int(screen.frame.width * screen.backingScaleFactor)
            config.height = Int(screen.frame.height * screen.backingScaleFactor)
            config.showsCursor = false
            config.captureResolution = .best
            result.append((screen, try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)))
        }
        return result
    }

    private func show(_ pictures: [(NSScreen, CGImage)], copyingAtOnce: Bool) {
        state.tool = nil
        panels = pictures.map { OverlayPanel(frame: $0.frame, image: $1, state: state) }
        for (panel, screen) in zip(panels, pictures.map(\.0)) {
            let canvas = panel.canvas
            canvas.copiesAtOnce = copyingAtOnce
            canvas.onClose = { [weak self] in self?.closeOverlay() }
            canvas.onCopy = { CopiedNote.show(on: screen) }
            canvas.onSave = { [weak self] in self?.save($0) }
            canvas.mayStartSelection = { [weak self] in
                let others = self?.panels.map(\.canvas).filter { $0 !== canvas } ?? []
                guard others.allSatisfy({ $0.annotations.isEmpty && $0.editor == nil }) else { return false }
                others.forEach { $0.select(nil) }
                return true
            }
            panel.orderFrontRegardless()
        }
        (panels.first { $0.frame.contains(NSEvent.mouseLocation) } ?? panels.first)?.makeKey()
        NSCursor.crosshair.set()
    }

    private func closeOverlay() {
        panels.forEach {
            $0.canvas.stop()
            $0.close()
        }
        panels = []
        NSCursor.arrow.set()
    }

    private func save(_ output: Output) {
        let key = panels.first(where: \.isKeyWindow)
        panels.forEach { $0.orderOut(nil) }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let dialog = NSSavePanel()
        dialog.allowedContentTypes = [output.type]
        dialog.nameFieldStringValue = "Screenshot \(format.string(from: .now)).\(output.type.preferredFilenameExtension ?? "png")"
        NSApp.activate()
        if dialog.runModal() == .OK, let url = dialog.url {
            do {
                try output.data.write(to: url)
                return closeOverlay()
            } catch {
                NSAlert(error: error).runModal()
            }
        }
        // Cancelled or failed: go back to the markup rather than lose it.
        panels.forEach { $0.orderFrontRegardless() }
        key?.makeKey()
    }

    private func askForPermission() {
        // macOS shows its own prompt once for each signature; after that we have to point the way.
        if Permission.needsFreshStart(for: Permission.signature) {
            Permission.forget()
            CGRequestScreenCaptureAccess()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Croppet needs Screen Recording permission"
        alert.informativeText = "Turn on Croppet under Privacy & Security → Screen & System Audio Recording, then quit and reopen it."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            // Asking again puts Croppet back in the list if its permission was reset.
            CGRequestScreenCaptureAccess()
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
    }
}
