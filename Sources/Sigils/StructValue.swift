import Foundation

public enum LanguageCapability: Hashable, Sendable {
    case readable
    case http

    public var name: String {
        switch self {
        case .readable: "readable"
        case .http: "http"
        }
    }
}

public enum LanguageType: Hashable, Sendable, CustomStringConvertible {
    case any
    case string
    case integer
    case boolean
    case resource
    case capability(LanguageCapability)
    case structure(StructDefinition)
    case enumeration(EnumDefinition)

    public static let primitiveBindings: [String: Value] = [
        "string": .type(.string),
        "integer": .type(.integer),
        "boolean": .type(.boolean),
        "resource": .type(.resource),
        "readable": .type(.capability(.readable)),
        "Boolean": .type(.enumeration(.boolean)),
        "NullValue": .type(.enumeration(.null)),
        "TaskState": .type(.enumeration(.taskState)),
    ]

    func accepts(_ value: Value) -> Bool {
        switch (self, value) {
        case (.any, _): return true
        case (.string, .string), (.boolean, .boolean): return true
        case (.integer, .number(let number)):
            return number.isFinite && number.rounded(.towardZero) == number
        case (.resource, .resource): return true
        case (.capability(.readable), .fileHandle(let handle)):
            return handle.mode == .read && !handle.closed
        case (.capability(.readable), .stdioHandle(.input)): return true
        case (.capability(.http), .resource(let resource)):
            return resource.uri.hasPrefix("http://") || resource.uri.hasPrefix("https://")
        case (.structure(let expected), .structure(let actual)):
            return expected == actual.definition
        case (.structure, .record):
            return true
        case (.enumeration(let expected), .enumeration(let actual)):
            return expected == actual.definition
        case (.enumeration(let expected), .symbol(let name)):
            return expected.cases.contains(name)
        case (.enumeration(let expected), .string(let rawValue)):
            return expected.caseName(for: rawValue) != nil
        case (.enumeration(let expected), .boolean):
            return expected.builtin == .boolean
        case (.enumeration(let expected), .null):
            return expected.builtin == .null
        case (.enumeration(let expected), .taskState):
            return expected.builtin == .taskState
        default: return false
        }
    }

    func prepare(_ value: Value) -> Value? {
        guard case .enumeration(let definition) = self else {
            return accepts(value) ? value : nil
        }
        switch value {
        case .enumeration(let enumeration) where enumeration.definition == definition:
            return value
        case .symbol(let name) where definition.cases.contains(name):
            return definition.value(named: name)
        case .string(let rawValue):
            guard let caseName = definition.caseName(for: rawValue) else { return nil }
            return definition.value(named: caseName)
        case .boolean where definition.builtin == .boolean:
            return value
        case .null where definition.builtin == .null:
            return value
        case .taskState where definition.builtin == .taskState:
            return value
        default:
            return nil
        }
    }

    public var description: String {
        switch self {
        case .any: return ""
        case .string: return "string"
        case .integer: return "integer"
        case .boolean: return "boolean"
        case .resource: return "resource"
        case .capability(let capability): return capability.name
        case .structure(let definition): return definition.name
        case .enumeration(let definition): return definition.name
        }
    }
}

public enum BuiltinEnum: Hashable, Sendable {
    case boolean
    case null
    case taskState
}

public struct EnumDefinition: Hashable, Sendable {
    internal let identity: UUID
    public let name: String
    public let cases: [String]
    public let rawValues: [String: String]?
    internal let builtin: BuiltinEnum?

    internal static let boolean = EnumDefinition(
        identity: UUID(uuidString: "A20CB1F8-6C2E-4213-9CB5-E7F1C8D6BBA1")!,
        name: "Boolean", cases: ["false", "true"], builtin: .boolean
    )
    internal static let null = EnumDefinition(
        identity: UUID(uuidString: "10E0E6F3-E7D6-4F86-9D2A-7D00DCC52AD5")!,
        name: "NullValue", cases: ["null"], builtin: .null
    )
    internal static let taskState = EnumDefinition(
        identity: UUID(uuidString: "EAE7D530-0DE1-4D45-A4EA-DAD85DAF4D2C")!,
        name: "TaskState",
        cases: ["pending", "running", "completed", "failed", "cancelled", "stopped"],
        builtin: .taskState
    )
    internal static let requestMethod = EnumDefinition(
        identity: UUID(uuidString: "CA4D8D96-F96E-45D0-AB38-C6C3F1BCB9E6")!,
        name: "RequestMethod",
        cases: ["get", "post", "put", "patch", "delete", "head", "options"],
        rawValues: [
            "get": "GET", "post": "POST", "put": "PUT", "patch": "PATCH",
            "delete": "DELETE", "head": "HEAD", "options": "OPTIONS",
        ]
    )

    internal init(
        identity: UUID = UUID(), name: String, cases: [String],
        rawValues: [String: String]? = nil, builtin: BuiltinEnum? = nil
    ) {
        self.identity = identity
        self.name = name
        self.cases = cases
        self.rawValues = rawValues
        self.builtin = builtin
    }

