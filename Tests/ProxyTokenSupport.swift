import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Ce que ProxyToken.swift prend au reste de l'app (Constants.swift,
// Logger.swift), en plus simple : tools/test-proxy-token.sh.
let kAPIURL = "https://main.workers.example"
let kAPIFallbackURLs = ["https://backup.workers.example"]

enum APIConfig {
    static var custom: String?
}

#if canImport(FoundationNetworking)
// Foundation pour Linux suit les redirections sans demander au délégué d'une
// tâche `data(for:delegate:)` : lecture par une séance à délégué, qui le lui
// demande. Sur macOS, c'est la vraie méthode, comme dans l'app.
extension URLSession {
    func tracedData(for request: URLRequest, delegate: URLSessionTaskDelegate? = nil) async throws -> (Data, URLResponse) {
        let delegate = delegate ?? ProxyToken.redirectGuard(for: request.url)
        return try await withCheckedThrowingContinuation { done in
            let session = URLSession(configuration: .default, delegate: Reader(asking: delegate, done), delegateQueue: nil)
            session.dataTask(with: request).resume()
            session.finishTasksAndInvalidate()
        }
    }
}

private final class Reader: NSObject, URLSessionDataDelegate {
    private let asked: URLSessionTaskDelegate?
    private let done: CheckedContinuation<(Data, URLResponse), Error>
    private var body = Data()

    init(asking delegate: URLSessionTaskDelegate?, _ done: CheckedContinuation<(Data, URLResponse), Error>) {
        asked = delegate
        self.done = done
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let asked else { return completionHandler(request) }
        asked.urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: request, completionHandler: completionHandler)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { body.append(data) }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let response = task.response, error == nil { done.resume(returning: (body, response)) }
        else { done.resume(throwing: error ?? URLError(.badServerResponse)) }
    }
}
#else
extension URLSession {
    func tracedData(for request: URLRequest, delegate: URLSessionTaskDelegate? = nil) async throws -> (Data, URLResponse) {
        try await data(for: request, delegate: delegate ?? ProxyToken.redirectGuard(for: request.url))
    }
}
#endif
