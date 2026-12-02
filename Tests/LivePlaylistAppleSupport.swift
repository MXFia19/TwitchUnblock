// Minimal app dependencies for typechecking the shared playback services against
// the real Apple frameworks in CI, without building UI or contacting Twitch.
import Foundation

typealias QualityLinks = [String: String]
struct PlaylistTestLogger {
    func info(_ category: String, _ message: String, _ detail: String? = nil) {}
    func trace(_ category: String, _ message: @autoclosure () -> String, _ detail: @autoclosure () -> String? = nil) {}
    func step(_ category: String, _ message: String, _ detail: String? = nil) {}
    func mark(_ what: StaticString) {}
}
let logger = PlaylistTestLogger()

// Constants.swift: live source name for /stats (used by AdBreakMonitor since 44f20e5).
func statsLiveSource(_ id: String) -> String { id }

// Logger.swift: network calls written to the detailed log.
extension URLSession {
    func tracedData(for request: URLRequest) async throws -> (Data, URLResponse) { try await data(for: request) }
    func tracedData(from url: URL) async throws -> (Data, URLResponse) { try await data(from: url) }
}
