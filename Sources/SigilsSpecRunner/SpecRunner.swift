import Foundation
import Sigils
import Yams
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

#if canImport(Glibc)
private let loopbackSocketStreamType = Int32(SOCK_STREAM.rawValue)
#else
private let loopbackSocketStreamType = SOCK_STREAM
#endif

private struct LoopbackRoute {
    let path: String
    let status: Int
    let reason: String
    let body: String
    let headers: [String: String]
    let delayMilliseconds: Int
    let expectedMethod: String?
    let expectedBody: String?
}

private func reasonPhrase(for status: Int) -> String {
    switch status {
    case 200: "OK"
    case 302: "Found"
    case 404: "Not Found"
    default: "Response"
    }
}

private final class LoopbackHTTPServer: @unchecked Sendable {
    private let routes: [LoopbackRoute]
    private var socketFD: Int32 = -1
    private var thread: Thread?
    private var stopped = false
    private(set) var port = 8765

    init(routes: [LoopbackRoute]) {
        self.routes = routes
    }

    func start() throws {
        socketFD = socket(AF_INET, loopbackSocketStreamType, 0)
        guard socketFD >= 0 else { throw POSIXError(.EIO) }
        var enabled: Int32 = 1
        setsockopt(socketFD, SOL_SOCKET, SO_REUSEADDR, &enabled, socklen_t(MemoryLayout.size(ofValue: enabled)))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(8765).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(socketFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(socketFD, 8) == 0 else { throw POSIXError(.EIO) }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(socketFD, $0, &length)
            }
        }
        port = Int(UInt16(bigEndian: address.sin_port))
        thread = Thread { [weak self] in self?.serve() }
        thread?.start()
    }

    func stop() {
        stopped = true
        if port > 0 {
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = UInt16(port).bigEndian
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            let wake = socket(AF_INET, loopbackSocketStreamType, 0)
            _ = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    connect(wake, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            close(wake)
        }
        if socketFD >= 0 { close(socketFD) }
        socketFD = -1
    }

    private func serve() {
        while !stopped {
            let client = accept(socketFD, nil, nil)
            guard client >= 0 else { continue }
            handle(client)
            close(client)
        }
    }

    private func handle(_ client: Int32) {
        var buffer = [UInt8](repeating: 0, count: 4096)
        var bytes: [UInt8] = []
        var expectedLength: Int?
        repeat {
            let count = read(client, &buffer, buffer.count)
            guard count > 0 else { return }
            bytes.append(contentsOf: buffer[..<count])
            let text = String(decoding: bytes, as: UTF8.self)
            if expectedLength == nil, let headerEnd = text.range(of: "\r\n\r\n") {
                let headers = text[..<headerEnd.lowerBound]
                let length = headers.split(separator: "\r\n").compactMap { line -> Int? in
                    let parts = line.split(separator: ":", maxSplits: 1)
                    guard parts.count == 2,
                          parts[0].trimmingCharacters(in: .whitespaces)
                            .lowercased() == "content-length" else { return nil }
                    return Int(parts[1].trimmingCharacters(in: .whitespaces))
                }.first ?? 0
                expectedLength = text[..<headerEnd.upperBound].utf8.count + length
            }
        } while bytes.count < (expectedLength ?? Int.max)
        let request = String(decoding: bytes, as: UTF8.self)
        let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
        let response: String
        guard let route = routes.first(where: { $0.path == path }) else {
            response = http(500, reason: "Error", body: "unconfigured route")
            _ = response.withCString { write(client, $0, strlen($0)) }
            return
        }
        let method = request.split(separator: " ").first.map(String.init)
        let requestBody = request.components(separatedBy: "\r\n\r\n").dropFirst()
            .joined(separator: "\r\n\r\n")
        guard route.expectedMethod == nil || route.expectedMethod == method,
              route.expectedBody == nil || route.expectedBody == requestBody else {
            response = http(500, reason: "Fixture Mismatch", body: "fixture mismatch")
            _ = response.withCString { write(client, $0, strlen($0)) }
            return
        }
        if route.delayMilliseconds > 0 {
            Thread.sleep(forTimeInterval: Double(route.delayMilliseconds) / 1000)
        }
        response = http(
            route.status, reason: route.reason, body: route.body,
            headers: route.headers.mapValues {
                $0.replacingOccurrences(of: "{{port}}", with: String(port))
            }
        )
        _ = response.withCString { write(client, $0, strlen($0)) }
    }


    private func http(
        _ status: Int, reason: String, body: String,
        headers: [String: String] = ["Content-Type": "text/plain"]
    ) -> String {
        var fields = headers
        fields["Content-Length"] = String(body.utf8.count)
        fields["Connection"] = "close"
        let head = fields.map { "\($0.key): \($0.value)" }.sorted()
            .joined(separator: "\r\n")
        return "HTTP/1.1 \(status) \(reason)\r\n\(head)\r\n\r\n\(body)"
    }

}

public struct SpecReport: Sendable {
    public var passed = 0
    public var failed = 0
    public var lowPassed = 0
    public var lowFailed = 0
    public var results: [String] = []
    public var cases: [SpecCaseResult] = []
}

public struct SpecCaseResult: Sendable, Equatable, Identifiable {
    public enum Status: Sendable, Equatable {
        case passed
        case failed
    }

    public var id: String { "\(file):\(document)" }
    public let file: String
    public let document: Int
    public let name: String
    public let lowConfidence: Bool
    public let status: Status
    public let detail: String?
    public let comparisons: [SpecComparison]
}

