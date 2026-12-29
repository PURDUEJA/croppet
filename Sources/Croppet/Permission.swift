import Foundation
import Security

/// macOS ties Screen Recording to the app's signature. Releases all have the same one, so the permission lasts. If the
/// signature changes, as it did after version 1.3.0 and does with every build made from source, the old permission still
/// looks switched on in System Settings but no longer works. So the app clears it and asks again.
enum Permission {
    static let setting = "askedForScreenRecordingBy"

    /// What macOS knows this app by: its certificate, or the exact build if it has none.
    static var signature: String {
        var code: SecCode?, file: SecStaticCode?, rule: SecRequirement?, text: CFString?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              SecCodeCopyDesignatedRequirement(file, [], &rule) == errSecSuccess, let rule,
              SecRequirementCopyString(rule, [], &text) == errSecSuccess, let text else { return "unsigned" }
        return text as String
    }

    /// True once for each signature, so that saying no is not undone every time.
    static func needsFreshStart(for signature: String, in settings: UserDefaults = .standard) -> Bool {
        guard settings.string(forKey: setting) != signature else { return false }
        settings.set(signature, forKey: setting)
        settings.removeObject(forKey: "askedForScreenRecording")  // Version 1.0 kept this instead.
        return true
    }

    /// Clears Croppet's own Screen Recording permission, and no other app's.
    static func forget() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let reset = Process()
        reset.executableURL = URL(filePath: "/usr/bin/tccutil")
        reset.arguments = ["reset", "ScreenCapture", id]
        reset.standardOutput = FileHandle.nullDevice
        reset.standardError = FileHandle.nullDevice
        guard (try? reset.run()) != nil else { return }
        reset.waitUntilExit()
    }
}