    public static func == (lhs: EnumDefinition, rhs: EnumDefinition) -> Bool {
        lhs.identity == rhs.identity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identity)
    }

    func value(named caseName: String) -> Value? {
        guard cases.contains(caseName) else { return nil }
        switch builtin {
        case .boolean:
            return .boolean(caseName == "true")
        case .null:
            return .null
        case .taskState:
            guard let state = TaskState(rawValue: caseName) else { return nil }
            return .taskState(state)
        case nil:
            return .enumeration(EnumValue(definition: self, caseName: caseName))
        }
    }

    func caseName(for rawValue: String) -> String? {
        if let rawValues {
            return rawValues.first(where: { $0.value == rawValue })?.key
        }
        return cases.contains(rawValue) ? rawValue : nil
    }

    public func rawValue(for caseName: String) -> String? {
        guard cases.contains(caseName) else { return nil }
        return rawValues?[caseName] ?? caseName
    }
}

public struct EnumValue: Hashable, Sendable {
    internal let definition: EnumDefinition
    public let caseName: String

    public var typeName: String { definition.name }
    public var rawValue: String { definition.rawValue(for: caseName) ?? caseName }
}

public struct ShapeValue: Hashable, Sendable {
    internal let fields: [ShapeField]
    internal let captured: [String: Value]
    internal let parentScope: Int

    public static func == (lhs: ShapeValue, rhs: ShapeValue) -> Bool {
        guard lhs.fields.count == rhs.fields.count else { return false }
        return lhs.fields.allSatisfy { field in
            rhs.fields.contains(field)
        }
    }

    public func hash(into hasher: inout Hasher) {
        for field in fields.sorted(by: { $0.name < $1.name }) {
            hasher.combine(field)
        }
    }
}

internal struct ShapeField: Hashable, Sendable {
    let name: String
    let type: LanguageType
    let optional: Bool
    let defaultValue: FunctionBody?
    let literalDefault: Value?
    let converter: FunctionBody?
    let recovery: FunctionBody?
    let captured: [String: Value]
    let parentScope: Int

    init(
        name: String,
        type: LanguageType,
        optional: Bool,
        defaultValue: FunctionBody?,
        literalDefault: Value?,
        converter: FunctionBody?,
        recovery: FunctionBody?,
        captured: [String: Value] = [:],
        parentScope: Int = 0
    ) {
        self.name = name
        self.type = type
        self.optional = optional
        self.defaultValue = defaultValue
        self.literalDefault = literalDefault
        self.converter = converter
        self.recovery = recovery
        self.captured = captured
        self.parentScope = parentScope
    }

    static func == (lhs: ShapeField, rhs: ShapeField) -> Bool {
        lhs.name == rhs.name
            && lhs.type == rhs.type
            && lhs.optional == rhs.optional
            && lhs.defaultValue == rhs.defaultValue
            && lhs.literalDefault == rhs.literalDefault
            && lhs.converter == rhs.converter
            && lhs.recovery == rhs.recovery
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(name)
        hasher.combine(type)
        hasher.combine(optional)
        hasher.combine(defaultValue)
        hasher.combine(literalDefault)
        hasher.combine(converter)
        hasher.combine(recovery)
    }
}

internal struct StructField: Sendable {
    let name: String
    let type: LanguageType
    let optional: Bool
    let defaultValue: FunctionBody?
    let literalDefault: Value?
    let converter: FunctionBody?
    let recovery: FunctionBody?
    let captured: [String: Value]
    let parentScope: Int
}

internal struct StructOption: Sendable {
    let name: String
    let typeName: String
    let type: LanguageType?
    let optional: Bool
    let defaultValue: FunctionBody?
    let literalDefault: Value?
    let converter: FunctionBody?
    let recovery: FunctionBody?
    let captured: [String: Value]
    let parentScope: Int

    init(
        name: String,
        typeName: String,
        type: LanguageType?,
        optional: Bool,
        defaultValue: FunctionBody?,
        literalDefault: Value?,
        converter: FunctionBody?,
        recovery: FunctionBody?,
        captured: [String: Value] = [:],
        parentScope: Int = 0
    ) {
        self.name = name
        self.typeName = typeName
        self.type = type
        self.optional = optional
        self.defaultValue = defaultValue
        self.literalDefault = literalDefault
        self.converter = converter
        self.recovery = recovery
        self.captured = captured
        self.parentScope = parentScope
    }
}

internal struct StructMethod: Sendable {
    let function: FunctionValue
    let options: [StructOption]?
    var isPublic: Bool { function.exported }
}

public struct StructDefinition: Hashable, Sendable {
    internal let identity: UUID
    public let name: String
    internal let fields: [StructField]
    internal let seed: FunctionBody
    internal let methods: [String: [StructMethod]]
    internal let captured: [String: Value]
    internal let parentScope: Int

    public var methodNames: [String] {
        methods.filter { _, overloads in overloads.contains(where: \.isPublic) }
            .map(\.key)
            .sorted()
    }

    public static func == (lhs: StructDefinition, rhs: StructDefinition) -> Bool {
        lhs.identity == rhs.identity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identity)
    }
}

public struct StructValue: Hashable, Sendable {
    internal let definition: StructDefinition
    public let fields: RecordValue

    public var name: String { definition.name }
}

public struct ErrorDefinition: Hashable, Sendable {
    internal let identity: UUID
    public let name: String
    internal let context: ShapeValue

    public static func == (lhs: ErrorDefinition, rhs: ErrorDefinition) -> Bool {
        lhs.identity == rhs.identity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identity)
    }
}
