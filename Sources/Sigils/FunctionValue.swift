import Foundation

public struct FunctionValue: Hashable, Sendable {
    internal let identity: UUID
    internal let name: String?
    internal let isFenceConstructor: Bool
    /// Marked with the definition colon; meaningful at a library's root scope.
    internal let exported: Bool
    internal let inputs: FunctionInputs
    internal let copiesInputs: Bool
    internal let outputs: FunctionOutputs
    internal let options: [StructOption]?
    internal let optionsPrepared: Bool
    internal let callback: CallbackContract?
    internal let dispatchGate: FunctionBody?
    internal let body: FunctionBody
    internal let captured: [String: Value]
    internal let parentScope: Int
    internal let overloads: [FunctionValue]

    internal init(
        identity: UUID,
        name: String?,
        isFenceConstructor: Bool,
        exported: Bool,
        inputs: FunctionInputs,
        copiesInputs: Bool,
        outputs: FunctionOutputs,
        options: [StructOption]?,
        optionsPrepared: Bool,
        callback: CallbackContract?,
        dispatchGate: FunctionBody? = nil,
        body: FunctionBody,
        captured: [String: Value],
        parentScope: Int,
        overloads: [FunctionValue] = []
    ) {
        self.identity = identity
        self.name = name
        self.isFenceConstructor = isFenceConstructor
        self.exported = exported
        self.inputs = inputs
        self.copiesInputs = copiesInputs
        self.outputs = outputs
        self.options = options
        self.optionsPrepared = optionsPrepared
        self.callback = callback
        self.dispatchGate = dispatchGate
        self.body = body
        self.captured = captured
        self.parentScope = parentScope
        self.overloads = overloads
    }

    internal var dispatchCandidates: [FunctionValue] {
        guard !overloads.isEmpty else { return [self] }
        return overloads.flatMap(\.dispatchCandidates)
    }



    public static func == (lhs: FunctionValue, rhs: FunctionValue) -> Bool {
        lhs.identity == rhs.identity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identity)
    }

    internal enum FunctionInputs: Equatable, Sendable {
        case shared
        case fixed(Int)
        case bounded
    }

    internal enum FunctionOutputs: Equatable, Sendable {
        case shared
        case fixed(Int)
        case collection
    }

    internal struct CallbackContract: Equatable, Sendable {
        let name: String
        let inputs: FunctionInputs
        let outputs: FunctionOutputs
    }

    internal enum NativeFunction: Hashable, Sendable {
        case parseNumber
        case tryParseNumber
        case toString
        case bytesFromArray
        case bytesToArray
        case bytesEncodeUTF8
        case bytesDecodeUTF8
        case coerceBytes
        case randomInt
        case compileRegex
        case regexIsMatch
        case regexFirstMatch
        case regexMatches
        case regexSplit
        case regexReplace
        case regexReplaceAll
        case delay
        case interval
        case httpGet
        case httpRequest
        case tcpListen
        case tcpConnect
        case collectionTuples
        case collectionZip
        case lowercaseString
        case parseJSON
        case tryParseJSON
        case stringifyJSON
    }

    public var signature: String {
        let input = switch inputs {
        case .shared: "…"
        case .fixed(let count): "<\(count)"
        case .bounded: "<bounded"
        }
        let output = switch outputs {
        case .shared: "…"
        case .fixed(let count): ">\(count)"
        case .collection: ">|"
        }
        return "\(input) \(output)"
    }

    public var description: String {
        "{\(signature)}"
    }

    public var source: String {
        String(body.characters).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var displayName: String? { name }
}

internal struct FunctionBody: Hashable, Sendable {
    let characters: [Character]
    let locations: [SourceLocation]
    /// Directory of the defining source file; relative imports in the body
    /// resolve against it.
    var base: URL? = nil
    /// File that supplied this body, for runtime diagnostics.
    var sourceURL: URL? = nil
}

public struct FenceTemplateValue: Hashable, Sendable {
    internal let identity: UUID
    internal let name: String
    internal let constructor: FunctionValue
    internal let shape: ShapeValue
    internal let body: FunctionBody
    internal let captured: [String: Value]

    public static func == (lhs: FenceTemplateValue, rhs: FenceTemplateValue) -> Bool {
        lhs.identity == rhs.identity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identity)
    }

    public var description: String { "<\(name) template>" }
}

/// A library's opaque export table, bound under the library name or an alias.
public struct ModuleValue: Hashable, Sendable {
    internal let identity: UUID
    internal let name: String
    internal let table: [String: Value]

    public static func == (lhs: ModuleValue, rhs: ModuleValue) -> Bool {
        lhs.identity == rhs.identity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identity)
    }

    public var description: String {
        "<module \(name)>"
    }
}

internal struct LexicalScope: Sendable {
    var bindings: [String: Value]
    let parent: Int?
    var immutableStructFields: Set<String> = []
    var errorHandlers: [String: RegisteredErrorHandler] = [:]
}

