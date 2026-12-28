import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

internal enum HTTPClient {
    static func request(
        url: String, method: String = "GET", headers: [String: String] = [:],
        body: String = "", timeoutMilliseconds: Int = 30_000
    ) -> HTTPRequestValue {
        HTTPRequestValue(
            url: url, method: method, headers: headers,
            body: body, timeoutMilliseconds: timeoutMilliseconds
        )
    }

    static func send(_ request: HTTPRequestValue, task: TaskValue, sourceURL: URL?) {
        guard let url = URL(string: request.url) else {
            _ = task.failExternally(LanguageError(
                code: .argumentError, line: 1, column: 1,
                message: "Request URL is invalid", sourceURL: sourceURL
            ))
            return
        }
        start(
            request, url: url, task: task, sourceURL: sourceURL
        )
    }

    private static func start(
        _ request: HTTPRequestValue, url: URL, task: TaskValue, sourceURL: URL?
    ) {
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method
        urlRequest.allHTTPHeaderFields = request.headers
        if !request.body.isEmpty {
            urlRequest.httpBody = Data(request.body.utf8)
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest =
            Double(request.timeoutMilliseconds) / 1000
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration)
        let dataTask = session.dataTask(with: urlRequest) {
            data, response, error in
            defer { session.finishTasksAndInvalidate() }
            completeTask(
                task, data: data, response: response, error: error,
                sourceURL: sourceURL, fallbackURL: url
            )
        }
        task.onCancel { dataTask.cancel() }
        dataTask.resume()
    }

    static func startGet(
        url: URL, timeoutMilliseconds: Int, task: TaskValue,
        sourceURL: URL?
    ) {
        send(
            request(url: url.absoluteString, timeoutMilliseconds: timeoutMilliseconds),
            task: task, sourceURL: sourceURL
        )
    }

    private static func completeTask(
        _ task: TaskValue, data: Data?, response: URLResponse?, error: Error?,
        sourceURL: URL?, fallbackURL: URL
    ) {
            if let error {
                let timedOut = (error as NSError).code == NSURLErrorTimedOut
                _ = task.failExternally(LanguageError(
                    code: timedOut ? .timeout : .invalidContext,
                    line: 1, column: 1,
                    message: error.localizedDescription,
                    sourceURL: sourceURL
                ))
                return
            }
            guard let response = response as? HTTPURLResponse else {
                _ = task.failExternally(LanguageError(
                    code: .invalidContext, line: 1, column: 1,
                    message: "HTTP request did not return an HTTP response",
                    sourceURL: sourceURL
                ))
                return
            }
            guard let data, let body = String(data: data, encoding: .utf8) else {
                _ = task.failExternally(LanguageError(
                    code: .typeError, line: 1, column: 1,
                    message: "HTTP response body is not valid UTF-8",
                    sourceURL: sourceURL
                ))
                return
            }
            let responseHeaders = RecordValue(
                fields: Dictionary(uniqueKeysWithValues: response.allHeaderFields.compactMap {
                    let name = String(describing: $0.key).lowercased()
                    guard name != "content-length", name != "connection" else { return nil }
                    return (
                        Value.string(name),
                        Value.string(String(describing: $0.value))
                    )
                }),
                entries: response.allHeaderFields.compactMap {
                    let name = String(describing: $0.key).lowercased()
                    guard name != "content-length", name != "connection" else { return nil }
                    return (
                        Value.string(name),
                        Value.string(String(describing: $0.value))
                    )
                }
            )
            let responseFields: [(key: Value, value: Value)] = [
                (.string("status"), .number(Double(response.statusCode))),
                (.string("headers"), .record(responseHeaders)),
                (.string("body"), .string(body)),
                (.string("finalURL"), .string(
                    response.url?.absoluteString ?? fallbackURL.absoluteString
                )),
            ]
            _ = task.completeExternally(.record(RecordValue(
                fields: Dictionary(uniqueKeysWithValues: responseFields),
                entries: responseFields
            )))
    }
}

public struct HTTPRequestValue: Hashable, Sendable {
    public let url: String
    public let method: String
    public let headers: [String: String]
    public let body: String
    public let timeoutMilliseconds: Int
}