public struct SpecComparison: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let expected: String
    public let received: String
}

public struct SpecError: Error, LocalizedError, CustomStringConvertible {
    public let description: String

    public var errorDescription: String? { description }
}

public enum SpecRunner {
    public static func run(paths: [String]) throws -> SpecReport {
        let files = try discover(paths: paths)
        guard !files.isEmpty else { throw SpecError(description: "No YAML spec files found") }
        var report = SpecReport()
        for file in files {
            do {
                let yaml = try String(contentsOfFile: file, encoding: .utf8)
                let fileReport = try evaluate(
                    yaml: yaml,
                    label: file,
                    projectRoot: URL(fileURLWithPath: file).deletingLastPathComponent()
                )
                report.passed += fileReport.passed
                report.failed += fileReport.failed
                report.lowPassed += fileReport.lowPassed
                report.lowFailed += fileReport.lowFailed
                report.results += fileReport.results
                report.cases += fileReport.cases
            } catch {
                report.failed += 1
                let detail = String(describing: error)
                report.results.append("FAIL \(file): \(detail)")
                report.cases.append(SpecCaseResult(
                    file: file, document: 0, name: URL(fileURLWithPath: file).lastPathComponent,
                    lowConfidence: false, status: .failed, detail: detail
                    , comparisons: []
                ))
            }
        }
        return report
    }

