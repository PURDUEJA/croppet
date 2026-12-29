import Foundation
import Security

/// macOS ties Screen Recording to the exact build. After an update the old permission still looks switched on in
/// System Settings but no longer works, so each new build clears it and asks again.
enum Permission {
    static let setting = "askedForScreenRecordingBy"

    /// What macOS knows this build by.
    static var build: String {
        var code: SecCode?, file: SecStaticCode?, info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              SecCodeCopySigningInformation(file, [], &info) == errSecSuccess,
              let hash = (info as? [CFString: Any])?[kSecCodeInfoUnique] as? Data else { return "unsigned" }
        return hash.map { String(format: "%02x", $0) }.joined()
    }

    /// True once for each build, so that saying no is not undone every time.
    static func needsFreshStart(for build: String, in settings: UserDefaults = .standard) -> Bool {
        guard settings.string(forKey: setting) != build else { return false }
        settings.set(build, forKey: setting)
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
