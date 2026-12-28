import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

internal enum HTTPClient {
    static func startGet(
        url: URL, timeoutMilliseconds: Int, task: TaskValue,
        sourceURL: URL?
    ) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = Double(timeoutMilliseconds) / 1000
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration)
        let dataTask = session.dataTask(with: url) { data, response, error in
            defer { session.finishTasksAndInvalidate() }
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
            _ = task.completeExternally(.record(RecordValue([
                .string("status"): .number(Double(response.statusCode)),
                .string("headers"): .record(responseHeaders),
                .string("body"): .string(body),
                .string("finalURL"): .string(
                    response.url?.absoluteString ?? url.absoluteString
                ),
            ])))
        }
        task.onCancel { dataTask.cancel() }
        dataTask.resume()
    }
}