    public static func evaluate(
        yaml: String, label: String = "<yaml>", projectRoot: URL? = nil
    ) throws -> SpecReport {
        var documents = try Yams.compose_all(yaml: yaml)
        var report = SpecReport()
        var index = 0
        var cases = 0
        while let node = documents.next() {
            index += 1
            // A trailing YAML document separator creates an empty document.
            if node.tag == Tag(.null), node.scalar?.string.isEmpty == true { continue }
            cases += 1
            var location = "\(label):document \(index)"
            do {
                let spec = try decode(node)
                location += " (\(spec.name))"
                let lowConfidence = spec.confidence == .low
                if lowConfidence { location += " [low confidence; non-blocking]" }
                var interpreter = Interpreter()
                let consolePrelude = interpreter.executeInteractive("&:console")
                if let error = consolePrelude.error {
                    throw SpecError(
                        description: "\(location): console prelude failed: \(error.description)"
                    )
                }
                var fixtureRoot: URL?
                defer {
                    if let root = fixtureRoot { try? FileManager.default.removeItem(at: root) }
                }
                let root = FileManager.default.temporaryDirectory
                    .appendingPathComponent("sigils-spec-\(UUID().uuidString)", isDirectory: true)
                fixtureRoot = root
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                if spec.project || spec.invoke != nil {
                    guard let projectRoot else {
                        throw SpecError(
                            description: "\(location): project invocation requires a spec file path"
                        )
                    }
                    try copyProjectFiles(from: projectRoot, to: root)
                }
                for (path, source) in spec.files {
                    let file = root.appendingPathComponent(path)
                    try FileManager.default.createDirectory(
                        at: file.deletingLastPathComponent(), withIntermediateDirectories: true
                    )
                    try source.write(to: file, atomically: true, encoding: .utf8)
                }
                interpreter.importRoot = root
                interpreter.standardInput = spec.stdin
                interpreter.processArguments = spec.argv
                interpreter.processEnvironment = spec.environment
                let deadline = Date().addingTimeInterval(spec.timeout)
                var timedOut = false
                interpreter.standardInputCancellation = {
                    timedOut = Date() >= deadline
                    return timedOut
                }
                let source: String
                if let invoke = spec.invoke {
                    let entrypoint = root.appendingPathComponent(invoke)
                    guard FileManager.default.fileExists(atPath: entrypoint.path),
                          isContained(entrypoint, in: root) else {
                        throw SpecError(
                            description: "\(location): invoke entrypoint \(invoke) was not found in the project"
                        )
                    }
                    source = try String(contentsOf: entrypoint, encoding: .utf8)
                } else {
                    source = spec.code ?? ""
                }
                var server: LoopbackHTTPServer?
                var executableSource = source
                if !spec.loopbackHTTP.isEmpty {
                    server = LoopbackHTTPServer(routes: spec.loopbackHTTP)
                    try server?.start()
                    executableSource = executableSource.replacingOccurrences(
                        of: "127.0.0.1:8765", with: "127.0.0.1:\(server!.port)"
                    )
                }
                defer { server?.stop() }
                let execution = interpreter.evaluate(executableSource)
                var output = execution.output
                var asynchronousError: LanguageError?
                while interpreter.hasPendingAsyncObservers {
                    if Date() >= deadline {
                        timedOut = true
                        break
                    }
                    RunLoop.current.run(
                        mode: .default, before: Date().addingTimeInterval(0.001)
                    )
                    let observed = interpreter.pumpTimers()
                    output += observed.output
                    if let failure = observed.error {
                        asynchronousError = failure
                        break
                    }
                }
                interpreter.cancelTransientWork()
                let effectiveError = asynchronousError ?? execution.error
                let receivedError = effectiveError.map {
                    describeError($0, relativeTo: root)
                } ?? "none"
                var differences: [String] = []
                var comparisons: [SpecComparison] = []
                if timedOut {
                    differences.append("execution timed out after \(formatTimeout(spec.timeout)) seconds")
                } else if effectiveError?.identifier != spec.error {
                    differences.append(
                        "error expected \(spec.error ?? "none"), got \(receivedError)"
                    )
                    comparisons.append(SpecComparison(
                        id: "error", title: "Error",
                        expected: spec.error ?? "none",
                        received: receivedError
                    ))
                }
                if let expectedMessage = spec.errorMessage,
                   effectiveError?.message != expectedMessage {
                    differences.append(
                        "error message expected \(String(reflecting: expectedMessage)), "
                            + "got \(String(reflecting: effectiveError?.message ?? "none"))"
                    )
                    comparisons.append(SpecComparison(
                        id: "error-message", title: "Error message",
                        expected: expectedMessage,                         received: effectiveError?.message ?? "none"
                    ))
                }
                if let expectedContext = spec.errorContext,
                   !expectedContext.matches(.record(effectiveError?.context ?? RecordValue([:]))) {
                    differences.append(
                        "error context expected \(expectedContext.description), "
                            + "got \(Value.record(effectiveError?.context ?? RecordValue([:])).description)"
                    )
                    comparisons.append(SpecComparison(
                        id: "error-context", title: "Error context",
                        expected: expectedContext.description,
                        received: Value.record(
                            effectiveError?.context ?? RecordValue([:])
                        ).description
                    ))
                }
                if let expectedSource = spec.errorSource {
                    let actualSource = effectiveError?.sourceURL?.path ?? ""
                    if !actualSource.hasSuffix(expectedSource) {
                        differences.append(
                            "error source expected \(String(reflecting: expectedSource)), got \(String(reflecting: actualSource))"
                        )
                        comparisons.append(SpecComparison(
                            id: "error-source", title: "Error source",
                            expected: expectedSource, received: actualSource
                        ))
                    }
                }
                let actualOutput = spec.exactOutput ? output : removingFinalNewline(output)
                if let expected = spec.output {
                    let expectedOutput = spec.exactOutput ? expected : removingFinalNewline(expected)
                    if actualOutput != expectedOutput {
                        differences.append(
                            "output expected \(String(reflecting: expected)), got \(String(reflecting: output))"
                        )
                        comparisons.append(SpecComparison(
                            id: "output", title: "Output",
                            expected: expected, received: output
                        ))
                    }
                }
                for pattern in spec.outputMatches {
                    let regex = try NSRegularExpression(pattern: pattern)
                    let range = NSRange(output.startIndex..<output.endIndex, in: output)
                    if regex.firstMatch(in: output, range: range) == nil {
                        differences.append(
                            "output did not match \(String(reflecting: pattern))"
                        )
                        comparisons.append(SpecComparison(
                            id: "output-pattern-\(comparisons.count)", title: "Output pattern",
                            expected: pattern, received: output
                        ))
                    }
                }
                if let expected = spec.standardError,
                   execution.standardError != expected {
                    differences.append(
                        "stderr expected \(String(reflecting: expected)), got \(String(reflecting: execution.standardError))"
                    )
                    comparisons.append(SpecComparison(
                        id: "stderr", title: "Standard error",
                        expected: expected, received: execution.standardError
                    ))
                }
                if let expectedStack = spec.stack,
                   !expectedStack.elementsEqual(interpreter.stack, by: { $0.matches($1) }) {
                    differences.append(
                        "stack expected \(describeExpected(expectedStack)), got \(describe(interpreter.stack))"
                    )
                    comparisons.append(SpecComparison(
                        id: "stack", title: "Stack",
                        expected: describeExpected(expectedStack),
                        received: describe(interpreter.stack)
                    ))
                }
                if differences.isEmpty {
                    if lowConfidence { report.lowPassed += 1 }
                    else { report.passed += 1 }
                    report.results.append("PASS \(location)")
                    report.cases.append(SpecCaseResult(
                        file: label, document: index, name: spec.name,
                        lowConfidence: lowConfidence, status: .passed, detail: nil,
                        comparisons: []
                    ))
                } else {
                    if lowConfidence { report.lowFailed += 1 }
                    else { report.failed += 1 }
                    let detail = differences.joined(separator: "; ")
                    report.results.append("FAIL \(location): \(detail)")
                    report.cases.append(SpecCaseResult(
                        file: label, document: index, name: spec.name,
                        lowConfidence: lowConfidence, status: .failed, detail: detail,
                        comparisons: comparisons
                    ))
                }
            } catch {
                report.failed += 1
                report.results.append("FAIL \(location): \(error)")
                report.cases.append(SpecCaseResult(
                    file: label, document: index, name: "Case \(index)",
                    lowConfidence: false, status: .failed, detail: String(describing: error),
                    comparisons: []
                ))
            }
        }
        if let error = documents.error { throw error }
        guard cases > 0 else { throw SpecError(description: "\(label): No spec cases found") }
        return report
    }

    private struct Case {
        let name: String
        let code: String?
        let invoke: String?
        let output: String?
        let outputMatches: [String]
        let exactOutput: Bool
        let stack: [ExpectedValue]?
        let error: String?
        let errorMessage: String?
        let errorContext: ExpectedValue?
        let confidence: Confidence
        let files: [String: String]
        let project: Bool
        let loopbackHTTP: [LoopbackRoute]
        let argv: [String]
        let environment: [String: String]
        let stdin: String
        let timeout: TimeInterval
        let standardError: String?
        let errorSource: String?
    }

    private enum Confidence: String {
        case low, medium, high
    }

    private struct ExpectedField: Equatable {
        let key: ExpectedValue
        let value: ExpectedValue
    }