internal enum RegisteredErrorHandler: Sendable {
    case callable(FunctionValue)
    case value(Value)
}

internal struct FunctionContext: Sendable {
    var scopes: [Int: LexicalScope] = [0: LexicalScope(bindings: [:], parent: nil)]
    var nextScope = 1
    var activeCalls: [FunctionValue] = []
    /// Loaded libraries by canonical path; imports reuse these export tables.
    var loadedModules: [String: Value] = [:]
    /// Canonical paths currently mid-load, for import cycle detection.
    var activeLoads: [String] = []
    var rootDocumentURL: URL?
    var hasRootDocument = false
    /// Non-fatal channel: import-time library output diverts here.
    var diagnostics = ""
    /// Recoverable errors that were successfully handled during this execution.
    var handledErrors: [LanguageError] = []
    var standardIO = StandardIOState()
    var pendingTasks: [TaskValue] = []
    var pendingTimers: [TimerValue] = []
    var pendingTCPListeners: [TCPListenerValue] = []
    var taskScopeOwner: [Int: UUID] = [:]
    var taskCaptureScopes: Set<Int> = []
    var interactivePrelude = true
    var processArguments: [String] = []
    var processEnvironment: [String: String] = [:]
    var stdoutSupportsANSI = false
    mutating func makeScope(
        bindings: [String: Value], parent: Int?, taskOwner: UUID? = nil
    ) -> Int {
        let id = nextScope
        nextScope += 1
        scopes[id] = LexicalScope(bindings: bindings, parent: parent)
        if let taskOwner { taskScopeOwner[id] = taskOwner }
        return id
    }

    /// Keep escaped environments, but not every completed call in a long-lived REPL.
    mutating func collect(stack: [Value]) {
        var reachable: Set<Int> = [0]
        var scopeQueue = [0]
        var values = stack + Array(loadedModules.values)
            + pendingTasks.map(Value.task) + pendingTimers.map(Value.timer)
            + pendingTCPListeners.map(Value.tcpListener)
        var functions: Set<UUID> = []
        var modules: Set<UUID> = []
        var tasks: Set<UUID> = []
        var listeners: Set<UUID> = []
        while !scopeQueue.isEmpty || !values.isEmpty {
            if let scope = scopeQueue.popLast(), let environment = scopes[scope] {
                values.append(contentsOf: environment.bindings.values)
                for handler in environment.errorHandlers.values {
                    if case .callable(let function) = handler {
                        values.append(.function(function))
                    } else if case .value(let value) = handler {
                        values.append(value)
                    }
                }
                if let parent = environment.parent, reachable.insert(parent).inserted {
                    scopeQueue.append(parent)
                }
            } else if let value = values.popLast() {
                switch value {
                case .array(let elements), .tuple(let elements):
                    values.append(contentsOf: elements)
                case .record(let record):
                    values.append(contentsOf: record.fields.keys)
                    values.append(contentsOf: record.fields.values)
                case .shape(let shape):
                    values.append(contentsOf: shape.captured.values)
                    values.append(contentsOf: shape.fields.compactMap { field in
                        if case .structure(let definition) = field.type {
                            return .structType(definition)
                        }
                        return nil
                    })
                    if reachable.insert(shape.parentScope).inserted {
                        scopeQueue.append(shape.parentScope)
                    }
                case .fenceTemplate(let template):
                    values.append(.function(template.constructor))
                    values.append(.shape(template.shape))
                    values.append(contentsOf: template.captured.values)
                case .errorType:
                    break
                case .error(let error):
                    values.append(contentsOf: error.context.fields.keys)
                    values.append(contentsOf: error.context.fields.values)
                case .structure(let instance):
                    values.append(.structType(instance.definition))
                    values.append(.record(instance.fields))
                case .structType(let definition):
                    values.append(contentsOf: definition.captured.values)
                    values.append(contentsOf: definition.methods.values.flatMap {
                        $0.map { .function($0.function) }
                    })
                    if reachable.insert(definition.parentScope).inserted {
                        scopeQueue.append(definition.parentScope)
                    }
                case .module(let module) where modules.insert(module.identity).inserted:
                    values.append(contentsOf: module.table.values)
                case .task(let task) where tasks.insert(task.identity).inserted:
                    values.append(contentsOf: task.references())
                case .timer(let timer):
                    values.append(contentsOf: timer.references())
                case .tcpListener(let listener) where listeners.insert(listener.identity).inserted:
                    values.append(contentsOf: listener.references())
                case .function(let function) where functions.insert(function.identity).inserted:
                    values.append(contentsOf: function.captured.values)
                    if reachable.insert(function.parentScope).inserted {
                        scopeQueue.append(function.parentScope)
                    }
                default:
                    break
                }
            }
        }
        scopes = scopes.filter { reachable.contains($0.key) }
        taskScopeOwner = taskScopeOwner.filter { reachable.contains($0.key) }
        taskCaptureScopes = taskCaptureScopes.filter { reachable.contains($0) }
    }
}
