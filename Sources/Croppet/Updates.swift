import Foundation

/// Finds out whether a newer version has been published. It downloads nothing: the user does that from the release page.
@MainActor
final class Updates: NSObject, ObservableObject, URLSessionTaskDelegate {
    /// GitHub sends this address on to the newest published version, so where it points says which one that is.
    nonisolated static let page = URL(string: "https://github.com/PURDUEJA/croppet/releases/latest")!

    @Published var newVersion: String?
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