    private indirect enum ExpectedValue: Equatable {
        case scalar(Value)
        case array([ExpectedValue])
        case tuple([ExpectedValue])
        case record([ExpectedField])
        case structure(String, [ExpectedField])
        case symbol(String)
        case enumeration(String, String)
        case resource(String)
        case fileHandle(location: String, mode: String, closed: Bool)
        case stdioHandle(String)
        case request(url: String, method: ExpectedValue, headers: [ExpectedField], body: String)
        case task(String)

        static func == (lhs: ExpectedValue, rhs: ExpectedValue) -> Bool {
            switch (lhs, rhs) {
            case (.scalar(let left), .scalar(let right)): return left == right
            case (.array(let left), .array(let right)),
                 (.tuple(let left), .tuple(let right)): return left == right
            case (.record(let left), .record(let right)):
                return left.count == right.count && left.allSatisfy { right.contains($0) }
            case (.structure(let leftName, let left), .structure(let rightName, let right)):
                return leftName == rightName
                    && left.count == right.count && left.allSatisfy { right.contains($0) }
            case (.symbol(let left), .symbol(let right)):
                return left == right
            case (.enumeration(let leftType, let leftCase),
                  .enumeration(let rightType, let rightCase)):
                return leftType == rightType && leftCase == rightCase
            case (.fileHandle(let leftLocation, let leftMode, let leftClosed),
                  .fileHandle(let rightLocation, let rightMode, let rightClosed)):
                return leftLocation == rightLocation && leftMode == rightMode && leftClosed == rightClosed
            case (.resource(let left), .resource(let right)):
                return left == right
            case (.stdioHandle(let left), .stdioHandle(let right)):
                return left == right
            case (.request(let lu, let lm, let lh, let lb),
                  .request(let ru, let rm, let rh, let rb)):
                return lu == ru && lm == rm && lh == rh && lb == rb
            case (.task(let left), .task(let right)):
                return left == right
            default: return false
            }
        }

        func matches(_ actual: Value) -> Bool {
            switch (self, actual) {
            case (.scalar(let expected), _): return expected == actual
            case (.array(let expected), .array(let values)),
                 (.tuple(let expected), .tuple(let values)):
                return expected.elementsEqual(values, by: { $0.matches($1) })
            case (.record(let expected), .record(let record)):
                return expected.count == record.fields.count && expected.allSatisfy { field in
                    record.fields.contains { key, value in
                        field.key.matches(key) && field.value.matches(value)
                    }
                }
            case (.structure(let name, let expected), .structure(let instance)):
                return name == instance.name && ExpectedValue.record(expected).matches(.record(instance.fields))
            case (.symbol(let name), .symbol(let actual)):
                return name == actual
            case (.enumeration(let type, let caseName), .enumeration(let actual)):
                return type == actual.typeName && caseName == actual.caseName
            case (.enumeration("Boolean", "true"), .boolean(true)),
                 (.enumeration("Boolean", "false"), .boolean(false)),
                 (.enumeration("NullValue", "null"), .null):
                return true
            case (.enumeration("TaskState", let expected), .taskState(let actual)):
                return expected == actual.rawValue
            case (.enumeration("RequestMethod", let expected), .httpRequest(let actual)):
                return expected.uppercased() == actual.method
            case (.fileHandle(let location, let mode, let closed), .fileHandle(let handle)):
                return location == handle.location.uri && mode == handle.specMode && closed == handle.closed
            case (.resource(let location), .resource(let resource)):
                return location == resource.uri
            case (.stdioHandle(let stream), _):
                if case .stdioHandle(let actual) = actual { return stream == actual.rawValue }
                return false
            case (.task(let state), .task(let actual)):
                return state == actual.state
            case (.request(let url, let method, let headers, let body),
                  .httpRequest(let actual)):
                let methodMatches: Bool
                switch method {
                case .scalar(.string(let expected)):
                    methodMatches = expected == actual.method
                case .enumeration("RequestMethod", let expected):
                    methodMatches = expected.uppercased() == actual.method
                case .symbol(let expected):
                    methodMatches = expected.uppercased() == actual.method
                default:
                    methodMatches = false
                }
                return url == actual.url && methodMatches
                    && body == actual.body
                    && headers.allSatisfy { header in
                        guard case .scalar(.string(let key)) = header.key,
                              case .scalar(.string(let value)) = header.value else { return false }
                        return actual.headers[key] == value
                    }
            default: return false
            }
        }

        var description: String {
            switch self {
            case .scalar(.string(let text)): return String(reflecting: text)
            case .scalar(let value): return value.description
            case .array(let values):
                return "[" + values.map(\.description).joined(separator: ", ") + "]"
            case .tuple(let values):
                return "(" + values.map(\.description).joined(separator: ", ") + ")"
            case .record(let fields):
                return "#(" + fields.map { "\($0.key.description): \($0.value.description)" }
                    .joined(separator: ", ") + ")"
            case .structure(let name, let fields):
                return name + "#(" + fields.map { "\($0.key.description): \($0.value.description)" }
                    .joined(separator: ", ") + ")"
            case .symbol(let name):
                return ".\(name)"
            case .enumeration(let type, let caseName):
                return "\(type).\(caseName)"
            case .fileHandle(let location, let mode, let closed):
                return "file-handle:(\(String(reflecting: location)), \(String(reflecting: mode)), closed: \(closed))"
            case .resource(let location):
                return "resource:(\(String(reflecting: location)))"
            case .stdioHandle(let stream):
                return "stdio-handle:(\(String(reflecting: stream)))"
            case .task(let state):
                return "task:(\(String(reflecting: state)))"
            case .request(let url, let method, let headers, let body):
                let headerText = headers.map {
                    "\($0.key.description): \($0.value.description)"
                }.joined(separator: ", ")
                return "request:(\(String(reflecting: url)), \(method.description), "
                    + "#(\(headerText)), "
                    + String(reflecting: body) + ")"
            }
        }
    }

