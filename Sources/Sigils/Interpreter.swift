import Foundation
import CoreFoundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public struct RecordValue: Hashable, Sendable {
    public let fields: [Value: Value]
    internal let entries: [(key: Value, value: Value)]

    public init(_ fields: [Value: Value]) {
        self.fields = fields
        self.entries = fields.map { (key: $0.key, value: $0.value) }
    }

    internal init(fields: [Value: Value], entries: [(key: Value, value: Value)]) {
        self.fields = fields
        self.entries = entries
    }

    public static func == (lhs: RecordValue, rhs: RecordValue) -> Bool {
        lhs.fields == rhs.fields
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(fields)
    }
}

public enum Value: Hashable, Sendable, CustomStringConvertible {
    case number(Double)
    case string(String)
    case bytes(BytesValue)
    case regex(RegexValue)
    case null
    case error(LanguageError)
    case function(FunctionValue)
    case module(ModuleValue)
    case boolean(Bool)
    case symbol(String)
    case enumeration(EnumValue)
    case array([Value])
    case tuple([Value])
    case record(RecordValue)
    case type(LanguageType)
    case shape(ShapeValue)
    case fenceTemplate(FenceTemplateValue)
    case errorType(ErrorDefinition)
    case structType(StructDefinition)
    case structure(StructValue)
    case resource(ResourceLocation)
    case fileHandle(FileHandleValue)
    case stdioHandle(StandardStream)
    case task(TaskValue)
    case timer(TimerValue)
    case tcpListener(TCPListenerValue)
    case tcpStream(TCPStreamValue)
    case taskState(TaskState)
    case httpRequest(HTTPRequestValue)
    // Structural stack entry; ordinary reads observe null, never this marker.
    case boundary

    public var description: String {
        switch self {
        case .number(let number):
            let text = String(number)
            return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
        case .string(let string):
            return string
        case .bytes(let bytes):
            return bytes.description
        case .regex(let regex):
            return regex.description
        case .null:
            return "null"
        case .error(let error):
            return "err:<\(error.identifier), \(error.line)>"
        case .function(let function):
            return function.description
        case .module(let module):
            return module.description
        case .boolean(let boolean):
            return boolean ? ".true" : ".false"
        case .symbol(let name):
            return "." + name
        case .enumeration(let value):
            return value.definition.name + "." + value.caseName
        case .array(let elements):
            return "[" + elements.map { element in
                if case .string(let text) = element { return String(reflecting: text) }
                return element.description
            }.joined(separator: ", ") + "]"
        case .tuple(let elements):
            return "(" + elements.map { element in
                if case .string(let text) = element { return String(reflecting: text) }
                return element.description
            }.joined(separator: ", ") + ")"
        case .record(let record):
            return "#(" + record.entries.map { key, value in
                let keyText: String
                if case .string(let text) = key {
                    let characters = Array(text)
                    let valid = !characters.isEmpty && characters.enumerated().allSatisfy { index, char in
                        let letter = char == "_" || ("a"..."z").contains(char) || ("A"..."Z").contains(char)
                        return letter || (index > 0 && ("0"..."9").contains(char))
                    }
                    keyText = valid ? text : String(reflecting: text)
                } else {
                    keyText = key.description
                }
                let valueText: String
                if case .string(let text) = value { valueText = String(reflecting: text) }
                else { valueText = value.description }
                return "\(keyText): \(valueText)"
            }.joined(separator: ", ") + ")"
        case .type(let type):
            return "<type \(type.description.isEmpty ? "any" : type.description)>"
        case .shape(let shape):
            return "#<(" + shape.fields.map { field in
                let optional = field.optional ? "~" : ""
                let type = field.type == .any ? "" : field.type.description
                return "\(optional)\(field.name):\(type)"
            }.joined(separator: ", ") + ")"
        case .fenceTemplate(let template):
            return template.description
        case .errorType(let definition):
            return "<error \(definition.name)>"
        case .structType(let definition):
            return "<struct \(definition.name)>"
        case .structure(let instance):
            return instance.name + Value.record(instance.fields).description
        case .resource(let resource):
            return resource.uri
        case .fileHandle(let handle):
            return "<file-handle \(handle.location.uri) mode=\(handle.specMode)>"
        case .stdioHandle(let stream):
            return "<stdio-handle \(stream.rawValue)>"
        case .task(let task):
            return "<task \(task.state)>"
        case .timer(let timer):
            return "<timer \(timer.status)>"
        case .tcpListener(let listener):
            return "<tcp-listener \(listener.localEndpoint.address):\(listener.localEndpoint.port) \(listener.status)>"
        case .tcpStream(let stream):
            return "<tcp-stream \(stream.remoteEndpoint.address):\(stream.remoteEndpoint.port)>"
        case .taskState(let state):
            return "." + state.rawValue
        case .httpRequest(let request):
            return "<http-request \(request.method) \(request.url)>"
        case .boundary:
            return "|"
        }
    }
}

public enum ErrorCode: String, Sendable {
    case syntaxError = "syntax-error"
    case stackUnderflow = "stack-underflow"
    case typeError = "type-error"
    case argumentError = "argument-error"
    case ambiguousCall = "ambiguous-call"
    case dispatchMatchError = "dispatch-match-error"
    case declarationError = "declaration-error"
    case enumValueNotFound = "enum-value-not-found"
    case initializationError = "initialization-error"
    case immutableStructUpdate = "immutable-struct-update"
    case invalidContext = "invalid-context"
    case parseError = "parse-error"
    case numericOverflow = "numeric-overflow"
    case unknownFunction = "unknown-function"
    case undefinedVariable = "undefined-variable"
    case missingAttachedDestination = "missing-attached-destination"
    case invalidDestination = "invalid-destination"
    case invalidStackIndex = "invalid-stack-index"
    case timeout = "timeout-error"
    case stackIndexOutOfBounds = "stack-index-out-of-bounds"
    case mixedStackOperandStyles = "mixed-stack-operand-styles"
    case undefinedField = "undefined-field"
    case nameLookupError = "name-lookup-error"
    case taskCancelled = "task-cancelled"
}

public struct LanguageError: Error, Hashable, Sendable, CustomStringConvertible {
    public let code: ErrorCode
    public let customIdentifier: String?
    public let line: Int
    public let column: Int
    public let message: String
    public let sourceURL: URL?
    public let context: RecordValue
    public let recoverable: Bool

    public init(
        code: ErrorCode, line: Int, column: Int, message: String, sourceURL: URL? = nil,
        customIdentifier: String? = nil, context: RecordValue = RecordValue([:]),
        recoverable: Bool = true
    ) {
        self.code = code
        self.customIdentifier = customIdentifier
        self.line = line
        self.column = column
        self.message = message
        self.sourceURL = sourceURL
        self.context = context
        self.recoverable = recoverable
    }

    public var identifier: String { customIdentifier ?? code.rawValue }

    public var description: String {
        if let sourceURL {
            return "\(sourceURL.path):\(line):\(column): \(identifier): \(message)"
        }
        return "\(line):\(column): \(identifier): \(message)"
    }
}

public struct ExecutionResult: Sendable {
    public let output: String
    public let standardError: String
    public let error: LanguageError?
    /// Non-fatal channel: import-time library output.
    public let diagnostics: String
    /// Recoverable errors that were successfully handled during execution.
    public let handledErrors: [LanguageError]
    public var warnings: String {
        handledErrors.map { "warning: \($0.description)\n" }.joined()
    }

    internal init(
        output: String, error: LanguageError?, diagnostics: String = "",
        standardError: String = "", handledErrors: [LanguageError] = []
    ) {
        self.output = output
        self.standardError = standardError
        self.error = error
        self.diagnostics = diagnostics
        self.handledErrors = handledErrors
    }
}

public struct RuntimeTaskSnapshot: Hashable, Sendable {
    public let id: UUID
    public let name: String
    public let kind: String
    public let state: String
    public let cancellable: Bool
}

public enum TaskState: String, Hashable, Sendable {
    case pending
    case running
    case completed
    case failed
    case cancelled
    case stopped
}

public struct Interpreter {
    public private(set) var stack: [Value] = []
    public private(set) var variables: [String: Value] = [:]
    /// Base directory for resolving relative imports; nil resolves against
    /// the process working directory. See Spec/imports.md.
    public var importRoot: URL?
    public var sourceURL: URL?
    /// Allows rune YAML frontmatter; file-based CLI execution enables it for
    /// `.rune` inputs. Imports enable it independently.
    public var allowsFrontmatter = false
    public var standardInput = ""
    public var standardInputReader: (() -> String?)?
    public var standardOutputFlusher: ((String) -> Void)?
    public var standardErrorFlusher: ((String) -> Void)?
    public var standardInputCancellation: (() -> Bool)?
    public var processArguments: [String] = []
    public var processEnvironment = ProcessInfo.processInfo.environment
    /// Host-provided capability for semantic ANSI styling on standard output.
    public var stdoutSupportsANSI = false
    /// Host-provided interactive behavior. Non-interactive script hosts should
    /// disable it so console symbols require an explicit import.
    public var interactivePrelude = true
    private var context = FunctionContext()

    public init() {}

    public init(stack: [Value], variables: [String: Value]) {
        self.stack = stack
        self.variables = variables
        context = FunctionContext(scopes: [0: LexicalScope(bindings: variables, parent: nil)])
    }

    public mutating func execute(_ source: String) throws -> String {
        let result = evaluate(source)
        if let error = result.error { throw error }
        return result.output
    }

    /// Stops at the first error while retaining successful instructions and output.
    public mutating func evaluate(_ source: String) -> ExecutionResult {
        context.diagnostics = ""
        context.handledErrors = []
        let existingTimers = Set(context.pendingTimers.map(\.identity))
        if context.standardIO.input.isEmpty {
            context.standardIO.input = standardInput
        }
        context.standardIO.readLine = standardInputReader
        context.standardIO.flushOutput = standardOutputFlusher
        context.standardIO.flushError = standardErrorFlusher
        context.standardIO.isInputCancelled = standardInputCancellation
        context.interactivePrelude = interactivePrelude
        context.processArguments = processArguments
        context.processEnvironment = processEnvironment
        context.stdoutSupportsANSI = stdoutSupportsANSI
        var session = ExecutionSession(
            source: source, stack: stack, context: context, importRoot: importRoot,
            sourceURL: sourceURL, allowsFrontmatter: allowsFrontmatter
        )
        while !session.isFinished { _ = session.step() }
        if session.error != nil {
            for timer in session.parser.context.pendingTimers
            where !existingTimers.contains(timer.identity) {
                timer.stop()
            }
        }
        stack = session.stack
        variables = session.variables
        context = session.parser.context
        let diagnostics = context.diagnostics
        let handledErrors = context.handledErrors
        let standardError = context.standardIO.error
        context.diagnostics = ""
        context.handledErrors = []
        context.standardIO.error = ""
        context.collect(stack: stack)
        return ExecutionResult(
            output: session.output, error: session.error, diagnostics: diagnostics,
            standardError: standardError, handledErrors: handledErrors
        )
    }

    public mutating func executeInteractive(_ source: String) -> ExecutionResult {
        let result = evaluate(source)
        if let error = result.error { stack.append(.error(error)) }
        return result
    }

    public mutating func pumpTimers() -> ExecutionResult {
        var parser = Parser(
            source: "", stack: stack, context: context,
            importBase: importRoot, sourceURL: sourceURL
        )
        var output = ""
        var failure: LanguageError?
        do { try parser.drainTimerCallbacks(output: &output) }
        catch let error { failure = error }
        stack = parser.stack.values
        variables = parser.variables
        context = parser.context
        return ExecutionResult(output: output, error: failure)
    }

    public var hasPendingAsyncObservers: Bool {
        let pending = context.pendingTasks.contains {
            ($0.isExternalPending || $0.isCompleted) && $0.hasAsyncObservers
        } || context.pendingTCPListeners.contains { $0.hasAsyncObservers }
        return pending
    }

    public func cancelTransientWork() {
        context.pendingTasks.forEach { $0.cancel() }
        context.pendingTimers.forEach { $0.stop() }
        context.pendingTCPListeners.forEach { $0.stop() }
    }

    public mutating func renderConsoleTable(
        headers: [String], rows: [[String]]
    ) -> ExecutionResult {
        let imported = evaluate("&:console")
        if imported.error != nil { return imported }
        let records = rows.map { row -> Value in
            var fields: [Value: Value] = [:]
            for (key, value) in zip(headers, row) {
                fields[.string(key)] = .string(value)
            }
            return .record(RecordValue(fields))
        }
        let binding = "__replTableRows"
        context.scopes[0]?.bindings[binding] = .array(records)
        let result = evaluate("\(binding) !console:table")
        context.scopes[0]?.bindings.removeValue(forKey: binding)
        variables.removeValue(forKey: binding)
        return result
    }

    public func taskSnapshots() -> [RuntimeTaskSnapshot] {
        var names: [UUID: [String]] = [:]
        var states: [UUID: (kind: String, state: String, cancellable: Bool)] = [:]
        func visit(_ value: Value, name: String? = nil) {
            switch value {
            case .task(let task):
                if let name { names[task.identity, default: []].append(name) }
                states[task.identity] = (
                    "task", task.state,
                    task.state == "pending" || task.state == "running"
                )
            case .timer(let timer):
                if let name { names[timer.identity, default: []].append(name) }
                states[timer.identity] = (
                    "timer", timer.status, timer.status == "running"
                )
            default:
                break
            }
        }
        stack.forEach { visit($0) }
        variables.forEach { visit($0.value, name: $0.key) }
        for task in context.pendingTasks { visit(.task(task)) }
        for timer in context.pendingTimers { visit(.timer(timer)) }
        return states.map { id, runtime in
            RuntimeTaskSnapshot(
                id: id,
                name: names[id]?.sorted().joined(separator: ", ") ?? "<anonymous>",
                kind: runtime.kind,
                state: runtime.state,
                cancellable: runtime.cancellable
            )
        }.sorted {
            ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString)
        }
    }

    @discardableResult
    public func cancelTask(id: UUID) -> Bool {
        for value in stack + variables.values {
            if case .task(let task) = value, task.identity == id {
                task.cancel()
                return true
            }
            if case .timer(let timer) = value, timer.identity == id {
                timer.stop()
                return true
            }
        }
        if let task = context.pendingTasks.first(where: { $0.identity == id }) {
            task.cancel()
            return true
        }
        if let timer = context.pendingTimers.first(where: { $0.identity == id }) {
            timer.stop()
            return true
        }
        return false
    }

    public func sessionSnapshotData(name: String? = nil) throws -> Data {
        try SessionSnapshotCodec.encode(
            name: name, stack: stack, variables: variables, context: context,
            importRoot: importRoot, sourceURL: sourceURL
        )
    }

    public init(restoringSession data: Data) throws {
        let decoded = try SessionSnapshotCodec.decode(data)
        stack = decoded.stack
        variables = decoded.variables
        context = decoded.context
        importRoot = decoded.importRoot
        sourceURL = decoded.sourceURL
    }

    public static func sessionName(in data: Data) throws -> String? {
        try SessionSnapshotCodec.decode(data).name
    }
}

public struct SourceLocation: Hashable, Sendable {
    public let line: Int
    public let column: Int
}

public struct SourceSpan: Equatable, Sendable {
    public let start: SourceLocation
    public let end: SourceLocation
}

/// Executes an immutable source snapshot, pausing between complete instructions.
public struct ExecutionSession: Sendable {
    fileprivate var parser: Parser
    public private(set) var output = ""
    public private(set) var error: LanguageError?
    public private(set) var lastInstruction: SourceSpan?

    public var stack: [Value] { parser.stack.values }
    public var variables: [String: Value] { parser.variables }
    public var failureLocation: SourceLocation? {
        error.map { SourceLocation(line: $0.line, column: $0.column) }
    }

    public struct ResumableSnapshot: Sendable {
        public let stack: [Value]
        public let variables: [String: Value]
        public let output: String
        public let error: LanguageError?
        public let location: SourceLocation?
        public let callStack: [String]
        public let sourceURL: URL?
        public let handledErrors: [LanguageError]
        public let instruction: Int
        public let depth: Int
        public let isFinished: Bool
    }

    /// Replays an immutable source snapshot to an instruction boundary, including
    /// instructions nested inside calls. Ordinary interpretation does not use this
    /// path and keeps its existing execution strategy.
    public struct ResumableExecutionSession: Sendable {
        private let source: String
        private let importRoot: URL?
        private let sourceURL: URL?
        private let allowsFrontmatter: Bool
        public private(set) var snapshot: ResumableSnapshot

        public init(
            source: String, importRoot: URL? = nil, sourceURL: URL? = nil,
            allowsFrontmatter: Bool = false
        ) {
            self.source = source
            self.importRoot = importRoot
            self.sourceURL = sourceURL
            self.allowsFrontmatter = allowsFrontmatter
            snapshot = ResumableExecutionSession.replay(
                source: source, importRoot: importRoot,
                sourceURL: sourceURL, allowsFrontmatter: allowsFrontmatter, goal: .initial
            )
        }

        public mutating func stepInto() {
            snapshot = Self.replay(
                source: source, importRoot: importRoot, sourceURL: sourceURL,
                allowsFrontmatter: allowsFrontmatter,
                goal: .after(
                    instruction: snapshot.instruction, depth: snapshot.depth, relation: .any
                )
            )
        }

        public mutating func stepOver() {
            snapshot = Self.replay(
                source: source, importRoot: importRoot, sourceURL: sourceURL,
                allowsFrontmatter: allowsFrontmatter,
                goal: .after(
                    instruction: snapshot.instruction, depth: snapshot.depth, relation: .sameOrOuter
                )
            )
        }

        public mutating func stepOut() {
            snapshot = Self.replay(
                source: source, importRoot: importRoot, sourceURL: sourceURL,
                allowsFrontmatter: allowsFrontmatter,
                goal: .after(
                    instruction: snapshot.instruction, depth: snapshot.depth, relation: .outer
                )
            )
        }

        public mutating func runToLine(_ line: Int) {
            snapshot = Self.replay(
                source: source, importRoot: importRoot, sourceURL: sourceURL,
                allowsFrontmatter: allowsFrontmatter,
                goal: .line(line, after: snapshot.instruction)
            )
        }

        public mutating func continueExecution() {
            snapshot = Self.replay(
                source: source, importRoot: importRoot,
                sourceURL: sourceURL, allowsFrontmatter: allowsFrontmatter, goal: .finish
            )
        }

        private static func replay(
            source: String, importRoot: URL?, sourceURL: URL?,
            allowsFrontmatter: Bool, goal: ReplayGoal
        ) -> ResumableSnapshot {
            let trace = DebuggerTrace(goal: goal, sourceURL: sourceURL)
            return DebuggerTrace.withValue(trace) {
                executeReplay(
                    trace: trace, source: source, importRoot: importRoot,
                    sourceURL: sourceURL, allowsFrontmatter: allowsFrontmatter
                )
            }
        }

        private static func executeReplay(
            trace: DebuggerTrace, source: String, importRoot: URL?,
            sourceURL: URL?, allowsFrontmatter: Bool
        ) -> ResumableSnapshot {
            var context = FunctionContext()
            var parser = Parser(
                source: source, stack: [], context: context,
                importBase: importRoot, sourceURL: sourceURL,
                allowingFrontmatter: allowsFrontmatter, debugging: true
            )
            var output = ""
            var failure: LanguageError?
            if parser.lexicalError == nil {
                do {
                    while let next = parser.nextPosition {
                        parser.position = next
                        parser.instructionStart = next
                        try parser.executeInstructionDebug(output: &output)
                    }
                } catch {
                    if trace.paused == nil { failure = error }
                }
            } else {
                failure = parser.lexicalError
            }
            if let paused = trace.paused { return paused }
            context = parser.context
            context.collect(stack: parser.stack.values)
            return ResumableSnapshot(
                stack: parser.stack.values,
                variables: parser.variables,
                output: output,
                error: failure,
                location: failure.map { SourceLocation(line: $0.line, column: $0.column) },
                callStack: failure == nil ? [] : trace.lastCallStack,
                sourceURL: failure == nil ? sourceURL : trace.lastSourceURL,
                handledErrors: context.handledErrors,
                instruction: trace.instruction,
                depth: failure == nil ? 0 : trace.lastDepth,
                isFinished: failure != nil || parser.nextPosition == nil
            )
        }
    }

    enum ReplayRelation: Sendable {
        case any, sameOrOuter, outer
    }

    enum ReplayGoal: Sendable {
        case initial
        case after(instruction: Int, depth: Int, relation: ReplayRelation)
        case line(Int, after: Int)
        case finish
    }

    final class DebuggerTrace: @unchecked Sendable {
        private static let threadKey = "Sigils.DebuggerTrace.current"
        static var current: DebuggerTrace? {
            Thread.current.threadDictionary[threadKey] as? DebuggerTrace
        }

        static func withValue<Result>(
            _ trace: DebuggerTrace, _ operation: () -> Result
        ) -> Result {
            let dictionary = Thread.current.threadDictionary
            let previous = dictionary[threadKey]
            dictionary[threadKey] = trace
            defer {
                if let previous { dictionary[threadKey] = previous }
                else { dictionary.removeObject(forKey: threadKey) }
            }
            return operation()
        }
        private var goal: ReplayGoal
        private var frames: [String] = []
        private var functionSources: [UUID: URL] = [:]
        private var sourceStack: [URL?]
        private(set) var instruction = 0
        private(set) var paused: ResumableSnapshot?
        private(set) var lastSourceURL: URL?
        private(set) var lastCallStack: [String] = []
        private(set) var lastDepth = 0

        init(goal: ReplayGoal, sourceURL: URL?) {
            self.goal = goal
            sourceStack = [sourceURL]
        }

        fileprivate func visit(
            parser: Parser, output: String
        ) throws(LanguageError) {
            if Task.isCancelled {
                paused = makeSnapshot(
                    parser: parser, output: output, location: parser.locations[parser.position],
                    depth: parser.context.activeCalls.count + frames.count
                )
                throw LanguageError(
                    code: .invalidContext, line: parser.locations[parser.position].line,
                    column: parser.locations[parser.position].column,
                    message: "Debugger cancelled"
                )
            }
            instruction += 1
            let depth = parser.context.activeCalls.count + frames.count
            let location = parser.locations[parser.position]
            lastSourceURL = sourceStack.last ?? nil
            lastCallStack = parser.context.activeCalls.compactMap(\.name) + frames
            lastDepth = depth
            let shouldPause: Bool
            switch goal {
            case .initial:
                shouldPause = true
            case .after(let previous, let previousDepth, let relation):
                guard instruction > previous else {
                    shouldPause = false
                    break
                }
                switch relation {
                case .any: shouldPause = true
                case .sameOrOuter: shouldPause = depth <= previousDepth
                case .outer: shouldPause = depth < previousDepth
                }
            case .line(let line, let after):
                shouldPause = instruction > after && depth == 0 && location.line >= line
            case .finish:
                shouldPause = false
            }
            guard shouldPause else { return }
            paused = makeSnapshot(
                parser: parser, output: output, location: location, depth: depth
            )
            throw LanguageError(
                code: .invalidContext, line: location.line, column: location.column,
                message: "Debugger pause"
            )
        }

        private func makeSnapshot(
            parser: Parser, output: String, location: SourceLocation, depth: Int
        ) -> ResumableSnapshot {
            ResumableSnapshot(
                stack: parser.stack.values,
                variables: parser.variables,
                output: output,
                error: nil,
                location: location,
                callStack: parser.context.activeCalls.compactMap(\.name) + frames,
                sourceURL: sourceStack.last ?? nil,
                handledErrors: parser.context.handledErrors,
                instruction: instruction,
                depth: depth,
                isFinished: false
            )
        }

        func enterFrame(_ name: String) {
            frames.append(name)
        }

        func exitFrame() {
            _ = frames.popLast()
        }

        func register(_ function: FunctionValue, sourceURL: URL?) {
            register(function.identity, sourceURL: sourceURL)
        }

        func register(_ identity: UUID, sourceURL: URL?) {
            if let sourceURL { functionSources[identity] = sourceURL }
        }

        func sourceURL(for function: FunctionValue) -> URL? {
            functionSources[function.identity]
        }

        func sourceURL(for identity: UUID) -> URL? {
            functionSources[identity]
        }

        var currentSourceURL: URL? { sourceStack.last ?? nil }

        func enterSource(_ sourceURL: URL?) {
            sourceStack.append(sourceURL)
        }

        func exitSource() {
            if sourceStack.count > 1 { sourceStack.removeLast() }
        }
    }
    public var nextLocation: SourceLocation? {
        guard error == nil, let position = parser.nextPosition else { return nil }
        return parser.locations[position]
    }
    public var isFinished: Bool { nextLocation == nil }
    /// Import-time library output accumulated so far.
    public var diagnostics: String { parser.context.diagnostics }
    /// Recoverable errors handled so far.
    public var handledErrors: [LanguageError] { parser.context.handledErrors }
    public var warnings: String {
        handledErrors.map { "warning: \($0.description)\n" }.joined()
    }

    public init(
        source: String, importRoot: URL? = nil, sourceURL: URL? = nil,
        allowsFrontmatter: Bool = false
    ) {
        self.init(
            source: source, stack: [], context: FunctionContext(),
            importRoot: importRoot, sourceURL: sourceURL, allowsFrontmatter: allowsFrontmatter
        )
    }

    fileprivate init(
        source: String, stack: [Value], context: FunctionContext, importRoot: URL? = nil,
        sourceURL: URL? = nil, allowsFrontmatter: Bool = false
    ) {
        parser = Parser(
            source: source, stack: stack, context: context, importBase: importRoot,
            sourceURL: sourceURL, allowingFrontmatter: allowsFrontmatter
        )
    }

    /// Returns only this instruction's output; `output` retains the complete run.
    @discardableResult
    public mutating func step() -> ExecutionResult {
        guard !isFinished else { return ExecutionResult(output: "", error: error) }
        if let lexicalError = parser.lexicalError {
            self.error = lexicalError
            return ExecutionResult(output: "", error: lexicalError)
        }
        parser.skipWhitespace()
        parser.instructionStart = parser.position
        let start = parser.locations[parser.position]
        var emitted = ""
        do {
            try parser.executeInstruction(output: &emitted)
            try parser.drainTimerCallbacks(output: &emitted)
            if parser.nextPosition == nil {
                try parser.drainPendingTasks(output: &emitted)
            }
        } catch { self.error = error }
        lastInstruction = SourceSpan(start: start, end: parser.locations[parser.position])
        output += emitted
        return ExecutionResult(
            output: emitted, error: error, handledErrors: parser.context.handledErrors
        )
    }
}

fileprivate struct LoopFrame: Sendable {
    let label: String?
    let repeating: Bool
}

fileprivate enum LoopTransfer: Sendable {
    case stop(Int)
    case restart(Int)

    var target: Int {
        switch self {
        case .stop(let target), .restart(let target): return target
        }
    }
}

internal enum IndexSelector: Sendable {
    case scalar(Double)
    case slice(start: Double, width: Double)
}

fileprivate struct ExpressionEvaluation {
    let values: [Value]
    let segmentStart: Int
    var consumedPositions: Set<Int> = []
    var popCount = 0

    init(stack: EvaluationStack) {
        values = stack.values
        segmentStart = stack.segmentStart
    }
}

fileprivate struct LoopConfiguration {
    let savedStart: Int
    let finish: Int
    let start: Int
    let end: Int
    let separator: Int?
    let repeating: Bool
    let sharedStack: Bool
    let label: String?
    let batchSize: Int
    let returns: FunctionValue.FunctionOutputs
    let source: [Value]
}

fileprivate enum ErrorRecovery {
    case value(ParsedExpression)
    case callable(FunctionValue)
    case reference(Range<Int>)
    case eager(Value)
}

fileprivate extension RegisteredErrorHandler {
    var recovery: ErrorRecovery {
        switch self {
        case .callable(let function): return .callable(function)
        case .value(let value): return .value(.literal(value, 0))
        }
    }
}

fileprivate indirect enum StructExecutionContext: Sendable {
    case seed(StructDefinition, RecordValue)
    case method(StructValue)
}

fileprivate final class PreparedMethodCall {
    let function: FunctionValue
    let receiver: StructValue

    init(function: FunctionValue, receiver: StructValue) {
        self.function = function
        self.receiver = receiver
    }
}

fileprivate struct PreparedFunctionFallback {
    let callStart: Int
    let optionsEnd: Int
    let suppliedOptions: RecordValue
    let optionsAttached: Bool
    let methodGateMiss: Bool
}

fileprivate struct PreparedInvocation {
    let function: FunctionValue
    let callback: FunctionValue?
    let isSelfCall: Bool
}

fileprivate struct DispatchGateMatch {
    let specificity: Int
    let captures: [String: Value]
}

fileprivate enum PreparedInvocationResult {
    case called(FunctionValue.FunctionOutputs)
    case invocation(PreparedInvocation)
}

fileprivate enum PreparedStructCall {
    case notFound
    case cast
    case method(PreparedMethodCall)
    case fallback(PreparedFunctionFallback)
}

fileprivate enum StructCallResult {
    case notFound
    case called(FunctionValue.FunctionOutputs)
    case fallback(PreparedFunctionFallback)
}

fileprivate struct Parser: Sendable {
    private static let parseNumberIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C001"
    )!
    private static let tryParseNumberIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C002"
    )!
    private static let toStringIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C004"
    )!
    private static let randomIntIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C005"
    )!
    private static let bytesFromArrayIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C040"
    )!
    private static let bytesToArrayIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C041"
    )!
    private static let bytesEncodeUTF8Identity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C042"
    )!
    private static let bytesDecodeUTF8Identity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C043"
    )!
    private static let coerceBytesIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C044"
    )!
    private static let collectionTuplesIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C070"
    )!
    private static let collectionZipIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C071"
    )!
    private static let lowercaseStringIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C072"
    )!
    private static let parseJSONIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C080"
    )!
    private static let tryParseJSONIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C081"
    )!
    private static let stringifyJSONIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C082"
    )!
    private static let delayIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C020"
    )!
    private static let intervalIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C021"
    )!
    private static let httpGetIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C030"
    )!
    private static let httpRequestIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C031"
    )!
    private static let tcpListenIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C050"
    )!
    private static let tcpConnectIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C051"
    )!
    private static let compileRegexIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C010"
    )!
    private static let regexIsMatchIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C011"
    )!
    private static let regexFirstMatchIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C012"
    )!
    private static let regexMatchesIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C013"
    )!
    private static let regexSplitIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C014"
    )!
    private static let regexReplaceIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C015"
    )!
    private static let regexReplaceAllIdentity = UUID(
        uuidString: "1E9D70F1-B1A5-4C20-84E3-A5D3D8D7C016"
    )!
    let characters: [Character]
    let locations: [SourceLocation]
    let debugging: Bool
    var position = 0
    var stack: EvaluationStack
    var context: FunctionContext
    let scopeID: Int
    let taskOwner: UUID?
    /// Directory this source resolves relative imports against; nil means the
    /// process working directory (REPL and STDIN programs).
    let importBase: URL?
    let sourceURL: URL?
    let lexicalError: LanguageError?
    /// Names bound at this parser's scope by export-marked definitions.
    var exportedNames: Set<String> = []
    var exportedValues: [String: Value] = [:]
    let exportsRuneValues: Bool
    var variables: [String: Value] {
        // Scope IDs are allocated internally and remain live for the active parser.
        context.scopes[scopeID]!.bindings
    }
    var instructionStart = 0
    var controlDepth = 0
    var loops: [LoopFrame] = []
    var loopTransfer: LoopTransfer?
    var pendingOutput = ""
    var structContext: StructExecutionContext?
    var pendingRecoveryStack: [Value]?
    var pendingRecoveryOutputs: FunctionValue.FunctionOutputs?
    var contextualInvocationSignature: (
        FunctionValue.FunctionInputs, FunctionValue.FunctionOutputs
    )?
    var allowsPartialAnonymousCall = false

    init(
        source: String, stack: [Value], context: FunctionContext,
        importBase: URL? = nil, sourceURL: URL? = nil, scopeID: Int = 0,
        allowingFrontmatter: Bool = false, debugging: Bool = false,
        exportsRuneValues: Bool = false, taskOwner: UUID? = nil
    ) {
        let sanitized = sanitizeSource(source, allowingFrontmatter: allowingFrontmatter)
        characters = sanitized.characters
        locations = sanitized.locations
        self.debugging = debugging
        lexicalError = sanitized.error.map {
            LanguageError(
                code: $0.code, line: $0.line, column: $0.column,
                message: $0.message, sourceURL: sourceURL
            )
        }
        self.stack = EvaluationStack(stack)
        var initializedContext = context
        if !initializedContext.hasRootDocument {
            initializedContext.hasRootDocument = true
            initializedContext.rootDocumentURL = sourceURL
        }
        self.context = initializedContext
        self.importBase = importBase
        self.sourceURL = sourceURL
        self.scopeID = scopeID
        self.taskOwner = taskOwner
        self.exportsRuneValues = exportsRuneValues
    }

    init(
        body: FunctionBody, stack: EvaluationStack, context: FunctionContext,
        scopeID: Int, debugging: Bool = false, taskOwner: UUID? = nil
    ) {
        characters = body.characters
        locations = body.locations
        self.stack = stack
        self.context = context
        importBase = body.base
        lexicalError = nil
        self.scopeID = scopeID
        self.taskOwner = taskOwner
        self.debugging = debugging
        exportsRuneValues = false
        sourceURL = body.sourceURL
    }

    var nextPosition: Int? {
        if lexicalError != nil { return position }
        var next = position
        while next < characters.count, characters[next].isWhitespace {
            next += 1
        }
        return next < characters.count ? next : nil
    }

    mutating func executeInstruction(output: inout String) throws(LanguageError) {
        defer {
            output += pendingOutput
            pendingOutput = ""
        }
        try instruction(output: &output)
    }

    mutating func executeInstructionDebug(
        output: inout String
    ) throws(LanguageError) {
        try ExecutionSession.DebuggerTrace.current?.visit(parser: self, output: output)
        try executeInstruction(output: &output)
    }

    mutating func instruction(output: inout String) throws(LanguageError) {
        switch characters[position] {
        case ".":
            try dotInstruction()
        case "[", "{", ":", "#", "`":
            try pushValueInstruction()
        case "(":
            if position + 1 < characters.count, characters[position + 1] == "$" {
                try recoveryBoundary(output: &output)
            } else if position + 3 < characters.count, characters[position + 1] == "?",
                      characters[position + 2] == ":", characters[position + 3] == ":",
                      isRootQueryEnd(at: position + 4) {
                try rootConditional(output: &output)
            } else if position + 1 < characters.count, characters[position + 1] == "?" {
                _ = try conditional(output: &output)
            } else if try looksLikeTupleLiteral() {
                try pushTupleLiteral()
            } else {
                try loop(segmentInput: false, output: &output)
            }
        case "?":
            position += 1
            if isRootQueryEnd(at: position + 2) && position + 1 < characters.count,
               characters[position] == ":", characters[position + 1] == ":" {
                position += 2
                stack.append(.boolean(isRootExecution))
                return
            }
            if position < characters.count, characters[position] == "[" {
                try loopTest()
            } else if position < characters.count, characters[position] == "#" {
                try conformsTo()
            } else if position < characters.count, characters[position] == "!" {
                position += 1
                guard let value = stack.popLast() else {
                    throw error("Task state inspection needs a value", code: .stackUnderflow)
                }
                if case .task(let task) = value {
                    stack.append(.taskState(TaskState(rawValue: task.state)!))
                } else if case .timer(let timer) = value {
                    stack.append(.taskState(TaskState(rawValue: timer.status)!))
                } else if case .tcpListener(let listener) = value {
                    stack.append(.taskState(TaskState(rawValue: listener.status)!))
                } else {
                    stack.append(value)
                    throw error(
                        "Task state inspection requires a task, timer, or TCP listener",
                        code: .typeError
                    )
                }
            } else if position < characters.count, characters[position] == "|" {
                position += 1
                stack.append(.boolean(stack.values.last == .boundary))
            } else if position < characters.count, characters[position] == "@" {
                try accessStack(consuming: false)
            } else if position + 1 < characters.count,
                      characters[position] == "-", characters[position + 1] == ">" {
                try store(consuming: false)
            } else if position < characters.count,
                      isIdentifierStart(characters[position]) || characters[position] == ":" {
                position -= 1
                stack.append(try evaluateExpression(try existenceExpression()))
            } else {
                throw error("Peek must modify attached storage or stack access: ?->x or ?@0")
            }
        case "@":
            try accessStack(consuming: true)
        case "^":
            try accessSequence()
        case "-" where position + 1 < characters.count && characters[position + 1] == ">":
            try store(consuming: true)
        case "-" where position + 1 < characters.count && isDigit(characters[position + 1]):
            try pushValueInstruction()
        case "/" where startsRegexLiteral():
            try pushValueInstruction()
        case "+", "-", "*", "/":
            try applyPostfixOperation()
        case "|" where position + 1 < characters.count && characters[position + 1] == "|":
            try applyPostfixOperation()
        case "|" where position + 1 < characters.count && characters[position + 1] == "!":
            position += 1
            try call(segmentInput: true, output: &output)
        case "|" where position + 1 < characters.count && characters[position + 1] == "(":
            position += 1
            try loop(segmentInput: true, output: &output)
        case "|":
            try collectSegment()
        case ",":
            try composeTuple()
        case "&" where position + 1 < characters.count && characters[position + 1] == "!":
            try inlineScript(output: &output)
        case "&" where position + 1 < characters.count
            && (isIdentifierStart(characters[position + 1]) || characters[position + 1] == ":"):
            try importLibrary()
        case "<" where position + 1 < characters.count && characters[position + 1] == "|":
            try expandArray()
        case "<" where position + 1 < characters.count && characters[position + 1] == "-":
            try discardStackValue()
        case "<", ">", "=", "&":
            try applyPostfixOperation()
        case "!":
            try call(segmentInput: false, output: &output)
        case "$":
            if case .task = stack.last {
                let handler = try errorRecoveryClause(output: &output)
                guard case .task(let task) = stack.last else {
                    preconditionFailure("Task receiver changed")
                }
                let recovery: TaskRecovery
                switch handler {
                case .callable(let callback):
                    let prepared = try adapting(
                        callback, inputs: .fixed(1), outputs: .fixed(1),
                        role: "Task failure callback"
                    )
                    recovery = .callback(TaskCallback(plan: TaskExecutionPlan(
                        function: prepared,
                        capturedScopes: taskCapturedScopes(from: prepared.parentScope)
                    )))
                case .value(let expression):
                    let value = try evaluateExpression(expression)
                    if case .function(let callback) = value {
                        let prepared = try adapting(
                            callback, inputs: .fixed(1), outputs: .fixed(1),
                            role: "Task failure callback"
                        )
                        recovery = .callback(TaskCallback(plan: TaskExecutionPlan(
                            function: prepared,
                            capturedScopes: taskCapturedScopes(from: prepared.parentScope)
                        )))
                    } else {
                        recovery = .value(value)
                    }
                case .eager(let value):
                    recovery = .value(value)
                case .reference:
                    throw error("Task failure reference handlers are not supported yet",
                                code: .typeError)
                }
                task.attachFailureRecovery(recovery)
                _ = stack.popLast()
                try drainTimerCallbacks(output: &output)
            } else {
                try registerErrorHandler()
            }
        case "~":
            try defaultValue(output: &output)
        default:
            try pushValueInstruction()
        }
    }

    mutating func pushTupleLiteral() throws(LanguageError) {
        stack.append(try evaluateExpression(tupleExpression(depth: 0)))
    }

    mutating func dotInstruction() throws(LanguageError) {
        if position > 0,
           isIdentifierStart(characters[position - 1]) || isDigit(characters[position - 1])
            || characters[position - 1] == ")" || characters[position - 1] == "]"
            || characterStartsWithQuote(characters[position - 1]) {
            try accessField()
        } else {
            try pushValueInstruction()
        }
    }

    // Value construction must finish before recursive dispatch retains this frame.
    mutating func pushValueInstruction() throws(LanguageError) {
        switch characters[position] {
        case "`":
            stack.append(try fencedLiteral())
        case ".":
            if position + 1 < characters.count,
               (characters[position + 1] == "("
                    || characterStartsWithQuote(characters[position + 1])) {
                let expression = try symbolExpression(depth: 0)
                stack.append(try evaluateExpression(expression))
                return
            }
            let start = position
            let name = try dotName()
            let value = try dotValue(name)
            if name == "type", position < characters.count, characters[position] == "#" {
                guard case .structType(let definition) = value else {
                    throw error(".type is not a struct", code: .typeError)
                }
                let input = try structInputExpression(depth: 0)
                try constructWithRecovery(
                    type: .literal(.structType(definition), start), input: input, start: start
                )
            } else {
                stack.append(value)
            }
        case "[":
            let expression = try bracketedExpression(depth: 0)
            stack.append(try evaluateExpression(expression))
        case "#":
            if position + 1 < characters.count, characters[position + 1] == "<" {
                stack.append(.shape(try shapeLiteral(depth: 0)))
            } else if position + 1 < characters.count, characters[position + 1] == "(" {
                let expression = try recordExpression(depth: 0)
                stack.append(try evaluateExpression(expression))
            } else {
                try cardinality()
            }
        case "{":
            if position + 1 < characters.count, characters[position + 1] == "$" {
                let definition = try errorDefinition()
                try bind(.errorType(definition), named: definition.name, in: scopeID)
                return
            }
            if position + 1 < characters.count, characters[position + 1] == "." {
                let result = try enumDefinition()
                let value = Value.type(.enumeration(result.definition))
                try bind(value, named: result.definition.name, in: scopeID)
                if result.exported {
                    exportValue(value, named: result.definition.name)
                }
                return
            }
            if position + 1 < characters.count, characters[position + 1] == "#" {
                let result = try structDefinition()
                let definition = result.definition
                try bind(.structType(definition), named: definition.name, in: scopeID)
                if result.exported {
                    exportValue(.structType(definition), named: definition.name)
                }
                return
            }
            let function = try functionDefinition()
            if let name = function.name {
                if function.isFenceConstructor,
                   LanguageType.primitiveBindings[name] != nil {
                    // Fence constructors have their own lookup path and may share
                    // a spelling with a primitive type.
                } else {
                    var stored = function
                    if case .function(let existing) =
                        context.scopes[scopeID]?.bindings[name],
                       existing.dispatchGate != nil || function.dispatchGate != nil
                            || !existing.overloads.isEmpty {
                        stored = grouping(
                            existing.dispatchCandidates + [function], from: function
                        )
                    }
                    try bind(.function(stored), named: name, in: scopeID)
                }
                if function.exported {
                    exportedNames.insert(name)
                    let value = context.scopes[scopeID]?.bindings[name]
                        ?? .function(function)
                    exportValue(value, named: name)
                }
            } else {
                stack.append(.function(function))
            }
        case ":":
            let reference = try scopedName()
            do {
                stack.append(try variable(named: reference.name, in: reference.scope))
            } catch let failure where failure.code == .undefinedVariable
                && position < characters.count && characters[position] == "~" {
                stack.append(.null)
            }
        case "%":
            if case .task = stack.last {
                guard let callback = try callbackClause() else {
                    throw error("Task completion requires an attached callback", code: .typeError)
                }
                let prepared = try adapting(
                    callback, inputs: .fixed(1), outputs: .fixed(0),
                    role: "Task callback"
                )
                guard case .task(let task) = stack.last else {
                    preconditionFailure("Task receiver changed")
                }
                task.attachDeferredSuccessCallback(TaskCallback(plan: TaskExecutionPlan(
                    function: prepared,
                    capturedScopes: taskCapturedScopes(from: prepared.parentScope)
                )))
                _ = stack.popLast()
            } else {
                try applyPostfixModulo()
            }
        default:
            if isURIStart(in: characters, at: position) {
                let uri = try uriLiteral()
                if uri == "stdio://in" {
                    stack.append(.stdioHandle(.input))
                } else if uri == "stdio://out" {
                    stack.append(.stdioHandle(.output))
                } else if uri == "stdio://err" {
                    stack.append(.stdioHandle(.error))
                } else {
                    stack.append(.resource(ResourceLocation(uri, baseURL: importBase)))
                }
            } else if isIdentifierStart(characters[position]) {
                let start = position
                let reference: (value: Value, path: String)
                do {
                    reference = try parseValueReference()
                } catch let failure where failure.code == .undefinedVariable
                    && position < characters.count && characters[position] == "~" {
                    stack.append(.null)
                    return
                }
                let value = sameNamedTypeExport(
                    of: reference.value,
                    named: reference.path.split(separator: ":").last.map(String.init) ?? reference.path
                ) ?? reference.value
                if position < characters.count, characters[position] == "#",
                   (isStructTarget(value) || isShapeTarget(value) || isFenceTemplate(value)) {
                    let input = try structInputExpression(depth: 0)
                    try constructWithRecovery(
                        type: .literal(value, start), input: input, start: start
                    )
                    return
                }
                stack.append(value)
            } else {
                stack.append(try scalar())
            }
        }
    }

    func grouping(
        _ candidates: [FunctionValue], from representative: FunctionValue
    ) -> FunctionValue {
        FunctionValue(
            identity: representative.identity, name: representative.name,
            isFenceConstructor: representative.isFenceConstructor,
            exported: representative.exported, inputs: representative.inputs,
            copiesInputs: representative.copiesInputs,
            outputs: representative.outputs, options: representative.options,
            optionsPrepared: representative.optionsPrepared,
            callback: representative.callback,
            dispatchGate: representative.dispatchGate,
            body: representative.body, captured: representative.captured,
            parentScope: representative.parentScope, overloads: candidates
        )
    }

    @discardableResult
    mutating func call(
        segmentInput: Bool, output: inout String
    ) throws(LanguageError) -> FunctionValue.FunctionOutputs {
        pendingRecoveryStack = nil
        pendingRecoveryOutputs = nil
        do {
            let outputs = try callCore(segmentInput: segmentInput, output: &output)
            if advanceToRecoveryClause() {
                _ = try errorRecoveryClause(output: &output)
            }
            return outputs
        } catch let failure {
            if failure.recoverable, advanceToRecoveryClause() {
                let recovery = try errorRecoveryClause(output: &output)
                try recover(
                    from: failure, using: recovery,
                    outputs: pendingRecoveryOutputs ?? .fixed(1), output: &output
                )
                return pendingRecoveryOutputs ?? .fixed(1)
            }
            if failure.recoverable, advanceToDefaultClause(),
               let recovery = try deferredRecoveryAfterDefault(output: &output) {
                try recover(
                    from: failure, using: recovery,
                    outputs: pendingRecoveryOutputs ?? .fixed(1), output: &output
                )
                return pendingRecoveryOutputs ?? .fixed(1)
            }
            if failure.recoverable,
               let handler = localErrorHandler(for: failure.identifier, in: scopeID) {
                try recover(
                    from: failure, using: handler.recovery,
                    outputs: pendingRecoveryOutputs ?? .fixed(1), output: &output
                )
                return pendingRecoveryOutputs ?? .fixed(1)
            }
            throw failure
        }
    }

    mutating func advanceToCallbackClause() {
        let original = position
        skipWhitespace()
        guard position + 1 < characters.count, characters[position] == "%" else {
            position = original
            return
        }
        let operand = characters[position + 1]
        if operand != "{", operand != ":", !isIdentifierStart(operand) {
            position = original
        }
    }

    mutating func advanceToRecoveryClause() -> Bool {
        let original = position
        skipWhitespace()
        guard position < characters.count, characters[position] == "$",
              !looksLikeRegisteredHandler(at: position, before: characters.count) else {
            position = original
            return false
        }
        return true
    }

    mutating func advanceToDefaultClause() -> Bool {
        let original = position
        skipWhitespace()
        guard position < characters.count, characters[position] == "~" else {
            position = original
            return false
        }
        return true
    }

    mutating func constructWithRecovery(
        type: ParsedExpression, input: ParsedExpression, start: Int
    ) throws(LanguageError) {
        pendingRecoveryStack = stack.values
        pendingRecoveryOutputs = .fixed(1)
        do {
            let value = try evaluateExpression(.structConstruction(type, input, start))
            if advanceToRecoveryClause() {
                var output = pendingOutput
                pendingOutput = ""
                _ = try errorRecoveryClause(output: &output)
                pendingOutput = output
            }
            stack.append(value)
        } catch let failure {
            if failure.recoverable, advanceToRecoveryClause() {
                var recoveryOutput = pendingOutput
                pendingOutput = ""
                let recovery = try errorRecoveryClause(output: &recoveryOutput)
                var output = recoveryOutput
                try recover(
                    from: failure, using: recovery,
                    outputs: .fixed(1), output: &output
                )
                pendingOutput = output
                return
            }
            if failure.recoverable,
               let handler = exactErrorHandler(for: failure.identifier, in: scopeID) {
                var output = pendingOutput
                pendingOutput = ""
                try recover(
                    from: failure, using: handler.recovery,
                    outputs: .fixed(1), output: &output
                )
                pendingOutput = output
                return
            }
            throw failure
        }
    }

    @discardableResult
    mutating func callCore(
        segmentInput: Bool, output: inout String
    ) throws(LanguageError) -> FunctionValue.FunctionOutputs {
        if position + 1 < characters.count, characters[position + 1] == "%" {
            return try detachedCall(segmentInput: segmentInput)
        }
        if position + 1 < characters.count, characters[position + 1] == "-" {
            position += 2
            guard let receiver = stack.popLast() else {
                throw error("Cancellation needs a task or timer", code: .stackUnderflow)
            }
            if case .task(let task) = receiver { task.cancel() }
            else if case .timer(let timer) = receiver { timer.stop() }
            else if case .tcpListener(let listener) = receiver { listener.stop() }
            else {
                stack.append(receiver)
                throw error(
                    "Cancellation requires a task, timer, or TCP listener",
                    code: .typeError
                )
            }
            return .fixed(0)
        }
        if position + 1 < characters.count, characters[position + 1] == "$" {
            pendingRecoveryStack = stack.values
            pendingRecoveryOutputs = .fixed(1)
            try raiseError()
            return .shared
        }
        if position + 1 == characters.count || characters[position + 1].isWhitespace
            || characters[position + 1] == "}" || characters[position + 1] == ")" {
            return try callStackValue(segmentInput: segmentInput, output: &output)
        }
        if position + 2 < characters.count, characters[position + 1] == "!",
           isIdentifierStart(characters[position + 2]) {
            return try callSelfMethod(segmentInput: segmentInput, output: &output)
        }
        let isSelfCall = position + 1 < characters.count && characters[position + 1] == "!"
        if let outputs = try ioCall(segmentInput: segmentInput, output: &output) {
            return outputs
        }
        if let outputs = try taskMethodCall(segmentInput: segmentInput, output: &output) {
            return outputs
        }
        if let outputs = try timerMethodCall(segmentInput: segmentInput, output: &output) {
            return outputs
        }
        if let outputs = try tcpMethodCall(segmentInput: segmentInput, output: &output) {
            return outputs
        }
        if try taskConstructorCall(segmentInput: segmentInput) {
            return .fixed(1)
        }
        if try enumCall(segmentInput: segmentInput) {
            return .fixed(1)
        }
        if try shapeCall(segmentInput: segmentInput, output: &output) {
            return .shared
        }
        let prepared = try prepareNamedInvocation(
            segmentInput: segmentInput, output: &output, isSelfCall: isSelfCall
        )
        guard case .invocation(let prepared) = prepared else {
            if case .called(let outputs) = prepared { return outputs }
            return .shared
        }
        try resolveFunctionInputs(
            prepared.function, segmentInput: segmentInput, output: &output
        )
        if try invokeNativeIfNeeded(
            prepared.function, callback: prepared.callback, segmentInput: segmentInput,
            output: &output
        ) {
            return prepared.function.outputs
        }

        let registeredRecovery = !advanceToRecoveryClause()
        try invoke(
            prepared.function, callback: prepared.callback,
            segmentInput: segmentInput, output: &output,
            structContext: prepared.isSelfCall ? structContext : nil,
            registeredRecovery: registeredRecovery
        )
        return prepared.function.outputs
    }

    mutating func resolveFunctionInputs(
        _ function: FunctionValue, segmentInput: Bool, output: inout String
    ) throws(LanguageError) {
        guard !segmentInput else { return }
        switch function.inputs {
        case .fixed(let count):
            guard count <= stack.segmentCount else { return }
            let start = stack.count - count
            for index in start..<stack.count {
                if case .task(let task) = stack[index] {
                    stack[index] = try concreteTaskValue(task, output: &output)
                }
            }
        case .bounded:
            if case .task(let task) = stack.last {
                stack[stack.count - 1] = try concreteTaskValue(task, output: &output)
            }
        case .shared:
            break
        }
    }

    @inline(never)
    mutating func prepareNamedInvocation(
        segmentInput: Bool, output: inout String, isSelfCall: Bool
    ) throws(LanguageError) -> PreparedInvocationResult {
        var preparedFallback: PreparedFunctionFallback?
        if position + 1 < characters.count, isIdentifierStart(characters[position + 1]) {
            switch try structCall(segmentInput: segmentInput, output: &output) {
            case .called(let outputs):
                return .called(outputs)
            case .fallback(let fallback):
                preparedFallback = fallback
            case .notFound:
                break
            }
        }
        if let fallback = preparedFallback {
            position = fallback.callStart
        }
        var function: FunctionValue
        do {
            guard let resolved = try resolveCall(segmentInput: segmentInput, output: &output) else {
                return .called(.shared)
            }
            function = resolved
        } catch let failure where preparedFallback != nil && failure.code == .unknownFunction {
            throw error(
                "No struct method overload accepts the supplied options",
                code: preparedFallback?.methodGateMiss == true
                    ? .dispatchMatchError : .argumentError
            )
        }
        if let fallback = preparedFallback {
            position = fallback.optionsEnd
        }
        var suppliedOptions = preparedFallback.map {
            ($0.suppliedOptions, $0.optionsAttached)
        }
        if !function.overloads.isEmpty || function.dispatchGate != nil,
           suppliedOptions == nil,
           position < characters.count,
           characters[position] == "#" {
            let expression = try structInputExpression(depth: 0)
            guard case .record(let record) = try evaluateExpression(expression) else {
                throw error("Function options require a record", code: .argumentError)
            }
            suppliedOptions = (record, true)
        }
        if !function.overloads.isEmpty || function.dispatchGate != nil {
            do {
                function = try selectDispatchFunction(
                    from: function.dispatchCandidates,
                    supplied: suppliedOptions?.0 ?? RecordValue([:]),
                    optionsAttached: suppliedOptions?.1 ?? false,
                    segmentInput: segmentInput,
                    receiver: nil,
                    output: &output
                )
            } catch let failure {
                guard failure.code == .dispatchMatchError,
                      let name = function.name else { throw failure }
                let imported = importedExportCandidates(named: name).compactMap {
                    if case .function(let candidate) = $0 { return candidate }
                    return nil
                }
                guard imported.count <= 1 else {
                    throw error("Ambiguous name \(name) from imported runes",
                                code: .nameLookupError)
                }
                guard let fallback = imported.first else { throw failure }
                function = try selectDispatchFunction(
                    from: fallback.dispatchCandidates,
                    supplied: suppliedOptions?.0 ?? RecordValue([:]),
                    optionsAttached: suppliedOptions?.1 ?? false,
                    segmentInput: segmentInput,
                    receiver: nil,
                    output: &output
                )
            }
        }
        var preparedFunction = try prepareFunctionOptions(
            function, supplied: suppliedOptions, output: &output
        )
        if let (inputs, outputs) = contextualInvocationSignature {
            preparedFunction = completing(
                preparedFunction, inputs: inputs, outputs: outputs
            )
        }
        advanceToCallbackClause()
        let suppliedCallback = try callbackClause()
        let callbackNative = nativeFunction(for: preparedFunction.identity)
            .map {
                $0 == .delay || $0 == .interval || $0 == .httpGet
                    || $0 == .tcpConnect
            } ?? false
        if preparedFunction.callback == nil, suppliedCallback != nil, !callbackNative {
            throw error("Function \(preparedFunction.name ?? "value") does not accept a callback", code: .typeError)
        }
        let callback: FunctionValue?
        if let contract = preparedFunction.callback {
            guard let suppliedCallback else {
                throw error("Function \(preparedFunction.name ?? "value") requires callback %\(contract.name)",
                            code: .typeError)
            }
            callback = try adapting(
                suppliedCallback, inputs: contract.inputs, outputs: contract.outputs,
                role: "Callback \(contract.name)"
            )
        } else if callbackNative, let suppliedCallback {
            callback = try adapting(
                suppliedCallback, inputs: .fixed(1), outputs: .fixed(0),
                role: "Timer callback"
            )
        } else {
            callback = nil
        }
        pendingRecoveryOutputs = preparedFunction.outputs
        pendingRecoveryStack = try recoveryStack(
            after: preparedFunction, segmentInput: segmentInput
        )
        return .invocation(PreparedInvocation(
            function: preparedFunction, callback: callback, isSelfCall: isSelfCall
        ))
    }

    mutating func selectDispatchFunction(
        from candidates: [FunctionValue],
        supplied: RecordValue,
        optionsAttached: Bool,
        segmentInput: Bool,
        receiver: StructValue?,
        output: inout String
    ) throws(LanguageError) -> FunctionValue {
        let shapeMatches = candidates.filter {
            functionOptionsAcceptShape(
                $0, supplied: supplied, optionsAttached: optionsAttached
            )
        }
        if shapeMatches.isEmpty {
            throw error("No callable overload accepts the supplied options",
                        code: .argumentError)
        }
        var contractMatches = shapeMatches
        let compatibleInputs = contractMatches.filter {
            callableInputsCompatible(
                $0, segmentInput: segmentInput, receiverOnStack: false
            )
        }
        if !compatibleInputs.isEmpty { contractMatches = compatibleInputs }
        if contractMatches.count > 1 {
            let exact = contractMatches.filter {
                functionOptionMatchGrade($0, supplied: supplied) == .exact
            }
            if !exact.isEmpty { contractMatches = exact }
        }
        var matches: [(function: FunctionValue, gate: DispatchGateMatch)] = []
        for candidate in contractMatches {
            if let gate = try dispatchGateMatch(
                for: candidate, segmentInput: segmentInput,
                suppliedOptions: supplied, receiver: receiver,
                receiverOnStack: false
            ) {
                let captured = candidate.captured.merging(gate.captures) { _, _ in
                    return Value.null
                }
                let selected = FunctionValue(
                    identity: candidate.identity, name: candidate.name,
                    isFenceConstructor: candidate.isFenceConstructor,
                    exported: candidate.exported, inputs: candidate.inputs,
                    copiesInputs: candidate.copiesInputs, outputs: candidate.outputs,
                    options: candidate.options, optionsPrepared: candidate.optionsPrepared,
                    callback: candidate.callback, dispatchGate: nil,
                    body: candidate.body, captured: captured,
                    parentScope: candidate.parentScope
                )
                matches.append((selected, gate))
            }
        }
        let highest = matches.map(\.gate.specificity).max()
        let best = matches.filter { $0.gate.specificity == highest }
        guard best.count > 1 else {
            guard let found = best.first?.function else {
                throw error(
                    "No callable dispatch gate matches the call",
                    code: .dispatchMatchError
                )
            }
            return found
        }
        throw error("Multiple callable dispatch gates match", code: .ambiguousCall)
    }

    @inline(never)
    func recoveryStack(
        after function: FunctionValue, segmentInput: Bool
    ) throws(LanguageError) -> [Value] {
        var probe = self
        _ = try probe.functionInputStack(function, segmentInput: segmentInput)
        return probe.stack.values
    }

    mutating func taskConstructorCall(segmentInput: Bool) throws(LanguageError) -> Bool {
        guard position + 4 < characters.count,
              String(characters[(position + 1)...(position + 4)]) == "task",
              position + 5 == characters.count
                || !isIdentifierStart(characters[position + 5])
                && !isDigit(characters[position + 5]) else {
            return false
        }
        position += 5
        guard !segmentInput else {
            throw error("task does not accept segment input", code: .typeError)
        }
        guard position >= characters.count || characters[position] != "#" else {
            throw error("task does not declare options", code: .argumentError)
        }
        advanceToCallbackClause()
        guard let callback = try callbackClause() else {
            throw error("task requires an attached callback", code: .typeError)
        }
        guard callback.inputs != .shared,
              case .fixed(1) = callback.outputs else {
            throw error("Task callbacks require a private input signature and exactly one output",
                        code: .typeError)
        }
        let inputs = try functionInputStack(callback, segmentInput: false)
        let task = TaskValue(
            plan: TaskExecutionPlan(
                function: callback, capturedScopes: taskCapturedScopes(from: callback.parentScope)
            ),
            inputs: inputs.values
        )
        context.pendingTasks.append(task)
        stack.append(.task(task))
        pendingRecoveryOutputs = .fixed(1)
        return true
    }

    @inline(never)
    mutating func detachedCall(
        segmentInput: Bool
    ) throws(LanguageError) -> FunctionValue.FunctionOutputs {
        position += 1
        guard !segmentInput else {
            throw error("Detached invocation does not accept segment input", code: .typeError)
        }
        let function: FunctionValue
        if position + 1 < characters.count,
           !characters[position + 1].isWhitespace {
            guard let supplied = try callbackClause() else {
                throw error("Detached invocation requires a named or anonymous function",
                            code: .typeError)
            }
            function = supplied
        } else {
            guard let top = stack.last, case .function(let callable) = top else {
                throw error("Detached invocation requires a callable on the stack",
                            code: .typeError)
            }
            _ = stack.popLast()
            function = callable
            position += 1
        }
        let prepared = completing(function, inputs: .fixed(0), outputs: .fixed(1))
        guard case .fixed(let outputCount) = prepared.outputs, outputCount <= 1,
              prepared.inputs == .fixed(0)
                || prepared.inputs == .fixed(1)
                || prepared.inputs == .bounded else {
            throw error(
                "Detached tasks require a private input signature and zero or one output",
                code: .typeError
            )
        }
        let inputs = try functionInputStack(prepared, segmentInput: false)
        let task = TaskValue(
            plan: TaskExecutionPlan(
                function: prepared,
                capturedScopes: taskCapturedScopes(from: prepared.parentScope)
            ),
            inputs: inputs.values
        )
        context.pendingTasks.append(task)
        stack.append(.task(task))
        return .fixed(1)
    }

    mutating func taskMethodCall(
        segmentInput: Bool, output: inout String
    ) throws(LanguageError) -> FunctionValue.FunctionOutputs? {
        guard position + 1 < characters.count, characters[position] == "!",
              isIdentifierStart(characters[position + 1]),
              let receiver = stack.last, case .task(let task) = receiver else {
            return nil
        }
        var end = position + 1
        while end < characters.count,
              isIdentifierStart(characters[end]) || isDigit(characters[end]) {
            end += 1
        }
        let method = String(characters[(position + 1)..<end])
        guard ["await", "cancel", "state", "then"].contains(method) else { return nil }
        position = end
        guard !segmentInput else {
            throw error("\(method) does not accept segment input", code: .typeError)
        }
        switch method {
        case "await":
            _ = stack.popLast()
            pendingRecoveryStack = stack.values
            pendingRecoveryOutputs = .fixed(1)
            try settle(task, output: &output)
            switch task.execution() {
            case .completed(let value):
                stack.append(value)
                return .fixed(1)
            case .failed(let failure):
                throw failure
            case .cancelled:
                let failure = error("Task was cancelled", code: .taskCancelled)
                let recoveries = task.takeCancellationRecoveries()
                guard let recovery = recoveries.first else { throw failure }
                let recovered: Value
                switch recovery {
                case .value(let value):
                    recovered = value
                case .callback(let handler):
                    let values = try executeIsolated(
                        handler.plan, inputs: [.error(failure)],
                        taskOwner: task.identity, output: &output
                    )
                    guard values.count == 1, let result = values.first else {
                        throw error(
                            "Task failure handler must return one value", code: .typeError
                        )
                    }
                    recovered = result
                }
                stack.append(recovered)
                context.handledErrors.append(failure)
                return .fixed(1)
            case .start, .external, .running:
                throw error("Task is already running", code: .invalidContext)
            }
        case "cancel":
            _ = stack.popLast()
            task.cancel()
            return .fixed(0)
        case "state":
            _ = stack.popLast()
            stack.append(.string(task.state))
            return .fixed(1)
        case "then":
            _ = stack.popLast()
            advanceToCallbackClause()
            guard let supplied = try callbackClause() else {
                throw error("then requires an attached callback", code: .typeError)
            }
            let callback = try adapting(
                supplied, inputs: .fixed(1), outputs: .fixed(0), role: "Task callback"
            )
            let continuation = TaskCallback(plan: TaskExecutionPlan(
                function: callback,
                capturedScopes: taskCapturedScopes(from: callback.parentScope)
            ))
            if case .invoke(let callback, let value) =
                task.attachSuccessCallback(continuation) {
                _ = try executeIsolated(
                    callback.plan, inputs: [value], taskOwner: task.identity,
                    output: &output
                )
            }
            return .fixed(0)
        default:
            preconditionFailure("Validated task method changed")
        }
    }

    mutating func timerMethodCall(
        segmentInput: Bool, output: inout String
    ) throws(LanguageError) -> FunctionValue.FunctionOutputs? {
        guard position + 1 < characters.count, characters[position] == "!",
              isIdentifierStart(characters[position + 1]),
              let receiver = stack.last, case .timer(let timer) = receiver else {
            return nil
        }
        var end = position + 1
        while end < characters.count,
              isIdentifierStart(characters[end]) || isDigit(characters[end]) {
            end += 1
        }
        let method = String(characters[(position + 1)..<end])
        guard ["await", "state", "next", "each", "stop", "completion"].contains(method) else {
            return nil
        }
        position = end
        guard !segmentInput else {
            throw error("\(method) does not accept segment input", code: .typeError)
        }
        switch method {
        case "await":
            throw error(
                "An interval has no single result; use next or completion",
                code: .invalidContext
            )
        case "state":
            _ = stack.popLast()
            stack.append(.string(timer.status))
            return .fixed(1)
        case "next":
            _ = stack.popLast()
            stack.append(.task(timer.next()))
            return .fixed(1)
        case "each":
            _ = stack.popLast()
            advanceToCallbackClause()
            guard let supplied = try callbackClause() else {
                throw error("each requires an attached callback", code: .typeError)
            }
            let callback = try adapting(
                supplied, inputs: .fixed(1), outputs: .fixed(0), role: "Interval callback"
            )
            timer.attach(TaskCallback(plan: TaskExecutionPlan(
                function: callback,
                capturedScopes: taskCapturedScopes(from: callback.parentScope)
            )))
            return .fixed(0)
        case "stop":
            _ = stack.popLast()
            timer.stop()
            return .fixed(0)
        case "completion":
            _ = stack.popLast()
            stack.append(.task(timer.completion))
            return .fixed(1)
        default:
            preconditionFailure("Validated interval method changed")
        }
    }

    mutating func settle(_ task: TaskValue, output: inout String) throws(LanguageError) {
        switch task.claim() {
        case .completed:
            try runReadyTaskCallbacks(task, output: &output)
            return
        case .failed, .cancelled:
            return
        case .running:
            throw error("Task is already running", code: .invalidContext)
        case .external:
            while task.isExternalPending {
                try drainTimerCallbacks(output: &output)
                try drainPendingTasks(output: &output)
                if task.isExternalPending {
                    Thread.sleep(forTimeInterval: 0.001)
                }
            }
            try drainTimerCallbacks(output: &output)
            try runReadyTaskCallbacks(task, output: &output)
        case .start(let plan, let inputs):
            context.pendingTasks.removeAll { $0 == task }
            let result: [Value]
            do {
                result = try executeIsolated(
                    plan, inputs: inputs,
                    taskOwner: task.identity, output: &output
                )
            } catch let failure {
                task.fail(failure)
                return
            }
            let expected = task.hasValue ? 1 : 0
            guard result.count == expected else {
                let failure = error(
                    "Task produced \(result.count) outputs; expected \(expected)",
                    code: result.count < expected ? .stackUnderflow : .typeError
                )
                task.fail(failure)
                return
            }
            let value = result.first ?? .null
            let callbacks = task.complete(value)
            for callback in callbacks {
                _ = try executeIsolated(
                    callback.plan, inputs: [value],
                    taskOwner: task.identity, output: &output
                )
            }
        }
    }

    mutating func runReadyTaskCallbacks(
        _ task: TaskValue, output: inout String
    ) throws(LanguageError) {
        for (callback, value) in task.takeReadyCallbacks() {
            _ = try executeIsolated(
                callback.plan, inputs: [value],
                taskOwner: task.identity, output: &output
            )
        }
    }

    mutating func drainTimerCallbacks(output: inout String) throws(LanguageError) {
        for timer in context.pendingTimers {
            let callbacks = timer.consumeCallbacks()
            for (callback, value) in callbacks {
                do {
                    _ = try executeIsolated(
                        callback.plan, inputs: [value],
                        taskOwner: timer.identity, output: &output
                    )
                } catch let failure {
                    timer.fail(failure)
                    timer.callbackFinished()
                    return
                }
            }
            if !callbacks.isEmpty { timer.callbackFinished() }
        }
        context.pendingTimers.removeAll { $0.status != "running" }
        for listener in context.pendingTCPListeners {
            for (callback, value) in listener.consumeCallbacks() {
                do {
                    _ = try executeIsolated(
                        callback.plan, inputs: [value], taskOwner: listener.identity,
                        output: &output
                    )
                } catch let failure {
                    listener.fail(failure)
                    context.handledErrors.append(failure)
                    return
                }
            }
        }
        context.pendingTCPListeners.removeAll { $0.status != "running" }
        while let task = context.pendingTasks.first(where: {
            $0.isCompleted && $0.hasAsyncObservers
        }) {
            try runReadyTaskCallbacks(task, output: &output)
        }
        for task in context.pendingTasks where task.state == "failed" {
            if let (failure, recoveries) = task.takeUnhandledFailureRecoveries() {
                for recovery in recoveries {
                    _ = try taskRecoveryValue(
                        recovery, failure: failure, task: task, output: &output
                    )
                }
                context.handledErrors.append(failure)
            }
        }
        for task in context.pendingTasks where task.state == "cancelled" {
            let failure = error("Task was cancelled", code: .taskCancelled)
            let recoveries = task.takeUnhandledCancellationRecoveries()
            for recovery in recoveries {
                _ = try taskRecoveryValue(
                    recovery, failure: failure, task: task, output: &output
                )
            }
            if !recoveries.isEmpty {
                context.handledErrors.append(failure)
            }
        }
        context.pendingTasks.removeAll {
            $0.isCompleted && $0.state == "completed" && !$0.hasAsyncObservers
        }
    }

    mutating func drainPendingTasks(output: inout String) throws(LanguageError) {
        while let task = context.pendingTasks.first(where: {
            $0.state == "pending" && !$0.isExternalPending
        }) {
            try settle(task, output: &output)
        }
        context.pendingTasks.removeAll {
            $0.isSettled
        }
    }

    mutating func executeIsolated(
        _ plan: TaskExecutionPlan, inputs: [Value], taskOwner: UUID,
        output: inout String
    ) throws(LanguageError) -> [Value] {
        let function = plan.function
        guard context.activeCalls.count < 128 else {
            throw error("Call depth exceeds 128 active frames", code: .typeError)
        }
        guard context.activeCalls.count < 14 || !context.activeCalls.contains(function) else {
            throw error(
                "Recursive calls cannot start at 14 or more active function frames",
                code: .typeError
            )
        }
        var capturedParent: Int?
        for bindings in plan.capturedScopes {
            capturedParent = context.makeScope(
                bindings: bindings, parent: capturedParent, taskOwner: taskOwner
            )
            if let capturedParent {
                context.taskCaptureScopes.insert(capturedParent)
            }
        }
        let childScope = context.makeScope(
            bindings: function.captured, parent: capturedParent, taskOwner: taskOwner
        )
        let activeCalls = context.activeCalls
        context.activeCalls.append(function)
        var child = Parser(
            body: function.body, stack: EvaluationStack(inputs), context: context,
            scopeID: childScope, taskOwner: taskOwner
        )
        var failure: LanguageError?
        do {
            while let next = child.nextPosition {
                child.position = next
                child.instructionStart = next
                try child.executeInstruction(output: &output)
            }
        } catch let caught {
            failure = caught
        }
        context = child.context
        context.activeCalls = activeCalls
        if let failure { throw failure }
        switch function.outputs {
        case .fixed(let count):
            guard child.stack.segmentCount >= count else {
                throw error(
                    "Task callback produced fewer than \(count) declared outputs",
                    code: .stackUnderflow
                )
            }
            return Array(child.stack.suffix(count))
        case .collection:
            return [.array(child.stack.values)]
        case .shared:
            return child.stack.values
        }
    }

    func taskCapturedScopes(from scopeID: Int) -> [[String: Value]] {
        var captured: [[String: Value]] = []
        var current: Int? = scopeID
        while let scope = current, let lexical = context.scopes[scope] {
            captured.append(lexical.bindings)
            current = lexical.parent
        }
        return captured.reversed()
    }

    mutating func errorRecoveryClause(output: inout String) throws(LanguageError) -> ErrorRecovery {
        guard position < characters.count, characters[position] == "$" else {
            throw error("Expected attached error recovery")
        }
        position += 1
        guard position < characters.count, !characters[position].isWhitespace else {
            throw error("Attach a recovery value to $")
        }
        if position < characters.count, characters[position] == "*" {
            position += 1
            guard position < characters.count, !characters[position].isWhitespace else {
                throw error("Attach a catch-all recovery value to $*")
            }
        }
        if position < characters.count, characters[position] == "!" {
            let range = try defaultCallRange()
            return .eager(try evaluateDefaultCall(range, output: &output))
        }
        return .value(try expressionOperand(
            depth: 0, allowPartialAnonymousFunction: true
        ))
    }

    func exactErrorHandler(for identifier: String, in scope: Int) -> RegisteredErrorHandler? {
        var current: Int? = scope
        while let id = current, let lexical = context.scopes[id] {
            if let handler = lexical.errorHandlers[identifier] ?? lexical.errorHandlers["*"] {
                return handler
            }
            current = lexical.parent
        }
        return nil
    }

    func localErrorHandler(for identifier: String, in scope: Int) -> RegisteredErrorHandler? {
        guard let handlers = context.scopes[scope]?.errorHandlers else { return nil }
        return handlers[identifier] ?? handlers["*"]
    }

    mutating func recover(
        from failure: LanguageError, using recovery: ErrorRecovery,
        outputs: FunctionValue.FunctionOutputs, output: inout String
    ) throws(LanguageError) {
        if let stack = pendingRecoveryStack { self.stack = EvaluationStack(stack) }
        let recoveryBase = stack.values
        let origin = stack.count
        switch recovery {
        case .value(let expression):
            let value = try evaluateExpression(expression)
            if case .function(let function) = value {
                try invokeErrorHandler(
                    function, failure: failure, outputs: outputs, output: &output
                )
            } else {
                stack.append(value)
            }
        case .callable(let function):
            try invokeErrorHandler(
                function, failure: failure, outputs: outputs, output: &output
            )
        case .reference(let range):
            position = range.lowerBound
            let reference = try parseValueReference()
            let callable = sameNamedFunctionExport(
                of: reference.value,
                named: reference.path.split(separator: ":").last.map(String.init) ?? reference.path
            ) ?? reference.value
            guard case .function(let function) = callable else {
                throw error("\(reference.path) is not a callable error handler", code: .typeError)
            }
            try invokeErrorHandler(
                function, failure: failure, outputs: outputs, output: &output
            )
        case .eager(let value):
            stack.append(value)
        }
        let produced = stack.count - origin
        switch outputs {
        case .fixed(let count) where produced != count:
            stack = EvaluationStack(recoveryBase)
            throw error(
                "Error recovery produced \(produced) outputs; the failed call requires \(count)",
                code: produced < count ? .stackUnderflow : .typeError
            )
        case .collection where produced != 1:
            stack = EvaluationStack(recoveryBase)
            throw error(
                "Error recovery produced \(produced) outputs; the failed call requires one collection",
                code: produced < 1 ? .stackUnderflow : .typeError
            )
        case .fixed, .collection, .shared:
            break
        }
        context.handledErrors.append(failure)
    }

    mutating func invokeErrorHandler(
        _ function: FunctionValue, failure: LanguageError,
        outputs: FunctionValue.FunctionOutputs, output: inout String
    ) throws(LanguageError) {
        let expectedOutputs = switch outputs {
        case .shared: FunctionValue.FunctionOutputs.fixed(1)
        default: outputs
        }
        guard function.inputs == .shared || function.inputs == .fixed(1) else {
            throw error("Error handlers must consume one private error input", code: .typeError)
        }
        let handler = completing(
            function, inputs: .fixed(1), outputs: expectedOutputs
        )
        stack.append(.error(failure))
        try invoke(handler, callback: nil, segmentInput: false, output: &output)
    }

    mutating func callSelfMethod(
        segmentInput: Bool, output: inout String
    ) throws(LanguageError) -> FunctionValue.FunctionOutputs {
        guard case .method(let receiver) = structContext else {
            throw error("A self method call requires a method context", code: .invalidContext)
        }
        position += 1
        switch try structCall(segmentInput: segmentInput, output: &output, receiver: receiver) {
        case .called(let outputs): return outputs
        case .fallback, .notFound:
            throw error("Unknown self method", code: .unknownFunction)
        }
    }

    mutating func callStackValue(
        segmentInput: Bool, output: inout String
    ) throws(LanguageError) -> FunctionValue.FunctionOutputs {
        position += 1
        guard let value = stack.last else {
            throw error("Invocation needs a callable on the stack", code: .stackUnderflow)
        }
        if case .task(let task) = value {
            _ = stack.popLast()
            return try forceTask(task, output: &output)
        }
        if case .timer = value {
            throw error(
                "An interval has no single result; use next or completion",
                code: .invalidContext
            )
        }
        guard case .function(let function) = value else {
            throw error("Invocation requires a callable", code: .typeError)
        }
        var probe = self
        _ = probe.stack.removeLast()
        let callable: FunctionValue
        if !function.overloads.isEmpty || function.dispatchGate != nil {
            callable = try probe.selectDispatchFunction(
                from: function.dispatchCandidates,
                supplied: RecordValue([:]), optionsAttached: false,
                segmentInput: segmentInput, receiver: nil, output: &output
            )
        } else {
            callable = function
        }
        guard callable.callback == nil else {
            throw error("Invocation requires the declared callback", code: .typeError)
        }
        _ = try probe.functionInputStack(callable, segmentInput: segmentInput)
        _ = stack.removeLast()
        try invoke(callable, callback: nil, segmentInput: segmentInput, output: &output)
        return callable.outputs
    }

    @inline(never)
    mutating func forceTask(
        _ task: TaskValue, output: inout String
    ) throws(LanguageError) -> FunctionValue.FunctionOutputs {
        pendingRecoveryStack = stack.values
        pendingRecoveryOutputs = .fixed(1)
        let result = try resolvedTaskValue(task, output: &output)
        if task.hasValue {
            stack.append(result)
            return .fixed(1)
        }
        return .fixed(0)
    }

    @inline(never)
    mutating func resolvedTaskValue(
        _ task: TaskValue, output: inout String
    ) throws(LanguageError) -> Value {
        try settle(task, output: &output)
        switch task.execution() {
        case .completed(let result):
            return result
        case .failed(let failure):
            if let (_, recoveries) = task.takeFailureRecoveries(),
               let recovery = recoveries.first {
                let result = try taskRecoveryValue(
                    recovery, failure: failure, task: task, output: &output
                )
                context.handledErrors.append(failure)
                return result
            }
            throw failure
        case .cancelled:
            let failure = error("Task was cancelled", code: .taskCancelled)
            if let recovery = task.takeCancellationRecoveries().first {
                let result = try taskRecoveryValue(
                    recovery, failure: failure, task: task, output: &output
                )
                context.handledErrors.append(failure)
                return result
            }
            throw failure
        case .start, .external, .running:
            throw error("Task is still running", code: .invalidContext)
        }
    }

    @inline(never)
    mutating func concreteTaskValue(
        _ task: TaskValue, output: inout String
    ) throws(LanguageError) -> Value {
        guard task.hasValue else {
            try settle(task, output: &output)
            throw error("Task completed without a value", code: .invalidContext)
        }
        return try resolvedTaskValue(task, output: &output)
    }

    @inline(never)
    mutating func taskRecoveryValue(
        _ recovery: TaskRecovery, failure: LanguageError, task: TaskValue,
        output: inout String
    ) throws(LanguageError) -> Value {
        switch recovery {
        case .value(let value):
            return value
        case .callback(let handler):
            let values = try executeIsolated(
                handler.plan, inputs: [.error(failure)],
                taskOwner: task.identity, output: &output
            )
            guard values.count == 1, let result = values.first else {
                throw error("Task failure handler must return one value", code: .typeError)
            }
            return result
        }
    }

    @discardableResult
    mutating func tcpMethodCall(
        segmentInput: Bool, output: inout String
    ) throws(LanguageError) -> FunctionValue.FunctionOutputs? {
        guard position + 1 < characters.count, characters[position] == "!",
              isIdentifierStart(characters[position + 1]),
              let receiver = stack.last else { return nil }
        var end = position + 1
        while end < characters.count,
              isIdentifierStart(characters[end]) || isDigit(characters[end]) {
            end += 1
        }
        let method = String(characters[(position + 1)..<end])
        let listener: TCPListenerValue?
        let stream: TCPStreamValue?
        if case .tcpListener(let value) = receiver {
            listener = value
            stream = nil
        } else if case .tcpStream(let value) = receiver {
            listener = nil
            stream = value
        } else {
            return nil
        }
        let listenerMethods = [
            "accept", "each", "completion", "state",
        ]
        let streamMethods = [
            "read", "readLine", "readBytes", "readExactlyBytes", "write", "close", "state",
        ]
        guard listener.map({ _ in listenerMethods.contains(method) }) == true
                || stream.map({ _ in streamMethods.contains(method) }) == true else {
            return nil
        }
        position = end
        guard !segmentInput else {
            throw error("\(method) does not accept segment input", code: .typeError)
        }
        if let listener {
            switch method {
            case "accept":
                _ = stack.popLast()
                let task = listener.accept()
                context.pendingTasks.append(task)
                stack.append(.task(task))
                return .fixed(1)
            case "each":
                _ = stack.popLast()
                advanceToCallbackClause()
                guard let supplied = try callbackClause() else {
                    throw error("each requires an attached callback", code: .typeError)
                }
                let callback = try adapting(
                    supplied, inputs: .fixed(1), outputs: .fixed(0),
                    role: "TCP listener callback"
                )
                listener.attach(TaskCallback(plan: TaskExecutionPlan(
                    function: callback,
                    capturedScopes: taskCapturedScopes(from: callback.parentScope)
                )))
                return .fixed(0)
            case "completion":
                _ = stack.popLast()
                stack.append(.task(listener.completion))
                return .fixed(1)
            case "state":
                _ = stack.popLast()
                stack.append(.string(listener.status))
                return .fixed(1)
            default:
                preconditionFailure("Validated TCP listener method changed")
            }
        }
        guard let stream else { preconditionFailure("Validated TCP receiver changed") }
        switch method {
        case "readLine":
            _ = stack.popLast()
            let task = TaskValue(external: true)
            context.pendingTasks.append(task)
            let parser = self
            DispatchQueue.global(qos: .utility).async {
                do {
                    let line = try stream.readLine()
                    _ = task.completeExternally(line.map(Value.string) ?? .null)
                } catch {
                    _ = task.failExternally(parser.tcpError(error))
                }
            }
            stack.append(.task(task))
            return .fixed(1)
        case "read":
            _ = stack.popLast()
            let task = TaskValue(external: true)
            context.pendingTasks.append(task)
            let parser = self
            DispatchQueue.global(qos: .utility).async {
                do {
                    let data = try stream.readAll()
                    guard let text = String(data: data, encoding: .utf8) else {
                        throw TCPError.invalidUTF8
                    }
                    _ = task.completeExternally(.string(text))
                } catch {
                    _ = task.failExternally(parser.tcpError(error))
                }
            }
            stack.append(.task(task))
            return .fixed(1)
        case "readBytes":
            let maximum = try readByteLimit(named: "max")
            _ = stack.popLast()
            let task = TaskValue(external: true)
            context.pendingTasks.append(task)
            let parser = self
            DispatchQueue.global(qos: .utility).async {
                do {
                    let bytes = try maximum.map { try stream.read(maximum: $0) }
                        ?? BytesValue(stream.readAll())
                    _ = task.completeExternally(.bytes(bytes))
                } catch {
                    _ = task.failExternally(parser.tcpError(error))
                }
            }
            stack.append(.task(task))
            return .fixed(1)
        case "readExactlyBytes":
            guard let count = try readByteLimit(named: "count", required: true) else {
                preconditionFailure("Required TCP byte count returned nil")
            }
            _ = stack.popLast()
            let task = TaskValue(external: true)
            context.pendingTasks.append(task)
            let parser = self
            DispatchQueue.global(qos: .utility).async {
                do {
                    let bytes = try stream.readExactly(count: count)
                    _ = task.completeExternally(.bytes(bytes))
                } catch {
                    _ = task.failExternally(parser.tcpError(error))
                }
            }
            stack.append(.task(task))
            return .fixed(1)
        case "write":
            guard stack.segmentCount >= 2 else {
                throw error("write requires a value beneath its handle",
                            code: .stackUnderflow)
            }
            let value = stack[stack.count - 2]
            let bytes: BytesValue
            switch value {
            case .string(let text): bytes = BytesValue(Data(text.utf8))
            case .bytes(let value): bytes = value
            default:
                throw error("TCP write requires a string or bytes", code: .typeError)
            }
            do { try stream.write(bytes) }
            catch { throw tcpError(error) }
            stack.removeLast(2)
            return .fixed(0)
        case "close":
            do { try stream.close() }
            catch { throw tcpError(error) }
            _ = stack.popLast()
            return .fixed(0)
        case "state":
            _ = stack.popLast()
            stack.append(.string(stream.closed ? "stopped" : "running"))
            return .fixed(1)
        default:
            preconditionFailure("Validated TCP stream method changed")
        }
    }

    @discardableResult
    mutating func ioCall(
        segmentInput: Bool, output: inout String
    ) throws(LanguageError) -> FunctionValue.FunctionOutputs? {
        guard position + 1 < characters.count, characters[position] == "!",
              isIdentifierStart(characters[position + 1]),
              let receiver = stack.last else { return nil }
        var end = position + 1
        while end < characters.count, isIdentifierStart(characters[end]) || isDigit(characters[end]) {
            end += 1
        }
        let method = String(characters[(position + 1)..<end])
        switch (method, receiver) {
        case ("open", .resource):
            break
        case ("get", .resource),
            ("head", .resource),
            ("options", .resource),
             ("post", .resource),
             ("put", .resource),
             ("patch", .resource),
             ("delete", .resource),
             ("get", .string),
             ("head", .string),
             ("options", .string),
             ("post", .string),
             ("put", .string),
             ("patch", .string),
             ("delete", .string):
            break
        case ("send", .httpRequest):
            break
        case ("read", .fileHandle),
             ("readBytes", .fileHandle),
             ("readExactlyBytes", .fileHandle),
             ("readLine", .fileHandle),
             ("readLines", .fileHandle),
             ("write", .fileHandle),
             ("writeLines", .fileHandle),
             ("close", .fileHandle):
            break
        case ("read", .stdioHandle(.input)),
             ("readBytes", .stdioHandle(.input)),
             ("readExactlyBytes", .stdioHandle(.input)),
             ("read", .stdioHandle(.output)),
             ("read", .stdioHandle(.error)),
             ("readLine", .stdioHandle(.input)),
             ("readLine", .stdioHandle(.output)),
             ("readLine", .stdioHandle(.error)),
             ("readLines", .stdioHandle(.input)),
             ("readLines", .stdioHandle(.output)),
             ("readLines", .stdioHandle(.error)),
             ("write", .stdioHandle(.input)),
             ("write", .stdioHandle(.output)),
             ("write", .stdioHandle(.error)),
             ("writeLines", .stdioHandle(.output)),
             ("writeLines", .stdioHandle(.error)),
             ("close", .stdioHandle):
            break
        default:
            return nil
        }

        position = end
        switch receiver {
        case .httpRequest(let request):
            _ = stack.removeLast()
            let task = TaskValue(external: true)
            context.pendingTasks.append(task)
            HTTPClient.send(request, task: task, sourceURL: sourceURL)
            stack.append(.task(task))
            return .fixed(1)
        case .resource(let location):
            if ["get", "head", "options", "post", "put", "patch", "delete"].contains(method) {
                guard location.uri.hasPrefix("http://")
                        || location.uri.hasPrefix("https://") else {
                    return nil
                }
                let timeout: Int
                var headers: [String: String] = [:]
                var body = ""
                if position < characters.count, characters[position] == "#" {
                    let options = try structInputExpression(depth: 0)
                    guard case .record(let record) = try evaluateExpression(options),
                          record.fields.count <= 3,
                          record.fields.keys.allSatisfy({
                              [.string("timeoutMilliseconds"), .string("headers"), .string("body")]
                                  .contains($0)
                          })
                    else {
                        throw error(
                            "http:get options accept timeoutMilliseconds",
                            code: .argumentError
                        )
                    }
                    if let supplied = record.fields[.string("timeoutMilliseconds")] {
                        guard case .number(let number) = supplied,
                              let parsed = Int(exactly: number), parsed > 0 else {
                            throw error(
                                "http:get requires positive integer timeoutMilliseconds",
                                code: .argumentError
                            )
                        }
                        timeout = parsed
                    } else {
                        timeout = 30_000
                    }
                    if let headerValue = record.fields[.string("headers")] {
                        guard case .record(let headerRecord) = headerValue else {
                            throw error("HTTP headers require a record", code: .typeError)
                        }
                        for (key, value) in headerRecord.fields {
                            guard case .string(let name) = key,
                                  case .string(let headerValue) = value else {
                                throw error(
                                    "HTTP header names and values must be strings",
                                    code: .typeError
                                )
                            }
                            headers[name] = headerValue
                        }
                    }
                    if let suppliedBody = record.fields[.string("body")] {
                        guard case .string(let text) = suppliedBody else {
                            throw error("HTTP body must be a string", code: .typeError)
                        }
                        body = text
                    }
                } else {
                    timeout = 30_000
                }
                guard let url = URL(string: location.uri), url.host != nil else {
                    throw error("http:get requires an HTTP URL", code: .argumentError)
                }
                _ = stack.removeLast()
                let task = TaskValue(external: true)
                context.pendingTasks.append(task)
                HTTPClient.send(
                    HTTPClient.request(
                        url: url.absoluteString, method: method.uppercased(),
                        headers: headers, body: body,
                        timeoutMilliseconds: timeout
                    ),
                    task: task, sourceURL: sourceURL
                )
                stack.append(.task(task))
                return .fixed(1)
            }
            let mode: FileHandleMode
            if position < characters.count, characters[position] == "#" {
                let options = try structInputExpression(depth: 0)
                guard case .record(let record) = try evaluateExpression(options),
                      record.fields.keys.allSatisfy({ $0 == .string("mode") }),
                      let modeValue = record.fields[.string("mode")],
                      case .string(let modeText) = modeValue,
                      let parsedMode = FileHandleMode(rawValue: modeText) else {
                    throw error("open options require a valid string mode", code: .argumentError)
                }
                mode = parsedMode
            } else {
                mode = .read
            }
            let handle: FileHandleValue
            do {
                handle = try openFileHandle(location, mode: mode, relativeTo: importBase)
            } catch FileIOError.invalidUTF8 {
                throw error("File is not valid UTF-8", code: .typeError)
            } catch FileIOError.system(let underlying) {
                let nsError = underlying as NSError
                let missing = (nsError.domain == NSCocoaErrorDomain
                    && (nsError.code == NSFileReadNoSuchFileError
                        || nsError.code == NSFileNoSuchFileError))
                    || (nsError.domain == NSPOSIXErrorDomain && nsError.code == ENOENT)
                let code: ErrorCode = missing
                    ? .nameLookupError : .invalidContext
                throw error("Cannot open \(location.uri): \(underlying.localizedDescription)", code: code)
            } catch FileIOError.invalidState {
                throw error("Cannot open resource \(location.uri)", code: .invalidContext)
            } catch let underlying {
                throw error("Cannot open \(location.uri): \(underlying.localizedDescription)",
                            code: .invalidContext)
            }
            _ = stack.removeLast()
            stack.append(.fileHandle(handle))
            return .fixed(1)
        case .string(let text):
            guard text.hasPrefix("http://") || text.hasPrefix("https://"),
                  let url = URL(string: text), url.host != nil else {
                return nil
            }
            let timeout: Int
            var headers: [String: String] = [:]
            var body = ""
            if position < characters.count, characters[position] == "#" {
                let options = try structInputExpression(depth: 0)
                guard case .record(let record) = try evaluateExpression(options),
                      record.fields.count <= 3,
                      record.fields.keys.allSatisfy({
                          [.string("timeoutMilliseconds"), .string("headers"), .string("body")]
                              .contains($0)
                      }) else {
                    throw error("HTTP method options are invalid", code: .argumentError)
                }
                if let supplied = record.fields[.string("timeoutMilliseconds")] {
                    guard case .number(let number) = supplied,
                          let parsed = Int(exactly: number), parsed > 0 else {
                        throw error(
                            "HTTP methods require positive integer timeoutMilliseconds",
                            code: .argumentError
                        )
                    }
                    timeout = parsed
                } else {
                    timeout = 30_000
                }
                if let supplied = record.fields[.string("headers")] {
                    guard case .record(let record) = supplied else {
                        throw error("HTTP headers require a record", code: .typeError)
                    }
                    for (key, value) in record.fields {
                        guard case .string(let name) = key,
                              case .string(let text) = value else {
                            throw error(
                                "HTTP header names and values must be strings",
                                code: .typeError
                            )
                        }
                        headers[name] = text
                    }
                }
                if let supplied = record.fields[.string("body")] {
                    guard case .string(let suppliedBody) = supplied else {
                        throw error("HTTP body must be a string", code: .typeError)
                    }
                    body = suppliedBody
                }
            } else {
                timeout = 30_000
            }
            _ = stack.removeLast()
            let task = TaskValue(external: true)
            context.pendingTasks.append(task)
            HTTPClient.send(
                HTTPClient.request(
                    url: url.absoluteString, method: method.uppercased(),
                    headers: headers, body: body, timeoutMilliseconds: timeout
                ),
                task: task, sourceURL: sourceURL
            )
            stack.append(.task(task))
            return .fixed(1)
        case .fileHandle(let handle):
            guard !handle.closed else {
                throw error("File handle \(handle.location.uri) is closed", code: .invalidContext)
            }
            switch method {
            case "readBytes":
                let maximum = try readByteLimit(named: "max")
                guard !segmentInput else {
                    throw error("readBytes does not accept segment input", code: .typeError)
                }
                let bytes: BytesValue
                do { bytes = try handle.readBytes(maximum: maximum) }
                catch { throw fileIOError(error, handle: handle) }
                _ = stack.removeLast()
                stack.append(.bytes(bytes))
                return .fixed(1)
            case "readExactlyBytes":
                let count = try readByteLimit(named: "count", required: true)
                guard !segmentInput else {
                    throw error("readExactlyBytes does not accept segment input",
                                code: .typeError)
                }
                let bytes: BytesValue
                do { bytes = try handle.readExactlyBytes(count: count!) }
                catch { throw fileIOError(error, handle: handle) }
                _ = stack.removeLast()
                stack.append(.bytes(bytes))
                return .fixed(1)
            case "read":
                guard !segmentInput else {
                    throw error("read does not accept segment input", code: .typeError)
                }
                let text: String
                do { text = try handle.read() }
                catch { throw fileIOError(error, handle: handle) }
                _ = stack.removeLast()
                stack.append(.string(text))
                return .fixed(1)
            case "readLine":
                guard !segmentInput else {
                    throw error("readLine does not accept segment input", code: .typeError)
                }
                let line: String?
                do { line = try handle.readLine() }
                catch { throw fileIOError(error, handle: handle) }
                _ = stack.removeLast()
                stack.append(line.map(Value.string) ?? .null)
                return .fixed(1)
            case "readLines":
                guard !segmentInput else {
                    throw error("readLines does not accept segment input", code: .typeError)
                }
                let lines: [String]
                do { lines = try handle.readLines() }
                catch { throw fileIOError(error, handle: handle) }
                _ = stack.removeLast()
                stack.append(.array(lines.map(Value.string)))
                return .fixed(1)
            case "write":
                guard !segmentInput else {
                    throw error("write does not accept segment input", code: .typeError)
                }
                guard stack.segmentCount >= 2 else {
                    throw error("write requires a value beneath its handle", code: .stackUnderflow)
                }
                let value = stack[stack.count - 2]
                switch value {
                case .string(let text):
                    do { try handle.write(text) }
                    catch { throw fileIOError(error, handle: handle) }
                case .bytes(let bytes):
                    do { try handle.write(bytes) }
                    catch { throw fileIOError(error, handle: handle) }
                default:
                    throw error("write requires a string or bytes", code: .typeError)
                }
                stack.removeLast(2)
                return .fixed(0)
            case "writeLines":
                guard segmentInput else {
                    throw error("writeLines requires a marked segment call", code: .typeError)
                }
                let start = stack.segmentStart
                let values = Array(stack.values[start..<(stack.count - 1)])
                var text = ""
                for value in values {
                    guard isWritableLine(value) else {
                        throw error("writeLines requires scalar values", code: .typeError)
                    }
                    text += try interpolationDescription(value) + "\n"
                }
                do { try handle.write(text) }
                catch { throw fileIOError(error, handle: handle) }
                stack.removeLast(stack.count - start + (start > 0 ? 1 : 0))
                return .fixed(0)
            case "close":
                guard !segmentInput else {
                    throw error("close does not accept segment input", code: .typeError)
                }
                do { try handle.close() }
                catch { throw fileIOError(error, handle: handle) }
                _ = stack.removeLast()
                return .fixed(0)
            default:
                preconditionFailure("Validated method changed")
            }
        case .stdioHandle(let stream):
            return try standardIOCall(
                stream, method: method, segmentInput: segmentInput, output: &output
            )
        default:
            return nil
        }
    }

    mutating func readByteLimit(
        named name: String, required: Bool = false
    ) throws(LanguageError) -> Int? {
        guard position < characters.count, characters[position] == "#" else {
            if required {
                throw error("\(name) is required", code: .argumentError)
            }
            return nil
        }
        let options = try structInputExpression(depth: 0)
        guard case .record(let record) = try evaluateExpression(options),
              record.fields.count == 1,
              let value = record.fields[.string(name)],
              case .number(let number) = value,
              let parsed = Int(exactly: number), parsed > 0 else {
            throw error("\(name) requires a positive integer", code: .argumentError)
        }
        return parsed
    }

    mutating func standardIOCall(
        _ stream: StandardStream, method: String, segmentInput: Bool, output: inout String
    ) throws(LanguageError) -> FunctionValue.FunctionOutputs? {
        switch method {
            case "readBytes":
                guard stream == .input, !segmentInput else {
                    throw error("This standard stream cannot be read", code: .invalidContext)
                }
                let maximum = try readByteLimit(named: "max")
                let bytes = standardInputBytes(maximum: maximum)
                _ = stack.removeLast()
                stack.append(.bytes(BytesValue(bytes)))
                return .fixed(1)
            case "readExactlyBytes":
                guard stream == .input, !segmentInput else {
                    throw error("This standard stream cannot be read", code: .invalidContext)
                }
                guard let count = try readByteLimit(named: "count", required: true) else {
                    preconditionFailure("Required byte count returned nil")
                }
                let remaining = Data(context.standardIO.input.utf8).dropFirst(
                    context.standardIO.inputOffset
                )
                guard remaining.count >= count else {
                    throw error("Standard input reached EOF before the requested byte count",
                                code: .invalidContext)
                }
                let bytes = Data(remaining.prefix(count))
                context.standardIO.inputOffset += count
                _ = stack.removeLast()
                stack.append(.bytes(BytesValue(bytes)))
                return .fixed(1)
            case "read":
                guard stream == .input, !segmentInput else {
                    throw error("This standard stream cannot be read", code: .invalidContext)
                }

                let bytes = standardInputBytes()
                guard let text = String(data: bytes, encoding: .utf8) else {
                    throw error("Standard input is not valid UTF-8", code: .typeError)
                }
                _ = stack.removeLast()
                stack.append(.string(text))
                return .fixed(1)
            case "readLine":
                guard stream == .input, !segmentInput else {
                    throw error("This standard stream cannot be read", code: .invalidContext)
                }
                let value = try nextStandardInputLine(output: &output)
                _ = stack.removeLast()
                stack.append(value.map(Value.string) ?? .null)
                return .fixed(1)
            case "readLines":
                guard stream == .input, !segmentInput else {
                    throw error("This standard stream cannot be read", code: .invalidContext)
                }
                var lines: [Value] = []
                while let line = try nextStandardInputLine(output: &output) { lines.append(.string(line)) }
                _ = stack.removeLast()
                stack.append(.array(lines))
                return .fixed(1)
            case "write":
                guard stream != .input, !segmentInput else {
                    throw error("This standard stream cannot be written", code: .invalidContext)
                }
                guard stack.segmentCount >= 2 else {
                    throw error("write requires a value beneath its handle", code: .stackUnderflow)
                }
                let value = stack[stack.count - 2]
                switch value {
                case .string(let text):
                    writeStandard(stream, text: text, output: &output)
                case .bytes(let bytes):
                    guard let text = String(data: bytes.data, encoding: .utf8) else {
                        throw error("Standard byte output is not valid UTF-8",
                                    code: .typeError)
                    }
                    writeStandard(stream, text: text, output: &output)
                default:
                    throw error("write requires a string or bytes", code: .typeError)
                }
                stack.removeLast(2)
                return .fixed(0)
            case "writeLines":
                guard stream != .input, segmentInput else {
                    throw error("Standard writeLines requires a writable stream segment",
                                code: .invalidContext)
                }
                let start = stack.segmentStart
                let values = Array(stack.values[start..<(stack.count - 1)])
                var text = ""
                for value in values {
                    guard isWritableLine(value) else {
                        throw error("writeLines requires scalar values", code: .typeError)
                    }
                    text += try interpolationDescription(value) + "\n"
                }
                writeStandard(stream, text: text, output: &output)
                stack.removeLast(stack.count - start + (start > 0 ? 1 : 0))
                return .fixed(0)
            case "close":
                throw error("Standard stream stdio://\(stream.rawValue) cannot be closed",
                            code: .invalidContext)
            default:
                preconditionFailure("Validated standard stream method changed")
        }
    }

    func standardInputBytes(maximum: Int? = nil) -> Data {
        let bytes = Data(context.standardIO.input.utf8)
        guard context.standardIO.inputOffset <= bytes.count else { return Data() }
        let remaining = bytes.dropFirst(context.standardIO.inputOffset)
        let count = maximum.map { min($0, remaining.count) } ?? remaining.count
        context.standardIO.inputOffset += count
        return Data(remaining.prefix(count))
    }

    mutating func nextStandardInputLine(output: inout String) throws(LanguageError) -> String? {
        let input = Array(context.standardIO.input.utf8)
        guard context.standardIO.inputOffset < input.count else {
            if context.standardIO.isInputCancelled?() == true {
                throw error("Execution cancelled", code: .invalidContext)
            }
            guard let readLine = context.standardIO.readLine else { return nil }
            if let flush = context.standardIO.flushOutput {
                flush(output)
                output = ""
            }
            if let flush = context.standardIO.flushError, !context.standardIO.error.isEmpty {
                flush(context.standardIO.error)
                context.standardIO.error = ""
            }
            let line = readLine()
            if line == nil, context.standardIO.isInputCancelled?() == true {
                throw error("Execution cancelled", code: .invalidContext)
            }
            return line
        }
        let start = context.standardIO.inputOffset
        var next = start
        while next < input.count, input[next] != 0x0A { next += 1 }
        var end = next
        if end > start, input[end - 1] == 0x0D { end -= 1 }
        context.standardIO.inputOffset = next < input.count ? next + 1 : next
        guard let text = String(bytes: input[start..<end], encoding: .utf8) else {
            throw error("Standard input is not valid UTF-8", code: .typeError)
        }
        return text
    }

    mutating func writeStandard(
        _ stream: StandardStream, text: String, output: inout String
    ) {
        if stream == .error { context.standardIO.error += text }
        else { output += text }
    }

    func isWritableLine(_ value: Value) -> Bool {
        switch value {
        case .string, .number, .boolean, .null: return true
        default: return false
        }
    }

    func printableDescription(_ value: Value) throws(LanguageError) -> String {
        if case .array = value {
            throw error("Array printing is not supported yet", code: .typeError)
        }
        return value.description
    }

    func fileIOError(_ failure: Error, handle: FileHandleValue) -> LanguageError {
        switch failure {
        case FileIOError.invalidUTF8:
            return error("File \(handle.location.uri) is not valid UTF-8", code: .typeError)
        case FileIOError.unexpectedEndOfFile:
            return error("File \(handle.location.uri) reached EOF before the requested byte count",
                         code: .invalidContext)
        case FileIOError.invalidState:
            return error("File handle \(handle.location.uri) is unavailable for this operation",
                         code: .invalidContext)
        case FileIOError.system(let underlying):
            return error("I/O failed for \(handle.location.uri): \(underlying.localizedDescription)",
                         code: .invalidContext)
        default:
            return error("I/O failed for \(handle.location.uri)", code: .invalidContext)
        }
    }

    func tcpError(_ failure: Error) -> LanguageError {
        switch failure {
        case TCPError.invalidAddress:
            return error("TCP address could not be resolved", code: .nameLookupError)
        case TCPError.invalidUTF8:
            return error("TCP stream is not valid UTF-8", code: .typeError)
        case TCPError.unexpectedEndOfFile:
            return error("TCP stream closed before the requested byte count",
                         code: .invalidContext)
        case TCPError.closed:
            return error("TCP stream is closed", code: .invalidContext)
        case TCPError.system(let code):
            return error(
                "TCP I/O failed: \(String(cString: strerror(code)))",
                code: code == ETIMEDOUT ? .timeout : .invalidContext
            )
        default:
            return error("TCP operation failed", code: .invalidContext)
        }
    }

    func adapting(
        _ function: FunctionValue,
        inputs: FunctionValue.FunctionInputs,
        outputs: FunctionValue.FunctionOutputs,
        role: String
    ) throws(LanguageError) -> FunctionValue {
        guard function.inputs == .shared || function.inputs == inputs,
              function.outputs == .shared || function.outputs == outputs else {
            throw error("\(role) has incompatible input/output signature", code: .typeError)
        }
        return completing(function, inputs: inputs, outputs: outputs)
    }

    func completing(
        _ function: FunctionValue,
        inputs: FunctionValue.FunctionInputs,
        outputs: FunctionValue.FunctionOutputs
    ) -> FunctionValue {
        let resolvedInputs = function.inputs == .shared ? inputs : function.inputs
        let resolvedOutputs = function.outputs == .shared ? outputs : function.outputs
        guard resolvedInputs != function.inputs || resolvedOutputs != function.outputs else {
            return function
        }
        return FunctionValue(
            identity: function.identity, name: function.name,
            isFenceConstructor: function.isFenceConstructor, exported: function.exported,
            inputs: resolvedInputs, copiesInputs: function.copiesInputs,
            outputs: resolvedOutputs, options: function.options,
            optionsPrepared: function.optionsPrepared, callback: function.callback,
            dispatchGate: function.dispatchGate,
            body: function.body, captured: function.captured,
            parentScope: function.parentScope, overloads: function.overloads
        )
    }

    mutating func callbackClause() throws(LanguageError) -> FunctionValue? {
        guard position < characters.count, characters[position] == "%" else { return nil }
        position += 1
        guard position < characters.count else {
            throw error("Attach a named or anonymous function to %")
        }
        if characters[position] == "{" {
            let function = try functionDefinition(allowPartialSignature: true)
            guard function.name == nil else {
                throw error("A callback clause requires an anonymous function")
            }
            return function
        }

        guard isIdentifierStart(characters[position]) || characters[position] == ":" else {
            throw error("Attach a named or anonymous function to %")
        }
        let reference: (value: Value, path: String)
        if characters[position] == ":" {
            let scoped = try scopedName()
            guard let value = context.scopes[scoped.scope]?.bindings[scoped.name] else {
                throw error("Unknown callback %\(scoped.name)", code: .unknownFunction)
            }
            reference = (value, scoped.name)
        } else {
            do {
                reference = try parseValueReference()
            } catch let failure where failure.code == .undefinedVariable {
                throw error("Unknown callback", code: .unknownFunction)
            }
        }
        let callable = sameNamedFunctionExport(
            of: reference.value,
            named: reference.path.split(separator: ":").last.map(String.init) ?? reference.path
        ) ?? reference.value
        guard case .function(let function) = callable else {
            throw error("%\(reference.path) requires a function value", code: .typeError)
        }
        return function
    }

    mutating func resolveCall(
        segmentInput: Bool, output: inout String
    ) throws(LanguageError) -> FunctionValue? {
        position += 1
        if position < characters.count, characters[position] == "!" {
            position += 1
            guard let function = context.activeCalls.last else {
                throw error("Self invocation requires an active function", code: .invalidContext)
            }
            return function
        }
        if position < characters.count, characters[position] == "(" {
            let origin = stack.nextOrigin
            guard try conditional(output: &output) else { return nil }
            guard let function = stack.producedCallable(since: origin) else {
                throw error("Conditional invocation requires exactly one new callable on top",
                            code: .typeError)
            }
            stack.removeLast()
            return function
        }
        if position < characters.count, characters[position] == "{" {
            let function = try functionDefinition(
                allowPartialSignature: allowsPartialAnonymousCall
            )
            guard function.name == nil else {
                throw error("An immediate call requires an anonymous function")
            }
            return function
        }
        let referenceStart = position
        let reference: (name: String, scope: Int)
        if position < characters.count, characters[position] == ":" {
            reference = try scopedName()
        } else {
            reference = (identifier(), scopeID)
        }
        if reference.name == "print", reference.scope == scopeID,
           context.interactivePrelude,
           context.scopes[scopeID]?.bindings["print"] == nil,
           importedExportCandidates(named: "print").isEmpty,
           case .module(let console) = try loadSystemLibrary(named: "console"),
           case .function(let function) = console.table["print"] {
            return function
        }
        if reference.name == "toString", reference.scope == scopeID {
            return nativeFunction(
                named: "toString", kind: .toString, outputs: .fixed(1)
            )
        } else {
            let current: Value
            let path: String
            if reference.scope != scopeID {
                guard let value = context.scopes[reference.scope]?.bindings[reference.name] else {
                    throw error("Unknown function !\(reference.name)", code: .unknownFunction)
                }
                current = value
                path = reference.name
            } else {
                position = referenceStart
                do {
                    let resolved = try parseValueReference()
                    current = sameNamedFunctionExport(
                        of: resolved.value,
                        named: resolved.path.split(separator: ":").last.map(String.init)
                            ?? resolved.path
                    ) ?? resolved.value
                    path = resolved.path
                } catch let failure where failure.code == .undefinedVariable {
                    throw error(failure.message, code: .unknownFunction)
                }
            }
            guard case .function(let function) = current else {
                throw error("!\(path) requires a function value", code: .typeError)
            }
            return function
        }
    }

    mutating func defaultValue(output: inout String) throws(LanguageError) {
        position += 1
        guard position < characters.count, !characters[position].isWhitespace else {
            throw error("Attach a fallback to ~")
        }
        let needed = stack.last == nil || stack.last == .null
        let value: Value
        let eager = characters[position] == "!"
        if eager {
            let range = try defaultCallRange()
            value = try evaluateDefaultCall(range, output: &output)
        } else {
            let expression = try expressionOperand(
                depth: 0, allowPartialAnonymousFunction: true
            )
            guard needed else {
                if advanceToRecoveryClause() {
                    _ = try errorRecoveryClause(output: &output)
                }
                return
            }
            value = try evaluateExpression(expression)
        }
        let replacement: Value
        if eager {
            replacement = value
        } else if case .function(let function) = value {
            replacement = try evaluateFallbackFunction(function, output: &output)
        } else {
            replacement = value
        }
        if needed {
            _ = stack.popLast()
            stack.append(replacement)
        }
        if advanceToRecoveryClause() {
            _ = try errorRecoveryClause(output: &output)
        }
    }

    mutating func deferredRecoveryAfterDefault(
        output: inout String
    ) throws(LanguageError) -> ErrorRecovery? {
        var probe = self
        probe.position += 1
        guard probe.position < probe.characters.count,
              !probe.characters[probe.position].isWhitespace else { return nil }
        if probe.characters[probe.position] == "!" {
            _ = try probe.defaultCallRange()
        } else {
            _ = try probe.expressionOperand(
                depth: 0, allowPartialAnonymousFunction: true
            )
        }
        guard probe.advanceToRecoveryClause() else {
            return nil
        }
        position = probe.position
        return try errorRecoveryClause(output: &output)
    }

    mutating func defaultCallRange() throws(LanguageError) -> Range<Int> {
        let start = position
        position += 1
        guard position < characters.count else { throw error("Attach a fallback function to !") }
        if characters[position] == "!" {
            position += 1
            if position < characters.count, isIdentifierStart(characters[position]) {
                _ = identifier()
            }
        } else if characters[position] == "{" {
            let function = try functionDefinition(allowPartialSignature: true)
            guard function.name == nil else {
                throw error("An immediate fallback call requires an anonymous function")
            }
        } else {
            guard isIdentifierStart(characters[position]) || characters[position] == ":" else {
                throw error("A fallback call requires a named or anonymous function")
            }
            _ = try expressionOperand(depth: 0)
        }
        return start..<position
    }

    mutating func evaluateDefaultCall(
        _ range: Range<Int>, output: inout String
    ) throws(LanguageError) -> Value {
        guard context.activeCalls.count < 16 else {
            throw error("Computed default call depth exceeds 16 levels", code: .typeError)
        }
        var child = Parser(
            body: FunctionBody(
                characters: characters, locations: locations, base: importBase
            ),
            stack: EvaluationStack([]), context: context,
            scopeID: scopeID, debugging: debugging, taskOwner: taskOwner
        )
        child.structContext = structContext
        child.contextualInvocationSignature = (.fixed(0), .fixed(1))
        child.allowsPartialAnonymousCall = true
        defer { context = child.context }
        child.position = range.lowerBound
        child.instructionStart = range.lowerBound
        let outputs = try child.call(segmentInput: false, output: &output)
        guard child.stack.segmentCount > 0 else {
            throw error("A fallback call produced no result", code: .stackUnderflow)
        }
        if case .shared = outputs {
            return child.stack[child.stack.count - 1]
        }
        guard child.stack.count == 1 else {
            throw error("An explicitly declared fallback must return exactly one value", code: .typeError)
        }
        return child.stack[0]
    }

    mutating func evaluateFallbackFunction(
        _ function: FunctionValue, output: inout String
    ) throws(LanguageError) -> Value {
        guard context.activeCalls.count < 16 else {
            throw error("Computed default call depth exceeds 16 levels", code: .typeError)
        }
        guard function.callback == nil else {
            throw error(
                "Fallback function requires callback %\(function.callback?.name ?? "value")",
                code: .typeError
            )
        }
        let location = locations.indices.contains(instructionStart)
            ? locations[instructionStart] : SourceLocation(line: 1, column: 1)
        var evaluator = Parser(
            body: FunctionBody(characters: [], locations: [location]),
            stack: EvaluationStack([]), context: context,
            scopeID: scopeID, debugging: debugging, taskOwner: taskOwner
        )
        evaluator.structContext = structContext
        defer { context = evaluator.context }
        let prepared = evaluator.completing(
            try evaluator.prepareFunctionOptions(function, output: &output),
            inputs: .fixed(0), outputs: .fixed(1)
        )
        if try evaluator.invokeNativeIfNeeded(
            prepared, callback: nil, segmentInput: false, output: &output
        ) {
            guard evaluator.stack.segmentCount > 0 else {
                throw error("A fallback call produced no result", code: .stackUnderflow)
            }
            return evaluator.stack[evaluator.stack.count - 1]
        }
        try evaluator.invoke(prepared, callback: nil, segmentInput: false, output: &output)
        guard evaluator.stack.segmentCount > 0 else {
            throw error("A fallback call produced no result", code: .stackUnderflow)
        }
        if case .shared = prepared.outputs {
            return evaluator.stack[evaluator.stack.count - 1]
        }
        guard evaluator.stack.count == 1 else {
            throw error("An explicitly declared fallback must return exactly one value", code: .typeError)
        }
        return evaluator.stack[0]
    }

    mutating func collectSegment() throws(LanguageError) {
        position += 1
        guard position < characters.count, characters[position] == "<" || characters[position] == ">" else {
            stack.append(.boundary)
            return
        }
        let storing = characters[position] == ">"
        position += 1
        if storing {
            let reference = try storageDestination()
            try bind(.array(stack.takeSegment(consuming: true)), named: reference.name, in: reference.scope)
        } else {
            stack.append(.array(stack.takeSegment(consuming: true)))
        }
    }

    mutating func expandArray() throws(LanguageError) {
        position += 2
        guard stack.segmentCount > 0 else {
            throw error("Array expansion needs a value on the stack", code: .stackUnderflow)
        }
        guard case .array(let elements) = stack[stack.count - 1] else {
            throw error("Array expansion requires an array", code: .typeError)
        }
        stack.removeLast()
        stack.append(contentsOf: elements)
    }

    mutating func discardStackValue() throws(LanguageError) {
        position += 2
        guard stack.segmentCount > 0 else {
            throw error("Discard needs a value on the stack", code: .stackUnderflow)
        }
        stack.removeLast()
    }

    mutating func composeTuple() throws(LanguageError) {
        position += 1
        let available = stack.segmentCount
        if available >= 2 {
            let right = stack.removeLast()
            let left = stack.removeLast()
            stack.append(.tuple(tupleElements(left) + tupleElements(right)))
        } else if stack.segmentStart > 0 {
            stack.append(.tuple(stack.takeSegment(consuming: true)))
        } else {
            throw error("Tuple construction needs two values or a stack boundary",
                        code: .stackUnderflow)
        }
    }

    func tupleElements(_ value: Value) -> [Value] {
        if case .tuple(let elements) = value { return elements }
        return [value]
    }

    mutating func storageDestination() throws(LanguageError) -> (name: String, scope: Int) {
        guard position < characters.count,
              isIdentifierStart(characters[position]) || characters[position] == ":" else {
            let code: ErrorCode = position == characters.count || characters[position].isWhitespace
                ? .missingAttachedDestination : .invalidDestination
            throw error("Attach a destination name to storage", code: code)
        }
        let destination = try scopedName()
        if let taskOwner {
            guard context.taskScopeOwner[destination.scope] == taskOwner else {
                throw error("A task cannot store into an outer ordinary binding",
                            code: .invalidContext)
            }
            guard !context.taskCaptureScopes.contains(destination.scope) else {
                throw error("A task cannot store into a captured ordinary binding",
                            code: .invalidContext)
            }
        }
        if position + 1 < characters.count,
           characters[position] == ":",
           isIdentifierStart(characters[position + 1]) {
            throw error("Module exports are read-only", code: .invalidDestination)
        }
        if position + 1 < characters.count, characters[position] == ".",
           isIdentifierStart(characters[position + 1]) {
            throw error("Fields cannot be storage destinations", code: .invalidDestination)
        }
        if context.scopes[destination.scope]?.immutableStructFields.contains(destination.name) == true {
            throw error("Struct fields cannot be updated in a method", code: .immutableStructUpdate)
        }
        return destination
    }

    mutating func store(consuming: Bool) throws(LanguageError) {
        position += 2
        let exporting = exportsRuneValues
            && position < characters.count
            && characters[position] == ":"
            && (position + 1 >= characters.count || characters[position + 1] != ":")
        if exporting { position += 1 }
        let inserting = position < characters.count && characters[position] == "?"
        if inserting {
            position += 1
            guard consuming, position < characters.count, characters[position] == "@" else {
                throw error("Insertion currently requires consuming storage: ->?@index")
            }
        }
        if position < characters.count, characters[position] == "@" {
            let index = try stackIndex()
            guard stack.segmentCount > 0 || stack.segmentStart == 0 else {
                throw error("Indexed storage at a boundary is not supported yet", code: .typeError)
            }
            guard let source = stack.last else {
                throw error("Storage needs a value on the stack", code: .stackUnderflow)
            }
            let destination = try stackPosition(index, count: stack.count + (inserting ? 1 : 0))
            if inserting {
                stack.removeLast()
                // Removing the source shifts only the gap above the original top.
                stack.insert(source, at: min(destination, stack.count))
            } else {
                stack[destination] = source
                if consuming, destination != stack.count - 1 { stack.removeLast() }
            }
            return
        }
        let reference = try storageDestination()
        guard let value = stack.last else {
            throw error("Storage needs a value on the stack", code: .stackUnderflow)
        }
        try bind(value, named: reference.name, in: reference.scope)
        if exporting {
            exportedNames.insert(reference.name)
            exportedValues[reference.name] = value
        }
        if consuming { _ = stack.popLast() }
    }

    mutating func accessStack(consuming: Bool) throws(LanguageError) {
        switch try stackIndexSelector() {
        case .scalar(let index):
            let position = try stackPosition(index, count: stack.count)
            let value = stack[position]
            if consuming { stack.remove(at: position) }
            stack.append(value)
        case .slice(let start, let width):
            let positions = try stackSlicePositions(start: start, width: width)
            let values = positions.map { stack[$0] }
            if consuming {
                for position in positions.sorted(by: >) { stack.remove(at: position) }
            }
            stack.append(contentsOf: values)
        }
    }

    mutating func cardinality() throws(LanguageError) {
        position += 1
        let count: Int
        if position < characters.count, characters[position] == "#" {
            position += 1
            count = stack.values.count { $0 != .boundary }
        } else if position < characters.count {
            if position + 1 < characters.count,
               characters[position] == "#", characters[position + 1] == "(" {
                throw error("Count and record construction require separate instructions")
            }
            if isIdentifierStart(characters[position]) || characters[position] == ":" {
                let reference = try scopedName()
                count = try cardinality(of: variable(named: reference.name, in: reference.scope))
            } else if characterStartsWithQuote(characters[position]) {
                count = try cardinality(of: .string(stringLiteral()))
            } else if !characters[position].isWhitespace {
                throw error("Attach count to a name or string, or use bare # for a stack segment")
            } else {
                count = stack.segmentCount
            }
        } else {
            count = stack.segmentCount
        }
        stack.append(.number(Double(count)))
    }

    func jsonValue(from text: String) throws(LanguageError) -> Value {
        guard let data = text.data(using: .utf8) else {
            throw error("JSON source is not valid UTF-8", code: .parseError)
        }
        do {
            return try valueFromJSONObject(
                JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            )
        } catch let failure as LanguageError {
            throw failure
        } catch let failure {
            throw self.error(
                "Invalid JSON: \(failure.localizedDescription)",
                code: .parseError
            )
        }
    }

    func valueFromJSONObject(_ object: Any) throws(LanguageError) -> Value {
        if object is NSNull { return .null }
        if let string = object as? String { return .string(string) }
        if let number = object as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .boolean(number.boolValue)
            }
            return .number(number.doubleValue)
        }
        if let array = object as? [Any] {
            return .array(try array.map(valueFromJSONObject))
        }
        if let dictionary = object as? [String: Any] {
            var fields: [Value: Value] = [:]
            var entries: [(key: Value, value: Value)] = []
            for (key, value) in dictionary {
                let keyValue = Value.string(key)
                fields[keyValue] = try valueFromJSONObject(value)
                entries.append((key: keyValue, value: fields[keyValue]!))
            }
            entries.sort {
                guard case .string(let left) = $0.key,
                      case .string(let right) = $1.key else { return false }
                return left < right
            }
            return .record(RecordValue(fields: fields, entries: entries))
        }
        throw error("JSON contains an unsupported value", code: .parseError)
    }

    func jsonObject(from value: Value) throws(LanguageError) -> Any {
        switch value {
        case .null: return NSNull()
        case .boolean(let boolean): return boolean
        case .number(let number):
            guard number.isFinite else {
                throw error("JSON cannot encode non-finite numbers", code: .typeError)
            }
            return number
        case .string(let string): return string
        case .symbol(let name): return name
        case .enumeration(let enumeration): return enumeration.rawValue
        case .array(let values): return try values.map(jsonObject)
        case .record(let record):
            var object: [String: Any] = [:]
            for (key, value) in record.fields {
                guard case .string(let name) = key else {
                    throw error("JSON object keys must be strings", code: .typeError)
                }
                object[name] = try jsonObject(from: value)
            }
            return object
        case .structure(let structure):
            return try jsonObject(from: .record(structure.fields))
        case .tuple(let values):
            return try values.map(jsonObject)
        case .bytes, .regex, .function, .module, .type, .shape, .fenceTemplate,
             .errorType, .structType, .error, .resource, .fileHandle, .stdioHandle,
             .task, .timer, .taskState, .tcpListener, .tcpStream, .httpRequest,
             .boundary:
            throw error("Value cannot be encoded as JSON", code: .typeError)
        }
    }

    func cardinality(of value: Value) throws(LanguageError) -> Int {
        switch value {
        case .array(let values): return values.count
        case .tuple(let values): return values.count
        case .record(let record): return record.fields.count
        case .structure(let structure): return structure.fields.fields.count
        case .structType(let definition): return definition.fields.count
        case .string(let string): return string.count
        case .bytes(let bytes): return bytes.data.count
        case .symbol, .enumeration, .number, .boolean, .null, .function, .error, .boundary, .module, .regex, .type, .shape, .fenceTemplate, .errorType,
             .resource, .fileHandle, .stdioHandle, .task, .timer, .taskState,
             .httpRequest, .tcpListener, .tcpStream:
            throw error("Count requires a string or composite value", code: .typeError)
        }
    }

    mutating func accessSequence() throws(LanguageError) {
        position += 1
        if stack.count > 0, case .task(let task) = stack[stack.count - 1] {
            var output = ""
            stack[stack.count - 1] = try concreteTaskValue(task, output: &output)
            pendingOutput += output
        }
        if position < characters.count, characters[position] == "?",
           let source = stack.last {
            position += 1
            guard let record = keyedFields(source) else {
                throw error("Computed existence requires a record", code: .typeError)
            }
            guard position < characters.count, !characters[position].isWhitespace else {
                throw error("Attach a key to ^?")
            }
            let expression = try expressionOperand(depth: 0, allowFields: false)
            let key = try evaluateExpression(expression)
            _ = stack.removeLast()
            stack.append(.boolean(record.fields[key] != nil))
            return
        }
        if position < characters.count, characters[position] == "@",
           let source = stack.last, let record = keyedFields(source) {
            position += 1
            guard position < characters.count, !characters[position].isWhitespace else {
                throw error("Attach a key to ^@")
            }
            let expression = try expressionOperand(depth: 0, allowFields: false)
            let key = try evaluateExpression(expression)
            _ = stack.removeLast()
            stack.append(record.fields[key] ?? .null)
            return
        }
        let selector: IndexSelector?
        if position < characters.count, characters[position] == "@" {
            selector = try stackIndexSelector()
        } else {
            selector = nil
        }
        guard let source = stack.last else {
            throw error("Sequence access needs a value on the stack", code: .stackUnderflow)
        }

        let elements: [Value]
        switch source {
        case .array(let array):
            elements = array
        case .tuple(let tuple):
            elements = tuple
        case .string(let string):
            elements = string.map { .string(String($0)) }
        case .number(let count):
            guard count >= 0, let limit = Int(exactly: count) else {
                throw error(
                    "Sequence counts must be nonnegative whole numbers",
                    code: .typeError
                )
            }
            elements = (0..<limit).map { .number(Double($0)) }
        case .record(let record):
            guard selector == nil else {
                throw error("Record sequence expansion does not accept an index", code: .typeError)
            }
            elements = record.entries.map {
                .tuple([$0.key, $0.value])
            }
        default:
            throw error(
                "Sequence access requires a count, string, array, tuple, or record",
                code: .typeError
            )
        }

        let result: Value
        if let selector {
            switch selector {
            case .scalar(let index):
                guard let position = Int(exactly: index), elements.indices.contains(position) else {
                    throw error("Sequence index is out of bounds", code: .stackIndexOutOfBounds)
                }
                result = elements[position]
            case .slice(let start, let width):
                let indexes = try sequenceSliceIndexes(
                    start: start, width: width, count: elements.count
                )
                result = .array(indexes.map { elements[$0] })
            }
        } else {
            result = .array(elements)
        }
        _ = stack.removeLast()
        stack.append(result)
    }

    mutating func stackIndex() throws(LanguageError) -> Double {
        let selector = try stackIndexSelector()
        guard case .scalar(let index) = selector else {
            throw error("This operation requires a scalar index", code: .typeError)
        }
        return index
    }

    mutating func stackIndexSelector() throws(LanguageError) -> IndexSelector {
        position += 1
        guard position < characters.count, !characters[position].isWhitespace else {
            throw error("Attach an index to @")
        }
        let value: Value
        if isIdentifierStart(characters[position]) || characters[position] == ":" {
            let reference = try scopedName()
            value = try variable(named: reference.name, in: reference.scope)
        } else if characters[position] == "[" {
            value = try evaluateExpression(expressionOperand(depth: 0))
        } else if characters[position] == "(" {
            value = try tupleLiteral(depth: 0)
        } else {
            value = try scalar()
        }
        switch value {
        case .number(let number):
            return .scalar(try wholeIndex(number))
        case .tuple(let values):
            guard values.count == 2 else {
                throw error("Slice selectors require two elements", code: .typeError)
            }
            guard case .number(let start) = values[0],
                  case .number(let width) = values[1] else {
                throw error("Stack indices must be finite whole numbers", code: .invalidStackIndex)
            }
            return .slice(start: try wholeIndex(start), width: try wholeIndex(width))
        default:
            throw error("Stack indices must be finite whole numbers", code: .invalidStackIndex)
        }
    }

    func wholeIndex(_ number: Double) throws(LanguageError) -> Double {
        guard number.isFinite, number.rounded(.towardZero) == number else {
            throw error("Stack indices must be finite whole numbers", code: .invalidStackIndex)
        }
        return number
    }

    func stackSlicePositions(start: Double, width: Double) throws(LanguageError) -> [Int] {
        let startPosition = try stackPosition(start, count: stack.count)
        let normalizedStart = stack.count - 1 - startPosition
        guard let width = Int(exactly: width) else {
            throw error("Stack indices must be finite whole numbers", code: .invalidStackIndex)
        }
        guard width.magnitude <= UInt(stack.segmentCount) else {
            throw error("Stack index is out of bounds", code: .stackIndexOutOfBounds)
        }
        let magnitude = Int(width.magnitude)
        if magnitude == 0 { return [] }
        let direction = width > 0 ? 1 : -1
        var positions: [Int] = []
        for offset in 0..<magnitude {
            let normalized = normalizedStart + direction * offset
            guard normalized >= 0, normalized < stack.segmentCount else {
                throw error("Stack index is out of bounds", code: .stackIndexOutOfBounds)
            }
            let position = stack.count - 1 - normalized
            guard position >= stack.segmentStart else {
                throw error("Indexed access across a boundary is not supported yet",
                            code: .typeError)
            }
            positions.append(position)
        }
        return positions
    }

    func sequenceSliceIndexes(
        start: Double, width: Double, count: Int
    ) throws(LanguageError) -> [Int] {
        guard let start = Int(exactly: start), let width = Int(exactly: width) else {
            throw error("Sequence indices must be finite whole numbers", code: .invalidStackIndex)
        }
        if width == 0 {
            guard start >= 0, start <= count else {
                throw error("Sequence index is out of bounds", code: .stackIndexOutOfBounds)
            }
            return []
        }
        guard width.magnitude <= UInt(count) else {
            throw error("Sequence index is out of bounds", code: .stackIndexOutOfBounds)
        }
        let direction = width > 0 ? 1 : -1
        let magnitude = Int(width.magnitude)
        var indexes: [Int] = []
        for offset in 0..<magnitude {
            let index = start + direction * offset
            guard index >= 0, index < count else {
                throw error("Sequence index is out of bounds", code: .stackIndexOutOfBounds)
            }
            indexes.append(index)
        }
        return indexes
    }

    func stackPosition(_ index: Double, count: Int) throws(LanguageError) -> Int {
        try stackPosition(index, count: count, segmentStart: stack.segmentStart)
    }

    func stackPosition(
        _ index: Double, count: Int, segmentStart: Int
    ) throws(LanguageError) -> Int {
        guard let index = Int(exactly: index), index >= -count, index < count else {
            throw error("Stack index is out of bounds", code: .stackIndexOutOfBounds)
        }
        let destination = index >= 0 ? count - 1 - index : -index - 1
        guard destination >= segmentStart else {
            throw error("Indexed access to or across a boundary is not supported yet", code: .typeError)
        }
        return destination
    }

    func variable(named name: String) throws(LanguageError) -> Value {
        try variable(named: name, in: scopeID)
    }

    func variable(named name: String, in scope: Int) throws(LanguageError) -> Value {
        if let value = context.scopes[scope]?.bindings[name] { return value }
        if let primitive = LanguageType.primitiveBindings[name] {
            return primitive
        }
        throw error("Undefined variable \(name)", code: .undefinedVariable)
    }

    mutating func bind(_ value: Value, named name: String, in scope: Int) throws(LanguageError) {
        guard context.scopes[scope] != nil else {
            throw error("The selected lexical scope is unavailable", code: .undefinedVariable)
        }
        guard LanguageType.primitiveBindings[name] == nil else {
            throw error("Primitive type \(name) cannot be rebound", code: .syntaxError)
        }
        if context.scopes[scope]?.immutableStructFields.contains(name) == true {
            throw error("Struct fields cannot be updated in a method", code: .immutableStructUpdate)
        }
        context.scopes[scope]?.bindings[name] = value
    }

    mutating func exportValue(_ value: Value, named name: String) {
        guard exportsRuneValues else { return }
        exportedValues[name] = value
    }

    func importedExportCandidates(named name: String) -> [Value] {
        var candidates: [Value] = []
        var seenModules: Set<UUID> = []
        var pendingModules: [ModuleValue] = []
        var currentScope: Int? = scopeID
        while let scope = currentScope,
              let lexicalScope = context.scopes[scope] {
            for value in lexicalScope.bindings.values {
                if case .module(let module) = value { pendingModules.append(module) }
            }
            currentScope = lexicalScope.parent
        }
        var index = 0
        while index < pendingModules.count {
            let module = pendingModules[index]
            index += 1
            guard seenModules.insert(module.identity).inserted else { continue }
            if let exported = module.table[name] {
                if case .module(let child) = exported {
                    pendingModules.append(child)
                } else {
                    candidates.append(exported)
                }
            }
            for value in module.table.values {
                if case .module(let child) = value { pendingModules.append(child) }
            }
        }
        return candidates
    }

    func unqualifiedValue(named name: String) throws(LanguageError) -> Value {
        if let local = context.scopes[scopeID]?.bindings[name] {
            return local
        }
        if let primitive = LanguageType.primitiveBindings[name] {
            return primitive
        }
        let candidates = importedExportCandidates(named: name)
        guard candidates.count != 1 else { return candidates[0] }
        if candidates.count > 1 {
            throw error("Ambiguous name \(name) from imported runes", code: .nameLookupError)
        }
        throw error("Undefined variable \(name)", code: .undefinedVariable)
    }

    func resolveQualifiedValue(
        starting value: Value, atPath segments: [String], displayName: String
    ) throws(LanguageError) -> Value {
        var current = value
        var path = displayName
        for segment in segments {
            guard case .module(let module) = current else {
                throw error("\(path) is not a module", code: .typeError)
            }
            guard let exported = module.table[segment] else {
                throw error("Module \(path) has no export \(segment)", code: .unknownFunction)
            }
            current = exported
            path += ":" + segment
        }
        return current
    }

    mutating func parseValueReference() throws(LanguageError) -> (value: Value, path: String) {
        guard position < characters.count, isIdentifierStart(characters[position]) else {
            throw error("Expected an attached name")
        }
        let first = identifier()
        var segments: [String] = []
        while position + 1 < characters.count,
              characters[position] == ":",
              isIdentifierStart(characters[position + 1]) {
            position += 1
            segments.append(identifier())
        }
        let value: Value
        if segments.isEmpty {
            value = try unqualifiedValue(named: first)
        } else {
            guard let module = context.scopes[scopeID]?.bindings[first] else {
                throw error("Unknown module \(first)", code: .unknownFunction)
            }
            value = try resolveQualifiedValue(
                starting: module, atPath: segments, displayName: first
            )
        }
        return (value, ([first] + segments).joined(separator: ":"))
    }

    mutating func parseTypeReference() throws(LanguageError)
        -> (name: String, type: LanguageType) {
        let reference = try parseValueReference()
        let value = sameNamedTypeExport(of: reference.value, named: reference.path)
            ?? reference.value
        if case .type(let type) = value { return (reference.path, type) }
        if case .structType(let definition) = value {
            return (reference.path, .structure(definition))
        }
        throw error("\(reference.path) is not a type", code: .typeError)
    }

    mutating func parseOptionalTypeReference() throws(LanguageError)
        -> (name: String, type: LanguageType?) {
        let start = position
        guard position < characters.count, isIdentifierStart(characters[position]) else {
            throw error("A field requires a type")
        }
        let first = identifier()
        let qualified = position + 1 < characters.count
            && characters[position] == ":"
            && isIdentifierStart(characters[position + 1])
        position = start
        if qualified {
            let parsed = try parseTypeReference()
            return (parsed.name, parsed.type)
        }
        position = start
        _ = identifier()
        if let primitive = LanguageType.primitiveBindings[first] {
            guard case .type(let type) = primitive else { return (first, nil) }
            return (first, type)
        }
        if let local = context.scopes[scopeID]?.bindings[first] {
            let value = sameNamedTypeExport(of: local, named: first) ?? local
            if case .structType(let definition) = value {
                return (first, .structure(definition))
            }
            if case .type(let type) = value {
                return (first, type)
            }
            return (first, nil)
        }

        let candidates = importedExportCandidates(named: first)
        if candidates.count > 1 {
            throw error("Ambiguous name \(first) from imported runes", code: .nameLookupError)
        }
        if let value = candidates.first {
            if case .structType(let definition) = value {
                return (first, .structure(definition))
            }
            if case .type(let type) = value {
                return (first, type)
            }
            throw error("\(first) is not a type", code: .typeError)
        }
        return (first, nil)
    }

    func sameNamedTypeExport(of value: Value, named name: String) -> Value? {
        guard case .module(let module) = value,
              let exported = module.table[name] else { return nil }
        if case .structType = exported { return exported }
        if case .type = exported { return exported }
        return nil
    }

    func sameNamedFunctionExport(of value: Value, named name: String) -> Value? {
        guard case .module(let module) = value,
              let exported = module.table[name],
              case .function = exported else { return nil }
        return exported
    }

    mutating func scopedName() throws(LanguageError) -> (name: String, scope: Int) {
        var scope = scopeID
        if position < characters.count, characters[position] == ":" {
            position += 1
            if position < characters.count, characters[position] == ":" {
                position += 1
                scope = lexicalRoot()
            } else {
                guard let parent = context.scopes[scopeID]?.parent else {
                    throw error("The current scope has no parent", code: .undefinedVariable)
                }
                scope = parent
            }
        }
        guard position < characters.count, isIdentifierStart(characters[position]) else {
            throw error("Attach a variable name to its scope prefix")
        }
        return (identifier(), scope)
    }

    func lexicalRoot() -> Int {
        var scope = scopeID
        while let parent = context.scopes[scope]?.parent { scope = parent }
        return scope
    }

    var importBaseURL: URL {
        importBase ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    }

    mutating func importLibrary() throws(LanguageError) {
        position += 1
        let module: Value
        let defaultName: String
        if characters[position] == ":" {
            position += 1
            guard position < characters.count, isIdentifierStart(characters[position]) else {
                throw error("Attach a system library name to &:")
            }
            defaultName = identifier()
            module = try loadSystemLibrary(named: defaultName)
        } else {
            var segments = [errorIdentifier()]
            while position < characters.count, characters[position] == "/" {
                position += 1
                guard position < characters.count, isIdentifierStart(characters[position]) else {
                    throw error("Attach a path segment to / in an import")
                }
                segments.append(errorIdentifier())
            }
            defaultName = segments[segments.count - 1]
            module = try loadRelativeLibrary(segments: segments)
        }
        var bindingName = defaultName
        let beforeAlias = position
        skipWhitespace()
        if position + 1 < characters.count,
           characters[position] == "=", characters[position + 1] == ">" {
            position += 2
            guard position < characters.count, isIdentifierStart(characters[position]) else {
                throw error("Attach an alias name to =>")
            }
            bindingName = identifier()
        } else {
            position = beforeAlias
        }
        try bind(module, named: bindingName, in: scopeID)
    }

    mutating func inlineScript(output: inout String) throws(LanguageError) {
        position += 2
        guard position < characters.count, isIdentifierStart(characters[position]) else {
            throw error("Attach a .sigils path to &!")
        }
        var segments = [errorIdentifier()]
        while position < characters.count, characters[position] == "/" {
            position += 1
            guard position < characters.count, isIdentifierStart(characters[position]) else {
                throw error("Attach a path segment to / in an inline script")
            }
            segments.append(errorIdentifier())
        }
        let relative = segments.joined(separator: "/")
        let file = importBaseURL.appendingPathComponent(relative).appendingPathExtension("sigils")
            .resolvingSymlinksInPath().standardizedFileURL
        guard FileManager.default.isReadableFile(atPath: file.path) else {
            throw error("Cannot resolve inline script \(relative)", code: .nameLookupError)
        }
        let canonical = file.path
        guard !context.activeLoads.contains(canonical) else {
            throw error("Executing \(relative) closes an inline script cycle", code: .invalidContext)
        }
        guard let data = FileManager.default.contents(atPath: file.path),
              let source = String(data: data, encoding: .utf8) else {
            throw error("Cannot read inline script \(relative)", code: .nameLookupError)
        }
        context.activeLoads.append(canonical)
        let debugger = debugging ? ExecutionSession.DebuggerTrace.current : nil
        debugger?.enterSource(file)
        var child = Parser(
            source: source, stack: stack.values, context: context,
            importBase: file.deletingLastPathComponent(), sourceURL: file,
            scopeID: scopeID, allowingFrontmatter: true,
            debugging: debugging, taskOwner: taskOwner
        )
        defer {
            stack = child.stack
            context = child.context
            context.activeLoads.removeAll(where: { $0 == canonical })
            debugger?.exitSource()
        }
        if let lexicalError = child.lexicalError { throw lexicalError }
        while let next = child.nextPosition {
            child.position = next
            child.instructionStart = next
            if child.debugging {
                try child.executeInstructionDebug(output: &output)
            } else {
                try child.executeInstruction(output: &output)
            }
        }
    }

    mutating func loadRelativeLibrary(segments: [String]) throws(LanguageError) -> Value {
        let relative = segments.joined(separator: "/")
        if let module = try loadLibrary(at: importBaseURL.appendingPathComponent(relative)) {
            return module
        }
        throw error("Cannot resolve import \(relative)", code: .nameLookupError)
    }

    mutating func loadSystemLibrary(named name: String) throws(LanguageError) -> Value {
        if name == "json" {
            let key = "native:json"
            if let cached = context.loadedModules[key] { return cached }
            let module = Value.module(ModuleValue(
                identity: UUID(), name: name,
                table: [
                    "json": .function(FunctionValue(
                        identity: Self.parseJSONIdentity, name: "json",
                        isFenceConstructor: true, exported: true,
                        inputs: .fixed(1), copiesInputs: false, outputs: .fixed(1),
                        options: nil, optionsPrepared: false, callback: nil,
                        body: FunctionBody(characters: [], locations: []),
                        captured: [:], parentScope: lexicalRoot()
                    )),
                    "parse": .function(nativeFunction(
                        named: "parse", kind: .parseJSON, outputs: .fixed(1)
                    )),
                    "tryParse": .function(nativeFunction(
                        named: "tryParse", kind: .tryParseJSON, outputs: .fixed(1)
                    )),
                    "stringify": .function(nativeFunction(
                        named: "stringify", kind: .stringifyJSON, outputs: .fixed(1)
                    )),
                ]
            ))
            context.loadedModules[key] = module
            return module
        }
        if name == "process" {
            return Value.module(ModuleValue(
                identity: UUID(),
                name: name,
                table: [
                    "argv": .array(context.processArguments.map(Value.string)),
                    "env": .record(RecordValue(
                        Dictionary(
                            uniqueKeysWithValues: context.processEnvironment.map {
                                (Value.string($0.key), Value.string($0.value))
                            }
                        )
                    )),
                    "stdoutSupportsANSI": .boolean(context.stdoutSupportsANSI),
                ]
            ))
        }
        if name == "regex" {
            let key = "native:regex"
            if let cached = context.loadedModules[key] { return cached }
            let emptyCaptures = Value.array([])
            let emptyNamed = Value.record(RecordValue([:]))
            let emptyMatchFields: [Value: Value] = [
                .string("text"): .string(""),
                .string("start"): .number(0),
                .string("end"): .number(0),
                .string("captures"): emptyCaptures,
                .string("named"): emptyNamed,
            ]
            let matchShape = ShapeValue(
                fields: [
                    ShapeField(
                        name: "text", type: .string, optional: true,
                        defaultValue: nil, literalDefault: .string(""),
                        converter: nil, recovery: nil
                    ),
                    ShapeField(
                        name: "start", type: .integer, optional: true,
                        defaultValue: nil, literalDefault: .number(0),
                        converter: nil, recovery: nil
                    ),
                    ShapeField(
                        name: "end", type: .integer, optional: true,
                        defaultValue: nil, literalDefault: .number(0),
                        converter: nil, recovery: nil
                    ),
                    ShapeField(
                        name: "captures", type: .any, optional: true,
                        defaultValue: nil, literalDefault: emptyCaptures,
                        converter: nil, recovery: nil
                    ),
                    ShapeField(
                        name: "named", type: .any, optional: true,
                        defaultValue: nil, literalDefault: emptyNamed,
                        converter: nil, recovery: nil
                    ),
                ],
                captured: [:],
                parentScope: lexicalRoot()
            )
            let module = Value.module(ModuleValue(
                identity: UUID(),
                name: name,
                table: [
                    "RegexMatch": .shape(matchShape),
                    "emptyMatch": .record(RecordValue(emptyMatchFields)),
                    "compile": .function(nativeFunction(
                        named: "compile", kind: .compileRegex, outputs: .fixed(1)
                    )),
                    "isMatch": .function(nativeFunction(
                        named: "isMatch", kind: .regexIsMatch, outputs: .fixed(1),
                        inputs: .fixed(2)
                    )),
                    "firstMatch": .function(nativeFunction(
                        named: "firstMatch", kind: .regexFirstMatch, outputs: .fixed(1),
                        inputs: .fixed(2)
                    )),
                    "matches": .function(nativeFunction(
                        named: "matches", kind: .regexMatches, outputs: .fixed(1),
                        inputs: .fixed(2)
                    )),
                    "split": .function(nativeFunction(
                        named: "split", kind: .regexSplit, outputs: .fixed(1),
                        inputs: .fixed(2)
                    )),
                    "replace": .function(nativeFunction(
                        named: "replace", kind: .regexReplace, outputs: .fixed(1),
                        inputs: .fixed(3)
                    )),
                    "replaceAll": .function(nativeFunction(
                        named: "replaceAll", kind: .regexReplaceAll, outputs: .fixed(1),
                        inputs: .fixed(3)
                    )),
                ]
            ))
            context.loadedModules[key] = module
            return module
        }
        if name == "bytes" {
            let key = "native:bytes"
            if let cached = context.loadedModules[key] { return cached }
            let module = Value.module(ModuleValue(
                identity: UUID(),
                name: name,
                table: [
                    "fromArray": .function(nativeFunction(
                        named: "fromArray", kind: .bytesFromArray, outputs: .fixed(1)
                    )),
                    "toArray": .function(nativeFunction(
                        named: "toArray", kind: .bytesToArray, outputs: .fixed(1)
                    )),
                    "encodeUTF8": .function(nativeFunction(
                        named: "encodeUTF8", kind: .bytesEncodeUTF8, outputs: .fixed(1)
                    )),
                    "decodeUTF8": .function(nativeFunction(
                        named: "decodeUTF8", kind: .bytesDecodeUTF8, outputs: .fixed(1)
                    )),
                    "bytes": .function(nativeFunction(
                        named: "bytes", kind: .coerceBytes, outputs: .fixed(1)
                    )),
                ]
            ))
            context.loadedModules[key] = module
            return module
        }
        if name == "numbers" {
            let key = "native:numbers"
            if let cached = context.loadedModules[key] { return cached }
            let module = Value.module(ModuleValue(
                identity: UUID(),
                name: name,
                table: [
                    "parse": .function(nativeFunction(
                        named: "parse", kind: .parseNumber, outputs: .fixed(1)
                    )),
                    "tryParse": .function(nativeFunction(
                        named: "tryParse", kind: .tryParseNumber, outputs: .fixed(1)
                    )),
                    "randomInt": .function(nativeFunction(
                        named: "randomInt", kind: .randomInt, outputs: .fixed(1),
                        options: [
                            StructOption(
                                        name: "min", typeName: "integer", type: .integer,
                                        optional: false, defaultValue: nil, literalDefault: nil,
                                        converter: nil, recovery: nil
                            ),
                            StructOption(
                                        name: "max", typeName: "integer", type: .integer,
                                        optional: false, defaultValue: nil, literalDefault: nil,
                                        converter: nil, recovery: nil
                            ),
                        ],
                        inputs: .fixed(0)
                    )),
                ]
            ))
            context.loadedModules[key] = module
            return module
        }
        if name == "time" {
            let key = "native:time"
            if let cached = context.loadedModules[key] { return cached }
            let milliseconds = StructOption(
                name: "milliseconds", typeName: "integer", type: .integer,
                optional: false, defaultValue: nil, literalDefault: nil,
                converter: nil, recovery: nil
            )
            let module = Value.module(ModuleValue(
                identity: UUID(),
                name: name,
                table: [
                    "delay": .function(nativeFunction(
                        named: "delay", kind: .delay, outputs: .fixed(1),
                        options: [milliseconds], inputs: .fixed(0)
                    )),
                    "interval": .function(nativeFunction(
                        named: "interval", kind: .interval, outputs: .fixed(1),
                        options: [milliseconds], inputs: .fixed(0)
                    )),
                ]
            ))
            context.loadedModules[key] = module
            return module
        }
        if name == "net" {
            let key = "native:net"
            if let cached = context.loadedModules[key] { return cached }
            let tcp = Value.module(ModuleValue(
                identity: UUID(),
                name: "tcp",
                table: [
                    "listen": .function(nativeFunction(
                        named: "listen", kind: .tcpListen, outputs: .fixed(1),
                        options: [
                            StructOption(
                                name: "host", typeName: "string", type: .string,
                                optional: true, defaultValue: nil,
                                literalDefault: .string("127.0.0.1"),
                                converter: nil, recovery: nil
                            ),
                            StructOption(
                                name: "port", typeName: "integer", type: .integer,
                                optional: false, defaultValue: nil, literalDefault: nil,
                                converter: nil, recovery: nil
                            ),
                        ],
                        inputs: .fixed(0)
                    )),
                    "connect": .function(nativeFunction(
                        named: "connect", kind: .tcpConnect, outputs: .fixed(1),
                        options: [
                            StructOption(
                                name: "host", typeName: "string", type: .string,
                                optional: false, defaultValue: nil, literalDefault: nil,
                                converter: nil, recovery: nil
                            ),
                            StructOption(
                                name: "port", typeName: "integer", type: .integer,
                                optional: false, defaultValue: nil, literalDefault: nil,
                                converter: nil, recovery: nil
                            ),
                            StructOption(
                                name: "timeoutMilliseconds", typeName: "integer",
                                type: .integer, optional: true, defaultValue: nil,
                                literalDefault: .number(30_000),
                                converter: nil, recovery: nil
                            ),
                        ],
                        inputs: .fixed(0)
                    )),
                ]
            ))
            let module = Value.module(ModuleValue(
                identity: UUID(), name: name, table: ["tcp": tcp]
            ))
            context.loadedModules[key] = module
            return module
        }
        if name == "http" {
            let key = "native:http"
            if let cached = context.loadedModules[key] { return cached }
            var table: [String: Value] = [
                    "RequestMethod": .type(.enumeration(.requestMethod)),
                    "get": .function(nativeFunction(
                        named: "get", kind: .httpGet, outputs: .fixed(1),
                        options: [
                            StructOption(
                                name: "timeoutMilliseconds", typeName: "integer",
                                type: .integer, optional: true,
                                defaultValue: nil, literalDefault: .number(30_000),
                                converter: nil, recovery: nil
                            )
                        ],
                        inputs: .fixed(1)
                    )),
                    "request": .function(nativeFunction(
                        named: "request", kind: .httpRequest, outputs: .fixed(1),
                        options: [
                            StructOption(
                                name: "url", typeName: "any", type: .any,
                                optional: true, defaultValue: nil, literalDefault: .null,
                                converter: nil, recovery: nil
                            ),
                            StructOption(
                                name: "method", typeName: "RequestMethod",
                                type: .enumeration(.requestMethod),
                                optional: true, defaultValue: nil,
                                literalDefault: EnumDefinition.requestMethod.value(named: "get"),
                                converter: nil,
                                recovery: nil
                            ),
                            StructOption(
                                name: "headers", typeName: "any", type: .any,
                                optional: true, defaultValue: nil,
                                literalDefault: .record(RecordValue([:])),
                                converter: nil, recovery: nil
                            ),
                            StructOption(
                                name: "body", typeName: "string", type: .string,
                                optional: true, defaultValue: nil,
                                literalDefault: .string(""), converter: nil,
                                recovery: nil
                            ),
                            StructOption(
                                name: "timeoutMilliseconds", typeName: "integer",
                                type: .integer, optional: true, defaultValue: nil,
                                literalDefault: .number(30_000), converter: nil,
                                recovery: nil
                            ),
                        ],
                        inputs: .shared
                    )),
                ]
            let moduleIdentity = UUID()
            let partialModule = Value.module(ModuleValue(
                identity: moduleIdentity, name: name, table: table
            ))
            context.loadedModules[key] = partialModule
            var roots: [URL] = []
            if let override = ProcessInfo.processInfo.environment["SIGILS_GRIMOIRE"] {
                roots.append(URL(fileURLWithPath: override))
            }
            roots.append(importBaseURL.appendingPathComponent("Grimoire"))
            if let bundled = StandardLibrary.grimoireURL { roots.append(bundled) }
            for root in roots {
                if let server = try loadLibrary(
                    at: root.appendingPathComponent("http/server")
                ), case .module = server {
                    table["server"] = server
                    break
                }
            }
            let module = Value.module(ModuleValue(
                identity: moduleIdentity, name: name, table: table
            ))
            context.loadedModules[key] = module
            return module
        }
        var roots: [URL] = []
        if let override = ProcessInfo.processInfo.environment["SIGILS_GRIMOIRE"] {
            roots.append(URL(fileURLWithPath: override))
        }
        roots.append(importBaseURL.appendingPathComponent("Grimoire"))
        if let bundled = StandardLibrary.grimoireURL {
            roots.append(bundled)
        }
        for root in roots {
            if let module = try loadLibrary(at: root.appendingPathComponent(name)) {
                if name == "collections", case .module(let loaded) = module {
                    var table = loaded.table
                    table["tuples"] = .function(nativeFunction(
                        named: "tuples", kind: .collectionTuples,
                        outputs: .fixed(1),
                        options: [
                            StructOption(
                                name: "size", typeName: "integer", type: .integer,
                                optional: true, defaultValue: nil,
                                literalDefault: .number(2), converter: nil,
                                recovery: nil
                            )
                        ]
                    ))
                    table["zip"] = .function(nativeFunction(
                        named: "zip", kind: .collectionZip, outputs: .fixed(1)
                    ))
                    return .module(ModuleValue(
                        identity: loaded.identity, name: loaded.name, table: table
                    ))
                }
                if name == "strings", case .module(let loaded) = module {
                    var table = loaded.table
                    table["lowercase"] = .function(nativeFunction(
                        named: "lowercase", kind: .lowercaseString,
                        outputs: .fixed(1)
                    ))
                    return .module(ModuleValue(
                        identity: loaded.identity, name: loaded.name, table: table
                    ))
                }
                return module
            }
        }
        throw error("Cannot resolve system library :\(name)", code: .nameLookupError)
    }

    func nativeFunction(
        named name: String, kind: FunctionValue.NativeFunction,
        outputs: FunctionValue.FunctionOutputs, options: [StructOption]? = nil,
        inputs: FunctionValue.FunctionInputs = .fixed(1)
    ) -> FunctionValue {
        let identity = switch kind {
        case .parseNumber: Self.parseNumberIdentity
        case .tryParseNumber: Self.tryParseNumberIdentity
        case .toString: Self.toStringIdentity
        case .bytesFromArray: Self.bytesFromArrayIdentity
        case .bytesToArray: Self.bytesToArrayIdentity
        case .bytesEncodeUTF8: Self.bytesEncodeUTF8Identity
        case .bytesDecodeUTF8: Self.bytesDecodeUTF8Identity
        case .coerceBytes: Self.coerceBytesIdentity
        case .randomInt: Self.randomIntIdentity
        case .delay: Self.delayIdentity
        case .interval: Self.intervalIdentity
        case .httpGet: Self.httpGetIdentity
        case .httpRequest: Self.httpRequestIdentity
        case .tcpListen: Self.tcpListenIdentity
        case .tcpConnect: Self.tcpConnectIdentity
        case .collectionTuples: Self.collectionTuplesIdentity
        case .collectionZip: Self.collectionZipIdentity
        case .lowercaseString: Self.lowercaseStringIdentity
        case .parseJSON: Self.parseJSONIdentity
        case .tryParseJSON: Self.tryParseJSONIdentity
        case .stringifyJSON: Self.stringifyJSONIdentity
        case .compileRegex: Self.compileRegexIdentity
        case .regexIsMatch: Self.regexIsMatchIdentity
        case .regexFirstMatch: Self.regexFirstMatchIdentity
        case .regexMatches: Self.regexMatchesIdentity
        case .regexSplit: Self.regexSplitIdentity
        case .regexReplace: Self.regexReplaceIdentity
        case .regexReplaceAll: Self.regexReplaceAllIdentity
        }
        return FunctionValue(
            identity: identity, name: name, isFenceConstructor: false, exported: true,
            inputs: inputs, copiesInputs: false, outputs: outputs,
            options: options, optionsPrepared: false, callback: nil,
            body: FunctionBody(characters: [], locations: []),
            captured: [:], parentScope: lexicalRoot()
        )
    }

    /// Resolves name.rune before the folder name/: the file wins and the
    /// folder is its private implementation area.
    mutating func loadLibrary(at location: URL) throws(LanguageError) -> Value? {
        let manager = FileManager.default
        let file = location.appendingPathExtension("rune")
        var isDirectory: ObjCBool = false
        if manager.fileExists(atPath: file.path, isDirectory: &isDirectory),
           !isDirectory.boolValue {
            return try loadLibraryFile(file, name: location.lastPathComponent)
        }
        if manager.fileExists(atPath: location.path, isDirectory: &isDirectory),
           isDirectory.boolValue {
            return try loadLibraryFolder(location, name: location.lastPathComponent)
        }
        return nil
    }

    mutating func loadLibraryFile(_ file: URL, name: String) throws(LanguageError) -> Value {
        let canonical = file.resolvingSymlinksInPath().standardizedFileURL.path
        if let cached = context.loadedModules[canonical] { return cached }
        guard !context.activeLoads.contains(canonical) else {
            throw error("Importing \(name) closes an import cycle", code: .invalidContext)
        }
        guard let data = FileManager.default.contents(atPath: file.path),
              let source = String(data: data, encoding: .utf8) else {
            throw error("Cannot read library \(name)", code: .nameLookupError)
        }
        do {
            _ = try RuneCatalog.metadata(in: source)
        } catch let metadataError as RuneMetadataError {
            throw error(metadataError.description)
        } catch {
            throw self.error("Cannot parse rune metadata")
        }
        context.activeLoads.append(canonical)
        let debugger = debugging ? ExecutionSession.DebuggerTrace.current : nil
        debugger?.enterFrame("module \(name)")
        debugger?.enterSource(file)
        let rootScope = context.makeScope(bindings: [:], parent: nil)
        var child = Parser(
            source: source, stack: [], context: context,
            importBase: file.deletingLastPathComponent(), sourceURL: file,
            scopeID: rootScope, allowingFrontmatter: true, debugging: debugging,
            exportsRuneValues: true
        )
        var libraryOutput = ""
        defer {
            debugger?.exitFrame()
            debugger?.exitSource()
            context = child.context
            context.activeLoads.removeLast()
            context.diagnostics += libraryOutput
        }
        if let lexicalError = child.lexicalError { throw lexicalError }
        while let next = child.nextPosition {
            child.position = next
            child.instructionStart = next
            if child.debugging { try child.executeInstructionDebug(output: &libraryOutput) }
            else { try child.executeInstruction(output: &libraryOutput) }
        }
        var table = child.exportedValues
        for exported in child.exportedNames {
            if let value = child.context.scopes[rootScope]?.bindings[exported] {
                table[exported] = table[exported] ?? value
            }
        }
        let module = Value.module(ModuleValue(identity: UUID(), name: name, table: table))
        child.context.loadedModules[canonical] = module
        return module
    }

    mutating func loadLibraryFolder(_ folder: URL, name: String) throws(LanguageError) -> Value {
        let canonical = folder.resolvingSymlinksInPath().standardizedFileURL.path
        if let cached = context.loadedModules[canonical] { return cached }
        guard !context.activeLoads.contains(canonical) else {
            throw error("Importing \(name) closes an import cycle", code: .invalidContext)
        }
        context.activeLoads.append(canonical)
        defer { context.activeLoads.removeLast() }
        guard let module = try collectFolder(folder, name: name) else {
            throw error("Folder \(name) contains no runes", code: .nameLookupError)
        }
        context.loadedModules[canonical] = module
        return module
    }

    mutating func collectFolder(_ folder: URL, name: String) throws(LanguageError) -> Value? {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey]
        ) else { return nil }
        var files: [URL] = []
        var directories: [URL] = []
        for entry in entries {
            if (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                directories.append(entry)
            } else if entry.pathExtension == "rune" {
                files.append(entry)
            }
        }
        var table: [String: Value] = [:]
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let child = file.deletingPathExtension().lastPathComponent
            table[child] = try loadLibraryFile(file, name: child)
        }
        for directory in directories.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let child = directory.lastPathComponent
            // A rune file beside a folder of the same name wins.
            guard table[child] == nil else { continue }
            if let nested = try collectFolder(directory, name: child) {
                table[child] = nested
            }
        }
        guard !table.isEmpty else { return nil }
        return .module(ModuleValue(identity: UUID(), name: name, table: table))
    }

    mutating func dotName() throws(LanguageError) -> String {
        position += 1
        guard position < characters.count, isIdentifierStart(characters[position]) else {
            throw error("Attach a value name to the dot")
        }
        return identifier()
    }

    mutating func symbolExpression(depth: Int) throws(LanguageError) -> ParsedExpression {
        guard depth < 128 else { throw error("Symbol expression nesting exceeds 128 levels") }
        let start = position
        position += 1
        let source: ParsedExpression
        if position < characters.count, characterStartsWithQuote(characters[position]) {
            let literalStart = position
            source = .literal(try scalar(), literalStart)
        } else if position < characters.count, characters[position] == "(" {
            position += 1
            skipWhitespace()
            guard position < characters.count, characters[position] != ")" else {
                throw error("A symbol constructor requires one string expression")
            }
            source = try expressionOperand(depth: depth + 1)
            skipWhitespace()
            guard position < characters.count, characters[position] == ")" else {
                throw error("A symbol constructor requires one string expression")
            }
            position += 1
        } else {
            throw error("Attach a symbol name or string expression to the dot")
        }
        return .symbol(source, start)
    }

    func dotValue(_ name: String) throws(LanguageError) -> Value {
        switch name {
        case "true": return .boolean(true)
        case "false": return .boolean(false)
        case "null": return .null
        case "pending", "running", "completed", "failed", "cancelled", "stopped":
            return .taskState(TaskState(rawValue: name)!)
        case "self":
            switch structContext {
            case .method(let instance): return .structure(instance)
            case .seed(let definition, let source):
                var fields = source.fields
                for field in definition.fields {
                    if let value = variables[field.name] {
                        fields[.string(field.name)] = value
                    } else {
                        fields.removeValue(forKey: .string(field.name))
                    }
                }
                return .structure(StructValue(definition: definition, fields: RecordValue(fields)))
            case nil: throw error(".self requires a struct context", code: .invalidContext)
            }
        case "type":
            switch structContext {
            case .method(let instance): return .structType(instance.definition)
            case .seed(let definition, _): return .structType(definition)
            case nil: throw error(".type requires a struct context", code: .invalidContext)
            }
        default: return .symbol(name)
        }
    }

    func symbolValue(named name: String) -> Value {
        switch name {
        case "true": return .boolean(true)
        case "false": return .boolean(false)
        case "null": return .null
        default: return .symbol(name)
        }
    }

    func fieldValue(_ source: Value, name: String) throws(LanguageError) -> Value {
        if case .type(.enumeration(let definition)) = source {
            guard let value = definition.value(named: name) else {
                throw error("Unknown \(definition.name) case .\(name)", code: .typeError)
            }
            return value
        }
        if case .error(let failure) = source {
            switch name {
            case "type":
                return .string(failure.identifier)
            case "message":
                return .string(failure.message)
            case "source":
                return .string(failure.sourceURL?.path ?? "")
            case "line":
                return .number(Double(failure.line))
            case "column":
                return .number(Double(failure.column))
            case "context":
                return .record(failure.context)
            default:
                throw error("Undefined error field \(name)", code: .undefinedField)
            }
        }
        guard let record = keyedFields(source) else {
            throw error("Field access requires a record", code: .typeError)
        }

        guard let value = record.fields[.string(name)] else {
            throw error("Undefined field \(name)", code: .undefinedField)
        }
        return value
    }

    func keyedFields(_ source: Value) -> RecordValue? {
        switch source {
        case .record(let record): return record
        case .structure(let instance): return instance.fields
        case .tcpListener(let listener):
            return RecordValue([
                .string("local"): .record(endpointRecord(listener.localEndpoint)),
            ])
        case .tcpStream(let stream):
            return RecordValue([
                .string("local"): .record(endpointRecord(stream.localEndpoint)),
                .string("remote"): .record(endpointRecord(stream.remoteEndpoint)),
            ])
        default: return nil
        }
    }

    func endpointRecord(_ endpoint: NetworkEndpoint) -> RecordValue {
        RecordValue([
            .string("address"): .string(endpoint.address),
            .string("port"): .number(Double(endpoint.port)),
        ])
    }

    func isStructTarget(_ value: Value) -> Bool {
        if case .structType = value { return true }
        return false
    }

    func isShapeTarget(_ value: Value) -> Bool {
        if case .shape = value { return true }
        return false
    }

    func isFenceTemplate(_ value: Value) -> Bool {
        if case .fenceTemplate = value { return true }
        return false
    }

    mutating func accessField() throws(LanguageError) {
        let name = try dotName()
        guard let source = stack.last else {
            throw error("Field access requires a value", code: .stackUnderflow)
        }
        let resolved: Value
        if case .task(let task) = source {
            var output = pendingOutput
            pendingOutput = ""
            resolved = try concreteTaskValue(task, output: &output)
            pendingOutput = output
        } else {
            resolved = source
        }
        let value: Value
        if case .type(.enumeration) = resolved {
            _ = stack.removeLast()
            value = try fieldValue(resolved, name: name)
        } else {
            value = try fieldValue(resolved, name: name)
            _ = stack.removeLast()
        }
        stack.append(value)
    }

    mutating func binaryOperation() throws(LanguageError) -> BinaryOperation {
        if position + 1 < characters.count,
           let operation = BinaryOperation(rawValue: String(characters[position...position + 1])) {
            position += 2
            return operation
        }
        if position < characters.count,
           let operation = BinaryOperation(rawValue: String(characters[position])) {
            position += 1
            return operation
        }
        throw error("Expected a binary operation")
    }

    mutating func applyPostfixModulo() throws(LanguageError) {
        position += 1
        let available = stack.segmentCount
        guard available >= 2 || stack.segmentStart > 0 else {
            throw error("Operator % needs two values on the stack", code: .stackUnderflow)
        }
        let left: Value = available >= 2 ? stack[stack.count - 2] : .null
        let right: Value = available >= 1 ? stack[stack.count - 1] : .null
        let result = try evaluateModulo(left, right: right)
        stack.removeLast(min(2, available))
        stack.append(result)
    }

    mutating func conformsTo() throws(LanguageError) {
        position += 1
        guard position < characters.count else {
            throw error("Attach a conformance target to ?#", code: .missingAttachedDestination)
        }
        let target: Value
        if isIdentifierStart(characters[position]) {
            let saved = position
            let name = identifier()
            if name == "http" {
                target = .type(.capability(.http))
            } else {
                position = saved
                target = try evaluateExpression(
                    expressionOperand(depth: 0, allowFields: false)
                )
            }
        } else {
            target = try evaluateExpression(
                expressionOperand(depth: 0, allowFields: false)
            )
        }
        guard var value = stack.popLast() else {
            throw error("Conformance needs a value", code: .stackUnderflow)
        }
        if case .task(let task) = value {
            var output = pendingOutput
            pendingOutput = ""
            value = try concreteTaskValue(task, output: &output)
            pendingOutput += output
        }
        stack.append(.boolean(try conformance(of: value, to: target)))
    }

    func conformance(of value: Value, to target: Value) throws(LanguageError) -> Bool {
        switch target {
        case .shape(let shape):
            return shapeConforms(value, to: shape)
        case .type(let type):
            return type.accepts(value)
        default:
            throw error("Conformance target must be a shape, capability, or type",
                        code: .typeError)
        }
    }

    func shapeConforms(_ value: Value, to shape: ShapeValue) -> Bool {
        guard let record = keyedFields(value) else { return false }
        return shape.fields.allSatisfy { field in
            guard let actual = record.fields[.string(field.name)] else {
                return field.optional
            }
            return field.type.accepts(actual)
        }
    }

    mutating func applyPostfixOperation() throws(LanguageError) {
        let operation = try binaryOperation()
        let available = stack.segmentCount
        guard available >= 2 || stack.segmentStart > 0 else {
            throw error("Operator \(operation.rawValue) needs two values on the stack", code: .stackUnderflow)
        }
        let originalStack = stack
        let originalPendingOutput = pendingOutput
        var output = ""
        pendingOutput = ""
        do {
            if available >= 1 { try resolveTask(at: stack.count - 1, output: &output) }
            if available >= 2 { try resolveTask(at: stack.count - 2, output: &output) }
            let left: Value = available >= 2 ? stack[stack.count - 2] : .null
            let right: Value = available >= 1 ? stack[stack.count - 1] : .null
            let result = try evaluateOperation(operation, left: left, right: right)
            stack.removeLast(min(2, available))
            stack.append(result)
            pendingOutput = originalPendingOutput + output
        } catch {
            stack = originalStack
            pendingOutput = originalPendingOutput + output
            throw error
        }
    }

    mutating func resolveTask(at index: Int, output: inout String) throws(LanguageError) {
        guard case .task(let task) = stack[index] else { return }
        guard task.hasValue else {
            try settle(task, output: &output)
            throw error("Task completed without a value", code: .invalidContext)
        }
        stack[index] = try resolvedTaskValue(task, output: &output)
    }

    func evaluateOperation(_ operation: BinaryOperation, left: Value, right: Value) throws(LanguageError) -> Value {
        if case .tuple(let lhs) = left, case .tuple(let rhs) = right {
            switch operation {
            case .add:
                guard lhs.count == rhs.count else {
                    throw error("Tuple addition requires equal arity", code: .typeError)
                }
                var elements: [Value] = []
                for index in lhs.indices {
                    elements.append(try evaluateOperation(.add, left: lhs[index], right: rhs[index]))
                }
                return .tuple(elements)
            case .multiply:
                guard lhs.count == rhs.count else {
                    throw error("Tuple dot product requires equal arity", code: .typeError)
                }
                var sum = Value.number(0)
                for index in lhs.indices {
                    if case .tuple = lhs[index] {
                        throw error("Tuple dot product requires scalar numeric components",
                                    code: .typeError)
                    }
                    if case .tuple = rhs[index] {
                        throw error("Tuple dot product requires scalar numeric components",
                                    code: .typeError)
                    }
                    let product = try evaluateOperation(.multiply, left: lhs[index], right: rhs[index])
                    guard case .number = product else {
                        throw error("Tuple dot product requires scalar numeric components",
                                    code: .typeError)
                    }
                    sum = try evaluateOperation(.add, left: sum, right: product)
                }
                return sum
            case .equal, .notEqual:
                return .boolean(operation == .equal ? lhs == rhs : lhs != rhs)
            default:
                break
            }
        }
        if operation == .multiply, case .tuple = left {
            return try scaleTuple(left, by: right)
        }
        if operation == .multiply, case .tuple = right {
            return try scaleTuple(right, by: left)
        }
        switch operation {
        case .add: return try evaluate("+", left: left, right: right)
        case .subtract: return try evaluate("-", left: left, right: right)
        case .multiply: return try evaluate("*", left: left, right: right)
        case .divide: return try evaluate("/", left: left, right: right)
        case .modulo: preconditionFailure("Modulo is dispatched before general binary evaluation")
        case .and, .or:
            guard case .boolean(let lhs) = left, case .boolean(let rhs) = right else {
                throw error("Logical operators require two booleans; use [value] to coerce",
                            code: .typeError)
            }
            return .boolean(operation == .and ? lhs && rhs : lhs || rhs)
        case .equal, .notEqual:
            switch (left, right) {
            case (.null, .null):
                return .boolean(operation == .equal)
            case (.null, _), (_, .null):
                return .boolean(operation == .notEqual)
            case (.bytes, .string), (.string, .bytes):
                return .boolean(operation == .notEqual)
            case (.structure(let lhs), .structure(let rhs)) where lhs.definition != rhs.definition:
                throw error("Equality between different struct types is not supported yet", code: .typeError)
            case (.enumeration(let lhs), .enumeration(let rhs)):
                guard lhs.definition == rhs.definition else {
                    return .boolean(operation == .notEqual)
                }
                return .boolean(operation == .equal ? lhs.caseName == rhs.caseName
                                : lhs.caseName != rhs.caseName)
            case (.enumeration(let enumeration), .symbol(let name)),
                 (.symbol(let name), .enumeration(let enumeration)):
                guard let coerced = enumeration.definition.value(named: name) else {
                    throw error(
                        "Symbol .\(name) is not a case of \(enumeration.definition.name)",
                        code: .typeError
                    )
                }
                let typed = Value.enumeration(enumeration)
                return .boolean(operation == .equal ? coerced == typed : coerced != typed)
            case (.enumeration(let enumeration), .string(let rawValue)),
                 (.string(let rawValue), .enumeration(let enumeration)):
                let matches = enumeration.definition.rawValue(for: enumeration.caseName) == rawValue
                return .boolean(operation == .equal ? matches : !matches)
            case (.number, .number), (.string, .string), (.bytes, .bytes), (.symbol, .symbol),
                 (.boolean, .boolean),
                 (.record, .record), (.structure, .structure), (.stdioHandle, .stdioHandle),
                 (.taskState, .taskState):
                return .boolean(operation == .equal ? left == right : left != right)
            default:
                throw error("Equality requires matching scalar types", code: .typeError)
            }
        case .conforms:
            return .boolean(try conformance(of: left, to: right))
        case .less, .lessOrEqual, .greater, .greaterOrEqual:
            guard case .number(let lhs) = left, case .number(let rhs) = right else {
                throw error("Ordering requires two numbers", code: .typeError)
            }
            switch operation {
            case .less: return .boolean(lhs < rhs)
            case .lessOrEqual: return .boolean(lhs <= rhs)
            case .greater: return .boolean(lhs > rhs)
            case .greaterOrEqual: return .boolean(lhs >= rhs)
            default: preconditionFailure("Ordering operation invariant")
            }
        }
    }

    func scaleTuple(_ tuple: Value, by scalar: Value) throws(LanguageError) -> Value {
        guard case .tuple(let elements) = tuple else {
            preconditionFailure("Tuple scaling requires a tuple")
        }
        var scaled: [Value] = []
        for element in elements {
            if case .tuple = element {
                scaled.append(try scaleTuple(element, by: scalar))
            } else {
                scaled.append(try evaluateOperation(.multiply, left: element, right: scalar))
            }
        }
        return .tuple(scaled)
    }

    func booleanValue(_ value: Value) throws(LanguageError) -> Value {
        switch value {
        case .boolean: return value
        case .enumeration: return .boolean(true)
        case .symbol(let name):
            guard ["true", "false"].contains(name) else {
                throw error("Symbol .\(name) cannot be coerced to Boolean", code: .typeError)
            }
            return .boolean(name == "true")
        case .number(let number): return .boolean(number != 0)
        case .string(let string): return .boolean(!string.isEmpty)
        case .bytes(let bytes): return .boolean(!bytes.data.isEmpty)
        case .null: return .boolean(false)
        case .function, .error, .array, .tuple, .record, .regex, .type, .shape,
             .fenceTemplate,
             .errorType, .structType, .structure, .boundary, .module,
             .resource, .fileHandle, .stdioHandle, .task, .timer, .taskState,
             .httpRequest, .tcpListener, .tcpStream:
            return .boolean(true)
        }
    }

    mutating func expressionOperand(
        depth: Int, allowFields: Bool = true, allowStackPeek: Bool = false,
        allowPartialAnonymousFunction: Bool = false
    ) throws(LanguageError) -> ParsedExpression {
        guard depth < 128 else { throw error("Expression nesting exceeds 128 levels") }
        skipWhitespace()
        guard position < characters.count else { throw error("Expected an expression operand") }
        let start = position
        var expression: ParsedExpression
        if position + 2 < characters.count,
           characters[position] == "?", characters[position + 1] == ":",
           characters[position + 2] == ":", isRootQueryEnd(at: position + 3) {
            position += 3
            expression = .rootContext(start)
        } else if characters[position] == "?", position + 1 < characters.count,
           (isIdentifierStart(characters[position + 1]) || characters[position + 1] == ":") {
            expression = try existenceExpression()
        } else if characters[position] == "@" {
            let selector = try stackIndexSelector()
            guard case .scalar = selector else {
                throw error("Stack value operands require a scalar index", code: .typeError)
            }
            expression = .stack(selector, true, start)
        } else if characters[position] == "?", position + 1 < characters.count,
                  characters[position + 1] == "@" {
            position += 1
            let selector = try stackIndexSelector()
            guard case .scalar = selector else {
                throw error("Stack value operands require a scalar index", code: .typeError)
            }
            expression = .stack(selector, false, start)
        } else if characters[position] == "?", position + 1 < characters.count,
                  characters[position + 1] == "!" {
            position += 2
            expression = .taskState(start)
        } else if position + 1 < characters.count,
                  characters[position] == "<", characters[position + 1] == "-" {
            position += 2
            expression = .pop(start)
        } else if characters[position] == "[" {
            expression = try bracketedExpression(depth: depth)
        } else if characters[position] == "(" {
            expression = try tupleExpression(depth: depth)
        } else if characters[position] == "#", allowStackPeek,
                  (position + 1 == characters.count
                    || characters[position + 1].isWhitespace
                    || characters[position + 1] == "#"
                    || characters[position + 1] == "]"
                    || "+-*/%<>=&".contains(characters[position + 1])) {
            let wholeStack = position + 1 < characters.count && characters[position + 1] == "#"
            position += wholeStack ? 2 : 1
            expression = .stackCount(wholeStack, start)
        } else if characters[position] == "#" {
            expression = position + 1 < characters.count && characters[position + 1] == "<"
                ? .literal(.shape(try shapeLiteral(depth: depth)), start)
                : try recordExpression(depth: depth)
        } else if characters[position] == "{" {
            let function = try functionDefinition(
                allowPartialSignature: allowPartialAnonymousFunction
            )
            guard function.name == nil else {
                throw error("Tuple expressions require an anonymous function")
            }
            expression = .literal(.function(function), start)
        } else if isURIStart(in: characters, at: position) {
            let uri = try uriLiteral(expressionContext: true)
            expression = .literal(
                uri.hasPrefix("stdio://in") ? .stdioHandle(.input)
                    : uri.hasPrefix("stdio://out") ? .stdioHandle(.output)
                    : uri.hasPrefix("stdio://err") ? .stdioHandle(.error)
                    : .resource(ResourceLocation(uri, baseURL: importBase)),
                start
            )
        } else if characters[position] == "." {
            if position + 1 < characters.count,
               (characters[position + 1] == "("
                    || characterStartsWithQuote(characters[position + 1])) {
                expression = try symbolExpression(depth: depth + 1)
            } else {
                let name = try dotName()
                let type = ParsedExpression.dot(name, start)
                if name == "type", position < characters.count, characters[position] == "#" {
                    expression = .structConstruction(
                        type, try structInputExpression(depth: depth + 1), start
                    )
                } else {
                    expression = type
                }
            }
        } else if isIdentifierStart(characters[position]) || characters[position] == ":" {
            var scopeDepth = 0
            while position < characters.count, characters[position] == ":" {
                scopeDepth += 1
                position += 1
            }
            guard scopeDepth <= 2, position < characters.count,
                  isIdentifierStart(characters[position]) else {
                throw error("Expected an attached scoped variable name")
            }
            let name = identifier()
            let isQualified = scopeDepth == 0 && position < characters.count
                && characters[position] == ":" && position + 1 < characters.count
                && isIdentifierStart(characters[position + 1])
            if isQualified {
                position = start
                let reference = try parseValueReference()
                if position < characters.count, characters[position] == "#" {
                    expression = .structConstruction(
                        .literal(reference.value, start),
                        try structInputExpression(depth: depth + 1), start
                    )
                } else {
                    expression = .literal(reference.value, start)
                }
            } else if scopeDepth == 0, position < characters.count, characters[position] == "#" {
                expression = .structConstruction(
                    .reference(name, 0, start),
                    try structInputExpression(depth: depth + 1), start
                )
            } else {
                expression = .reference(name, scopeDepth, start)
            }
        } else {
            expression = .literal(try scalar(allowStackPeek: allowStackPeek), start)
        }
        while allowFields, position < characters.count, characters[position] == "." {
            let fieldStart = position
            expression = .field(expression, try dotName(), fieldStart)
        }
        return expression
    }

    mutating func shapeLiteral(depth: Int) throws(LanguageError) -> ShapeValue {
        guard depth < 128 else { throw error("Shape nesting exceeds 128 levels") }
        guard position + 2 < characters.count,
              characters[position] == "#", characters[position + 1] == "<",
              characters[position + 2] == "(" else {
            throw error("A shape requires an attached #<(")
        }
        position += 3
        var fields: [ShapeField] = []
        var explicitFields: Set<String> = []
        skipWhitespace()
        while position < characters.count, characters[position] != ")" {
            if position + 2 < characters.count,
               characters[position...position + 2].allSatisfy({ $0 == "." }) {
                position += 3
                let source = try evaluateExpression(
                    expressionOperand(depth: depth + 1)
                )
                guard case .shape(let shape) = source else {
                    throw error("Shape spread requires a shape", code: .typeError)
                }
                for field in shape.fields {
                    fields.removeAll { $0.name == field.name }
                    fields.append(field)
                }
            } else {
                let option = try contractField(strictTypes: true, existing: [])
                guard explicitFields.insert(option.name).inserted else {
                    throw error("Duplicate struct field \(option.name)")
                }
                let field = ShapeField(
                    name: option.name, type: option.type ?? .any,
                    optional: option.optional, defaultValue: option.defaultValue,
                    literalDefault: option.literalDefault, converter: option.converter,
                    recovery: option.recovery, captured: variables,
                    parentScope: scopeID
                )
                fields.removeAll { $0.name == field.name }
                fields.append(field)
            }
            skipWhitespace()
            if position < characters.count, characters[position] == ")" { break }
            guard position < characters.count, characters[position] == "," else {
                throw error("Contract fields must be separated by commas")
            }
            position += 1
            skipWhitespace()
            guard position < characters.count, characters[position] != ")" else {
                throw error("A trailing contract comma requires a field")
            }
        }
        guard position < characters.count, characters[position] == ")" else {
            throw error("Unterminated contract")
        }
        position += 1
        return ShapeValue(fields: fields, captured: variables, parentScope: scopeID)
    }

    mutating func recordExpression(depth: Int) throws(LanguageError) -> ParsedExpression {
        guard depth < 128 else { throw error("Record nesting exceeds 128 levels") }
        let start = position
        position += 1
        guard position < characters.count, characters[position] == "(" else {
            throw error("A record requires an attached opening parenthesis")
        }
        position += 1
        skipWhitespace()
        var entries: [ParsedRecordEntry] = []
        if position < characters.count, characters[position] == ")" {
            position += 1
            return .record(entries, start)
        }
        while true {
            guard position < characters.count else { throw error("Unterminated record") }
            if position + 2 < characters.count,
               characters[position...position + 2].allSatisfy({ $0 == "." }) {
                let spreadStart = position
                position += 3
                let source = try expressionOperand(depth: depth + 1)
                entries.append(.spread(source, spreadStart))
                skipWhitespace()
                if position < characters.count, characters[position] == ")" {
                    position += 1
                    return .record(entries, start)
                }
                guard position < characters.count, characters[position] == "," else {
                    throw error("Record fields must be separated by commas")
                }
                position += 1
                skipWhitespace()
                guard position < characters.count, characters[position] != ")" else {
                    throw error("A trailing record comma requires a field")
                }
                continue
            }
            let key: ParsedExpression
            let fieldValue: ParsedExpression
            if isIdentifierStart(characters[position]) {
                let keyStart = position
                let name = identifier()
                key = .literal(.string(name), keyStart)
                skipWhitespace()
                if position < characters.count, characters[position] == ":" {
                    position += 1
                    fieldValue = try expressionOperand(depth: depth + 1)
                } else {
                    fieldValue = .reference(name, 0, keyStart)
                }
            } else {
                key = try expressionOperand(depth: depth + 1)
                skipWhitespace()
                guard position < characters.count, characters[position] == ":" else {
                    throw error("A record key requires a value")
                }
                position += 1
                fieldValue = try expressionOperand(depth: depth + 1)
            }
            entries.append(.field(ParsedRecordField(key: key, value: fieldValue)))
            skipWhitespace()
            if position < characters.count, characters[position] == ")" {
                position += 1
                return .record(entries, start)
            }
            guard position < characters.count, characters[position] == "," else {
                throw error("Record fields must be separated by commas")
            }
            position += 1
            skipWhitespace()
            guard position < characters.count, characters[position] != ")" else {
                throw error("A trailing record comma requires a field")
            }
        }
    }

    mutating func looksLikeTupleLiteral() throws(LanguageError) -> Bool {
        let end = try balancedEnd(from: position)
        if end + 1 < characters.count, characters[end + 1] == ">" { return false }

        var cursor = position + 1
        while cursor < end, characters[cursor].isWhitespace { cursor += 1 }
        if cursor == end { return true }

        var delimiterDepth = 0
        let loopCharacters: Set<Character> = [
            "+", "-", "*", "/", "<", ">", "=", "&", "!", "^", "{", "|", ";",
        ]
        while cursor < end {
            let character = characters[cursor]
            if characterStartsWithQuote(character) {
                guard let literalEnd = quotedLiteralEnd(in: characters, from: cursor),
                      literalEnd < end else {
                    throw error("Unterminated tuple string")
                }
                cursor = literalEnd + 1
                continue
            }
            if Sigils.isURIStart(in: characters, at: cursor) {
                cursor += 1
                while cursor < end,
                      !characters[cursor].isWhitespace,
                      characters[cursor] != ",",
                      characters[cursor] != ")",
                      characters[cursor] != "]",
                      characters[cursor] != "}" {
                    cursor += 1
                }
                continue
            }
            if Sigils.startsRegexLiteral(in: characters, at: cursor),
               let regexEnd = Sigils.regexLiteralEnd(in: characters, from: cursor) {
                cursor = regexEnd + 1
                while cursor < end, characters[cursor].isLetter { cursor += 1 }
                continue
            }
            if character == "(" || character == "[" {
                delimiterDepth += 1
            } else if character == ")" || character == "]" {
                delimiterDepth -= 1
            } else if delimiterDepth == 0 {
                if character == "," { return true }
                if character == "<", cursor + 1 < end, characters[cursor + 1] == "-" {
                    if cursor + 2 < end, isDigit(characters[cursor + 2]) { return false }
                    cursor += 2
                    continue
                }
                if character == "-", cursor + 1 < end,
                   isDigit(characters[cursor + 1]) {
                    cursor += 1
                    continue
                }
                if loopCharacters.contains(character) { return false }
            }
            cursor += 1
        }
        return true
    }

    mutating func tupleExpression(depth: Int) throws(LanguageError) -> ParsedExpression {
        guard depth < 128 else { throw error("Tuple nesting exceeds 128 levels") }
        let start = position
        position += 1
        skipWhitespace()
        var elements: [ParsedExpression] = []
        if position < characters.count, characters[position] == ")" {
            position += 1
            return .tuple(elements, start)
        }
        while true {
            elements.append(try expressionOperand(depth: depth + 1))
            skipWhitespace()
            if position < characters.count, characters[position] == ")" {
                position += 1
                return .tuple(elements, start)
            }
            guard position < characters.count, characters[position] == "," else {
                throw error("Tuple elements must be separated by commas")
            }
            position += 1
            skipWhitespace()
            guard position < characters.count, characters[position] != ")" else {
                throw error("A trailing tuple comma requires a value")
            }
        }
    }

    mutating func tupleLiteral(depth: Int) throws(LanguageError) -> Value {
        try evaluateExpression(tupleExpression(depth: depth))
    }

    mutating func bracketedExpression(depth: Int) throws(LanguageError) -> ParsedExpression {
        let start = position
        position += 1
        let left = try expressionOperand(depth: depth + 1, allowStackPeek: true)
        skipWhitespace()
        if position < characters.count, characters[position] == "]" {
            position += 1
            return .boolean(left, start)
        }
        if position < characters.count, characters[position] == "~" {
            position += 1
            let fallback = try expressionOperand(depth: depth + 1, allowStackPeek: true)
            skipWhitespace()
            guard position < characters.count, characters[position] == "]" else {
                throw error("A bracketed default requires one fallback operand")
            }
            position += 1
            return .defaultValue(left, fallback, start)
        }
        let operationStart = position
        let operation = try binaryOperation()
        let right = try expressionOperand(depth: depth + 1, allowStackPeek: true)
        skipWhitespace()
        guard position < characters.count, characters[position] == "]" else {
            throw error("A bracketed expression requires one binary operation or one coercion operand")
        }
        position += 1
        return .binary(operation, left, right, operationStart)
    }

    mutating func existenceExpression() throws(LanguageError) -> ParsedExpression {
        guard position < characters.count, characters[position] == "?" else {
            throw error("An existence query starts with ?")
        }
        let start = position
        position += 1
        var depth = 0
        while position < characters.count, characters[position] == ":" {
            depth += 1
            position += 1
        }
        guard depth <= 2, position < characters.count,
              isIdentifierStart(characters[position]) else {
            throw error("Attach a binding reference to ?")
        }
        let name = identifier()
        var fields: [String] = []
        while position < characters.count, characters[position] == "." {
            position += 1
            guard position < characters.count,
                  isIdentifierStart(characters[position]) else {
                throw error("Attach a field name to ?object.")
            }
            fields.append(identifier())
        }
        return .referenceExists(name, depth, fields, start)
    }

    mutating func evaluateExpression(_ expression: ParsedExpression) throws(LanguageError) -> Value {
        try rejectMixedStackOperands(expression)
        var evaluation = ExpressionEvaluation(stack: stack)
        let value = try evaluateExpression(expression, evaluation: &evaluation)
        let poppedPositions = evaluation.popCount == 0
            ? []
            : Array((evaluation.values.count - evaluation.popCount)..<evaluation.values.count)
        for position in (evaluation.consumedPositions.union(poppedPositions)).sorted(by: >) {
            stack.remove(at: position)
        }
        return value
    }

    mutating func evaluateExpression(
        _ expression: ParsedExpression, evaluation: inout ExpressionEvaluation
    ) throws(LanguageError) -> Value {
        let savedStart = instructionStart
        defer { instructionStart = savedStart }
        switch expression {
        case .literal(let value, _):
            return value
        case .dot(let name, let start):
            instructionStart = start
            return try dotValue(name)
        case .symbol(let expression, let start):
            instructionStart = start
            let value = try evaluateExpression(expression, evaluation: &evaluation)
            guard case .string(let name) = value else {
                throw error("Symbol construction requires a string", code: .typeError)
            }
            return symbolValue(named: name)
        case .reference(let name, let depth, let start):
            instructionStart = start
            let scope: Int
            switch depth {
            case 0:
                return try unqualifiedValue(named: name)
            case 2: scope = lexicalRoot()
            default:
                guard let parent = context.scopes[scopeID]?.parent else {
                    throw error("The current scope has no parent", code: .undefinedVariable)
                }
                scope = parent
            }
            return try variable(named: name, in: scope)
        case .referenceExists(let name, let depth, let fields, let start):
            instructionStart = start
            let root: Value
            do {
                if depth == 0 {
                    root = try unqualifiedValue(named: name)
                } else {
                    let scope: Int
                    if depth == 2 {
                        scope = lexicalRoot()
                    } else {
                        guard let parent = context.scopes[scopeID]?.parent else {
                            return .boolean(false)
                        }
                        scope = parent
                    }
                    root = try variable(named: name, in: scope)
                }
            } catch let failure where failure.code == .undefinedVariable {
                return .boolean(false)
            }
            var current = root
            for field in fields {
                guard let record = keyedFields(current) else {
                    throw error("Dot existence requires a record-like value", code: .typeError)
                }
                guard let value = record.fields[.string(field)] else {
                    return .boolean(false)
                }
                current = value
            }
            return .boolean(true)
        case .stack(let selector, let consuming, let start):
            instructionStart = start
            guard case .scalar(let index) = selector else {
                throw error("Stack value operands require a scalar index", code: .typeError)
            }
            let position = try stackPosition(
                index, count: evaluation.values.count, segmentStart: evaluation.segmentStart
            )
            if consuming { evaluation.consumedPositions.insert(position) }
            return evaluation.values[position]
        case .stackCount(let wholeStack, let start):
            instructionStart = start
            let count = wholeStack
                ? evaluation.values.count { $0 != .boundary }
                : evaluation.values.count - evaluation.segmentStart
            return .number(Double(count))
        case .taskState(let start):
            instructionStart = start
            guard let value = evaluation.values.last else {
                throw error("Task state inspection needs a value", code: .stackUnderflow)
            }
            if case .task(let task) = value {
                return .taskState(TaskState(rawValue: task.state)!)
            }
            if case .timer(let timer) = value {
                return .taskState(TaskState(rawValue: timer.status)!)
            }
            throw error("Task state inspection requires a task or timer", code: .typeError)
        case .rootContext(let start):
            instructionStart = start
            return .boolean(isRootExecution)
        case .pop(let start):
            instructionStart = start
            let position = evaluation.values.count - 1 - evaluation.popCount
            guard position >= evaluation.segmentStart else {
                throw error("Pop needs a value on the stack", code: .stackUnderflow)
            }
            evaluation.popCount += 1
            return evaluation.values[position]
        case .tuple(let expressions, _):
            var values: [Value] = []
            for expression in expressions {
                values.append(try evaluateExpression(expression, evaluation: &evaluation))
            }
            return .tuple(values)
        case .record(let entries, let start):
            var values: [Value: Value] = [:]
            var ordered: [(key: Value, value: Value)] = []
            var literalKeys: Set<Value> = []
            for entry in entries {
                switch entry {
                case .spread(let expression, let spreadStart):
                    instructionStart = spreadStart
                    let source = try evaluateExpression(
                        expression, evaluation: &evaluation
                    )
                    let record: RecordValue
                    switch source {
                    case .record(let value):
                        record = value
                    case .structure(let value):
                        record = value.fields
                    default:
                        throw error(
                            "Record spread requires a record or struct value",
                            code: .typeError
                        )
                    }
                    for (key, value) in record.entries {
                        values[key] = value
                        ordered.removeAll { $0.key == key }
                        ordered.append((key: key, value: value))
                    }
                case .field(let field):
                    let key = try evaluateExpression(field.key, evaluation: &evaluation)
                    instructionStart = start
                    guard literalKeys.insert(key).inserted else {
                        throw error("Duplicate record key")
                    }
                    let value = try evaluateExpression(
                        field.value, evaluation: &evaluation
                    )
                    values[key] = value
                    ordered.removeAll { $0.key == key }
                    ordered.append((key: key, value: value))
                }
            }
            return .record(RecordValue(fields: values, entries: ordered))
        case .structConstruction(let type, let input, let start):
            instructionStart = start
            let target = try evaluateExpression(type, evaluation: &evaluation)
            let value = try evaluateExpression(input, evaluation: &evaluation)
            var output = ""
            defer { pendingOutput += output }
            switch target {
            case .structType(let definition):
                return .structure(try prepareStruct(
                    definition, input: value, keepExtras: false, output: &output
                ))
            case .shape(let shape):
                return .record(try prepareRecord(shape, input: value, output: &output))
            case .fenceTemplate(let template):
                let fields = try prepareRecord(template.shape, input: value, output: &output)
                let text = try renderFenceBody(
                    template.body,
                    captured: template.captured,
                    fields: fields
                )
                return try invokeFenceConstructor(
                    template.constructor, text: text, output: &output
                )
            default:
                throw error("Construction requires a struct type or shape", code: .typeError)
            }
        case .field(let expression, let name, let start):
            let source = try evaluateExpression(expression, evaluation: &evaluation)
            instructionStart = start
            if case .task(let task) = source {
                var output = ""
                let resolved = try concreteTaskValue(task, output: &output)
                pendingOutput += output
                return try fieldValue(resolved, name: name)
            }
            return try fieldValue(source, name: name)
        case .binary(let operation, let left, let right, let start):
            let lhs = try evaluateExpression(left, evaluation: &evaluation)
            if operation == .and || operation == .or {
                instructionStart = start
                guard case .boolean(let boolean) = lhs else {
                    throw error("Logical operators require booleans; use [value] to coerce",
                                code: .typeError)
                }
                if (operation == .and && !boolean) || (operation == .or && boolean) {
                    return lhs
                }
            }
            let rhs = try evaluateExpression(right, evaluation: &evaluation)
            instructionStart = start
            if operation == .modulo {
                return try evaluateModulo(lhs, right: rhs)
            }
            return try evaluateOperation(operation, left: lhs, right: rhs)
        case .boolean(let operand, let start):
            let value = try evaluateExpression(operand, evaluation: &evaluation)
            instructionStart = start
            return try booleanValue(value)
        case .defaultValue(let source, let fallback, let start):
            instructionStart = start
            do {
                let value = try evaluateExpression(source, evaluation: &evaluation)
                if value != .null { return value }
            } catch let failure where failure.code == .undefinedVariable {
                // Only an attached default makes a missing reference defaultable.
            }
            return try evaluateExpression(fallback, evaluation: &evaluation)
        }
    }

    func rejectMixedStackOperands(_ expression: ParsedExpression) throws(LanguageError) {
        var stack = false
        var pop = false
        collectStackOperandStyles(expression, stack: &stack, pop: &pop)
        guard !(stack && pop) else {
            throw error(
                "A value expression cannot mix @ selectors with <- operands",
                code: .mixedStackOperandStyles
            )
        }
    }

    func collectStackOperandStyles(
        _ expression: ParsedExpression, stack: inout Bool, pop: inout Bool
    ) {
        switch expression {
        case .stack, .stackCount, .taskState:
            stack = true
        case .pop:
            pop = true
        case .tuple(let expressions, _):
            for expression in expressions {
                collectStackOperandStyles(expression, stack: &stack, pop: &pop)
            }
        case .symbol(let expression, _):
            collectStackOperandStyles(expression, stack: &stack, pop: &pop)
        case .record(let entries, _):
            for entry in entries {
                switch entry {
                case .spread(let source, _):
                    collectStackOperandStyles(source, stack: &stack, pop: &pop)
                case .field(let field):
                    collectStackOperandStyles(field.key, stack: &stack, pop: &pop)
                    collectStackOperandStyles(field.value, stack: &stack, pop: &pop)
                }
            }
        case .structConstruction(let type, let input, _):
            collectStackOperandStyles(type, stack: &stack, pop: &pop)
            collectStackOperandStyles(input, stack: &stack, pop: &pop)
        case .field(let source, _, _), .boolean(let source, _):
            collectStackOperandStyles(source, stack: &stack, pop: &pop)
        case .binary(_, let left, let right, _):
            collectStackOperandStyles(left, stack: &stack, pop: &pop)
            collectStackOperandStyles(right, stack: &stack, pop: &pop)
        case .defaultValue(let source, let fallback, _):
            collectStackOperandStyles(source, stack: &stack, pop: &pop)
            collectStackOperandStyles(fallback, stack: &stack, pop: &pop)
        case .literal, .dot, .rootContext, .reference, .referenceExists:
            break
        }
    }

    func balancedEnd(from start: Int) throws(LanguageError) -> Int {
        let closers: [Character: Character] = ["{": "}", "[": "]", "(": ")"]
        var pending: [Character] = []
        var cursor = start
        while cursor < characters.count {
            let character = characters[cursor]
            if startsFenceLiteral(in: characters, at: cursor) {
                guard let end = fenceLiteralEnd(in: characters, from: cursor) else {
                    throw error("Unterminated fenced literal")
                }
                cursor = end
            } else if characterStartsWithQuote(character) {
                guard let end = quotedLiteralEnd(in: characters, from: cursor) else {
                    throw error("Unterminated string")
                }
                cursor = end
            } else if Sigils.startsRegexLiteral(in: characters, at: cursor) {
                guard let end = Sigils.regexLiteralEnd(in: characters, from: cursor) else {
                    throw error("Unterminated regex literal")
                }
                cursor = end
                while cursor + 1 < characters.count, characters[cursor + 1].isLetter {
                    cursor += 1
                }
            } else if pending.last == "}", character != "{", character != "}" {
                // Function-body instruction syntax remains lazy, as before.
            } else if let closer = closers[character] {
                pending.append(closer)
            } else if character == "}" || character == "]" || character == ")" {
                guard pending.popLast() == character else { throw error("Mismatched closing delimiter") }
                if pending.isEmpty { return cursor }
            }
            cursor += 1
        }
        throw error("Unterminated delimited body")
    }

    var beginsFunctionBranch: Bool {
        position < characters.count && (characters[position] == "{"
            || (characters[position] == "!" && position + 1 < characters.count && characters[position + 1] == "{")
            || (characters[position] == "|" && position + 2 < characters.count
                && characters[position + 1] == "!" && characters[position + 2] == "{"))
    }

    mutating func functionBranch() throws(LanguageError) -> Range<Int> {
        let start = position
        if characters[position] == "|" { position += 1 }
        if characters[position] == "!" { position += 1 }
        // Locate and validate the definition without installing or invoking it.
        _ = try functionDefinition()
        return start..<position
    }

    mutating func executeBody(_ range: Range<Int>, output: inout String) throws(LanguageError) {
        if debugging {
            ExecutionSession.DebuggerTrace.current?.enterFrame("block")
        }
        defer {
            if debugging { ExecutionSession.DebuggerTrace.current?.exitFrame() }
        }
        position = range.lowerBound
        while loopTransfer == nil, let next = nextPosition, next < range.upperBound {
            position = next
            instructionStart = next
            if debugging { try executeInstructionDebug(output: &output) }
            else { try executeInstruction(output: &output) }
        }
    }

    mutating func loopTest() throws(LanguageError) {
        guard !loops.isEmpty else { throw error("Loop tests require an enclosing loop") }
        let expression = try bracketedExpression(depth: 0)
        var target: Int?
        if position < characters.count, characters[position] == ":" {
            position += 1
            guard position < characters.count, isIdentifierStart(characters[position]) else {
                throw error("Attach an enclosing loop label to the test")
            }
            let label = identifier()
            guard let index = loops.lastIndex(where: { $0.label == label }) else {
                throw error("Unknown enclosing loop label \(label)")
            }
            guard loops[index].repeating else {
                throw error("Labeled collection-loop restarts are not supported yet")
            }
            target = index
        }
        guard case .boolean(let matches) = try evaluateExpression(expression) else {
            throw error("Loop tests require a boolean; use [value] to coerce", code: .typeError)
        }
        if let target {
            if matches { loopTransfer = .restart(target) }
        } else if !matches {
            loopTransfer = .stop(loops.count - 1)
        }
    }

    mutating func recoveryBoundary(output: inout String) throws(LanguageError) {
        let end = try balancedEnd(from: position)
        var masked = characters
        var registrations: [(String, RegisteredErrorHandler)] = []
        var cursor = position + 1
        while cursor < end {
            if characterStartsWithQuote(characters[cursor]) {
                guard let literalEnd = quotedLiteralEnd(in: characters, from: cursor),
                      literalEnd < end else {
                    throw error("Unterminated string in recovery boundary")
                }
                cursor = literalEnd + 1
                continue
            }
            if characters[cursor] == "$", looksLikeRegisteredHandler(at: cursor, before: end) {
                var probe = self
                probe.position = cursor
                probe.instructionStart = cursor
                let registration = try probe.parseRegisteredErrorHandler()
                registrations.append((registration.identifier, registration.handler))
                for index in cursor..<probe.position where masked[index] != "\n" {
                    masked[index] = " "
                }
                cursor = probe.position
                continue
            }
            if characters[cursor] == "{"
                || characters[cursor] == "["
                || characters[cursor] == "(" {
                cursor = try balancedEnd(from: cursor) + 1
                continue
            }
            cursor += 1
        }

        let previousHandlers = context.scopes[scopeID]?.errorHandlers ?? [:]
        var scopedHandlers = previousHandlers
        for (identifier, handler) in registrations {
            scopedHandlers[identifier] = handler
        }
        context.scopes[scopeID]?.errorHandlers = scopedHandlers

        var child = Parser(
            body: FunctionBody(
                characters: masked, locations: locations, base: importBase,
                sourceURL: sourceURL
            ),
            stack: stack, context: context,
            scopeID: scopeID, debugging: debugging, taskOwner: taskOwner
        )
        child.position = position + 2
        child.structContext = structContext
        defer {
            context = child.context
            stack = child.stack
            context.scopes[scopeID]?.errorHandlers = previousHandlers
            position = end + 1
        }
        try child.executeBody((position + 2)..<end, output: &output)
    }

    func looksLikeRegisteredHandler(at start: Int, before end: Int) -> Bool {
        var cursor = start + 1
        guard cursor < end else { return false }
        if characters[cursor] == "*" {
            cursor += 1
        } else {
            guard isIdentifierStart(characters[cursor]) else { return false }
            while cursor < end,
                  isIdentifierStart(characters[cursor]) || isDigit(characters[cursor]) {
                cursor += 1
            }
            while cursor + 1 < end,
                  characters[cursor] == "-",
                  isIdentifierStart(characters[cursor + 1]) {
                cursor += 1
                while cursor < end,
                      isIdentifierStart(characters[cursor]) || isDigit(characters[cursor]) {
                    cursor += 1
                }
            }
        }
        return cursor < end && characters[cursor] == "%"
    }

    mutating func loop(segmentInput: Bool, output: inout String) throws(LanguageError) {
        let configuration = try prepareLoop(segmentInput: segmentInput)
        try executeLoop(configuration, segmentInput: segmentInput, output: &output)
    }

    mutating func prepareLoop(segmentInput: Bool) throws(LanguageError) -> LoopConfiguration {
        guard loops.count < 32 else { throw error("Loop nesting exceeds 32 levels") }
        guard controlDepth < 128 else { throw error("Control nesting exceeds 128 levels") }
        let savedStart = instructionStart
        let end = try balancedEnd(from: position)
        position += 1
        let repeating = position < end && characters[position] == "*"
        if repeating { position += 1 }
        let sharedStack = repeating && position < end && characters[position] == "|"
        if sharedStack { position += 1 }
        guard !segmentInput || !repeating else {
            throw error("Repetition loops do not select a collection source")
        }
        let batchSize = try loopBatchSize(before: end, repeating: repeating)
        var label: String?
        if repeating, position < end, characters[position] == ":" {
            position += 1
            guard position < end, isIdentifierStart(characters[position]) else {
                throw error("Attach a loop label to the colon")
            }
            let name = identifier()
            guard !loops.contains(where: { $0.label == name }) else {
                throw error("Duplicate enclosing loop label \(name)")
            }
            label = name
        }
        let start = position
        if let first = nextPosition, first < end, characters[first] == "?",
           first + 1 == end || characters[first + 1].isWhitespace {
            throw error("Attach ? to a conditional opener or loop test")
        }
        var separator: Int?
        var cursor = start
        while cursor < end {
            if characterStartsWithQuote(characters[cursor]) {
                guard let literalEnd = quotedLiteralEnd(in: characters, from: cursor),
                      literalEnd < end else {
                    throw error("Unterminated string in loop body")
                }
                cursor = literalEnd + 1
                continue
            }
            switch characters[cursor] {
            case "{", "[", "(":
                cursor = try balancedEnd(from: cursor) + 1
            case ";":
                guard separator == nil else {
                    throw error("Only one loop initialization separator is supported")
                }
                separator = cursor
                cursor += 1
            default:
                cursor += 1
            }
        }
        guard !sharedStack || separator == nil else {
            throw error("Shared-stack repetition does not accept initialization", code: .syntaxError)
        }
        position = end + 1
        var returns: FunctionValue.FunctionOutputs = .shared
        if position < characters.count, characters[position] == ">" {
            guard !sharedStack else {
                throw error("Shared-stack repetition does not declare outputs", code: .syntaxError)
            }
            position += 1
            if position < characters.count, characters[position] == "|" {
                position += 1
                returns = .collection
            } else {
                returns = .fixed(try functionCount())
            }
        }
        let finish = position
        let source: [Value]
        if repeating {
            source = []
        } else if segmentInput {
            source = Array(stack.takeSegment(consuming: true).reversed())
        } else {
            guard let value = stack.popLast() else {
                throw error("A collection loop needs one input value", code: .stackUnderflow)
            }
            if case .array(let elements) = value { source = elements }
            else { source = [value] }
        }
        return LoopConfiguration(
            savedStart: savedStart, finish: finish, start: start, end: end, separator: separator,
            repeating: repeating, sharedStack: sharedStack, label: label, batchSize: batchSize,
            returns: returns, source: source
        )
    }

    mutating func executeLoop(
        _ configuration: LoopConfiguration, segmentInput: Bool, output: inout String
    ) throws(LanguageError) {
        if configuration.sharedStack {
            try executeSharedStackLoop(configuration, output: &output)
            return
        }
        var child = Parser(
            body: FunctionBody(
                characters: characters, locations: locations, base: importBase
            ),
            stack: EvaluationStack([]), context: context,
            scopeID: scopeID, debugging: debugging, taskOwner: taskOwner
        )
        child.structContext = structContext
        child.controlDepth = controlDepth + 1
        child.loops = loops + [LoopFrame(label: configuration.label, repeating: configuration.repeating)]
        let frame = loops.count
        let body = (configuration.separator.map { $0 + 1 } ?? configuration.start)..<configuration.end
        defer {
            context = child.context
            position = configuration.finish
            instructionStart = configuration.savedStart
        }
        if let separator = configuration.separator {
            try child.executeBody(configuration.start..<separator, output: &output)
            guard child.loopTransfer == nil else {
                throw error("Loop control in initialization is not supported")
            }
        }
        var next = 0
        while configuration.repeating || next < configuration.source.count {
            if context.standardIO.isInputCancelled?() == true {
                throw error("Execution cancelled", code: .invalidContext)
            }
            if !configuration.repeating {
                child.appendLoopBatch(from: configuration.source, next: &next, limit: configuration.batchSize)
            }
            try child.executeBody(body, output: &output)
            if let transfer = child.loopTransfer, transfer.target != frame {
                loopTransfer = transfer
                return
            }
            try child.retainLoopValues(configuration.returns, at: configuration.savedStart)
            if case .stop = child.loopTransfer { break }
            child.loopTransfer = nil
        }
        try child.retainLoopValues(configuration.returns, at: configuration.savedStart)
        if case .shared = configuration.returns {
            stack.append(contentsOf: child.stack.values)
        } else {
            try returnValues(child.stack, outputs: configuration.returns, segmentOutput: segmentInput)
        }
    }

    mutating func executeSharedStackLoop(
        _ configuration: LoopConfiguration, output: inout String
    ) throws(LanguageError) {
        loops.append(LoopFrame(label: configuration.label, repeating: true))
        controlDepth += 1
        let frame = loops.count - 1
        defer {
            loops.removeLast()
            controlDepth -= 1
            position = configuration.finish
            instructionStart = configuration.savedStart
        }
        while true {
            if context.standardIO.isInputCancelled?() == true {
                throw error("Execution cancelled", code: .invalidContext)
            }
            try executeBody(configuration.start..<configuration.end, output: &output)
            if let transfer = loopTransfer, transfer.target != frame {
                return
            }
            if case .stop = loopTransfer { break }
            loopTransfer = nil
        }
        loopTransfer = nil
    }

    // Keep batch parsing and slicing temporaries off the recursive loop execution frame.
    mutating func loopBatchSize(before end: Int, repeating: Bool) throws(LanguageError) -> Int {
        guard position < end, characters[position] == "<" else { return 1 }
        guard !repeating else { throw error("Repetition loops do not accept a batch size") }
        position += 1
        if position < end, isIdentifierStart(characters[position]) || characters[position] == ":" {
            let reference = try scopedName()
            let value = try variable(named: reference.name, in: reference.scope)
            guard case .number(let number) = value, let size = Int(exactly: number), size != 0 else {
                throw error("Loop batch sizes must be nonzero whole numbers representable as integers",
                            code: .typeError)
            }
            return size
        }
        let size = try functionCount(allowNegative: true)
        guard size != 0 else { throw error("Loop batch sizes must be nonzero integers") }
        return size
    }

    mutating func appendLoopBatch(from source: [Value], next: inout Int, limit: Int) {
        let size = Int(min(limit.magnitude, UInt(source.count - next)))
        let end = next + size
        if limit < 0 {
            stack.append(contentsOf: source[(source.count - end)..<(source.count - next)].reversed())
        } else {
            stack.append(contentsOf: source[next..<end])
        }
        next = end
    }

    mutating func retainLoopValues(
        _ outputs: FunctionValue.FunctionOutputs, at start: Int
    ) throws(LanguageError) {
        instructionStart = start
        if case .fixed(let count) = outputs {
            guard stack.segmentCount >= count else {
                throw error("Loop produced fewer than \(count) declared carried values", code: .stackUnderflow)
            }
            let retained = Array(stack.suffix(count))
            stack = EvaluationStack(retained)
        } else if stack.segmentStart != 0 {
            throw error("Loop carry with unclosed private boundaries is not supported", code: .typeError)
        }
    }

    mutating func conditional(output: inout String) throws(LanguageError) -> Bool {
        guard position + 1 < characters.count, characters[position] == "(",
              characters[position + 1] == "?" else {
            throw error("A conditional must start with attached (?")
        }
        let inverted = position + 2 < characters.count && characters[position + 2] == "!"
        guard controlDepth < 128 else { throw error("Conditional nesting exceeds 128 levels") }
        let end = try balancedEnd(from: position)
        let savedStart = instructionStart
        controlDepth += 1
        defer {
            controlDepth -= 1
            instructionStart = savedStart
            position = end + 1
        }
        position += inverted ? 3 : 2
        let firstCondition = try expressionOperand(depth: 0)
        skipWhitespace()
        guard position < end else { throw error("A conditional requires a branch") }
        var arms: [(condition: ParsedExpression?, body: Range<Int>)] = []
        if beginsFunctionBranch {
            arms.append((firstCondition, try functionBranch()))
            skipWhitespace()
            while position < end {
                if beginsFunctionBranch {
                    arms.append((nil, try functionBranch()))
                    skipWhitespace()
                    guard position == end else { throw error("The default branch must be last") }
                } else {
                    let condition = try expressionOperand(depth: 0)
                    skipWhitespace()
                    guard position < end, beginsFunctionBranch else {
                        throw error("Each conditional-chain condition requires a delimited branch")
                    }
                    arms.append((condition, try functionBranch()))
                    skipWhitespace()
                }
            }
        } else {
            arms.append((firstCondition, position..<end))
        }
        for arm in arms {
            if let condition = arm.condition {
                guard case .boolean(let matches) = try evaluateExpression(condition) else {
                    throw error("Conditional selection requires a boolean; use [value] to coerce",
                                code: .typeError)
                }
                if inverted ? matches : !matches { continue }
            }
            try executeBody(arm.body, output: &output)
            return true
        }
        return false
    }

    mutating func rootConditional(output: inout String) throws(LanguageError) {
        let end = try balancedEnd(from: position)
        position += 4
        if isRootExecution {
            try executeBody(position..<end, output: &output)
        }
        position = end + 1
    }

    var isRootExecution: Bool {
        switch (context.rootDocumentURL, sourceURL) {
        case (nil, nil): return true
        case let (expected?, actual?): return expected == actual
        default: return false
        }
    }

    func isRootQueryEnd(at position: Int) -> Bool {
        guard position < characters.count else { return true }
        return characters[position].isWhitespace
            || ")]},<>=%!&|+*/~?-".contains(characters[position])
    }

    mutating func enumDefinition() throws(LanguageError)
        -> (definition: EnumDefinition, exported: Bool) {
        position += 2
        let exported = position < characters.count && characters[position] == ":"
        if exported { position += 1 }
        guard position < characters.count, isIdentifierStart(characters[position]) else {
            throw error("Attach a name to the enum definition")
        }
        let name = identifier()
        guard position + 1 < characters.count,
              characters[position] == "<", characters[position + 1] == "(" else {
            throw error("An enum requires an attached case list")
        }
        position += 2
        skipWhitespace()
        var cases: [String] = []
        var rawValues: [String: String]? = nil
        var hasRawValue = false
        var hasImplicitCase = false
        var seen: Set<String> = []
        guard position < characters.count, characters[position] != ")" else {
            throw error("An enum requires at least one case", code: .declarationError)
        }
        while position < characters.count {
            guard characters[position] == "." else {
                throw error("Enum cases require a leading dot")
            }
            let caseName = try dotName()
            guard !["true", "false", "null"].contains(caseName) else {
                throw error("Enum case .\(caseName) is reserved", code: .declarationError)
            }
            guard seen.insert(caseName).inserted else {
                throw error("Duplicate enum case .\(caseName)", code: .declarationError)
            }
            cases.append(caseName)
            skipWhitespace()
            if position < characters.count, characters[position] == ":" {
                hasRawValue = true
                position += 1
                skipWhitespace()
                guard position < characters.count,
                      characterStartsWithQuote(characters[position]) else {
                    throw error("Enum raw values must be strings", code: .typeError)
                }
                guard case .string(let rawValue) = try scalar() else {
                    throw error("Enum raw values must be strings", code: .typeError)
                }
                var values = rawValues ?? [:]
                guard !values.values.contains(rawValue) else {
                    throw error("Duplicate enum raw value \(rawValue)", code: .declarationError)
                }
                values[caseName] = rawValue
                rawValues = values
                skipWhitespace()
            } else {
                hasImplicitCase = true
            }
            if position < characters.count, characters[position] == ")" {
                position += 1
                break
            }
            guard position < characters.count, characters[position] == "," else {
                throw error("Enum cases require commas")
            }
            position += 1
            skipWhitespace()
            guard position < characters.count, characters[position] != ")" else {
                throw error("A trailing enum comma requires a case")
            }
        }
        skipWhitespace()
        guard position < characters.count, characters[position] == "}" else {
            throw error("Unterminated enum definition")
        }
        position += 1
        if hasRawValue && hasImplicitCase {
            throw error(
                "Every enum case requires a raw value once raw values are used",
                code: .declarationError
            )
        }
        return (EnumDefinition(name: name, cases: cases, rawValues: rawValues), exported)
    }

    mutating func structDefinition() throws(LanguageError)
        -> (definition: StructDefinition, exported: Bool) {
        position += 2
        let exported = position < characters.count && characters[position] == ":"
        if exported { position += 1 }
        guard position < characters.count, isIdentifierStart(characters[position]) else {
            throw error("Attach a name to the struct definition")
        }
        let name = identifier()
        guard position < characters.count, characters[position] == "<" else {
            throw error("A struct requires an attached shape contract")
        }
        position += 1
        let contract = try structContract()
        var fields: [StructField] = []
        for field in contract {
            let type: LanguageType
            if let resolved = field.type {
                type = resolved
            } else if field.typeName == name {
                throw error("A struct cannot contain itself by value", code: .typeError)
            } else {
                throw error("Unknown struct field type", code: .nameLookupError)
            }
            fields.append(StructField(name: field.name, type: type, optional: field.optional,
                                      defaultValue: field.defaultValue,
                                      literalDefault: field.literalDefault,
                                      converter: field.converter, recovery: field.recovery,
                                      captured: field.captured, parentScope: field.parentScope))
        }
        let seedStart = position
        while position < characters.count, characters[position] != ";", characters[position] != "}" {
            if startsFenceLiteral(in: characters, at: position) {
                guard let end = fenceLiteralEnd(in: characters, from: position) else {
                    throw error("Unterminated fenced literal in struct seed")
                }
                position = end + 1
            } else if characterStartsWithQuote(characters[position]) {
                guard let end = quotedLiteralEnd(in: characters, from: position) else {
                    throw error("Unterminated string in struct seed")
                }
                position = end + 1
            } else if characters[position] == "(" || characters[position] == "[" || characters[position] == "{" {
                position = try balancedEnd(from: position) + 1
            } else {
                position += 1
            }
        }
        guard position < characters.count else { throw error("Unterminated struct definition") }
        let seed: FunctionBody
        if characters[position] == ";" {
            seed = body(from: seedStart, to: position)
            position += 1
        } else {
            position = seedStart
            seed = body(from: seedStart, to: seedStart)
        }
        var methods: [String: [StructMethod]] = [:]
        skipWhitespace()
        while position < characters.count, characters[position] != "}" {
            guard characters[position] == "{" else { throw error("Expected a struct method") }
            let method = try functionDefinition()
            guard let methodName = method.name, method.callback == nil else {
                throw error("Struct methods require named definitions without callbacks")
            }
            if let options = method.options,
               options.contains(where: { option in fields.contains(where: { $0.name == option.name }) }) {
                throw error("Method options cannot shadow struct fields")
            }
            let overload = StructMethod(function: method, options: method.options)
            if methods[methodName]?.contains(where: {
                methodsHaveSameDispatchContract($0, overload)
            }) == true {
                throw error("Duplicate struct method \(methodName)")
            }
            methods[methodName, default: []].append(overload)
            skipWhitespace()
        }
        guard position < characters.count, characters[position] == "}" else {
            throw error("Unterminated struct definition")
        }
        position += 1
        let definition = StructDefinition(
            identity: UUID(), name: name, fields: fields, seed: seed,
            methods: methods, captured: variables, parentScope: scopeID
        )
        ExecutionSession.DebuggerTrace.current?.register(
            definition.identity,
            sourceURL: ExecutionSession.DebuggerTrace.current?.currentSourceURL
        )
        return (definition, exported)
    }

    func methodsHaveSameDispatchContract(
        _ lhs: StructMethod, _ rhs: StructMethod
    ) -> Bool {
        guard lhs.function.dispatchGate == nil, rhs.function.dispatchGate == nil else {
            return false
        }
        guard let left = lhs.options, let right = rhs.options else {
            return lhs.options == nil && rhs.options == nil
        }
        guard left.count == right.count else { return false }
        return left.allSatisfy { option in
            right.contains {
                $0.name == option.name && $0.typeName == option.typeName
                    && $0.optional == option.optional
            }
        }
    }

    mutating func methodOptionContract() throws(LanguageError) -> [StructOption] {
        guard position < characters.count, characters[position] == "#" else {
            throw error("A field contract requires #")
        }
        position += 1
        if position < characters.count, characters[position] == "(" {
            return try inlineOptionContract()
        }
        guard position < characters.count, isIdentifierStart(characters[position]) else {
            throw error("A bound field contract requires a shape name")
        }
        let shapeName = identifier()
        guard case .shape(let shape) = try variable(named: shapeName) else {
            throw error("\(shapeName) is not a shape", code: .typeError)
        }
        return try applyContractDefaults(to: options(from: shape))
    }

    mutating func structContract() throws(LanguageError) -> [StructOption] {
        if position < characters.count, characters[position] == "#" {
            return try methodOptionContract()
        }
        guard position < characters.count, isIdentifierStart(characters[position]) else {
            throw error("A struct requires an inline or bound shape contract")
        }
        let shapeName = identifier()
        guard case .shape(let shape) = try variable(named: shapeName) else {
            throw error("\(shapeName) is not a shape", code: .typeError)
        }
        return try applyContractDefaults(to: options(from: shape))
    }

    func options(from shape: ShapeValue) -> [StructOption] {
        shape.fields.map {
            StructOption(
                name: $0.name, typeName: $0.type.description, type: $0.type,
                optional: $0.optional, defaultValue: $0.defaultValue,
                literalDefault: $0.literalDefault, converter: $0.converter,
                recovery: $0.recovery, captured: $0.captured,
                parentScope: $0.parentScope
            )
        }
    }

    mutating func applyContractDefaults(
        to options: [StructOption]
    ) throws(LanguageError) -> [StructOption] {
        guard position < characters.count, characters[position] == "~" else {
            return options
        }
        position += 1
        let defaultValue: Value
        if position < characters.count, characters[position] == "#" {
            defaultValue = try evaluateExpression(recordExpression(depth: 0))
        } else if position < characters.count, isIdentifierStart(characters[position]) {
            defaultValue = try variable(named: identifier())
        } else {
            throw error("Attach a literal or bound record to contract defaults")
        }
        guard case .record(let defaults) = defaultValue else {
            throw error("Contract defaults require a record", code: .argumentError)
        }
        for key in defaults.fields.keys {
            guard case .string(let name) = key,
                  options.contains(where: { $0.name == name }) else {
                throw error("Unknown contract default \(key)", code: .argumentError)
            }
        }
        var prepared: [StructOption] = []
        for option in options {
            guard let value = defaults.fields[.string(option.name)] else {
                prepared.append(option)
                continue
            }
            guard let type = option.type, type.accepts(value) else {
                throw error("Contract default \(option.name) requires \(option.typeName)",
                            code: .typeError)
            }
            prepared.append(StructOption(
                name: option.name, typeName: option.typeName, type: option.type,
                optional: true, defaultValue: nil, literalDefault: value,
                converter: option.converter, recovery: option.recovery,
                captured: option.captured, parentScope: option.parentScope
            ))
        }
        return prepared
    }

    mutating func inlineOptionContract() throws(LanguageError) -> [StructOption] {
        position += 1
        return try contractFields(strictTypes: false)
    }

    private mutating func contractFields(
        strictTypes: Bool
    ) throws(LanguageError) -> [StructOption] {
        skipWhitespace()
        var fields: [StructOption] = []
        while position < characters.count, characters[position] != ")" {
            fields.append(try contractField(
                strictTypes: strictTypes, existing: fields.map(\.name)
            ))
            skipWhitespace()
            if position < characters.count, characters[position] == ")" { break }
            guard position < characters.count, characters[position] == "," else {
                throw error("Contract fields must be separated by commas")
            }
            position += 1
            skipWhitespace()
            guard position < characters.count, characters[position] != ")" else {
                throw error("A trailing contract comma requires a field")
            }
        }
        guard position < characters.count, characters[position] == ")" else {
            throw error("Unterminated contract")
        }
        position += 1
        return fields
    }

    private mutating func contractField(
        strictTypes: Bool, existing: [String]
    ) throws(LanguageError) -> StructOption {
        var optional = false
        if position < characters.count, characters[position] == "~" {
            optional = true
            position += 1
        }
        guard position < characters.count, isIdentifierStart(characters[position]) else {
            throw error("A struct field requires a name")
        }
        let fieldName = identifier()
        guard !existing.contains(fieldName) else {
            throw error("Duplicate struct field \(fieldName)")
        }
        guard position < characters.count, characters[position] == ":" else {
            throw error("A contract field requires an attached type")
        }
        position += 1
        skipWhitespace()
        let typeName: String
        let type: LanguageType?
        if position < characters.count,
           characters[position] == "," || characters[position] == ")"
                || characters[position] == "~" || characters[position] == "%" {
            typeName = "any"
            type = .any
        } else if position < characters.count, isIdentifierStart(characters[position]) {
            if strictTypes {
                let parsed = try parseTypeReference()
                typeName = parsed.name
                type = parsed.type
            } else {
                let parsed = try parseOptionalTypeReference()
                typeName = parsed.name
                type = parsed.type
            }
        } else {
            throw error("A contract field requires a type value")
        }
        skipWhitespace()
        let policies = try parseHydrationPolicies()
        if policies.defaultValue != nil || policies.literalDefault != nil {
            optional = true
        }
        return StructOption(
            name: fieldName, typeName: typeName, type: type,
            optional: optional, defaultValue: policies.defaultValue,
            literalDefault: policies.literalDefault, converter: policies.converter,
            recovery: policies.recovery, captured: variables, parentScope: scopeID
        )
    }

    func bodyWithInvocationPrefix(from start: Int, to end: Int) -> FunctionBody {
        FunctionBody(
            characters: ["!"] + Array(characters[start..<end]),
            locations: [locations[start]] + Array(locations[start..<end]),
            base: importBase, sourceURL: sourceURL
        )
    }

    mutating func parseHydrationPolicies()
        throws(LanguageError)
        -> (
            defaultValue: FunctionBody?, literalDefault: Value?,
            converter: FunctionBody?, recovery: FunctionBody?
        ) {
        var defaultValue: FunctionBody?
        var literalDefault: Value?
        var converter: FunctionBody?
        var recovery: FunctionBody?
        skipWhitespace()
        if position < characters.count, characters[position] == "~" {
            position += 1
            skipWhitespace()
            if position < characters.count, characters[position] == "{" {
                let end = try balancedEnd(from: position)
                defaultValue = body(from: position + 1, to: end)
                position = end + 1
            } else if position < characters.count, characters[position] == "[" {
                let end = try balancedEnd(from: position)
                defaultValue = body(from: position, to: end + 1)
                position = end + 1
            } else {
                let expression = try expressionOperand(depth: 0)
                literalDefault = try evaluateExpression(expression)
            }
            skipWhitespace()
        }
        if position < characters.count, characters[position] == "%" {
            position += 1
            skipWhitespace()
            let start = position
            if characters[position] == "{" {
                let function = try functionDefinition(allowPartialSignature: true)
                guard function.name == nil else {
                    throw error("A hydration converter requires an anonymous function")
                }
                let converterEnd = position
                if position < characters.count, characters[position] == "$" {
                    let recoveryStart = position
                    while position < characters.count,
                          characters[position] != ",",
                          characters[position] != ")" {
                        position += 1
                    }
                    recovery = body(from: recoveryStart, to: position)
                }
                converter = bodyWithInvocationPrefix(from: start, to: converterEnd)
            } else {
                var recoveryStart: Int?
                while position < characters.count,
                      characters[position] != ",",
                      characters[position] != ")" {
                    if characters[position].isWhitespace { break }
                    if characters[position] == "$" {
                        recoveryStart = position
                        break
                    }
                    position += 1
                }
                let converterEnd = recoveryStart ?? position
                converter = FunctionBody(
                    characters: ["!"] + Array(characters[start..<converterEnd]),
                    locations: [locations[start]] + Array(locations[start..<converterEnd]),
                    base: importBase, sourceURL: sourceURL
                )
                if let recoveryStart {
                    position = recoveryStart
                    while position < characters.count,
                          characters[position] != ",",
                          characters[position] != ")" {
                        position += 1
                    }
                    recovery = body(from: recoveryStart, to: position)
                }
            }
        }
        if recovery == nil, position < characters.count, characters[position] == "$" {
            let recoveryStart = position
            while position < characters.count,
                  characters[position] != ",",
                  characters[position] != ")" {
                position += 1
            }
            recovery = body(from: recoveryStart, to: position)
        }
        return (defaultValue, literalDefault, converter, recovery)
    }

    func body(from start: Int, to end: Int) -> FunctionBody {
        FunctionBody(characters: Array(characters[start..<end]),
                     locations: Array(locations[start...end]), base: importBase,
                     sourceURL: sourceURL)
    }

    mutating func constructAttachedStruct(named name: String) throws(LanguageError) {
        let input = try structInputExpression(depth: 0)
        stack.append(try evaluateExpression(.structConstruction(
            .reference(name, 0, instructionStart), input, instructionStart
        )))
    }

    mutating func structInputExpression(depth: Int) throws(LanguageError) -> ParsedExpression {
        if position + 1 < characters.count, characters[position + 1] == "(" {
            return try recordExpression(depth: depth)
        }
        position += 1
        guard position < characters.count, isIdentifierStart(characters[position]) else {
            throw error("Attach a record or binding to the struct name")
        }
        return try expressionOperand(depth: depth, allowFields: true)
    }

    mutating func structCall(
        segmentInput: Bool, output: inout String, receiver: StructValue? = nil
    ) throws(LanguageError) -> StructCallResult {
        switch try prepareStructCall(segmentInput: segmentInput, output: &output, receiver: receiver) {
        case .notFound: return .notFound
        case .fallback(let fallback): return .fallback(fallback)
        case .cast: return .called(.shared)
        case .method(let call):
            try invoke(call.function, callback: nil, segmentInput: segmentInput, output: &output,
                       structContext: .method(call.receiver))
            return .called(call.function.outputs)
        }
    }

    mutating func shapeCall(
        segmentInput: Bool, output: inout String
    ) throws(LanguageError) -> Bool {
        guard position + 1 < characters.count, characters[position] == "!",
              isIdentifierStart(characters[position + 1]) else { return false }
        let callStart = position
        position += 1
        let resolved: (value: Value, path: String)
        do {
            resolved = try parseValueReference()
        } catch let failure where failure.code == .undefinedVariable {
            position = callStart
            return false
        } catch {
            position = callStart
            throw error
        }
        guard case .shape(let shape) = resolved.value else {
            position = callStart
            return false
        }
        guard !segmentInput else {
            throw error("Shape casts do not accept segment input", code: .typeError)
        }
        guard stack.segmentCount > 0, let input = stack.last else {
            throw error("Shape cast requires a receiver", code: .stackUnderflow)
        }
        pendingRecoveryOutputs = .fixed(1)
        var recoveryProbe = self
        _ = recoveryProbe.stack.removeLast()
        pendingRecoveryStack = recoveryProbe.stack.values
        let record: RecordValue
        do {
            record = try prepareRecord(shape, input: input, output: &output)
        } catch {
            if shapeHasEnumMismatch(shape, input: input) {
                _ = stack.removeLast()
                pendingRecoveryStack = stack.values
            }
            throw error
        }
        _ = stack.removeLast()
        stack.append(.record(record))
        return true
    }

    mutating func enumCall(segmentInput: Bool) throws(LanguageError) -> Bool {
        guard position + 1 < characters.count, characters[position] == "!",
              isIdentifierStart(characters[position + 1]) else { return false }
        let callStart = position
        position += 1
        let resolved: (value: Value, path: String)
        do {
            resolved = try parseValueReference()
        } catch let failure where failure.code == .undefinedVariable {
            position = callStart
            return false
        } catch {
            position = callStart
            throw error
        }
        guard case .type(.enumeration(let definition)) = resolved.value else {
            position = callStart
            return false
        }
        guard !segmentInput else {
            throw error("Enum casts do not accept segment input", code: .typeError)
        }
        guard let input = stack.last else {
            throw error("Enum cast requires a receiver", code: .stackUnderflow)
        }
        guard let value = LanguageType.enumeration(definition).prepare(input) else {
            let code: ErrorCode = {
                if case .string = input { return .enumValueNotFound }
                return .typeError
            }()
            throw error(
                "\(definition.name) has no value for \(input.description)",
                code: code
            )
        }
        _ = stack.removeLast()
        stack.append(value)
        return true
    }

    func shapeHasEnumMismatch(_ shape: ShapeValue, input: Value) -> Bool {
        guard let record = keyedFields(input) else { return false }
        return shape.fields.contains { field in
            guard case .enumeration = field.type,
                  let value = record.fields[.string(field.name)] else {
                return false
            }
            return field.type.prepare(value) == nil
        }
    }

    mutating func prepareStructCall(
        segmentInput: Bool, output: inout String, receiver: StructValue?
    ) throws(LanguageError) -> PreparedStructCall {
        guard position + 1 < characters.count, characters[position] == "!",
              isIdentifierStart(characters[position + 1]) else { return .notFound }
        let callStart = position
        var end = position + 1
        while end < characters.count, isIdentifierStart(characters[end]) || isDigit(characters[end]) {
            end += 1
        }
        let name = String(characters[(position + 1)..<end])
        if name == "print", receiver == nil,
           !(stack.last.map {
               guard case .structure(let instance) = $0 else { return false }
               return instance.definition.methods[name]?.contains(where: \.isPublic) == true
           } ?? false) {
            return .notFound
        }
        let qualified = end < characters.count && characters[end] == ":"
        let binding: Value?
        if qualified {
            let callStart = position
            position += 1
            do {
                let resolved = try parseValueReference()
                guard case .structType = resolved.value else {
                    position = callStart
                    return .notFound
                }
                binding = resolved.value
                end = position
            } catch {
                position = callStart
                throw error
            }
        } else if let local = context.scopes[scopeID]?.bindings[name] {
            binding = local
        } else {
            let candidates = importedExportCandidates(named: name).filter {
                if case .structType = $0 { return true }
                return false
            }
            if candidates.count > 1 {
                throw error("Ambiguous name \(name) from imported runes", code: .nameLookupError)
            }
            binding = candidates.first
        }
        let definition: StructDefinition
        let methodCandidates: [StructMethod]?
        if let receiver {
            definition = receiver.definition
            guard let found = definition.methods[name], !found.isEmpty else {
                throw error("Unknown self method \(name)", code: .unknownFunction)
            }
            methodCandidates = found
        } else if case .structType(let found) = binding {
            definition = found
            methodCandidates = nil
        } else {
            guard binding == nil else { return .notFound }
            if case .structure(let instance) = stack.last {
                let found = instance.definition.methods[name]?.filter(\.isPublic) ?? []
                guard !found.isEmpty else { return .notFound }
                definition = instance.definition
                methodCandidates = found
            } else {
                let candidates = (context.scopes[scopeID]?.bindings.values ?? Dictionary<String, Value>().values)
                    .compactMap { value -> StructDefinition? in
                        guard case .structType(let candidate) = value,
                              candidate.methods[name]?.contains(where: \.isPublic) == true else {
                            return nil
                        }
                        return candidate
                    }
                let unique = Set(candidates)
                guard !unique.isEmpty else { return .notFound }
                guard unique.count == 1, let found = unique.first else {
                    throw error("Ambiguous struct method \(name)", code: .ambiguousCall)
                }
                definition = found
                methodCandidates = found.methods[name]?.filter(\.isPublic)
            }
        }
        guard methodCandidates != nil || !segmentInput else {
            throw error("Struct casts do not accept segment input", code: .typeError)
        }
        guard end == characters.count || characters[end] != "%" else {
            throw error("Struct calls do not accept callbacks", code: .typeError)
        }
        let input: Value
        if let receiver {
            input = .structure(receiver)
        } else {
            guard stack.segmentCount > 0, let value = stack.last else {
                throw error("Struct call requires a receiver", code: .stackUnderflow)
            }
            input = value
        }
        position = end
        let suppliedOptions: RecordValue
        let optionsAttached: Bool
        if position < characters.count, characters[position] == "#" {
            guard methodCandidates != nil else {
                throw error("This struct call does not declare options", code: .argumentError)
            }
            let expression = try structInputExpression(depth: 0)
            guard case .record(let record) = try evaluateExpression(expression) else {
                throw error("Method options require a record", code: .argumentError)
            }
            suppliedOptions = record
            optionsAttached = true
        } else {
            suppliedOptions = RecordValue([:])
            optionsAttached = false
        }
        let method: StructMethod?
        let dispatchReceiver: StructValue?
        if let candidates = methodCandidates {
            if case .structure(let existing) = input, existing.definition == definition {
                dispatchReceiver = existing
            } else {
                dispatchReceiver = try prepareStruct(
                    definition, input: input, keepExtras: true, output: &output
                )
            }
            let selection = try selectStructMethod(
                named: name, from: candidates, supplied: suppliedOptions,
                optionsAttached: optionsAttached, receiver: receiver?.definition ?? definition,
                instance: dispatchReceiver, segmentInput: segmentInput,
                receiverOnStack: receiver == nil, isSelfCall: receiver != nil,
                output: &output
            )
            method = selection.method
            if method == nil, receiver == nil {
                return .fallback(PreparedFunctionFallback(
                    callStart: callStart, optionsEnd: position,
                    suppliedOptions: suppliedOptions, optionsAttached: optionsAttached,
                    methodGateMiss: selection.gateMiss
                ))
            }
            if method == nil {
                throw error("No self method overload \(name) accepts the supplied options",
                            code: .argumentError)
            }
        } else {
            method = nil
            dispatchReceiver = nil
        }
        let instance: StructValue
        if method != nil, case .structure(let existing) = input, existing.definition == definition {
            guard definition.fields.allSatisfy({ field in
                guard let value = existing.fields.fields[.string(field.name)] else {
                    return field.optional
                }
                return value != .null || field.type == .any
            }) else {
                throw error("Cannot call a method on an incomplete struct", code: .initializationError)
            }
            instance = existing
        } else if method != nil, let dispatchReceiver {
            instance = dispatchReceiver
        } else {
            instance = try prepareStruct(definition, input: input, keepExtras: method != nil, output: &output)
        }
        guard let method else {
            if receiver == nil { _ = stack.removeLast() }
            stack.append(.structure(instance))
            return .cast
        }
        let methodFunction = method.function
        var captured = methodFunction.captured
        for field in definition.fields {
            captured[field.name] = instance.fields.fields[.string(field.name)]
        }
        try prepareMethodOptions(method, supplied: suppliedOptions, receiver: instance,
                                 captured: &captured, output: &output)
        let callable = FunctionValue(
            identity: methodFunction.identity, name: methodFunction.name,
            isFenceConstructor: methodFunction.isFenceConstructor,
            exported: methodFunction.exported,
            inputs: methodFunction.inputs, copiesInputs: methodFunction.copiesInputs, outputs: methodFunction.outputs,
            options: methodFunction.options, optionsPrepared: true, callback: methodFunction.callback,
            dispatchGate: methodFunction.dispatchGate,
            body: methodFunction.body, captured: captured,
            parentScope: methodFunction.parentScope, overloads: methodFunction.overloads
        )
        var probe = self
        if receiver == nil { _ = probe.stack.removeLast() }
        _ = try probe.functionInputStack(callable, segmentInput: segmentInput)
        if receiver == nil { _ = stack.removeLast() }
        return .method(PreparedMethodCall(function: callable, receiver: instance))
    }

    mutating func selectStructMethod(
        named name: String, from candidates: [StructMethod],
        supplied: RecordValue, optionsAttached: Bool,
        receiver: StructDefinition,
        instance: StructValue?, segmentInput: Bool, receiverOnStack: Bool,
        isSelfCall: Bool, output: inout String
    ) throws(LanguageError) -> (method: StructMethod?, gateMiss: Bool) {
        let shapeMatches = candidates.filter {
            methodOptionsAcceptShape($0, supplied: supplied, optionsAttached: optionsAttached)
        }
        if shapeMatches.isEmpty {
            let uniqueWithKnownKeys = candidates.filter {
                methodOptionsAcceptKnownKeys($0, supplied: supplied, optionsAttached: optionsAttached)
            }
            return (
                uniqueWithKnownKeys.count == 1 ? uniqueWithKnownKeys[0] : nil,
                false
            )
        }
        var contractMatches = shapeMatches
        let compatibleInputs = contractMatches.filter {
            callableInputsCompatible(
                $0.function, segmentInput: segmentInput,
                receiverOnStack: receiverOnStack
            )
        }
        if !compatibleInputs.isEmpty { contractMatches = compatibleInputs }
        let exact = contractMatches.filter {
            let grade = methodOptionMatchGrade(
                $0, supplied: supplied, receiver: receiver
            )
            return grade == .exact
        }
        if !exact.isEmpty {
            contractMatches = exact
        } else {
            contractMatches = contractMatches.filter {
                methodOptionMatchGrade(
                    $0, supplied: supplied, receiver: receiver
                ) == .convertible
            }
        }
        var matches: [(method: StructMethod, gate: DispatchGateMatch)] = []
        for method in contractMatches {
            if let gate = try dispatchGateMatch(
                for: method.function, segmentInput: segmentInput,
                suppliedOptions: supplied, receiver: instance,
                receiverOnStack: receiverOnStack
            ) {
                let captured = method.function.captured.merging(gate.captures) { _, new in
                    new
                }
                let function = FunctionValue(
                    identity: method.function.identity, name: method.function.name,
                    isFenceConstructor: method.function.isFenceConstructor,
                    exported: method.function.exported, inputs: method.function.inputs,
                    copiesInputs: method.function.copiesInputs,
                    outputs: method.function.outputs, options: method.function.options,
                    optionsPrepared: method.function.optionsPrepared,
                    callback: method.function.callback,
                    dispatchGate: nil,
                    body: method.function.body, captured: captured,
                    parentScope: method.function.parentScope
                )
                matches.append((
                    StructMethod(function: function, options: method.options), gate
                ))
            }
        }
        let highest = matches.map(\.gate.specificity).max()
        let best = matches.filter { $0.gate.specificity == highest }
        guard best.count > 1 else {
            guard let found = best.first?.method else {
                if isSelfCall {
                    throw error(
                        "No struct method dispatch gate matches the call",
                        code: .dispatchMatchError
                    )
                }
                return (nil, contractMatches.contains {
                    $0.function.dispatchGate != nil
                })
            }
            return (found, false)
        }
        throw error("Ambiguous struct method overload \(name)", code: .ambiguousCall)
    }

    func callableInputsCompatible(
        _ function: FunctionValue, segmentInput: Bool, receiverOnStack: Bool
    ) -> Bool {
        var stackProbe = stack
        if receiverOnStack, case .structure = stackProbe.last {
            _ = stackProbe.removeLast()
        }
        switch function.inputs {
        case .fixed(let count) where segmentInput:
            return stackProbe.availableSegments >= count
        case .fixed(let count):
            return stackProbe.segmentCount >= count
        case .bounded:
            return segmentInput ? stackProbe.availableSegments > 0 : !stackProbe.values.isEmpty
        case .shared:
            return !segmentInput
        }
    }

    mutating func dispatchGateMatch(
        for function: FunctionValue,
        segmentInput: Bool,
        suppliedOptions: RecordValue,
        receiver: StructValue?,
        receiverOnStack: Bool
    ) throws(LanguageError) -> DispatchGateMatch? {
        guard let gate = function.dispatchGate else {
            return DispatchGateMatch(specificity: 0, captures: [:])
        }
        var inputProbe = self
        if receiverOnStack, receiver != nil, inputProbe.stack.last.map({
            if case .structure = $0 { return true }
            return false
        }) == true {
            _ = inputProbe.stack.removeLast()
        }
        let inputs = try inputProbe.functionInputStack(
            function, segmentInput: segmentInput
        )
        var bindings = function.captured
        for option in function.options ?? [] {
            if let supplied = suppliedOptions.fields[.string(option.name)] {
                bindings[option.name] = supplied
            } else if let literalDefault = option.literalDefault {
                if case .function = literalDefault {
                    bindings.removeValue(forKey: option.name)
                } else {
                    bindings[option.name] = literalDefault
                }
            } else {
                bindings.removeValue(forKey: option.name)
            }
        }
        if let receiver {
            for (key, value) in receiver.fields.fields {
                guard case .string(let name) = key else { continue }
                bindings[name] = value
            }
        }
        var gateContext = inputProbe.context
        let gateScope = gateContext.makeScope(
            bindings: bindings, parent: function.parentScope,
            taskOwner: taskOwner
        )
        var gateParser = Parser(
            body: gate, stack: inputs, context: gateContext,
            scopeID: gateScope, debugging: debugging, taskOwner: taskOwner
        )
        gateParser.structContext = receiver.map { .method($0) }
        var captures: [String: Value] = [:]
        var specificity = 0
        while gateParser.position < gateParser.characters.count {
            gateParser.skipWhitespace()
            let criterion = try gateParser.parseDispatchGateCriterion()
            let matches: Bool
            switch criterion {
            case .predicate(let expression):
                let value = try gateParser.evaluateExpression(expression)
                guard case .boolean(let boolean) = value else {
                    throw error("Dispatch gate predicates require booleans", code: .typeError)
                }
                matches = boolean
            case .equal(let left, let right):
                let actual = try gateParser.evaluateExpression(left)
                let expected = try gateParser.evaluateExpression(right)
                if case .regex(let regex) = expected {
                    guard case .string(let text) = actual else {
                        throw error("Dispatch gate regex requires a string", code: .typeError)
                    }
                    let expression = try gateParser.compiledRegex(regex)
                    guard let match = expression.firstMatch(
                        in: text,
                        range: NSRange(location: 0, length: (text as NSString).length)
                    ) else {
                        matches = false
                        break
                    }
                    matches = true
                    _ = try gateParser.graphemeOffsets(for: match.range, in: text)
                    let names = gateParser.regexCaptureNames(in: regex.pattern)
                    for (name, index) in names {
                        guard captures[name] == nil,
                              gateParser.context.scopes[gateScope]?.bindings[name] == nil else {
                            throw error(
                                "Dispatch gate capture \(name) conflicts with a binding",
                                code: .argumentError
                            )
                        }
                        let range = match.range(at: index)
                        let value: Value
                        if range.location == NSNotFound {
                            value = .null
                        } else if let textRange = Range(range, in: text) {
                            value = .string(String(text[textRange]))
                        } else {
                            throw error("Named regex capture is outside the source",
                                        code: .argumentError)
                        }
                        captures[name] = value
                        gateParser.context.scopes[gateScope]?.bindings[name] = value
                    }
                } else {
                    guard case .boolean(let equal) = try gateParser.evaluateOperation(
                        .equal, left: actual, right: expected
                    ) else {
                        preconditionFailure("Enum equality did not produce a boolean")
                    }
                    matches = equal
                }
            }
            if !matches { return nil }
            specificity += 1
            gateParser.skipWhitespace()
            if gateParser.position < gateParser.characters.count {
                guard gateParser.characters[gateParser.position] == "," else {
                    throw error("Dispatch gate criteria require commas")
                }
                gateParser.position += 1
            }
        }
        return DispatchGateMatch(specificity: specificity, captures: captures)
    }

    func methodOptionsAcceptShape(
        _ method: StructMethod, supplied: RecordValue, optionsAttached: Bool
    ) -> Bool {
        guard let options = method.options else { return !optionsAttached && supplied.fields.isEmpty }
        guard supplied.fields.keys.allSatisfy({ key in
            guard case .string(let name) = key else { return false }
            return options.contains(where: { $0.name == name })
        }) else {
            return false
        }
        return options.allSatisfy { option in
            supplied.fields[.string(option.name)] != nil
                || option.optional || option.literalDefault != nil
                || option.defaultValue != nil
        }
    }

    func methodOptionsAcceptKnownKeys(
        _ method: StructMethod, supplied: RecordValue, optionsAttached: Bool
    ) -> Bool {
        guard let options = method.options else { return !optionsAttached && supplied.fields.isEmpty }
        return supplied.fields.keys.allSatisfy { key in
            guard case .string(let name) = key else { return false }
            return options.contains(where: { $0.name == name })
        }
    }

    private enum MethodOptionMatchGrade {
        case exact
        case convertible
        case incompatible
    }

    private func methodOptionMatchGrade(
        _ method: StructMethod, supplied: RecordValue, receiver: StructDefinition
    ) -> MethodOptionMatchGrade {
        guard let options = method.options else {
            return supplied.fields.isEmpty ? .exact : .incompatible
        }
        var converted = false
        for (key, value) in supplied.fields {
            guard case .string(let name) = key,
                  let option = options.first(where: { $0.name == name }) else {
                return .incompatible
            }
            guard let type = resolvedStructOptionType(
                option, function: method.function, receiver: receiver
            ) else {
                if option.converter != nil {
                    converted = true
                    continue
                }
                return .incompatible
            }
            if type.accepts(value) { continue }
            guard option.converter != nil else { return .incompatible }
            converted = true
        }
        return converted ? .convertible : .exact
    }

    func functionOptionsAcceptShape(
        _ function: FunctionValue,
        supplied: RecordValue,
        optionsAttached: Bool
    ) -> Bool {
        guard let options = function.options else {
            return !optionsAttached && supplied.fields.isEmpty
        }
        guard supplied.fields.keys.allSatisfy({ key in
            guard case .string(let name) = key else { return false }
            return options.contains(where: { $0.name == name })
        }) else {
            return false
        }
        return options.allSatisfy { option in
            supplied.fields[.string(option.name)] != nil
                || option.optional || option.literalDefault != nil
                || option.defaultValue != nil
        }
    }

    private func functionOptionMatchGrade(
        _ function: FunctionValue, supplied: RecordValue
    ) -> MethodOptionMatchGrade {
        guard let options = function.options else {
            return supplied.fields.isEmpty ? .exact : .incompatible
        }
        var converted = false
        for (key, value) in supplied.fields {
            guard case .string(let name) = key,
                  let option = options.first(where: { $0.name == name }) else {
                return .incompatible
            }
            guard let type = option.type else {
                if option.converter != nil { converted = true }
                continue
            }
            if type.accepts(value) { continue }
            guard option.converter != nil else { return .incompatible }
            converted = true
        }
        return converted ? .convertible : .exact
    }

    func resolvedStructOptionType(
        _ option: StructOption, function: FunctionValue, receiver: StructDefinition
    ) -> LanguageType? {
        if let type = option.type { return type }
        if option.typeName == receiver.name { return .structure(receiver) }
        if case .structType(let definition) = function.captured[option.typeName] {
            return .structure(definition)
        }
        if case .structType(let definition) =
            context.scopes[function.parentScope]?.bindings[option.typeName] {
            return .structure(definition)
        }
        if case .type(let type) =
            context.scopes[function.parentScope]?.bindings[option.typeName] {
            return type
        }
        return nil
    }

    mutating func prepareMethodOptions(
        _ method: StructMethod, supplied: RecordValue, receiver: StructValue,
        captured: inout [String: Value], output: inout String
    ) throws(LanguageError) {
        try prepareOptions(
            method.options ?? [], supplied: supplied, function: method.function,
            owner: "Method", inheritExisting: false, receiver: receiver,
            captured: &captured, output: &output
        )
    }

    mutating func prepareFunctionOptions(
        _ function: FunctionValue,
        supplied prepared: (RecordValue, attached: Bool)? = nil,
        output: inout String
    ) throws(LanguageError) -> FunctionValue {
        let supplied: RecordValue
        if let prepared {
            guard prepared.attached == false || function.options != nil else {
                throw error("Function \(function.name ?? "value") does not declare options",
                            code: .argumentError)
            }
            supplied = prepared.0
        } else if position < characters.count, characters[position] == "#" {
            guard function.options != nil else {
                throw error("Function \(function.name ?? "value") does not declare options",
                            code: .argumentError)
            }
            let expression = try structInputExpression(depth: 0)
            guard case .record(let record) = try evaluateExpression(expression) else {
                throw error("Function options require a record", code: .argumentError)
            }
            supplied = record
        } else {
            if function.optionsPrepared { return function }
            guard function.options != nil else { return function }
            supplied = RecordValue([:])
        }
        var captured = function.captured
        try prepareOptions(
            function.options ?? [], supplied: supplied, function: function,
            owner: "Function", inheritExisting: function.optionsPrepared,
            receiver: nil, captured: &captured, output: &output
        )
        return FunctionValue(
            identity: function.identity, name: function.name,
            isFenceConstructor: function.isFenceConstructor, exported: function.exported,
            inputs: function.inputs, copiesInputs: function.copiesInputs,
            outputs: function.outputs, options: function.options, optionsPrepared: true,
            callback: function.callback,
            dispatchGate: function.dispatchGate,
            body: function.body, captured: captured, parentScope: function.parentScope,
            overloads: function.overloads
        )
    }

    mutating func prepareOptions(
        _ options: [StructOption], supplied: RecordValue, function: FunctionValue,
        owner: String, inheritExisting: Bool, receiver: StructValue?,
        captured: inout [String: Value], output: inout String
    ) throws(LanguageError) {
        for key in supplied.fields.keys {
            guard case .string(let name) = key, options.contains(where: { $0.name == name }) else {
                throw error("Unknown \(owner.lowercased()) option \(key)", code: .argumentError)
            }
        }
        for option in options {
            let suppliedValue = supplied.fields[.string(option.name)]
            var value: Value
            if let suppliedValue {
                value = suppliedValue
            } else if inheritExisting, let inherited = captured[option.name] {
                value = inherited
            } else if let literalDefault = option.literalDefault {
                if case .function(let function) = literalDefault {
                    value = try evaluateFallbackFunction(function, output: &output)
                } else {
                    value = literalDefault
                }
            } else if let defaultValue = option.defaultValue {
                let local = context.makeScope(
                    bindings: option.captured, parent: option.parentScope,
                    taskOwner: taskOwner
                )
                var parser = Parser(
                    body: defaultValue,
                    stack: EvaluationStack([]), context: context,
                    scopeID: local, debugging: debugging, taskOwner: taskOwner
                )
                if let receiver {
                    parser.structContext = .method(receiver)
                }
                do {
                    value = try parser.structDefaultValue()
                    context = parser.context
                    output += parser.pendingOutput
                } catch let failure {
                    context = parser.context
                    output += parser.pendingOutput
                    guard let recovery = option.recovery else { throw failure }
                    value = try runHydrationRecovery(
                        recovery, failure: failure, captured: option.captured,
                        parentScope: option.parentScope,
                        field: "\(owner.lowercased()) option \(option.name)",
                        output: &output
                    )
                }
            } else if option.optional {
                captured.removeValue(forKey: option.name)
                continue
            } else {
                throw error("Missing required \(owner.lowercased()) option \(option.name)",
                            code: owner == "Function" ? .argumentError : .typeError)
            }
            if let type = option.type {
                if !type.accepts(value), let converter = option.converter {
                    value = try runHydrationConverter(
                        converter, input: value, captured: option.captured,
                        parentScope: option.parentScope,
                        field: "\(owner.lowercased()) option \(option.name)",
                        recovery: option.recovery, output: &output
                    )
                }
                guard let prepared = type.prepare(value) else {
                    throw error("\(owner) option \(option.name) requires \(option.typeName)",
                                code: .argumentError)
                }
                value = prepared
                if case .structure(let target) = type {
                    guard keyedFields(value) != nil else {
                        throw error("\(owner) option \(option.name) requires \(option.typeName)",
                                    code: .argumentError)
                    }
                    if case .structure(let instance) = value, instance.definition == target {
                        // Already prepared values retain their identity and do not rerun their seed.
                    } else {
                        value = .structure(try prepareStruct(
                            target, input: value, keepExtras: true, output: &output
                        ))
                    }
                }
            } else {
                let target: StructDefinition
                if let receiver, option.typeName == receiver.definition.name {
                    target = receiver.definition
                } else if case .structType(let found) = function.captured[option.typeName] {
                    target = found
                } else if case .structType(let found) =
                            context.scopes[function.parentScope]?.bindings[option.typeName] {
                    target = found
                } else if case .type(let primitive) =
                            context.scopes[function.parentScope]?.bindings[option.typeName] {
                    guard primitive.accepts(value) else {
                        throw error("\(owner) option \(option.name) requires \(option.typeName)",
                                    code: .argumentError)
                    }
                    captured[option.name] = value
                    continue
                } else {
                    throw error("Unknown \(owner.lowercased()) option type \(option.typeName)",
                                code: .nameLookupError)
                }
                guard keyedFields(value) != nil else {
                    throw error("\(owner) option \(option.name) requires \(option.typeName)",
                                code: .argumentError)
                }
                if case .structure(let instance) = value, instance.definition == target {
                    // Already prepared values retain their identity and do not rerun their seed.
                } else {
                    value = .structure(try prepareStruct(
                        target, input: value, keepExtras: true, output: &output
                    ))
                }
            }
            captured[option.name] = value
        }
    }

    mutating func prepareStruct(
        _ definition: StructDefinition, input: Value, keepExtras: Bool, output: inout String
    ) throws(LanguageError) -> StructValue {
        guard let source = keyedFields(input) else {
            throw error("Struct \(definition.name) requires a record", code: .typeError)
        }
        var suppliedFields = source.fields
        for field in definition.fields {
            if var value = source.fields[.string(field.name)] {
                if value == .null {
                    if field.literalDefault != nil || field.defaultValue != nil {
                        continue
                    }
                    suppliedFields[.string(field.name)] = try prepareFieldValue(
                        value, as: field.type, description: "\(definition.name).\(field.name)",
                        code: .argumentError, output: &output
                    )
                    continue
                }
                if !field.type.accepts(value), let converter = field.converter {
                    value = try runHydrationConverter(
                        converter, input: value, captured: field.captured,
                        parentScope: field.parentScope,
                        field: "\(definition.name).\(field.name)",
                        recovery: field.recovery, output: &output
                    )
                }
                suppliedFields[.string(field.name)] = try prepareFieldValue(
                    value, as: field.type, description: "\(definition.name).\(field.name)",
                    code: .argumentError, output: &output
                )
            } else if !field.optional, field.literalDefault == nil, field.defaultValue == nil {
                throw error("\(definition.name) requires field \(field.name)", code: .typeError)
            }
        }
        guard context.scopes[definition.parentScope] != nil else {
            throw error("The struct's defining scope is unavailable", code: .undefinedVariable)
        }
        var bindings = definition.captured
        for field in definition.fields {
            if let value = suppliedFields[.string(field.name)] {
                bindings[field.name] = value
            } else {
                bindings.removeValue(forKey: field.name)
            }
        }
        let local = context.makeScope(
            bindings: bindings, parent: definition.parentScope, taskOwner: taskOwner
        )
        let debugger = debugging ? ExecutionSession.DebuggerTrace.current : nil
        let definitionURL = debugger?.sourceURL(for: definition.identity)
        debugger?.enterSource(definitionURL)
        defer { debugger?.exitSource() }
        var seed = Parser(
            body: definition.seed,
            stack: EvaluationStack([]), context: context,
            scopeID: local, debugging: debugging, taskOwner: taskOwner
        )
        seed.structContext = .seed(definition, keepExtras ? source : RecordValue([:]))
        defer { context = seed.context }
        for field in definition.fields
        where source.fields[.string(field.name)] == nil
            || source.fields[.string(field.name)] == .null {
            if let literalDefault = field.literalDefault {
                let value: Value
                if case .function(let function) = literalDefault {
                    value = try evaluateFallbackFunction(function, output: &output)
                } else {
                    value = literalDefault
                }
                seed.context.scopes[local]?.bindings[field.name] = try prepareFieldValue(
                    value, as: field.type,
                    description: "\(definition.name).\(field.name)",
                    code: .typeError, output: &output
                )
                continue
            }
            guard let body = field.defaultValue else { continue }
            do {
                let value = try runHydrationBody(
                    body, captured: field.captured,
                    parentScope: field.parentScope,
                    field: "\(definition.name).\(field.name)", output: &output
                )
                seed.context = context
                seed.context.scopes[local]?.bindings[field.name] = try prepareFieldValue(
                    value, as: field.type, description: "\(definition.name).\(field.name)",
                    code: .typeError, output: &output
                )
            } catch let failure {
                guard let recovery = field.recovery else { throw failure }
                let value = try runHydrationRecovery(
                    recovery, failure: failure, captured: field.captured,
                    parentScope: field.parentScope,
                    field: "\(definition.name).\(field.name)", output: &output
                )
                seed.context.scopes[local]?.bindings[field.name] = try prepareFieldValue(
                    value, as: field.type, description: "\(definition.name).\(field.name)",
                    code: .typeError, output: &output
                )
            }
        }
        while let next = seed.nextPosition {
            seed.position = next
            seed.instructionStart = next
            if seed.debugging { try seed.executeInstructionDebug(output: &output) }
            else { try seed.executeInstruction(output: &output) }
        }
        var fields = keepExtras ? source.fields : [:]
        for field in definition.fields {
            guard let value = seed.context.scopes[local]?.bindings[field.name] else {
                if field.optional { continue }
                throw error("\(definition.name).\(field.name) was not initialized",
                            code: .initializationError)
            }
            guard value != .null || field.type == .any else {
                throw error("\(definition.name).\(field.name) was not initialized", code: .initializationError)
            }
            fields[.string(field.name)] = try prepareFieldValue(
                value, as: field.type, description: "\(definition.name).\(field.name)",
                code: .typeError, output: &output
            )
        }
        return StructValue(definition: definition, fields: RecordValue(fields))
    }

    mutating func prepareRecord(
        _ shape: ShapeValue, input: Value, output: inout String
    ) throws(LanguageError) -> RecordValue {
        guard let source = keyedFields(input) else {
            throw error("Shape hydration requires a record", code: .typeError)
        }
        var fields: [Value: Value] = [:]
        var entries: [(key: Value, value: Value)] = []
        for field in shape.fields {
            let key = Value.string(field.name)
            let supplied = source.fields[key]
            var value: Value
            if let supplied, supplied != .null {
                value = supplied
                if !field.type.accepts(value), let converter = field.converter {
                    value = try runHydrationConverter(
                        converter, input: value, captured: field.captured,
                        parentScope: field.parentScope, field: field.name,
                        recovery: field.recovery, output: &output
                    )
                }
            } else if let literalDefault = field.literalDefault {
                if case .function(let function) = literalDefault {
                    value = try evaluateFallbackFunction(function, output: &output)
                } else {
                    value = literalDefault
                }
            } else if let body = field.defaultValue {
                do {
                    value = try runHydrationBody(
                        body, captured: field.captured, parentScope: field.parentScope,
                        field: field.name, output: &output
                    )
                } catch let failure {
                    guard let recovery = field.recovery else { throw failure }
                    value = try runHydrationRecovery(
                        recovery, failure: failure, captured: field.captured,
                        parentScope: field.parentScope, field: field.name, output: &output
                    )
                }
            } else if field.optional {
                continue
            } else {
                throw error("Shape requires field \(field.name)", code: .argumentError)
            }
            value = try prepareFieldValue(
                value, as: field.type, description: "Shape field \(field.name)",
                code: .argumentError, output: &output
            )
            fields[key] = value
            entries.append((key: key, value: value))
        }
        return RecordValue(fields: fields, entries: entries)
    }

    mutating func runHydrationConverter(
        _ converter: FunctionBody, input: Value, captured: [String: Value],
        parentScope: Int, field: String, recovery: FunctionBody? = nil,
        output: inout String
    ) throws(LanguageError) -> Value {
        do {
            return try runHydrationBody(
                converter, initial: [input], captured: captured,
                parentScope: parentScope,
                field: field, invocationSignature: (.fixed(1), .fixed(1)),
                allowsPartialAnonymousCall: true, output: &output
            )
        } catch let failure {
            guard let recovery, failure.recoverable else { throw failure }
            return try runHydrationRecovery(
                recovery, failure: failure, captured: captured,
                parentScope: parentScope, field: field, output: &output
            )
        }
    }

    mutating func runHydrationRecovery(
        _ recovery: FunctionBody, failure: LanguageError, captured: [String: Value],
        parentScope: Int, field: String, output: inout String
    ) throws(LanguageError) -> Value {
        let bindings = captured.filter { _, value in
            switch value {
            case .module, .function, .errorType, .structType, .type, .shape:
                return true
            default:
                return false
            }
        }
        let local = context.makeScope(
            bindings: bindings, parent: parentScope, taskOwner: taskOwner
        )
        var parser = Parser(
            body: recovery, stack: EvaluationStack([]), context: context,
            scopeID: local, debugging: debugging, taskOwner: taskOwner
        )
        parser.pendingRecoveryStack = []
        parser.pendingRecoveryOutputs = .fixed(1)
        defer {
            context = parser.context
            output += parser.pendingOutput
        }
        let clause = try parser.errorRecoveryClause(output: &output)
        try parser.recover(
            from: failure, using: clause, outputs: .fixed(1), output: &output
        )
        guard parser.stack.values.count == 1 else {
            throw error("\(field) recovery must return exactly one value", code: .typeError)
        }
        return parser.stack.values[0]
    }

    mutating func runHydrationBody(
        _ body: FunctionBody, initial: [Value] = [], captured: [String: Value],
        parentScope: Int, field: String,
        invocationSignature: (
            FunctionValue.FunctionInputs, FunctionValue.FunctionOutputs
        )? = nil,
        allowsPartialAnonymousCall: Bool = false,
        output: inout String
    ) throws(LanguageError) -> Value {
        let bindings = captured.filter { _, value in
            switch value {
            case .module, .function, .structType, .errorType, .type, .shape:
                return true
            default:
                return false
            }
        }
        let local = context.makeScope(
            bindings: bindings, parent: parentScope, taskOwner: taskOwner
        )
        var parser = Parser(
            body: body, stack: EvaluationStack(initial), context: context,
            scopeID: local, debugging: debugging, taskOwner: taskOwner
        )
        parser.contextualInvocationSignature = invocationSignature
        parser.allowsPartialAnonymousCall = allowsPartialAnonymousCall
        while let next = parser.nextPosition {
            parser.position = next
            parser.instructionStart = next
            try parser.executeInstruction(output: &output)
        }
        context = parser.context
        output += parser.pendingOutput
        guard parser.stack.values.count == 1, let result = parser.stack.values.first else {
            throw error("\(field) converter must return exactly one value", code: .typeError)
        }
        return result
    }

    mutating func prepareFieldValue(
        _ value: Value, as type: LanguageType, description: String,
        code: ErrorCode, output: inout String
    ) throws(LanguageError) -> Value {
        if case .enumeration = type {
            guard let prepared = type.prepare(value) else {
                throw error("\(description) requires \(type.description)", code: .typeError)
            }
            return prepared
        }
        if case .structure(let definition) = type {
            if case .structure(let instance) = value, instance.definition == definition {
                return value
            }
            guard keyedFields(value) != nil else {
                throw error("\(description) requires \(type.description)", code: code)
            }
            return .structure(try prepareStruct(
                definition, input: value, keepExtras: true, output: &output
            ))
        }
        guard type.accepts(value) else {
            throw error("\(description) requires \(type.description)", code: code)
        }
        return value
    }

    mutating func structDefaultValue() throws(LanguageError) -> Value {
        let expression = try expressionOperand(depth: 0)
        skipWhitespace()
        guard position == characters.count else {
            throw error("A struct default requires one value expression")
        }
        return try evaluateExpression(expression)
    }

    mutating func functionDefinition(
        allowPartialSignature: Bool = false
    ) throws(LanguageError) -> FunctionValue {
        let opening = position
        position += 1
        var name: String?
        var exported = false
        var isFenceConstructor = false
        if position < characters.count, characters[position] == "`" {
            isFenceConstructor = true
            position += 1
            if position < characters.count, characters[position] == ":" {
                exported = true
                position += 1
            }
        } else if position < characters.count, characters[position] == ":" {
            exported = true
            position += 1
        }
        if position < characters.count, isIdentifierStart(characters[position]) {
            name = identifier()
        } else if exported || isFenceConstructor {
            throw error("Attach a name to the function definition")
        }
        let options = name != nil && position < characters.count && characters[position] == "#"
            ? try methodOptionContract() : nil
        var copiesInputs = false
        if position < characters.count, characters[position] == "?" {
            copiesInputs = true
            position += 1
            guard position < characters.count, characters[position] == "<" else {
                throw error("A copied input count requires ?<count")
            }
        }
        var inputs: FunctionValue.FunctionInputs = .shared
        var privateStack = false
        if position < characters.count, characters[position] == "<" {
            position += 1
            privateStack = true
            if position < characters.count, characters[position] == "|" {
                position += 1
                inputs = .bounded
            } else {
                inputs = .fixed(try functionCount())
            }
        }
        var callback: FunctionValue.CallbackContract?
        let beforeCallbackWhitespace = position
        skipWhitespace()
        if position < characters.count, characters[position] == "%" {
            position += 1
            guard position < characters.count, isIdentifierStart(characters[position]) else {
                throw error("Attach a callback name to % in a function definition")
            }
            let name = identifier()
            guard position < characters.count, characters[position] == "<" else {
                throw error("Attach an input signature to callback %\(name)")
            }
            position += 1
            let callbackInputs: FunctionValue.FunctionInputs
            if position < characters.count, characters[position] == "|" {
                position += 1
                callbackInputs = .bounded
            } else {
                callbackInputs = .fixed(try functionCount())
            }
            guard position < characters.count, characters[position] == ">" else {
                throw error("Attach an output signature to callback %\(name)")
            }
            position += 1
            let callbackOutputs: FunctionValue.FunctionOutputs
            if position < characters.count, characters[position] == "|" {
                position += 1
                callbackOutputs = .collection
            } else {
                callbackOutputs = .fixed(try functionCount())
            }
            callback = FunctionValue.CallbackContract(
                name: name, inputs: callbackInputs, outputs: callbackOutputs
            )
        } else {
            position = beforeCallbackWhitespace
        }
        let dispatchGate = try parseDispatchGate()
        let bodyStart = position
        let bodyEnd = try balancedEnd(from: opening)
        position = bodyEnd
        position += 1
        var outputs: FunctionValue.FunctionOutputs = .shared
        if privateStack {
            if position < characters.count, characters[position] == ">" {
                position += 1
                if position < characters.count, characters[position] == "|" {
                    position += 1
                    outputs = .collection
                } else {
                    outputs = .fixed(try functionCount())
                }
            } else if isFenceConstructor {
                outputs = .fixed(1)
            } else if !allowPartialSignature || name != nil {
                throw error("Private functions require attached outputs: }>count or }>|")
            }
        } else if position < characters.count, characters[position] == ">" {
            if isFenceConstructor || (allowPartialSignature && name == nil) {
                position += 1
                if position < characters.count, characters[position] == "|" {
                    position += 1
                    outputs = .collection
                } else {
                    outputs = .fixed(try functionCount())
                }
            } else {
                throw error("Shared-stack functions do not declare an output count")
            }
        }
        if isFenceConstructor {
            if !privateStack { inputs = .fixed(1) }
            if outputs == .shared { outputs = .fixed(1) }
            guard inputs == .fixed(1), outputs == .fixed(1),
                  options == nil, callback == nil, !copiesInputs else {
                throw error("Fence constructors require exactly one input and one output",
                            code: .typeError)
            }
        }
        let function = FunctionValue(
            identity: UUID(), name: name, isFenceConstructor: isFenceConstructor,
            exported: exported, inputs: inputs,
            copiesInputs: copiesInputs,
            outputs: outputs,
            options: options,
            optionsPrepared: false,
            callback: callback,
            dispatchGate: dispatchGate,
            body: FunctionBody(characters: Array(characters[bodyStart..<bodyEnd]),
                               locations: Array(locations[bodyStart...bodyEnd]),
                               base: importBase, sourceURL: sourceURL),
            captured: variables, parentScope: scopeID
        )
        ExecutionSession.DebuggerTrace.current?.register(
            function,
            sourceURL: ExecutionSession.DebuggerTrace.current?.currentSourceURL
        )
        return function
    }

    mutating func parseDispatchGate() throws(LanguageError) -> FunctionBody? {
        skipWhitespace()
        guard position + 1 < characters.count,
              characters[position] == "#", characters[position + 1] == "/" else {
            return nil
        }
        position += 2
        let start = position
        var count = 0
        while true {
            skipWhitespace()
            guard position < characters.count else {
                throw error("Unterminated dispatch gate")
            }
            if characters[position] == "/" {
                guard count > 0 else {
                    throw error("A dispatch gate requires at least one criterion")
                }
                let end = position
                position += 1
                return body(from: start, to: end)
            }
            _ = try parseDispatchGateCriterion()
            count += 1
            skipWhitespace()
            if position < characters.count, characters[position] == "," {
                position += 1
                skipWhitespace()
                guard position < characters.count, characters[position] != "/" else {
                    throw error("A dispatch gate comma requires another criterion")
                }
                continue
            }
            guard position < characters.count, characters[position] == "/" else {
                throw error("Dispatch gate criteria require commas")
            }
        }
    }

    mutating func parseDispatchGateCriterion() throws(LanguageError) -> ParsedDispatchGateCriterion {
        if position < characters.count, characters[position] == "[" {
            let expression = try bracketedExpression(depth: 0)
            try rejectConsumingGateOperand(expression)
            return .predicate(expression)
        }
        let left = try expressionOperand(depth: 0)
        skipWhitespace()
        guard position < characters.count, characters[position] == ":" else {
            throw error("A dispatch gate criterion requires ':' or a bracketed predicate")
        }
        position += 1
        let right = try expressionOperand(depth: 0)
        try rejectConsumingGateOperand(left)
        try rejectConsumingGateOperand(right)
        return .equal(left, right)
    }

    func rejectConsumingGateOperand(_ expression: ParsedExpression) throws(LanguageError) {
        if expressionContainsConsumingStackOperand(expression) {
            throw error("Dispatch gates require non-consuming ?@ selectors", code: .syntaxError)
        }
        if expressionContainsInvocation(expression) {
            throw error("Dispatch gates cannot contain callable expressions", code: .syntaxError)
        }
    }

    func expressionContainsInvocation(_ expression: ParsedExpression) -> Bool {
        switch expression {
        case .structConstruction, .pop, .taskState, .defaultValue:
            return true
        case .tuple(let expressions, _):
            return expressions.contains { expressionContainsInvocation($0) }
        case .record(let entries, _):
            return entries.contains { entry in
                switch entry {
                case .field(let field):
                    return expressionContainsInvocation(field.key)
                        || expressionContainsInvocation(field.value)
                case .spread(let source, _):
                    return expressionContainsInvocation(source)
                }
            }
        case .field(let value, _, _), .boolean(let value, _), .symbol(let value, _):
            return expressionContainsInvocation(value)
        case .binary(_, let left, let right, _):
            return expressionContainsInvocation(left)
                || expressionContainsInvocation(right)
        case .literal, .dot, .rootContext, .reference, .referenceExists, .stack, .stackCount:
            return false
        }
    }

    func expressionContainsConsumingStackOperand(_ expression: ParsedExpression) -> Bool {
        switch expression {
        case .stack(_, let consuming, _): return consuming
        case .pop: return true
        case .tuple(let expressions, _):
            return expressions.contains { expressionContainsConsumingStackOperand($0) }
        case .record(let entries, _):
            return entries.contains { entry in
                switch entry {
                case .field(let field):
                    return expressionContainsConsumingStackOperand(field.key)
                        || expressionContainsConsumingStackOperand(field.value)
                case .spread(let source, _):
                    return expressionContainsConsumingStackOperand(source)
                }
            }
        case .structConstruction(let target, let input, _):
            return expressionContainsConsumingStackOperand(target)
                || expressionContainsConsumingStackOperand(input)
        case .field(let value, _, _), .boolean(let value, _), .symbol(let value, _):
            return expressionContainsConsumingStackOperand(value)
        case .binary(_, let left, let right, _), .defaultValue(let left, let right, _):
            return expressionContainsConsumingStackOperand(left)
                || expressionContainsConsumingStackOperand(right)
        case .literal, .dot, .rootContext, .reference, .referenceExists, .stackCount, .taskState:
            return false
        }
    }

    mutating func errorDefinition() throws(LanguageError) -> ErrorDefinition {
        position += 2
        guard position < characters.count, isIdentifierStart(characters[position]) else {
            throw error("Attach an error name to {$")
        }
        let name = errorIdentifier()
        guard position < characters.count, characters[position] == "<" else {
            throw error("Error \(name) requires an attached context shape")
        }
        position += 1
        let contract = try structContract()
        guard contract.allSatisfy({ option in
            !option.optional && option.defaultValue == nil && option.literalDefault == nil
                && option.converter == nil
        }) else {
            throw error("Error context shapes require concrete fields without defaults")
        }
        skipWhitespace()
        guard position < characters.count, characters[position] == "}" else {
            throw error("Unterminated error definition")
        }
        position += 1
        return ErrorDefinition(
            identity: UUID(), name: name,
            context: ShapeValue(fields: contract.map {
                ShapeField(
                    name: $0.name, type: $0.type ?? .any, optional: false,
                    defaultValue: nil, literalDefault: nil, converter: nil, recovery: nil
                )
            }, captured: variables, parentScope: scopeID)
        )
    }

    mutating func raiseError() throws(LanguageError) {
        position += 2
        guard position < characters.count, isIdentifierStart(characters[position]) else {
            throw error("Attach a declared error name to !$")
        }
        let name = errorIdentifier()
        let declared = try? unqualifiedValue(named: name)
        let standardCode = ErrorCode(rawValue: name)
        guard standardCode != nil || declared.map({
            if case .errorType = $0 { true } else { false }
        }) == true else {
            let location = locations[instructionStart]
            throw LanguageError(
                code: .undefinedVariable, line: location.line, column: location.column,
                message: "\(name) is not a declared error", sourceURL: sourceURL,
                recoverable: false
            )
        }
        var supplied = RecordValue([:])
        if position < characters.count, characters[position] == "#" {
            let expression = try recordExpression(depth: 0)
            guard case .record(let record) = try evaluateExpression(expression) else {
                throw error("An error context requires a record", code: .argumentError)
            }
            supplied = record
        }
        var fields: [Value: Value] = [:]
        if let standardCode {
            guard case .string(let message) = supplied.fields[.string("message")] else {
                throw error("Standard error requires a string message", code: .argumentError)
            }
            var context = supplied.fields
            context.removeValue(forKey: .string("message"))
            let location = locations[instructionStart]
            throw LanguageError(
                code: standardCode, line: location.line, column: location.column,
                message: message, sourceURL: sourceURL, context: RecordValue(context)
            )
        }
        guard case .errorType(let definition) = declared else {
            preconditionFailure("Custom error validation changed")
        }
        for field in definition.context.fields {
            guard let value = supplied.fields[.string(field.name)] else {
                throw LanguageError(
                    code: .argumentError, line: locations[instructionStart].line,
                    column: locations[instructionStart].column,
                    message: "Error \(name) requires context field \(field.name)",
                    sourceURL: sourceURL, recoverable: false
                )
            }
            guard field.type.accepts(value) else {
                throw LanguageError(
                    code: .argumentError, line: locations[instructionStart].line,
                    column: locations[instructionStart].column,
                    message: "Error \(name) context field \(field.name) requires \(field.type.description)",
                    sourceURL: sourceURL, recoverable: false
                )
            }
            fields[.string(field.name)] = value
        }
        guard fields.count == supplied.fields.count else {
            throw LanguageError(
                code: .argumentError, line: locations[instructionStart].line,
                column: locations[instructionStart].column,
                message: "Error \(name) received an unknown context field",
                sourceURL: sourceURL, recoverable: false
            )
        }
        let location = locations[instructionStart]
        throw LanguageError(
            code: .invalidContext,
            line: location.line,
            column: location.column,
            message: "Raised \(name)",
            sourceURL: sourceURL,
            customIdentifier: name,
            context: RecordValue(fields)
        )
    }

    mutating func parseRegisteredErrorHandler() throws(LanguageError)
        -> (identifier: String, handler: RegisteredErrorHandler) {
        position += 1
        let identifier: String
        if position < characters.count, characters[position] == "*" {
            identifier = "*"
            position += 1
        } else {
            guard position < characters.count, isIdentifierStart(characters[position]) else {
                throw error("Attach an error identity or * to $")
            }
            identifier = errorIdentifier()
            guard ErrorCode(rawValue: identifier) != nil
                    || (try? unqualifiedValue(named: identifier)).flatMap({
                        if case .errorType = $0 { return true }
                        return false
                    }) == true else {
                throw error("\(identifier) is not a declared error", code: .undefinedVariable)
            }
        }
        guard position < characters.count, characters[position] == "%" else {
            throw error("Error registration requires an attached %handler")
        }
        position += 1
        guard position < characters.count, !characters[position].isWhitespace else {
            throw error("Attach a handler value to %")
        }
        let attachmentStart = position
        let expression = try expressionOperand(
            depth: 0, allowPartialAnonymousFunction: true
        )
        let evaluated = try evaluateExpression(expression)
        let attachment = String(characters[attachmentStart..<position])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let value = sameNamedFunctionExport(
            of: evaluated,
            named: attachment.split(separator: ":").last.map(String.init) ?? attachment
        ) ?? evaluated
        let handler: RegisteredErrorHandler
        if case .function(let function) = value {
            guard function.inputs == .shared || function.inputs == .fixed(1) else {
                throw error("Error handlers must consume one private error input", code: .typeError)
            }
            handler = .callable(function)
        } else {
            handler = .value(value)
        }
        return (identifier, handler)
    }

    mutating func registerErrorHandler() throws(LanguageError) {
        let registration = try parseRegisteredErrorHandler()
        guard registration.identifier != "*" else {
            throw error("$*% handler registration requires a ($ handler boundary", code: .syntaxError)
        }
        context.scopes[scopeID]?.errorHandlers[registration.identifier] = registration.handler
    }

    mutating func functionCount(allowNegative: Bool = false) throws(LanguageError) -> Int {
        let start = position
        if allowNegative, position < characters.count, characters[position] == "-" { position += 1 }
        let digits = position
        while position < characters.count, isDigit(characters[position]) { position += 1 }
        guard position > digits, let count = Int(String(characters[start..<position])),
              position == characters.count
                || (characters[position] != "." && !isIdentifierStart(characters[position])) else {
            throw error(allowNegative
                ? "Loop batch sizes must be attached nonzero integers"
                : "Function counts must be attached nonnegative integers")
        }
        return count
    }

    mutating func invoke(
        _ function: FunctionValue, callback: FunctionValue?, segmentInput: Bool,
        output: inout String, structContext: StructExecutionContext? = nil,
        registeredRecovery: Bool = true
    ) throws(LanguageError) {
        var function = function
        if !function.overloads.isEmpty || function.dispatchGate != nil {
            let receiver: StructValue?
            if case .method(let instance) = structContext {
                receiver = instance
            } else {
                receiver = nil
            }
            function = try selectDispatchFunction(
                from: function.dispatchCandidates,
                supplied: RecordValue([:]), optionsAttached: false,
                segmentInput: segmentInput, receiver: receiver, output: &output
            )
        }
        guard context.activeCalls.count < 128 else {
            throw error("Call depth exceeds 128 active frames", code: .typeError)
        }
        // Recursive re-entry needs a lower limit on small native worker stacks.
        guard context.activeCalls.count < 14 || !context.activeCalls.contains(function) else {
            throw error("Recursive calls cannot start at 14 or more active function frames",
                        code: .typeError)
        }
        guard context.scopes[function.parentScope] != nil else {
            throw error("The function's defining scope is unavailable", code: .undefinedVariable)
        }
        let childStack = try functionInputStack(function, segmentInput: segmentInput)
        var bindings = function.captured
        if let contract = function.callback, let callback {
            bindings[contract.name] = .function(callback)
        }
        let childScope = context.makeScope(
            bindings: bindings, parent: function.parentScope, taskOwner: taskOwner
        )
        protectMethodFields(in: childScope, structContext: structContext)
        context.activeCalls.append(function)
        let debugger = debugging ? ExecutionSession.DebuggerTrace.current : nil
        debugger?.enterSource(debugger?.sourceURL(for: function))
        var child = Parser(
            body: function.body, stack: childStack, context: context,
            scopeID: childScope, debugging: debugging, taskOwner: taskOwner
        )
        child.structContext = structContext
        var failure: LanguageError?
        do {
            while let next = child.nextPosition {
                child.position = next
                child.instructionStart = next
                if child.debugging { try child.executeInstructionDebug(output: &output) }
                else { try child.executeInstruction(output: &output) }
            }
        } catch let error {
            failure = error
        }
        context = child.context
        context.activeCalls.removeLast()
        debugger?.exitSource()
        if case .shared = function.inputs { stack = child.stack }
        if let failure {
            let localHandler = exactErrorHandler(for: failure.identifier, in: childScope)
            if registeredRecovery, failure.recoverable, let localHandler {
                try recover(
                    from: failure, using: localHandler.recovery,
                    outputs: function.outputs, output: &output
                )
                return
            }
            throw failure
        }
        try returnValues(child.stack, outputs: function.outputs, segmentOutput: segmentInput)
    }

    mutating func invokeNativeIfNeeded(
        _ function: FunctionValue, callback: FunctionValue?, segmentInput: Bool
        , output: inout String
    ) throws(LanguageError) -> Bool {
        guard let native = nativeFunction(for: function.identity) else { return false }
        guard !segmentInput else {
            throw error("Function needs one input value", code: .stackUnderflow)
        }
        if function.inputs != .fixed(0), case .task(let task) = stack.last {
            var pending = pendingOutput
            pendingOutput = ""
            stack[stack.count - 1] = try concreteTaskValue(task, output: &pending)
            pendingOutput += pending
        }
        switch native {
        case .tcpListen:
            guard case .string(let host) = function.captured["host"],
                  case .number(let portValue) = function.captured["port"],
                  let port = Int(exactly: portValue), (0...65_535).contains(port) else {
                throw error("net:tcp:listen requires a host and valid port",
                            code: .argumentError)
            }
            let listener: TCPListenerValue
            do { listener = try TCP.listen(host: host, port: port) }
            catch { throw tcpError(error) }
            context.pendingTCPListeners.append(listener)
            stack.append(.tcpListener(listener))
        case .tcpConnect:
            guard case .string(let host) = function.captured["host"],
                  case .number(let portValue) = function.captured["port"],
                  let port = Int(exactly: portValue), (1...65_535).contains(port),
                  case .number(let timeoutValue) =
                    function.captured["timeoutMilliseconds"],
                  let timeout = Int(exactly: timeoutValue), timeout > 0 else {
                throw error("net:tcp:connect requires a host, positive port, and timeout",
                            code: .argumentError)
            }
            let task = TaskValue(external: true)
            if let callback { _ = task.attachSuccessCallback(TaskCallback(
                plan: TaskExecutionPlan(
                    function: callback,
                    capturedScopes: taskCapturedScopes(from: callback.parentScope)
                )
            )) }
            context.pendingTasks.append(task)
            TCP.connect(
                host: host, port: port, timeoutMilliseconds: timeout,
                task: task, sourceURL: sourceURL
            )
            stack.append(.task(task))
        case .httpRequest:
            let optionURL: String? = function.captured["url"].flatMap {
                if case .resource(let resource) = $0 { return resource.uri }
                if case .string(let text) = $0 { return text }
                return nil
            }
            let receiverURL: String?
            if let receiver = stack.last {
                switch receiver {
                case .resource(let resource):
                    receiverURL = resource.uri
                case .string(let text):
                    receiverURL = text
                default:
                    receiverURL = nil
                }
            } else {
                receiverURL = nil
            }
            guard (receiverURL == nil) != (optionURL == nil),
                  let url = receiverURL ?? optionURL,
                  let parsedURL = URL(string: url),
                  let scheme = parsedURL.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                throw error(
                    "http:request requires exactly one HTTP URL receiver or option",
                    code: .argumentError
                )
            }
            guard case .enumeration(let method) = function.captured["method"],
                  method.definition == .requestMethod else {
                throw error("Unsupported HTTP method", code: .argumentError)
            }
            guard case .record(let headerRecord) = function.captured["headers"] else {
                throw error("HTTP headers require a record", code: .typeError)
            }
            var headers: [String: String] = [:]
            for (key, value) in headerRecord.fields {
                guard case .string(let name) = key,
                      case .string(let headerValue) = value else {
                    throw error("HTTP header names and values must be strings",
                                code: .typeError)
                }
                headers[name] = headerValue
            }
            guard case .string(let body) = function.captured["body"],
                  case .number(let timeoutValue) = function.captured["timeoutMilliseconds"],
                  let timeout = Int(exactly: timeoutValue), timeout > 0 else {
                throw error("HTTP request body and timeout are invalid",
                            code: .argumentError)
            }
            if receiverURL != nil { _ = stack.popLast() }
            stack.append(.httpRequest(HTTPClient.request(
                url: url, method: method.caseName.uppercased(), headers: headers,
                body: body, timeoutMilliseconds: timeout
            )))
        case .httpGet:
            guard let target = stack.last else {
                throw error("http:get requires a URL", code: .stackUnderflow)
            }
            let text: String
            switch target {
            case .string(let value):
                text = value
            case .resource(let resource):
                text = resource.uri
            default:
                throw error("http:get requires a URL string or resource", code: .typeError)
            }
            guard let url = URL(string: text),
                  let scheme = url.scheme?.lowercased(),
                  ["http", "https"].contains(scheme),
                  url.host != nil else {
                throw error("http:get requires an http:// or https:// URL",
                            code: .argumentError)
            }
            guard case .number(let timeoutValue) = function.captured["timeoutMilliseconds"],
                  let timeout = Int(exactly: timeoutValue), timeout > 0 else {
                throw error(
                    "http:get requires positive integer timeoutMilliseconds",
                    code: .argumentError
                )
            }
            _ = stack.popLast()
            let task = TaskValue(external: true)
            if let callback { _ = task.attachSuccessCallback(TaskCallback(
                plan: TaskExecutionPlan(
                    function: callback,
                    capturedScopes: taskCapturedScopes(from: callback.parentScope)
                )
            )) }
            context.pendingTasks.append(task)
            HTTPClient.startGet(
                url: url, timeoutMilliseconds: timeout, task: task,
                sourceURL: sourceURL
            )
            stack.append(.task(task))
        case .delay:
            guard case .number(let millisecondsValue) = function.captured["milliseconds"],
                  let milliseconds = Int(exactly: millisecondsValue),
                  milliseconds > 0 else {
                throw error("delay requires positive integer milliseconds",
                            code: .argumentError)
            }
            let task = TaskValue(external: true)
            if let callback {
                _ = task.attachSuccessCallback(TaskCallback(plan: TaskExecutionPlan(
                    function: callback,
                    capturedScopes: taskCapturedScopes(from: callback.parentScope)
                )))
            }
            DispatchQueue.global(qos: .utility).asyncAfter(
                deadline: .now() + .milliseconds(milliseconds)
            ) {
                task.completeExternally(.null)
            }
            context.pendingTasks.append(task)
            stack.append(.task(task))
        case .interval:
            guard case .number(let millisecondsValue) = function.captured["milliseconds"],
                  let milliseconds = Int(exactly: millisecondsValue),
                  milliseconds > 0 else {
                throw error("interval requires positive integer milliseconds",
                            code: .argumentError)
            }
            let timer = TimerValue(milliseconds: milliseconds)
            if let callback {
                timer.attach(TaskCallback(plan: TaskExecutionPlan(
                    function: callback,
                    capturedScopes: taskCapturedScopes(from: callback.parentScope)
                )))
            }
            context.pendingTimers.append(timer)
            stack.append(.timer(timer))
        case .randomInt:
            guard case .number(let minimum) = function.captured["min"],
                  case .number(let maximum) = function.captured["max"],
                  let lower = Int64(exactly: minimum),
                  let upper = Int64(exactly: maximum),
                  lower <= upper else {
                throw error("randomInt requires ordered Int64 integer bounds",
                            code: .argumentError)
            }
            stack.append(.number(Double(Int64.random(in: lower...upper))))
        case .compileRegex:
            guard stack.last != nil else {
                throw error("compile needs one pattern string", code: .stackUnderflow)
            }
            let value = stack.removeLast()
            guard case .string(let pattern) = value else {
                throw error("compile requires a string", code: .typeError)
            }
            let regex = RegexValue(pattern: pattern, flags: "")
            do {
                _ = try regex.expression()
            } catch let failure {
                throw error("Invalid regex pattern: \(failure.localizedDescription)",
                            code: .argumentError)
            }
            stack.append(.regex(regex))
        case .parseNumber:
            guard let input = stack.last else {
                throw error("Function needs one input value", code: .stackUnderflow)
            }
            guard case .string(let text) = input else {
                throw error("parse requires a string", code: .typeError)
            }
            let number = parseFiniteNumber(text)
            guard let number else {
                throw error("Cannot parse \(String(reflecting: text)) as a finite number",
                            code: .argumentError)
            }
            _ = stack.removeLast()
            stack.append(.number(number))
        case .tryParseNumber:
            guard let input = stack.last else {
                throw error("Function needs one input value", code: .stackUnderflow)
            }
            guard case .string(let text) = input else {
                throw error("tryParse requires a string", code: .typeError)
            }
            let number = parseFiniteNumber(text)
            _ = stack.removeLast()
            stack.append(number.map(Value.number) ?? .null)
        case .parseJSON, .tryParseJSON:
            guard let input = stack.last else {
                throw error("JSON parsing requires one string", code: .stackUnderflow)
            }
            guard case .string(let text) = input else {
                throw error("JSON parsing requires a string", code: .typeError)
            }
            _ = stack.removeLast()
            do {
                stack.append(try jsonValue(from: text))
            } catch let failure {
                if native == .tryParseJSON {
                    stack.append(.null)
                } else {
                    throw failure
                }
            }
        case .stringifyJSON:
            guard let input = stack.last else {
                throw error("JSON stringification requires one value", code: .stackUnderflow)
            }
            let object = try jsonObject(from: input)
            let data: Data
            do {
                data = try JSONSerialization.data(
                    withJSONObject: object, options: [.fragmentsAllowed, .sortedKeys]
                )
            } catch {
                throw self.error("Cannot encode JSON value", code: .typeError)
            }
            _ = stack.removeLast()
            stack.append(.string(String(decoding: data, as: UTF8.self)))
        case .toString:
            guard let input = stack.last else {
                throw error("Function needs one input value", code: .stackUnderflow)
            }
            _ = stack.removeLast()
            if case .task(let task) = input {
                let resolved = try concreteTaskValue(task, output: &output)
                stack.append(.string(resolved.description))
                break
            }
            switch input {
            case .symbol(let name):
                stack.append(.string(name))
            case .enumeration(let enumeration):
                stack.append(.string(enumeration.rawValue))
            case .boolean(let boolean):
                stack.append(.string(boolean ? "true" : "false"))
            case .null:
                stack.append(.string("null"))
            case .taskState(let state):
                stack.append(.string(state.rawValue))
            default:
                stack.append(.string(input.description))
            }
        case .bytesFromArray:
            guard let input = stack.last else {
                throw error("bytes:fromArray requires an array", code: .stackUnderflow)
            }
            guard case .array(let values) = input else {
                throw error("bytes:fromArray requires an array", code: .typeError)
            }
            var octets: [UInt8] = []
            for value in values {
                guard case .number(let number) = value else {
                    throw error("Byte array values must be numbers", code: .typeError)
                }
                guard number.rounded(.towardZero) == number else {
                    throw error("Byte array values must be integers", code: .typeError)
                }
                guard let octet = Int(exactly: number), (0...255).contains(octet) else {
                    throw error("Byte values must be integers from 0 through 255",
                                code: .argumentError)
                }
                octets.append(UInt8(octet))
            }
            _ = stack.popLast()
            stack.append(.bytes(BytesValue(octets)))
        case .bytesToArray:
            guard let input = stack.last else {
                throw error("bytes:toArray requires bytes", code: .stackUnderflow)
            }
            guard case .bytes(let bytes) = input else {
                throw error("bytes:toArray requires bytes", code: .typeError)
            }
            _ = stack.popLast()
            stack.append(.array(bytes.octets.map { .number(Double($0)) }))
        case .bytesEncodeUTF8:
            guard let input = stack.last else {
                throw error("bytes:encodeUTF8 requires a string", code: .stackUnderflow)
            }
            guard case .string(let text) = input else {
                throw error("bytes:encodeUTF8 requires a string", code: .typeError)
            }
            _ = stack.popLast()
            stack.append(.bytes(BytesValue(Data(text.utf8))))
        case .bytesDecodeUTF8:
            guard let input = stack.last else {
                throw error("bytes:decodeUTF8 requires bytes", code: .stackUnderflow)
            }
            guard case .bytes(let bytes) = input else {
                throw error("bytes:decodeUTF8 requires bytes", code: .typeError)
            }
            guard let text = String(data: bytes.data, encoding: .utf8) else {
                throw error("Bytes are not valid UTF-8", code: .typeError)
            }
            _ = stack.popLast()
            stack.append(.string(text))
        case .coerceBytes:
            guard let input = stack.last else {
                throw error("bytes:bytes requires a string or bytes",
                            code: .stackUnderflow)
            }
            switch input {
            case .bytes:
                break
            case .string(let text):
                _ = stack.popLast()
                stack.append(.bytes(BytesValue(Data(text.utf8))))
            default:
                throw error("bytes:bytes requires a string or bytes", code: .typeError)
            }
        case .collectionTuples:
            guard let input = stack.last, case .array(let values) = input else {
                throw error("collections:tuples requires an array", code: .typeError)
            }
            guard case .number(let sizeValue) = function.captured["size"],
                  let size = Int(exactly: sizeValue), size > 0 else {
                throw error(
                    "collections:tuples requires a positive integer size",
                    code: .argumentError
                )
            }
            guard values.count % size == 0 else {
                throw error(
                    "collections:tuples requires an array length divisible by size",
                    code: .argumentError
                )
            }
            var tuples: [Value] = []
            for start in stride(from: 0, to: values.count, by: size) {
                tuples.append(.tuple(Array(values[start..<(start + size)])))
            }
            _ = stack.popLast()
            stack.append(.array(tuples))
        case .collectionZip:
            guard let input = stack.last, case .array(let entries) = input else {
                throw error("collections:zip requires an array", code: .typeError)
            }
            var fields: [Value: Value] = [:]
            var ordered: [(key: Value, value: Value)] = []
            for entry in entries {
                guard case .tuple(let pair) = entry, pair.count == 2 else {
                    throw error(
                        "collections:zip requires two-element tuple entries",
                        code: .typeError
                    )
                }
                guard fields[pair[0]] == nil else {
                    throw error(
                        "collections:zip received duplicate key \(pair[0].description)",
                        code: .argumentError
                    )
                }
                fields[pair[0]] = pair[1]
                ordered.append((pair[0], pair[1]))
            }
            _ = stack.popLast()
            stack.append(.record(RecordValue(fields: fields, entries: ordered)))
        case .lowercaseString:
            guard let input = stack.last, case .string(let text) = input else {
                throw error("strings:lowercase requires a string", code: .typeError)
            }
            _ = stack.popLast()
            stack.append(.string(text.lowercased()))
        case .regexIsMatch:
            let (source, regex) = try regexOperands()
            let expression = try compiledRegex(regex)
            let match = expression.firstMatch(
                in: source, range: NSRange(location: 0, length: (source as NSString).length)
            )
            if let match { _ = try graphemeOffsets(for: match.range, in: source) }
            stack.append(.boolean(match != nil))
        case .regexFirstMatch:
            let (source, regex) = try regexOperands()
            let expression = try compiledRegex(regex)
            let match = expression.firstMatch(
                in: source, range: NSRange(location: 0, length: (source as NSString).length)
            )
            if let match {
                stack.append(try regexMatchRecord(match, source: source, regex: regex))
            } else {
                stack.append(.null)
            }
        case .regexMatches:
            let (source, regex) = try regexOperands()
            let expression = try compiledRegex(regex)
            let matches = expression.matches(
                in: source, range: NSRange(location: 0, length: (source as NSString).length)
            )
            var records: [Value] = []
            for match in matches {
                records.append(try regexMatchRecord(match, source: source, regex: regex))
            }
            stack.append(.array(records))
        case .regexSplit:
            let (source, regex) = try regexOperands()
            let expression = try compiledRegex(regex)
            let fields = try regexSplit(source: source, expression: expression)
            stack.append(.array(fields.map(Value.string)))
        case .regexReplace, .regexReplaceAll:
            let all = native == .regexReplaceAll
            let (source, regex, template) = try regexReplacementOperands()
            let expression = try compiledRegex(regex)
            let names = regexCaptureNames(in: regex.pattern)
            try validateReplacement(
                template, captureCount: expression.numberOfCaptureGroups, names: names
            )
            let replacement = try regexReplacement(
                source: source, template: template, expression: expression,
                names: names, all: all
            )
            stack.append(.string(replacement))
        }
        return true
    }

    mutating func regexOperands() throws(LanguageError) -> (String, RegexValue) {
        guard stack.count >= 2 else {
            throw error("Regex operation needs a source and pattern", code: .stackUnderflow)
        }
        let sourceValue = stack[stack.count - 2]
        let patternValue = stack[stack.count - 1]
        stack.removeLast(2)
        guard case .string(let source) = sourceValue else {
            throw error("Regex source must be a string", code: .typeError)
        }
        return (source, try regexValue(from: patternValue))
    }

    mutating func regexReplacementOperands() throws(LanguageError) -> (String, RegexValue, String) {
        guard stack.count >= 3 else {
            throw error("Regex replacement needs a source, pattern, and template",
                        code: .stackUnderflow)
        }
        let sourceValue = stack[stack.count - 3]
        let patternValue = stack[stack.count - 2]
        let templateValue = stack[stack.count - 1]
        stack.removeLast(3)
        guard case .string(let source) = sourceValue else {
            throw error("Regex source must be a string", code: .typeError)
        }
        let regex = try regexValue(from: patternValue)
        guard case .string(let template) = templateValue else {
            throw error("Regex replacement template must be a string", code: .typeError)
        }
        return (source, regex, template)
    }

    func regexValue(from value: Value) throws(LanguageError) -> RegexValue {
        switch value {
        case .regex(let regex):
            return regex
        case .string(let pattern):
            return RegexValue(pattern: pattern, flags: "")
        default:
            throw error("Regex pattern must be a regex value or string", code: .typeError)
        }
    }

    func compiledRegex(_ regex: RegexValue) throws(LanguageError) -> NSRegularExpression {
        do {
            return try regex.expression()
        } catch let failure {
            throw error("Invalid regex pattern: \(failure.localizedDescription)",
                        code: .argumentError)
        }
    }

    func regexMatchRecord(
        _ match: NSTextCheckingResult, source: String, regex: RegexValue
    ) throws(LanguageError) -> Value {
        let (start, end) = try graphemeOffsets(for: match.range, in: source)
        guard let matchedRange = Range(match.range, in: source) else {
            throw error("Regex match is outside the source", code: .argumentError)
        }
        var captures: [Value] = []
        if match.numberOfRanges > 1 {
            for index in 1..<match.numberOfRanges {
                let range = match.range(at: index)
                if range.location == NSNotFound {
                    captures.append(.null)
                } else if let valueRange = Range(range, in: source) {
                    captures.append(.string(String(source[valueRange])))
                } else {
                    throw error("Regex capture is outside the source", code: .argumentError)
                }
            }
        }
        let names = regexCaptureNames(in: regex.pattern)
        var named: [Value: Value] = [:]
        for (name, index) in names {
            let range = match.range(at: index)
            if range.location == NSNotFound {
                named[.string(name)] = .null
            } else if let valueRange = Range(range, in: source) {
                named[.string(name)] = .string(String(source[valueRange]))
            } else {
                throw error("Named regex capture is outside the source", code: .argumentError)
            }
        }
        return .record(RecordValue([
            .string("text"): .string(String(source[matchedRange])),
            .string("start"): .number(Double(start)),
            .string("end"): .number(Double(end)),
            .string("captures"): .array(captures),
            .string("named"): .record(RecordValue(named)),
        ]))
    }

    func graphemeOffsets(
        for range: NSRange, in source: String
    ) throws(LanguageError) -> (Int, Int) {
        var boundaries = [Int: Int]()
        var utf16Offset = 0
        var graphemeOffset = 0
        boundaries[0] = 0
        for character in source {
            utf16Offset += String(character).utf16.count
            graphemeOffset += 1
            boundaries[utf16Offset] = graphemeOffset
        }
        guard let start = boundaries[range.location],
              let end = boundaries[range.location + range.length] else {
            throw error("Regex match splits an extended grapheme cluster",
                        code: .argumentError)
        }
        return (start, end)
    }

    func regexSplit(
        source: String, expression: NSRegularExpression
    ) throws(LanguageError) -> [String] {
        let matches = expression.matches(
            in: source, range: NSRange(location: 0, length: (source as NSString).length)
        )
        var fields: [String] = []
        var previous = 0
        for match in matches {
            _ = try graphemeOffsets(for: match.range, in: source)
            guard let range = Range(
                NSRange(location: previous, length: match.range.location - previous),
                in: source
            ) else {
                throw error("Regex split produced an invalid source range", code: .argumentError)
            }
            fields.append(String(source[range]))
            previous = match.range.location + match.range.length
        }
        guard let range = Range(
            NSRange(location: previous, length: (source as NSString).length - previous),
            in: source
        ) else {
            throw error("Regex split produced an invalid trailing range", code: .argumentError)
        }
        fields.append(String(source[range]))
        return fields
    }

    func regexReplacement(
        source: String, template: String, expression: NSRegularExpression,
        names: [String: Int], all: Bool
    ) throws(LanguageError) -> String {
        let searchRange = NSRange(location: 0, length: (source as NSString).length)
        let matches = all
            ? expression.matches(in: source, range: searchRange)
            : expression.firstMatch(in: source, range: searchRange).map { [$0] } ?? []
        var result = ""
        var cursor = source.startIndex
        for match in matches {
            _ = try graphemeOffsets(for: match.range, in: source)
            guard let range = Range(match.range, in: source) else {
                throw error("Regex replacement is outside the source", code: .argumentError)
            }
            result += source[cursor..<range.lowerBound]
            result += try replacementText(
                template, match: match, source: source, names: names
            )
            cursor = range.upperBound
        }
        result += source[cursor...]
        return result
    }

    func replacementText(
        _ template: String, match: NSTextCheckingResult, source: String,
        names: [String: Int]
    ) throws(LanguageError) -> String {
        let characters = Array(template)
        var text = ""
        var position = 0
        while position < characters.count {
            guard characters[position] == "$" else {
                text.append(characters[position])
                position += 1
                continue
            }
            guard position + 1 < characters.count else {
                throw error("Replacement template has an unterminated $ reference",
                            code: .argumentError)
            }
            let next = characters[position + 1]
            if next == "$" {
                text.append("$")
                position += 2
            } else if next == "{" {
                let nameStart = position + 2
                guard let closing = characters[nameStart...].firstIndex(of: "}") else {
                    throw error("Replacement template has an unterminated ${name} reference",
                                code: .argumentError)
                }
                let name = String(characters[nameStart..<closing])
                guard !name.isEmpty, let group = names[name] else {
                    throw error("Replacement template references unknown named group \(name)",
                                code: .argumentError)
                }
                text += regexCapture(group, from: match, in: source)
                position = closing + 1
            } else if next.isNumber {
                var end = position + 1
                while end < characters.count, end < position + 3,
                      characters[end].isNumber {
                    end += 1
                }
                let digits = String(characters[(position + 1)..<end])
                let group = Int(digits)!
                guard group <= match.numberOfRanges - 1 else {
                    throw error("Replacement template references unknown group $\(digits)",
                                code: .argumentError)
                }
                text += regexCapture(group, from: match, in: source)
                position = end
            } else {
                throw error("Invalid replacement $ reference", code: .argumentError)
            }
        }
        return text
    }

    func validateReplacement(
        _ template: String, captureCount: Int, names: [String: Int]
    ) throws(LanguageError) {
        let characters = Array(template)
        var position = 0
        while position < characters.count {
            guard characters[position] == "$" else {
                position += 1
                continue
            }
            guard position + 1 < characters.count else {
                throw error("Replacement template has an unterminated $ reference",
                            code: .argumentError)
            }
            let next = characters[position + 1]
            if next == "$" {
                position += 2
            } else if next == "{" {
                let start = position + 2
                guard let closing = characters[start...].firstIndex(of: "}") else {
                    throw error("Replacement template has an unterminated ${name} reference",
                                code: .argumentError)
                }
                let name = String(characters[start..<closing])
                guard !name.isEmpty, names[name] != nil else {
                    throw error("Replacement template references unknown named group \(name)",
                                code: .argumentError)
                }
                position = closing + 1
            } else if next.isNumber {
                var end = position + 1
                while end < characters.count, end < position + 3,
                      characters[end].isNumber {
                    end += 1
                }
                let digits = String(characters[(position + 1)..<end])
                guard let group = Int(digits), group <= captureCount else {
                    throw error("Replacement template references unknown group $\(digits)",
                                code: .argumentError)
                }
                position = end
            } else {
                throw error("Invalid replacement $ reference", code: .argumentError)
            }
        }
    }

    func regexCapture(
        _ index: Int, from match: NSTextCheckingResult, in source: String
    ) -> String {
        let range = match.range(at: index)
        guard range.location != NSNotFound, let sourceRange = Range(range, in: source) else {
            return ""
        }
        return String(source[sourceRange])
    }

    func regexCaptureNames(in pattern: String) -> [String: Int] {
        let characters = Array(pattern)
        var names: [String: Int] = [:]
        var cursor = 0
        var escaped = false
        var inCharacterClass = false
        var capture = 0
        while cursor < characters.count {
            let character = characters[cursor]
            if escaped {
                escaped = false
                cursor += 1
                continue
            }
            if character == "\\" {
                escaped = true
                cursor += 1
                continue
            }
            if character == "[", !inCharacterClass {
                inCharacterClass = true
                cursor += 1
                continue
            }
            if character == "]", inCharacterClass {
                inCharacterClass = false
                cursor += 1
                continue
            }
            if character == "(", !inCharacterClass {
                let next = cursor + 1 < characters.count ? characters[cursor + 1] : nil
                if next != "?" {
                    capture += 1
                } else if cursor + 3 < characters.count,
                          characters[cursor + 2] == "<",
                          characters[cursor + 3] != "=", characters[cursor + 3] != "!" {
                    let nameStart = cursor + 3
                    if let closing = characters[nameStart...].firstIndex(of: ">") {
                        capture += 1
                        names[String(characters[nameStart..<closing])] = capture
                    }
                }
            }
            cursor += 1
        }
        return names
    }

    func nativeFunction(for identity: UUID) -> FunctionValue.NativeFunction? {
        if identity == Self.parseNumberIdentity { return .parseNumber }
        if identity == Self.tryParseNumberIdentity { return .tryParseNumber }
        if identity == Self.toStringIdentity { return .toString }
        if identity == Self.bytesFromArrayIdentity { return .bytesFromArray }
        if identity == Self.bytesToArrayIdentity { return .bytesToArray }
        if identity == Self.bytesEncodeUTF8Identity { return .bytesEncodeUTF8 }
        if identity == Self.bytesDecodeUTF8Identity { return .bytesDecodeUTF8 }
        if identity == Self.coerceBytesIdentity { return .coerceBytes }
        if identity == Self.collectionTuplesIdentity { return .collectionTuples }
        if identity == Self.collectionZipIdentity { return .collectionZip }
        if identity == Self.lowercaseStringIdentity { return .lowercaseString }
        if identity == Self.parseJSONIdentity { return .parseJSON }
        if identity == Self.tryParseJSONIdentity { return .tryParseJSON }
        if identity == Self.stringifyJSONIdentity { return .stringifyJSON }
        if identity == Self.randomIntIdentity { return .randomInt }
        if identity == Self.delayIdentity { return .delay }
        if identity == Self.intervalIdentity { return .interval }
        if identity == Self.httpGetIdentity { return .httpGet }
        if identity == Self.httpRequestIdentity { return .httpRequest }
        if identity == Self.tcpListenIdentity { return .tcpListen }
        if identity == Self.tcpConnectIdentity { return .tcpConnect }
        if identity == Self.compileRegexIdentity { return .compileRegex }
        if identity == Self.regexIsMatchIdentity { return .regexIsMatch }
        if identity == Self.regexFirstMatchIdentity { return .regexFirstMatch }
        if identity == Self.regexMatchesIdentity { return .regexMatches }
        if identity == Self.regexSplitIdentity { return .regexSplit }
        if identity == Self.regexReplaceIdentity { return .regexReplace }
        if identity == Self.regexReplaceAllIdentity { return .regexReplaceAll }
        return nil
    }

    func parseFiniteNumber(_ text: String) -> Double? {
        let trimmed = trimASCIIWhitespace(text)
        let bytes = Array(trimmed.utf8)
        var cursor = 0
        if cursor < bytes.count, bytes[cursor] == 43 || bytes[cursor] == 45 { cursor += 1 }
        let integerStart = cursor
        while cursor < bytes.count, (48...57).contains(bytes[cursor]) { cursor += 1 }
        guard cursor > integerStart else { return nil }
        if cursor < bytes.count, bytes[cursor] == 46 {
            cursor += 1
            let fractionStart = cursor
            while cursor < bytes.count, (48...57).contains(bytes[cursor]) { cursor += 1 }
            guard cursor > fractionStart else { return nil }
        }
        if cursor < bytes.count, bytes[cursor] == 101 || bytes[cursor] == 69 {
            cursor += 1
            if cursor < bytes.count, bytes[cursor] == 43 || bytes[cursor] == 45 { cursor += 1 }
            let exponentStart = cursor
            while cursor < bytes.count, (48...57).contains(bytes[cursor]) { cursor += 1 }
            guard cursor > exponentStart else { return nil }
        }
        guard cursor == bytes.count, let number = Double(trimmed), number.isFinite else {
            return nil
        }
        return number
    }

    func trimASCIIWhitespace(_ text: String) -> String {
        var start = text.startIndex
        var end = text.endIndex
        while start < end, isASCIIWhitespace(text[start]) {
            start = text.index(after: start)
        }
        while end > start {
            let previous = text.index(before: end)
            guard isASCIIWhitespace(text[previous]) else { break }
            end = previous
        }
        return String(text[start..<end])
    }

    func isASCIIWhitespace(_ character: Character) -> Bool {
        character.unicodeScalars.count == 1
            && character.unicodeScalars.first.map { scalar in
                scalar.value == 9 || (11...13).contains(scalar.value) || scalar.value == 32
            } == true
    }

    mutating func protectMethodFields(in scope: Int, structContext: StructExecutionContext?) {
        if case .method(let receiver) = structContext {
            context.scopes[scope]?.immutableStructFields = Set(receiver.definition.fields.map(\.name))
        }
    }

    // Keep input-selection temporaries off the recursive invocation frame.
    mutating func functionInputStack(
        _ function: FunctionValue, segmentInput: Bool
    ) throws(LanguageError) -> EvaluationStack {
        let childStack: EvaluationStack
        switch function.inputs {
        case .fixed(let count) where segmentInput:
            guard stack.availableSegments >= count else {
                throw error("Function needs \(count) input segments", code: .stackUnderflow)
            }
            var source = stack
            var arrays: [Value] = []
            for _ in 0..<count { arrays.append(.array(source.takeSegment(consuming: true))) }
            childStack = EvaluationStack(Array(arrays.reversed()))
            if !function.copiesInputs { stack = source }
        case .fixed(let count):
            if function.name == "print",
               function.body.sourceURL?.lastPathComponent == "console.rune",
               count == 1,
               stack.values.last == .boundary {
                return EvaluationStack([.null])
            }
            guard stack.segmentCount >= count else {
                throw error("Function needs \(count) input values", code: .stackUnderflow)
            }
            childStack = EvaluationStack(Array(stack.suffix(count)))
            if !function.copiesInputs { stack.removeLast(count) }
        case .bounded:
            if segmentInput {
                childStack = EvaluationStack(stack.takeSegment(consuming: !function.copiesInputs))
            } else {
                guard let value = stack.last else {
                    throw error("Function needs one input value", code: .stackUnderflow)
                }
                if case .array(let elements) = value {
                    childStack = EvaluationStack(elements)
                } else {
                    childStack = EvaluationStack([value])
                }
                if !function.copiesInputs { _ = stack.popLast() }
            }
        case .shared:
            guard !segmentInput else {
                throw error("Marked calls require a private input declaration", code: .typeError)
            }
            childStack = stack
        }
        return childStack
    }

    mutating func returnValues(
        _ result: EvaluationStack, outputs: FunctionValue.FunctionOutputs, segmentOutput: Bool
    ) throws(LanguageError) {
        switch outputs {
        case .fixed(let count):
            guard result.segmentCount >= count else {
                throw error("Function produced fewer than \(count) declared outputs", code: .stackUnderflow)
            }
            stack.append(contentsOf: result.suffix(count))
        case .collection:
            guard result.segmentStart == 0 else {
                throw error("Collection returns with unclosed private boundaries are not supported yet",
                            code: .typeError)
            }
            if segmentOutput {
                stack.append(.boundary)
                stack.append(contentsOf: result.values)
            } else {
                stack.append(.array(result.values))
            }
        case .shared:
            break
        }
    }

    func evaluate(_ operation: Character, left: Value, right: Value) throws(LanguageError) -> Value {
        switch (left, right) {
        case (.string(let lhs), .string(let rhs)) where operation == "+":
            return .string(lhs + rhs)
        case (.null, .string(let rhs)) where operation == "+":
            return .string(rhs)
        case (.string(let lhs), .null) where operation == "+":
            return .string(lhs)
        case (.null, .number), (.number, .null), (.null, .null):
            return .null
        case (.number(let lhs), .number(let rhs)):
            let result: Double
            switch operation {
            case "+": result = lhs + rhs
            case "-": result = lhs - rhs
            case "*": result = lhs * rhs
            case "/":
                guard rhs != 0 else { return .null }
                result = lhs / rhs
            default:
                throw error("Unknown operator \(operation)")
            }
            guard result.isFinite else { throw error("Numeric overflow", code: .numericOverflow) }
            return .number(result)
        default:
            throw error(operation == "+"
                        ? "Addition requires two numbers or two strings (null may coerce)"
                        : "Operator \(operation) requires numbers (null may propagate)", code: .typeError)
        }
    }

    func floorModulo(_ lhs: Double, _ rhs: Double) -> Double {
        let remainder = lhs.truncatingRemainder(dividingBy: rhs)
        return remainder != 0 && (remainder.sign == .minus) != (rhs.sign == .minus)
            ? remainder + rhs
            : remainder
    }

    func evaluateModulo(_ left: Value, right: Value) throws(LanguageError) -> Value {
        switch (left, right) {
        case (.null, .number), (.number, .null), (.null, .null):
            return .null
        case (.number(let lhs), .number(let rhs)):
            guard rhs != 0 else { return .null }
            return .number(floorModulo(lhs, rhs))
        default:
            throw error("Operator % requires numbers (null may propagate)", code: .typeError)
        }
    }

    mutating func scalar(allowStackPeek: Bool = false) throws(LanguageError) -> Value {
        guard position < characters.count else { throw error("Expected a value") }
        if allowStackPeek, position + 1 < characters.count,
           characters[position] == "?", characters[position + 1] == "@" {
            position += 1
            guard case .scalar(let index) = try stackIndexSelector() else {
                throw error("Bracketed stack inspection requires a scalar index", code: .typeError)
            }
            return stack[try stackPosition(index, count: stack.count)]
        }
        if characterStartsWithQuote(characters[position]) {
            return .string(try stringLiteral())
        }
        if startsRegexLiteral() {
            return .regex(try regexLiteral())
        }

        let start = position
        if characters[position] == "-" { position += 1 }
        let integerStart = position
        while position < characters.count, isDigit(characters[position]) {
            position += 1
        }
        guard position > integerStart else { throw error("Expected a number or quoted string") }
        if position < characters.count, characters[position] == ".",
           !(position + 1 < characters.count && isIdentifierStart(characters[position + 1])) {
            position += 1
            let fractionStart = position
            while position < characters.count, isDigit(characters[position]) {
                position += 1
            }
            guard position > fractionStart else { throw error("Expected digits after decimal point") }
        }
        let text = String(characters[start..<position])
        guard let value = Double(text), value.isFinite else {
            throw error("Number is outside the supported range")
        }
        return .number(value)
    }

    func startsRegexLiteral() -> Bool {
        Sigils.startsRegexLiteral(in: characters, at: position)
    }

    mutating func regexLiteral() throws(LanguageError) -> RegexValue {
        guard startsRegexLiteral() else { throw error("Expected a regex literal") }
        let patternStart = position + 1
        guard let closingSlash = Sigils.regexLiteralEnd(in: characters, from: position) else {
            throw error("Unterminated regex literal")
        }
        let pattern = String(characters[patternStart..<closingSlash])
        position = closingSlash + 1
        let flagsStart = position
        while position < characters.count,
              characters[position].isLetter || characters[position].isNumber
                || characters[position] == "_" {
            position += 1
        }
        let flags = String(characters[flagsStart..<position])
        guard Set(flags).count == flags.count,
              flags.allSatisfy({ "imsx".contains($0) }) else {
            throw error("Regex flags may contain i, m, s, and x at most once")
        }
        let regex = RegexValue(pattern: pattern, flags: flags)
        do {
            _ = try regex.expression()
        } catch let failure {
            throw error("Invalid regex pattern: \(failure.localizedDescription)")
        }
        return regex
    }

    mutating func stringLiteral() throws(LanguageError) -> String {
        if startsWithTripleQuote(characters, at: position) {
            return try multilineStringLiteral()
        }
        let opening = characters[position]
        position += 1
        return String(opening.unicodeScalars.dropFirst())
            + (try interpolatedText(quoted: true, allowNewlines: false))
    }

    mutating func uriLiteral(expressionContext: Bool = false) throws(LanguageError) -> String {
        var text = ""
        while position < characters.count, !characters[position].isWhitespace {
            if expressionContext, ",)]}".contains(characters[position]) { break }
            if position + 2 < characters.count,
               characters[position...position + 2].allSatisfy({ $0 == "{" }) {
                text += "{{"
                position += 3
                continue
            }
            if position + 1 < characters.count,
               characters[position] == "{", characters[position + 1] == "{" {
                text += try interpolate()
                continue
            }
            text.append(characters[position])
            position += 1
        }
        return text
    }

    mutating func interpolatedText(quoted: Bool, allowNewlines: Bool) throws(LanguageError) -> String {
        var text = ""
        while position < characters.count {
            if characters[position] == "\\" {
                let escapeLocation = locations[position]
                position += 1
                guard position < characters.count else {
                    throw LanguageError(
                        code: .syntaxError, line: escapeLocation.line,
                        column: escapeLocation.column,
                        message: "Unsupported string escape at end of string",
                        sourceURL: sourceURL, customIdentifier: "bad-escape",
                        recoverable: false
                    )
                }
                let decoded: Character
                switch characters[position] {
                case "\\": decoded = "\\"
                case "\"": decoded = "\""
                case "n": decoded = "\n"
                case "r": decoded = "\r"
                case "t": decoded = "\t"
                case "0": decoded = "\0"
                case "e": decoded = "\u{1B}"
                default:
                    let escape = "\\\(characters[position])"
                    throw LanguageError(
                        code: .syntaxError, line: escapeLocation.line,
                        column: escapeLocation.column,
                        message: "Unsupported string escape \(escape)",
                        sourceURL: sourceURL, customIdentifier: "bad-escape",
                        recoverable: false
                    )
                }
                text.append(decoded)
                position += 1
                continue
            }
            if quoted, characters[position] == "\"" {
                position += 1
                return text
            }
            if position + 2 < characters.count,
               characters[position...position + 2].allSatisfy({ $0 == "{" }) {
                text += "{{"
                position += 3
                continue
            }
            if position + 2 < characters.count,
               characters[position...position + 2].allSatisfy({ $0 == "}" }) {
                text += "}}"
                position += 3
                continue
            }
            if position + 1 < characters.count,
               characters[position] == "{", characters[position + 1] == "{" {
                text += try interpolate()
                continue
            }
            if characters[position].isNewline, !allowNewlines {
                throw error("Quoted strings must be on one line")
            }
            text.append(characters[position])
            position += 1
        }
        if quoted { throw error("Unterminated string") }
        return text
    }

    mutating func interpolate() throws(LanguageError) -> String {
        let opening = position
        position += 2
        let bodyStart = position
        let closing = try interpolationEnd(from: opening)
        let bodyEnd = closing - 1
        let body = FunctionBody(
            characters: Array(characters[bodyStart..<bodyEnd]),
            locations: Array(locations[bodyStart...bodyEnd]),
            base: importBase, sourceURL: sourceURL
        )
        var child = Parser(
            body: body,
            stack: EvaluationStack([]), context: context,
            scopeID: scopeID, debugging: debugging, taskOwner: taskOwner
        )
        child.structContext = structContext
        var output = ""
        defer {
            context = child.context
            pendingOutput += output
        }
        while let next = child.nextPosition {
            child.position = next
            child.instructionStart = next
            if child.debugging { try child.executeInstructionDebug(output: &output) }
            else { try child.executeInstruction(output: &output) }
        }
        guard !child.stack.values.isEmpty else {
            throw error("Interpolation must produce one result", code: .stackUnderflow)
        }
        guard child.stack.count == 1, child.stack.segmentStart == 0 else {
            throw error("Interpolation must produce exactly one result", code: .typeError)
        }
        position = closing + 1
        return try interpolationDescription(child.stack[0])
    }

    func interpolationEnd(from opening: Int) throws(LanguageError) -> Int {
        var pending: [Character] = []
        var cursor = opening + 2
        while cursor < characters.count {
            if startsFenceLiteral(in: characters, at: cursor) {
                guard let end = fenceLiteralEnd(in: characters, from: cursor) else {
                    throw error("Unterminated fenced literal in interpolation")
                }
                cursor = end + 1
                continue
            }
            if characterStartsWithQuote(characters[cursor]) {
                guard let end = quotedLiteralEnd(in: characters, from: cursor) else {
                    throw error("Unterminated string in interpolation")
                }
                cursor = end + 1
                continue
            }
            if Sigils.startsRegexLiteral(in: characters, at: cursor) {
                guard let end = Sigils.regexLiteralEnd(in: characters, from: cursor) else {
                    throw error("Unterminated regex literal in interpolation")
                }
                cursor = end + 1
                while cursor < characters.count, characters[cursor].isLetter {
                    cursor += 1
                }
                continue
            }
            if pending.isEmpty, cursor + 1 < characters.count,
               characters[cursor] == "}", characters[cursor + 1] == "}" {
                return cursor + 1
            }
            switch characters[cursor] {
            case "{", "[", "(":
                pending.append(["{": "}", "[": "]", "(": ")"][characters[cursor]]!)
            case "}", "]", ")":
                guard pending.popLast() == characters[cursor] else {
                    throw error("Mismatched closing delimiter")
                }
            default:
                break
            }
            cursor += 1
        }
        throw error("Unterminated string interpolation")
    }

    mutating func interpolationDescription(_ value: Value) throws(LanguageError) -> String {
        if case .task(let task) = value {
            var output = pendingOutput
            pendingOutput = ""
            let resolved = try concreteTaskValue(task, output: &output)
            pendingOutput += output
            return try interpolationDescription(resolved)
        }
        switch value {
        case .string(let text): return text
        case .symbol(let name): return name
        case .enumeration(let enumeration): return enumeration.rawValue
        case .boolean(let boolean): return boolean ? "true" : "false"
        case .null: return "null"
        case .number, .array, .tuple, .record, .shape, .structure,
             .bytes, .resource, .stdioHandle, .taskState, .httpRequest,
             .tcpListener, .tcpStream: return value.description
        case .function, .module, .type, .errorType, .structType, .fenceTemplate, .error, .boundary, .fileHandle,
             .regex, .task, .timer:
            throw error("This value cannot be interpolated", code: .typeError)
        }
    }

    mutating func fencedLiteral() throws(LanguageError) -> Value {
        guard startsFenceLiteral(in: characters, at: position) else {
            throw error("Expected a fenced literal")
        }
        let openingColumn = locations[position].column
        position += 3
        let referenceStart = position
        guard position < characters.count, isIdentifierStart(characters[position]) else {
            throw error("Attach a fence constructor name after ```")
        }
        let first = identifier()
        var segments: [String] = []
        while position + 1 < characters.count,
              characters[position] == ":",
              isIdentifierStart(characters[position + 1]) {
            position += 1
            segments.append(identifier())
        }
        let path = ([first] + segments).joined(separator: ":")
        let reference = try fenceReference(first: first, segments: segments)
        guard case .function(let constructor) = reference,
              constructor.isFenceConstructor else {
            throw error("\(path) is not a fence constructor", code: .nameLookupError)
        }

        var shape: ShapeValue?
        if position < characters.count, characters[position] == "#" {
            position += 1
            if position < characters.count, characters[position] == "<" {
                position -= 1
                shape = try shapeLiteral(depth: 0)
            } else {
                let shapeReference = try parseValueReference()
                guard case .shape(let found) = shapeReference.value else {
                    throw error(
                        "\(shapeReference.path) is not a shape", code: .typeError
                    )
                }
                shape = found
            }
        }
        while position < characters.count,
              characters[position] == " " || characters[position] == "\t" {
            position += 1
        }
        guard position < characters.count, characters[position].isNewline else {
            throw error("A fenced literal opener requires a newline")
        }
        position += 1

        var contentCharacters: [Character] = []
        var contentLocations: [SourceLocation] = []
        var hasContentLine = false
        var foundClosingDelimiter = false
        while position < characters.count {
            let lineStart = position
            var lineEnd = position
            while lineEnd < characters.count, !characters[lineEnd].isNewline { lineEnd += 1 }
            let indentation = openingColumn - 1
            let hasClosingIndent = lineEnd - lineStart >= indentation
                && characters[lineStart..<(lineStart + indentation)].allSatisfy({ $0 == " " })
            if hasClosingIndent,
               lineStart + indentation + 2 < characters.count,
               startsFenceLiteral(in: characters, at: lineStart + indentation),
               characters[(lineStart + indentation + 3)..<lineEnd]
                   .allSatisfy({ $0 == " " || $0 == "\t" }) {
                position = lineStart + indentation + 3
                while position < characters.count, !characters[position].isNewline {
                    position += 1
                }
                foundClosingDelimiter = true
                break
            }

            let line = characters[lineStart..<lineEnd]
            if hasContentLine {
                contentCharacters.append("\n")
                contentLocations.append(locations[lineStart])
            }
            hasContentLine = true
            if !line.allSatisfy({ $0.isWhitespace }) {
                guard line.count >= indentation,
                      characters[lineStart..<(lineStart + indentation)]
                        .allSatisfy({ $0 == " " }) else {
                    throw error("Fenced literal indentation is shorter than its opener")
                }
                for index in (lineStart + indentation)..<lineEnd {
                    contentCharacters.append(characters[index])
                    contentLocations.append(locations[index])
                }
            }
            if lineEnd >= characters.count {
                throw error("Unterminated fenced literal")
            }
            position = lineEnd + 1
        }
        guard foundClosingDelimiter else { throw error("Unterminated fenced literal") }

        let body = FunctionBody(
            characters: contentCharacters,
            locations: contentLocations.isEmpty
                ? [locations[max(0, referenceStart - 1)]]
                : contentLocations,
            base: importBase,
            sourceURL: sourceURL
        )
        if let shape {
            return .fenceTemplate(FenceTemplateValue(
                identity: UUID(), name: path,
                constructor: constructor, shape: shape, body: body,
                captured: capturedBindings(for: scopeID)
            ))
        }
        let text = try renderFenceBody(body)
        var output = ""
        let result = try invokeFenceConstructor(constructor, text: text, output: &output)
        pendingOutput += output
        return result
    }

    func fenceReference(first: String, segments: [String]) throws(LanguageError) -> Value {
        if segments.isEmpty {
            if let local = context.scopes[scopeID]?.bindings[first] {
                if case .function(let function) = local, function.isFenceConstructor {
                    return local
                }
            }
            let candidates = importedExportCandidates(named: first)
                .filter {
                    guard case .function(let function) = $0 else { return false }
                    return function.isFenceConstructor
                }
            guard candidates.count == 1 else {
                if candidates.isEmpty, let primitive = LanguageType.primitiveBindings[first] {
                    return primitive
                }
                let message = candidates.isEmpty
                    ? "Unknown fence constructor \(first)"
                    : "Ambiguous fence constructor \(first)"
                throw error(message, code: .nameLookupError)
            }
            return candidates[0]
        }
        guard var current = context.scopes[scopeID]?.bindings[first] else {
            throw error("Unknown fence module \(first)", code: .nameLookupError)
        }
        for segment in segments {
            guard case .module(let module) = current,
                  let exported = module.table[segment] else {
                throw error(
                    "Unknown fence constructor \(([first] + segments).joined(separator: ":"))",
                    code: .nameLookupError
                )
            }
            current = exported
        }
        return current
    }

    mutating func renderFenceBody(
        _ body: FunctionBody, captured: [String: Value] = [:],
        fields: RecordValue? = nil
    ) throws(LanguageError) -> String {
        var scopeID = self.scopeID
        var bindings = captured
        if let fields {
            for (key, value) in fields.fields {
                if case .string(let name) = key { bindings[name] = value }
            }
            scopeID = context.makeScope(
                bindings: bindings, parent: nil, taskOwner: taskOwner
            )
        }
        var child = Parser(
            body: body, stack: EvaluationStack([]), context: context,
            scopeID: scopeID, debugging: debugging, taskOwner: taskOwner
        )
        child.structContext = structContext
        do {
            let text = try child.interpolatedText(quoted: false, allowNewlines: true)
            context = child.context
            pendingOutput += child.pendingOutput
            return text
        } catch {
            context = child.context
            pendingOutput += child.pendingOutput
            throw error
        }
    }

    mutating func invokeFenceConstructor(
        _ constructor: FunctionValue, text: String, output: inout String
    ) throws(LanguageError) -> Value {
        let callerStack = stack
        stack = EvaluationStack([.string(text)])
        defer { stack = callerStack }
        if try invokeNativeIfNeeded(
            constructor, callback: nil, segmentInput: false, output: &output
        ) {
            guard let result = stack.last, stack.count == 1 else {
                throw error(
                    "Fence constructor did not produce exactly one value",
                    code: .typeError
                )
            }
            return result
        }
        try invoke(constructor, callback: nil, segmentInput: false, output: &output)
        guard let result = stack.last, stack.count == 1 else {
            throw error(
                "Fence constructor did not produce exactly one value",
                code: .typeError
            )
        }
        return result
    }

    func capturedBindings(for scopeID: Int) -> [String: Value] {
        var chain: [[String: Value]] = []
        var current: Int? = scopeID
        while let scope = current, let lexical = context.scopes[scope] {
            chain.append(lexical.bindings)
            current = lexical.parent
        }
        var captured: [String: Value] = [:]
        for bindings in chain.reversed() {
            captured.merge(bindings) { _, current in current }
        }
        return captured
    }

    mutating func multilineStringLiteral() throws(LanguageError) -> String {
        let openingColumn = locations[position].column
        position += 3
        guard position < characters.count, characters[position].isNewline else {
            throw error("A multiline string opener requires a newline")
        }
        position += 1

        var contentCharacters: [Character] = []
        var contentLocations: [SourceLocation] = []
        var hasContentLine = false
        var foundClosingDelimiter = false
        while position < characters.count {
            let lineStart = position
            var lineEnd = position
            while lineEnd < characters.count, !characters[lineEnd].isNewline { lineEnd += 1 }
            let indentation = openingColumn - 1
            let hasClosingIndent = lineEnd - lineStart >= indentation
                && characters[lineStart..<(lineStart + indentation)].allSatisfy({ $0 == " " })
            if hasClosingIndent,
               lineStart + indentation + 2 < characters.count,
               startsWithTripleQuote(characters, at: lineStart + indentation),
               characters[(lineStart + indentation + 3)..<lineEnd]
                   .allSatisfy({ $0 == " " || $0 == "\t" }) {
                position = lineStart + indentation + 3
                while position < characters.count, characters[position] != "\n",
                      characters[position] != "\r" {
                    position += 1
                }
                foundClosingDelimiter = true
                break
            }

            let line = characters[lineStart..<lineEnd]
            if hasContentLine {
                contentCharacters.append("\n")
                contentLocations.append(locations[lineStart])
            }
            hasContentLine = true
            if !line.allSatisfy({ $0.isWhitespace }) {
                guard line.count >= indentation,
                      characters[lineStart..<(lineStart + indentation)].allSatisfy({ $0 == " " }) else {
                    throw error("Multiline string indentation is shorter than its opener")
                }
                for index in (lineStart + indentation)..<lineEnd {
                    contentCharacters.append(characters[index])
                    contentLocations.append(locations[index])
                }
            }
            if lineEnd >= characters.count {
                throw error("Unterminated multiline string")
            }
            position = lineEnd + 1
        }
        guard foundClosingDelimiter else { throw error("Unterminated multiline string") }

        var child = Parser(
            body: FunctionBody(
                characters: contentCharacters,
                locations: contentLocations.isEmpty
                    ? [locations[max(0, position - 3)]]
                    : contentLocations,
                base: importBase
            ),
            stack: EvaluationStack([]), context: context,
            scopeID: scopeID, debugging: debugging, taskOwner: taskOwner
        )
        child.structContext = structContext
        do {
            let text = try child.interpolatedText(quoted: false, allowNewlines: true)
            context = child.context
            pendingOutput += child.pendingOutput
            return text
        } catch {
            context = child.context
            pendingOutput += child.pendingOutput
            throw error
        }
    }

    mutating func skipWhitespace() {
        while position < characters.count, characters[position].isWhitespace {
            position += 1
        }
    }

    func isDigit(_ character: Character) -> Bool {
        character >= "0" && character <= "9"
    }

    func isIdentifierStart(_ character: Character) -> Bool {
        character == "_" || (character >= "a" && character <= "z")
            || (character >= "A" && character <= "Z")
    }

    mutating func identifier() -> String {
        let start = position
        while position < characters.count,
              isIdentifierStart(characters[position]) || isDigit(characters[position]) {
            position += 1
        }
        return String(characters[start..<position])
    }

    mutating func errorIdentifier() -> String {
        let start = position
        _ = identifier()
        while position + 1 < characters.count, characters[position] == "-",
              isIdentifierStart(characters[position + 1]) {
            position += 1
            _ = identifier()
        }
        return String(characters[start..<position])
    }

    func error(_ message: String, code: ErrorCode = .syntaxError) -> LanguageError {
        let location = locations[instructionStart]
        return LanguageError(
            code: code, line: location.line, column: location.column,
            message: message, sourceURL: sourceURL
        )
    }
}
