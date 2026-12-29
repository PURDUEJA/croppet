import AppKit
import Security

/// Finds out whether a newer version has been published, and installs it when the user asks for it.
@MainActor
final class Updates: NSObject, ObservableObject, URLSessionTaskDelegate {
    /// GitHub sends this address on to the newest published version, so where it points says which one that is.
    nonisolated static let page = URL(string: "https://github.com/PURDUEJA/croppet/releases/latest")!

    /// Every release is signed with Croppet's own certificate, and this is its fingerprint. Nothing else may replace the app.
    nonisolated static let signature = #"identifier "io.github.purdueja.croppet" and certificate leaf = H"210E812E59C75D6A9304B42DDDA71548B87AFF36""#

    /// How the app is started after an update.
    nonisolated static let updated = "--updated"

    @Published var newVersion: String?
    @Published private(set) var isInstalling = false
    /// Croppet could not replace itself, so the user has to do it from the download page.
    @Published private(set) var hasFailed = false
    private var checkedAt = Date.distantPast

    /// Called when the dropdown opens. Asks at most once an hour, and keeps quiet if there is no answer.
    func check(current: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) async {
        guard let current, checkedAt.timeIntervalSinceNow < -3600 else { return }
        let before = checkedAt
        checkedAt = .now
        var request = URLRequest(url: Self.page, timeoutInterval: 15)
        request.httpMethod = "HEAD"
        request.setValue("Croppet", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let reply = try? await session.data(for: request, delegate: self).1 as? HTTPURLResponse,
              let address = reply.value(forHTTPHeaderField: "Location") else { return checkedAt = before }
        newVersion = Self.newer(address, than: current)
        hasFailed = false
    }

    /// Downloads the new version, puts it in this one's place and starts it. Waits while the user is busy, so no screenshot is lost.
    func install(unlessBusy isBusy: () -> Bool) async {
        guard let version = newVersion, !isInstalling else { return }
        isInstalling = true
        defer { isInstalling = false }
        do {
            let app = Bundle.main.bundleURL
            let new = try await Self.fetch(version, for: app)
            defer { try? FileManager.default.removeItem(at: new.deletingLastPathComponent()) }
            while isBusy() { try await Task.sleep(for: .seconds(0.5)) }
            _ = try FileManager.default.replaceItemAt(app, withItemAt: new)
            try Self.reopen(app)
            NSApp.terminate(nil)
        } catch {
            hasFailed = true
        }
    }

    /// Downloads a version and checks it. The copy is on the same disk as the app it will replace, in a folder of its own.
    nonisolated static func fetch(_ version: String, for app: URL) async throws -> URL {
        let files = FileManager.default
        let address = URL(string: "https://github.com/PURDUEJA/croppet/releases/download/v\(version)/Croppet-\(version)-Installer.dmg")!
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (download, reply) = try await session.download(from: address, delegate: OnlyGitHub())
        defer { try? files.removeItem(at: download) }
        guard (reply as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }

        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        do {
            let disk = files.temporaryDirectory.appending(path: "Croppet-\(UUID().uuidString)")
            try files.createDirectory(at: disk, withIntermediateDirectories: true)
            defer { try? files.removeItem(at: disk) }
            try run("/usr/bin/hdiutil", "attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", disk.path, download.path)
            defer { try? run("/usr/bin/hdiutil", "detach", "-force", disk.path) }
            let new = folder.appending(path: "Croppet.app")
            try files.copyItem(at: disk.appending(path: "Croppet.app"), to: new)
            guard isCroppet(version, at: new) else { throw CocoaError(.fileReadCorruptFile) }
            return new
        } catch {
            try? files.removeItem(at: folder)
            throw error
        }
    }

    /// Whether this is an undamaged and properly signed copy of that version, which this Mac can run.
    nonisolated static func isCroppet(_ version: String, at app: URL, signed signature: String = signature) -> Bool {
        // Read from the file, because Bundle remembers what used to be at an address.
        guard let data = try? Data(contentsOf: app.appending(path: "Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == "io.github.purdueja.croppet",
              info["CFBundleShortVersionString"] as? String == version,
              let oldest = info["LSMinimumSystemVersion"] as? String else { return false }
        let system = ProcessInfo.processInfo.operatingSystemVersion
        guard oldest.compare("\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)", options: .numeric) != .orderedDescending else { return false }
        var code: SecStaticCode?, rule: SecRequirement?
        let everything = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(signature as CFString, [], &rule) == errSecSuccess, let rule else { return false }
        return SecStaticCodeCheckValidity(code, everything, rule) == errSecSuccess
    }

    /// Starts the app again once this copy has quit.
    nonisolated private static func reopen(_ app: URL) throws {
        let wait = Process()
        wait.executableURL = URL(filePath: "/bin/sh")
        wait.arguments = ["-c", "while kill -0 $1 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open -n \"$2\" --args \(updated)",
                          "sh", String(getpid()), app.path]
        try wait.run()
    }

    nonisolated private static func run(_ tool: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.executableLoad) }
    }

    /// The version a release address is for, if it is newer than this one.
    nonisolated static func newer(_ address: String, than current: String) -> String? {
        let release = #/https://github\.com/PURDUEJA/croppet/releases/tag/v(\d{1,5}\.\d{1,5}\.\d{1,5})/#
        guard let version = address.wholeMatch(of: release).map({ String($0.1) }),
              version.compare(current, options: .numeric) == .orderedDescending else { return nil }
        return version
    }

    /// The address is all that is needed, so it is not followed.
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                                newRequest request: URLRequest) async -> URLRequest? { nil }
}

/// GitHub passes downloads on to its own file servers. Nowhere else will do.
private final class OnlyGitHub: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        request.url?.scheme == "https" && request.url?.host()?.hasSuffix(".githubusercontent.com") == true ? request : nil
    }
}