    private static func decode(_ node: Node) throws -> Case {
        guard let mapping = node.mapping else { throw invalid("Case must be a mapping") }
        let allowed: Set<String> = [
            "name", "code", "invoke", "output", "output_matches", "stack", "commentary",
            "confidence", "error", "files", "stdin", "stderr", "error-source", "project",
            "timeout", "loopback_http", "argv", "env",
        ]
        var seen: Set<String> = []
        for pair in mapping {
            guard pair.key.tag == Tag(.str), let key = pair.key.string, allowed.contains(key) else {
                throw invalid("Unknown case field \(pair.key)")
            }
            guard seen.insert(key).inserted else { throw invalid("Duplicate field \(key)") }
        }
        let confidence: Confidence
        if let node = node["confidence"] {
            guard node.tag == Tag(.str), let text = node.string,
                  let value = Confidence(rawValue: text) else {
                throw invalid("confidence must be low, medium, or high")
            }
            confidence = value
        } else { confidence = .high }
        guard let name = node["name"], name.tag == Tag(.str),
              let nameText = name.string, !nameText.isEmpty else {
            throw invalid("name must be a nonempty string")
        }
        let source: String?
        if let code = node["code"] {
            guard code.tag == Tag(.str), let text = code.string else {
                throw invalid("code must be a string")
            }
            source = text
        } else {
            source = nil
        }
        let invoke: String?
        if let value = node["invoke"] {
            if value.tag == Tag(.bool), value.bool == true {
                invoke = "invoke.sigils"
            } else if value.tag == Tag(.str), let path = value.string,
                      isFixturePath(path) {
                invoke = path
            } else {
                throw invalid("invoke must be true or a relative project path")
            }
        } else { invoke = nil }
        guard (source == nil) != (invoke == nil) else {
            throw invalid("Specify exactly one of code or invoke")
        }
        let expectedError: String?
        let expectedErrorMessage: String?
        let expectedErrorContext: ExpectedValue?
        if let error = node["error"] {
            if error.tag == Tag(.str), let text = error.string,
               isErrorIdentifier(text) {
                expectedError = text
                expectedErrorMessage = nil
                expectedErrorContext = nil
            } else if error.tag == Tag(.map), let mapping = error.mapping {
                var fields: Set<String> = []
                for pair in mapping {
                    guard pair.key.tag == Tag(.str), let name = pair.key.string else {
                        throw invalid("error mapping fields require string names")
                    }
                    guard fields.insert(name).inserted else {
                        throw invalid("Duplicate error mapping field \(name)")
                    }
                }
                guard fields == Set(["type"])
                    || fields == Set(["type", "message"])
                    || fields == Set(["type", "context"])
                    || fields == Set(["type", "message", "context"]) else {
                    throw invalid("error mapping requires type and only optional message and context")
                }
                guard let typeNode = error["type"], typeNode.tag == Tag(.str),
                      let type = typeNode.string, isErrorIdentifier(type) else {
                    throw invalid("error.type must be a built-in or custom error identity")
                }
                expectedError = type
                if let message = error["message"] {
                    guard message.tag == Tag(.str), let text = message.string else {
                        throw invalid("error.message must be a string")
                    }
                    expectedErrorMessage = text
                } else {
                    expectedErrorMessage = nil
                }
                if let context = error["context"] {
                    guard context.tag == Tag(.map) else {
                        throw invalid("error.context must be a record mapping")
                    }
                    guard let entries = context.mapping else {
                        throw invalid("error.context must be a record mapping")
                    }
                    var fields: [ExpectedField] = []
                    for entry in entries {
                        let key = try value(entry.key)
                        guard !fields.contains(where: { $0.key == key }) else {
                            throw invalid("Duplicate error.context field")
                        }
                        fields.append(ExpectedField(key: key, value: try value(entry.value)))
                    }
                    expectedErrorContext = .record(fields)
                } else {
                    expectedErrorContext = nil
                }
            } else {
                throw invalid("error must be an identity string or detailed mapping")
            }
        } else {
            expectedError = nil
            expectedErrorMessage = nil
            expectedErrorContext = nil
        }
        let outputText: String?
        if let output = node["output"] {
            if output.tag == Tag(.null) { outputText = "" }
            else if output.tag == Tag(.str), let text = output.string { outputText = text }
            else { throw invalid("output must be a string or null") }
        } else if expectedError != nil { outputText = nil }
        else { outputText = nil }
        let outputMatches: [String]
        if let matches = node["output_matches"] {
            if matches.tag == Tag(.str), let pattern = matches.string {
                outputMatches = [pattern]
            } else if let sequence = matches.sequence, !sequence.isEmpty {
                outputMatches = try sequence.map { pattern in
                    guard pattern.tag == Tag(.str), let text = pattern.string else {
                        throw invalid("output_matches array entries must be strings")
                    }
                    return text
                }
            } else {
                throw invalid("output_matches must be a string or nonempty array of strings")
            }
            for pattern in outputMatches {
                do { _ = try NSRegularExpression(pattern: pattern) }
                catch { throw invalid("output_matches contains an invalid regular expression: \(pattern)") }
            }
        } else {
            outputMatches = []
        }
        guard outputText != nil || !outputMatches.isEmpty || expectedError != nil else {
            throw invalid("Missing output or output_matches")
        }
        let stack: [ExpectedValue]?
        if let stackNode = node["stack"] {
            if stackNode.tag == Tag(.null) { stack = [] }
            else if let sequence = stackNode.sequence { stack = try sequence.map(value) }
            else { throw invalid("stack must be a sequence or null") }
        } else if expectedError != nil { stack = nil }
        else { throw invalid("Missing stack") }
        let files: [String: String]
        if let filesNode = node["files"] {
            guard let mapping = filesNode.mapping, !mapping.isEmpty else {
                throw invalid("files must be a nonempty mapping of relative paths to source text")
            }
            var entries: [String: String] = [:]
            for pair in mapping {
                guard pair.key.tag == Tag(.str), let path = pair.key.string,
                      isFixturePath(path) else {
                    throw invalid("files paths must be relative, without empty, ., or .. segments")
                }
                guard pair.value.tag == Tag(.str), let source = pair.value.string else {
                    throw invalid("files entries must be source text strings")
                }
                entries[path] = source
            }
            files = entries
        } else { files = [:] }
        let project: Bool
        if let node = node["project"] {
            guard node.tag == Tag(.bool), let value = node.bool else {
                throw invalid("project must be a boolean")
            }
            project = value
        } else {
            project = false
        }
        let loopbackHTTP: [LoopbackRoute]
        if let node = node["loopback_http"] {
            guard let sequence = node.sequence else {
                throw invalid("loopback_http must be an array of route fixtures")
            }
            loopbackHTTP = try sequence.map { route in
                guard let mapping = route.mapping else {
                    throw invalid("loopback_http route must be a mapping")
                }
                let fields = Set(mapping.compactMap { $0.key.string })
                let allowedFields = Set([
                    "path", "status", "body", "headers", "delayMilliseconds",
                    "expectMethod", "expectBody",
                ])
                guard fields.contains("path"), fields.isSubset(of: allowedFields) else {
                    throw invalid("loopback_http route requires path and only status, body, headers, delayMilliseconds")
                }
                guard let pathNode = route["path"], pathNode.tag == Tag(.str),
                      let path = pathNode.string, path.hasPrefix("/") else {
                    throw invalid("loopback_http path must be an absolute HTTP path")
                }
                let status = route["status"]?.int ?? 200
                let reason = reasonPhrase(for: status)
                let body = route["body"]?.string ?? ""
                var headers: [String: String] = [:]
                if let headerNode = route["headers"] {
                    guard let mapping = headerNode.mapping else {
                        throw invalid("loopback_http headers must be a mapping")
                    }
                    for pair in mapping {
                        guard let name = pair.key.string, let value = pair.value.string else {
                            throw invalid("loopback_http headers must map strings to strings")
                        }
                        headers[name] = value
                    }
                }
                let delay = route["delayMilliseconds"]?.int ?? 0
                return LoopbackRoute(
                    path: path, status: status, reason: reason, body: body,
                    headers: headers, delayMilliseconds: delay,
                    expectedMethod: route["expectMethod"]?.string,
                    expectedBody: route["expectBody"]?.string
                )
            }
        } else {
            loopbackHTTP = []
        }
        let argv: [String]
        if let node = node["argv"] {
            guard let sequence = node.sequence else {
                throw invalid("argv must be an array of strings")
            }
            argv = try sequence.map { argument in
                guard argument.tag == Tag(.str), let text = argument.string else {
                    throw invalid("argv entries must be strings")
                }
                return text
            }
        } else {
            argv = []
        }
        let environment: [String: String]
        if let node = node["env"] {
            guard let mapping = node.mapping else {
                throw invalid("env must be a mapping of strings to strings")
            }
            var entries: [String: String] = [:]
            for pair in mapping {
                guard let key = pair.key.string, let value = pair.value.string else {
                    throw invalid("env must map strings to strings")
                }
                entries[key] = value
            }
            environment = entries
        } else {
            environment = [:]
        }
        let stdin: String
        if let node = node["stdin"] {
            if node.tag == Tag(.str), let text = node.string {
                stdin = text
            } else if let sequence = node.sequence {
                let lines = try sequence.map { line -> String in
                    guard line.tag == Tag(.str), let text = line.string else {
                        throw invalid("stdin array entries must be strings")
                    }
                    return text
                }
                stdin = lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
            } else {
                throw invalid("stdin must be a string or array of strings")
            }
        } else { stdin = "" }
        let timeout: TimeInterval
        if let node = node["timeout"] {
            guard node.tag == Tag(.float) || node.tag == Tag(.int),
                  let text = node.string, let value = Double(text),
                  value.isFinite, value > 0 else {
                throw invalid("timeout must be a positive number of seconds")
            }
            timeout = value
        } else {
            timeout = 5
        }
        let standardError: String?
        if let node = node["stderr"] {
            guard node.tag == Tag(.str) || node.tag == Tag(.null) else {
                throw invalid("stderr must be a string or null")
            }
            standardError = node.tag == Tag(.null) ? "" : node.string
        } else { standardError = nil }
        let errorSource: String?
        if let node = node["error-source"] {
            guard node.tag == Tag(.str), let text = node.string, !text.isEmpty else {
                throw invalid("error-source must be a nonempty string")
            }
            errorSource = text
        } else { errorSource = nil }
        let style = node["output"]?.scalar?.style
        return Case(
            name: nameText, code: source, invoke: invoke,
            output: outputText, outputMatches: outputMatches,
            exactOutput: style == .literal || style == .folded, stack: stack,
            error: expectedError, errorMessage: expectedErrorMessage,
            errorContext: expectedErrorContext, confidence: confidence,
            files: files, project: project, loopbackHTTP: loopbackHTTP,
            argv: argv, environment: environment, stdin: stdin, timeout: timeout,
            standardError: standardError, errorSource: errorSource
        )
    }

    private static func formatTimeout(_ timeout: TimeInterval) -> String {
        if timeout.rounded() == timeout { return String(Int(timeout)) }
        return String(timeout)
    }

    private static func isFixturePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"),
              !path.contains("\\"), !path.contains(":") else { return false }
        let segments = path.split(separator: "/", omittingEmptySubsequences: false)
        return segments.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    private static func isContained(_ url: URL, in root: URL) -> Bool {
        let candidate = url.standardizedFileURL.resolvingSymlinksInPath().path
        let directory = root.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        return candidate.hasPrefix(directory)
    }

    private static func isErrorIdentifier(_ text: String) -> Bool {
        let segments = text.split(separator: "-", omittingEmptySubsequences: false)
        return !segments.isEmpty && segments.allSatisfy { segment in
            guard let first = segment.first,
                  first == "_" || first.isLetter else { return false }
            return segment.dropFirst().allSatisfy { $0 == "_" || $0.isLetter || $0.isNumber }
        }
    }

    private static func copyProjectFiles(from source: URL, to destination: URL) throws {
        let manager = FileManager.default
        let entries = try manager.contentsOfDirectory(
            at: source,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )
        for entry in entries {
            guard entry.pathExtension != "yml" && entry.pathExtension != "yaml" else {
                continue
            }
            let values = try entry.resourceValues(
                forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
            )
            guard values.isSymbolicLink != true else { continue }
            let target = destination.appendingPathComponent(entry.lastPathComponent)
            if values.isDirectory == true {
                try manager.createDirectory(at: target, withIntermediateDirectories: true)
                try copyProjectFiles(from: entry, to: target)
            } else if values.isRegularFile == true {
                try manager.copyItem(at: entry, to: target)
            }
        }
    }

    private static func value(_ node: Node) throws -> ExpectedValue {
        if node.tag == Tag(.seq), let sequence = node.sequence {
            return .array(try sequence.map(value))
        }
        if node.tag == Tag(.map), let mapping = node.mapping {
            guard mapping.count == 1,
                  mapping[0].key.tag == Tag(.str),
                  let tag = mapping[0].key.string else {
                throw invalid("Expected composite values require one recognized tagged field")
            }
            if tag == "tuple", mapping[0].value.tag == Tag(.seq),
               let elements = mapping[0].value.sequence {
                return .tuple(try elements.map(value))
            }
            let structName = tag.hasPrefix("struct:") ? String(tag.dropFirst("struct:".count)) : nil
            let isStruct = structName.map { !$0.isEmpty } ?? false
            if (tag == "record" || isStruct),
               mapping[0].value.tag == Tag(.map),
               let entries = mapping[0].value.mapping {
                var fields: [ExpectedField] = []
                for entry in entries {
                    let key = try value(entry.key)
                    guard !fields.contains(where: { $0.key == key }) else {
                        throw invalid("Duplicate \(isStruct ? "struct" : "record") key in expected stack")
                    }
                    fields.append(ExpectedField(key: key, value: try value(entry.value)))
                }
                if let structName { return .structure(structName, fields) }
                return .record(fields)
            }
            let enumName = tag.hasPrefix("enum:") ? String(tag.dropFirst("enum:".count)) : nil
            if let enumName {
                guard !enumName.isEmpty else {
                    throw invalid("Expected enum type name must not be empty")
                }
                guard mapping[0].value.tag == Tag(.str),
                      let caseName = mapping[0].value.string,
                      !caseName.isEmpty else {
                    throw invalid("Expected enum case must be one nonempty string")
                }
                return .enumeration(enumName, caseName)
            }
            if tag == "symbol", mapping[0].value.tag == Tag(.str),
               let name = mapping[0].value.string,
               !name.isEmpty {
                return .symbol(name)
            }
            if tag == "file-handle", mapping[0].value.tag == Tag(.map),
               let fields = mapping[0].value.mapping {
                guard fields.count == 3 else {
                    throw invalid("file-handle requires location, mode, and closed")
                }
                var location: String?
                var mode: String?
                var closed: Bool?
                for field in fields {
                    guard field.key.tag == Tag(.str), let name = field.key.string else {
                        throw invalid("file-handle fields require string names")
                    }
                    switch name {
                    case "location":
                        guard location == nil, field.value.tag == Tag(.str),
                              let text = field.value.string else {
                            throw invalid("file-handle location must be one string")
                        }
                        location = text
                    case "mode":
                        guard mode == nil, field.value.tag == Tag(.str),
                              let text = field.value.string else {
                            throw invalid("file-handle mode must be one string")
                        }
                        mode = text
                    case "closed":
                        guard closed == nil, field.value.tag == Tag(.bool),
                              let value = field.value.bool else {
                            throw invalid("file-handle closed must be one boolean")
                        }
                        closed = value
                    default:
                        throw invalid("Unknown file-handle field \(name)")
                    }
                }
                guard let location, let mode, let closed else {
                    throw invalid("file-handle requires location, mode, and closed")
                }
                return .fileHandle(location: location, mode: mode, closed: closed)
            }
            if tag == "request", mapping[0].value.tag == Tag(.map),
               let fields = mapping[0].value.mapping {
                let values = Dictionary(uniqueKeysWithValues: fields.map {
                    ($0.key.string!, $0.value)
                })
                guard let url = values["url"]?.string,
                      let methodNode = values["method"],
                      let headersNode = values["headers"],
                      let body = values["body"]?.string else {
                    throw invalid("request requires url, method, headers, and body")
                }
                guard headersNode.tag == Tag(.map), let entries = headersNode.mapping,
                      entries.count == 1, entries[0].key.string == "record" else {
                    throw invalid("request headers must be a record mapping")
                }
                guard let recordEntries = entries[0].value.mapping else {
                    throw invalid("request headers must be a record mapping")
                }
                let headerFields = try recordEntries.map {
                    ExpectedField(key: try value($0.key), value: try value($0.value))
                }
                return .request(
                    url: url, method: try value(methodNode),
                    headers: headerFields, body: body
                )
            }
            if tag == "resource", mapping[0].value.tag == Tag(.str),
               let location = mapping[0].value.string {
                return .resource(location)
            }
            if tag == "stdio-handle", mapping[0].value.tag == Tag(.str),
               let stream = mapping[0].value.string,
               ["in", "out", "err"].contains(stream) {
                return .stdioHandle(stream)
            }
            if tag == "task", mapping[0].value.tag == Tag(.str),
               let state = mapping[0].value.string,
               ["pending", "running", "completed", "failed", "cancelled"].contains(state) {
                return .task(state)
            }
            throw invalid("Expected composite values require a tuple sequence, record, struct, symbol, enum, or file-handle mapping")
        }
        if node.tag == Tag(.null) { return .scalar(.null) }
        if node.tag == Tag(.str), let text = node.string {
            if text.hasPrefix("."),
               let state = TaskState(rawValue: String(text.dropFirst())) {
                return .scalar(.taskState(state))
            }
            return .scalar(.string(text))
        }
        if node.tag == Tag(.bool), let boolean = node.bool { return .scalar(.boolean(boolean)) }
        if node.tag == Tag(.int) || node.tag == Tag(.float),
           let number = node.float, number.isFinite {
            return .scalar(.number(number))
        }
        throw invalid(
            "Expected stack values must be finite numbers, strings, booleans, null, arrays, tuples, records, structs, symbols, enums, resources, or file handles"
        )
    }

    private static func describeError(
        _ error: LanguageError, relativeTo fixtureRoot: URL
    ) -> String {
        let location = "\(error.line):\(error.column): \(error.identifier): \(error.message)"
        guard let sourceURL = error.sourceURL else { return location }
        let sourcePath = sourceURL.standardizedFileURL.path
        let rootPath = fixtureRoot.standardizedFileURL.path
        if sourcePath.hasPrefix(rootPath + "/") {
            return "\(String(sourcePath.dropFirst(rootPath.count + 1))):\(location)"
        }
        return "\(sourceURL.lastPathComponent):\(location)"
    }

    private static func invalid(_ message: String) -> SpecError {
        SpecError(description: message)
    }

    private static func removingFinalNewline(_ text: String) -> String {
        text.hasSuffix("\n") ? String(text.dropLast()) : text
    }

    private static func describe(_ stack: [Value]) -> String {
        let elements = stack.map { value in
            if case .string(let text) = value { return String(reflecting: text) }
            return value.description
        }
        return "[\(elements.joined(separator: ", "))]"
    }

    private static func describeExpected(_ stack: [ExpectedValue]) -> String {
        "[" + stack.map(\.description).joined(separator: ", ") + "]"
    }

    private static func discover(paths: [String]) throws -> [String] {
        let manager = FileManager.default
        var files: Set<String> = []
        for path in paths {
            let url = URL(fileURLWithPath: path).standardizedFileURL
            var directory: ObjCBool = false
            guard manager.fileExists(atPath: url.path, isDirectory: &directory) else {
                throw invalid("Spec path does not exist: \(path)")
            }
            if directory.boolValue {
                var enumerationError: Error?
                guard let enumerator = manager.enumerator(
                    at: url, includingPropertiesForKeys: [.isRegularFileKey],
                    errorHandler: { _, error in
                        enumerationError = error
                        return false
                    }
                ) else { throw invalid("Cannot read spec directory: \(path)") }
                for case let file as URL in enumerator where isYAML(file) {
                    if try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                        files.insert(file.standardizedFileURL.path)
                    }
                }
                if let error = enumerationError { throw error }
            } else if isYAML(url) {
                files.insert(url.path)
            } else if url.pathExtension.lowercased() == "rune" {
                let sibling = url.deletingPathExtension().appendingPathExtension("spec.yml")
                guard manager.isReadableFile(atPath: sibling.path) else {
                    throw invalid("No sibling spec file for \(path); expected \(sibling.path)")
                }
                files.insert(sibling.standardizedFileURL.path)
            } else {
                throw invalid("Not a YAML or rune file: \(path)")
            }
        }
        return files.sorted()
    }

    private static func isYAML(_ url: URL) -> Bool {
        ["yaml", "yml"].contains(url.pathExtension.lowercased())
    }
}
