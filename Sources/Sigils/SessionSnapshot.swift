import Foundation

public enum SessionSnapshotError: Error, CustomStringConvertible {
    case unsupportedValue(String)
    case invalidSnapshot(String)
    case referenceCycle(String)

    public var description: String {
        switch self {
        case .unsupportedValue(let message), .invalidSnapshot(let message),
             .referenceCycle(let message):
            return message
        }
    }
}

internal struct DecodedSessionState {
    let name: String?
    let stack: [Value]
    let variables: [String: Value]
    let context: FunctionContext
    let importRoot: URL?
    let sourceURL: URL?
}

internal enum SessionSnapshotCodec {
    static let formatVersion = 1

    static func encode(
        name: String?, stack: [Value], variables _: [String: Value],
        context: FunctionContext, importRoot: URL?, sourceURL: URL?
    ) throws -> Data {
        let encoder = Encoder()
        let scopes = try context.scopes.keys.sorted().map { id -> [String: Any] in
            let scope = context.scopes[id]!
            let handlers: [(String, RegisteredErrorHandler)] =
                scope.errorHandlers.compactMap { entry in
                guard encoder.canPersist(entry.value) else { return nil }
                return (entry.key, entry.value)
            }
            return [
                "id": id,
                "parent": scope.parent as Any? ?? NSNull(),
                "bindings": try encoder.encodeBindings(scope.bindings),
                "immutableStructFields": Array(scope.immutableStructFields).sorted(),
                "handlers": try handlers.map { identifier, handler in
                    [
                        "identifier": identifier,
                        "handler": try encoder.encodeHandler(handler),
                    ]
                },
            ]
        }
        let root: [String: Any] = [
            "format": formatVersion,
            "languageVersion": SigilsVersion.language,
            "name": name as Any? ?? NSNull(),
            "importRoot": importRoot?.path as Any? ?? NSNull(),
            "sourceURL": sourceURL?.path as Any? ?? NSNull(),
            "stack": try encoder.encodeValues(stack),
            "scopes": scopes,
            "nextScope": context.nextScope,
            "loadedModules": try encoder.encodeBindings(context.loadedModules),
            "functions": encoder.functions,
            "modules": encoder.modules,
            "structs": encoder.structs,
            "errorTypes": encoder.errorTypes,
        ]
        var previousCounts = (-1, -1, -1, -1)
        repeat {
            previousCounts = (
                encoder.functions.count, encoder.modules.count,
                encoder.structs.count, encoder.errorTypes.count
            )
            try encoder.finishDefinitions()
        } while previousCounts != (
            encoder.functions.count, encoder.modules.count,
            encoder.structs.count, encoder.errorTypes.count
        )
        var complete = root
        complete["functions"] = encoder.functions.values.sorted { "\($0["id"]!)" < "\($1["id"]!)" }
        complete["modules"] = encoder.modules.values.sorted { "\($0["id"]!)" < "\($1["id"]!)" }
        complete["structs"] = encoder.structs.values.sorted { "\($0["id"]!)" < "\($1["id"]!)" }
        complete["errorTypes"] = encoder.errorTypes.values.sorted { "\($0["id"]!)" < "\($1["id"]!)" }
        return try JSONSerialization.data(
            withJSONObject: complete, options: [.prettyPrinted, .sortedKeys]
        )
    }

    static func decode(_ data: Data) throws -> DecodedSessionState {
        let object: Any
        do { object = try JSONSerialization.jsonObject(with: data) }
        catch { throw SessionSnapshotError.invalidSnapshot("Session JSON is invalid") }
        guard let root = object as? [String: Any],
              root["format"] as? Int == formatVersion,
              root["languageVersion"] as? String == SigilsVersion.language else {
            throw SessionSnapshotError.invalidSnapshot("Unsupported session format")
        }
        let decoder = try Decoder(root)
        let stack = try decoder.decodeValues(root["stack"])
        var scopes: [Int: LexicalScope] = [:]
        guard let scopeObjects = root["scopes"] as? [[String: Any]] else {
            throw SessionSnapshotError.invalidSnapshot("Session scopes are missing")
        }
        for object in scopeObjects {
            guard let id = object["id"] as? Int else {
                throw SessionSnapshotError.invalidSnapshot("Session scope ID is invalid")
            }
            let parent = object["parent"] as? Int
            var scope = LexicalScope(
                bindings: try decoder.decodeBindings(object["bindings"]), parent: parent
            )
            if let immutable = object["immutableStructFields"] as? [String] {
                scope.immutableStructFields = Set(immutable)
            }
            if let handlers = object["handlers"] as? [[String: Any]] {
                for handler in handlers {
                    guard let identifier = handler["identifier"] as? String else {
                        throw SessionSnapshotError.invalidSnapshot(
                            "Session error handler identifier is invalid"
                        )
                    }
                    scope.errorHandlers[identifier] = try decoder.decodeHandler(
                        handler["handler"]
                    )
                }
            }
            scopes[id] = scope
        }
        guard scopes[0] != nil else {
            throw SessionSnapshotError.invalidSnapshot("Session root scope is missing")
        }
        var context = FunctionContext(
            scopes: scopes,
            nextScope: root["nextScope"] as? Int ?? (scopes.keys.max().map { $0 + 1 } ?? 1)
        )
        let modules = try decoder.decodeBindings(root["loadedModules"])
        context.loadedModules = modules
        return DecodedSessionState(
            name: root["name"] as? String,
            stack: stack,
            variables: scopes[0]!.bindings,
            context: context,
            importRoot: (root["importRoot"] as? String).map {
                URL(fileURLWithPath: $0)
            },
            sourceURL: (root["sourceURL"] as? String).map {
                URL(fileURLWithPath: $0)
            }
        )
    }

    private final class Encoder {
        var functions: [String: [String: Any]] = [:]
        var modules: [String: [String: Any]] = [:]
        var structs: [String: [String: Any]] = [:]
        var errorTypes: [String: [String: Any]] = [:]
        private var functionValues: [String: FunctionValue] = [:]
        private var moduleValues: [String: ModuleValue] = [:]
        private var structValues: [String: StructDefinition] = [:]
        private var errorValues: [String: ErrorDefinition] = [:]

        func canPersist(_ handler: RegisteredErrorHandler) -> Bool {
            switch handler {
            case .callable(let function):
                return canPersist(.function(function))
            case .value(let value):
                return canPersist(value)
            }
        }

        func canPersist(_ value: Value) -> Bool {
            var functions: Set<UUID> = []
            var modules: Set<UUID> = []
            var structs: Set<UUID> = []
            var errors: Set<UUID> = []
            return canPersist(
                value, functions: &functions, modules: &modules,
                structs: &structs, errors: &errors
            )
        }

        private func canPersist(
            _ value: Value, functions: inout Set<UUID>, modules: inout Set<UUID>,
            structs: inout Set<UUID>, errors: inout Set<UUID>
        ) -> Bool {
            switch value {
            case .resource, .fileHandle, .stdioHandle, .task, .timer,
                 .tcpListener, .tcpStream:
                return false
            case .array(let values), .tuple(let values):
                return values.allSatisfy {
                    canPersist(
                        $0, functions: &functions, modules: &modules,
                        structs: &structs, errors: &errors
                    )
                }
            case .record(let record):
                return record.fields.allSatisfy {
                    canPersist(
                        $0.key, functions: &functions, modules: &modules,
                        structs: &structs, errors: &errors
                    ) && canPersist(
                        $0.value, functions: &functions, modules: &modules,
                        structs: &structs, errors: &errors
                    )
                }
            case .function(let function):
                guard functions.insert(function.identity).inserted else { return true }
                return function.overloads.allSatisfy {
                    canPersist(
                        .function($0), functions: &functions, modules: &modules,
                        structs: &structs, errors: &errors
                    )
                } && canPersist(
                    function.captured, functions: &functions, modules: &modules,
                    structs: &structs, errors: &errors
                )
            case .module(let module):
                guard modules.insert(module.identity).inserted else { return true }
                return canPersist(
                    module.table, functions: &functions, modules: &modules,
                    structs: &structs, errors: &errors
                )
            case .shape(let shape):
                return canPersist(
                    shape.captured, functions: &functions, modules: &modules,
                    structs: &structs, errors: &errors
                ) && shape.fields.allSatisfy { field in
                    (field.literalDefault.map {
                        canPersist(
                            $0, functions: &functions, modules: &modules,
                            structs: &structs, errors: &errors
                        )
                    } ?? true) && canPersist(
                        field.type, functions: &functions, modules: &modules,
                        structs: &structs, errors: &errors
                    )
                }
            case .type(let type):
                return canPersist(
                    type, functions: &functions, modules: &modules,
                    structs: &structs, errors: &errors
                )
            case .structType(let definition):
                return canPersist(
                    definition, functions: &functions, modules: &modules,
                    structs: &structs, errors: &errors
                )
            case .structure(let structure):
                return canPersist(
                    structure.definition, functions: &functions,
                    modules: &modules, structs: &structs, errors: &errors
                ) && canPersist(
                    .record(structure.fields), functions: &functions,
                    modules: &modules, structs: &structs, errors: &errors
                )
            case .errorType(let definition):
                return canPersist(
                    definition, functions: &functions, modules: &modules,
                    structs: &structs, errors: &errors
                )
            case .error(let error):
                return error.context.fields.allSatisfy {
                    canPersist(
                        $0.key, functions: &functions, modules: &modules,
                        structs: &structs, errors: &errors
                    ) && canPersist(
                        $0.value, functions: &functions, modules: &modules,
                        structs: &structs, errors: &errors
                    )
                }
            default:
                return true
            }
        }

        private func canPersist(
            _ bindings: [String: Value], functions: inout Set<UUID>,
            modules: inout Set<UUID>, structs: inout Set<UUID>, errors: inout Set<UUID>
        ) -> Bool {
            bindings.values.allSatisfy {
                canPersist(
                    $0, functions: &functions, modules: &modules,
                    structs: &structs, errors: &errors
                )
            }
        }

        private func canPersist(
            _ type: LanguageType, functions: inout Set<UUID>, modules: inout Set<UUID>,
            structs: inout Set<UUID>, errors: inout Set<UUID>
        ) -> Bool {
            guard case .structure(let definition) = type else { return true }
            return canPersist(
                definition, functions: &functions, modules: &modules,
                structs: &structs, errors: &errors
            )
        }

        private func canPersist(
            _ definition: StructDefinition, functions: inout Set<UUID>,
            modules: inout Set<UUID>, structs: inout Set<UUID>, errors: inout Set<UUID>
        ) -> Bool {
            guard structs.insert(definition.identity).inserted else { return true }
            return definition.captured.values.allSatisfy {
                canPersist(
                    $0, functions: &functions, modules: &modules,
                    structs: &structs, errors: &errors
                )
            } && definition.methods.values.flatMap { $0 }.allSatisfy {
                canPersist(
                    .function($0.function), functions: &functions,
                    modules: &modules, structs: &structs, errors: &errors
                )
            } && definition.fields.allSatisfy { field in
                (field.literalDefault.map {
                    canPersist(
                        $0, functions: &functions, modules: &modules,
                        structs: &structs, errors: &errors
                    )
                } ?? true) && canPersist(
                    field.type, functions: &functions, modules: &modules,
                    structs: &structs, errors: &errors
                )
            }
        }

        private func canPersist(
            _ definition: ErrorDefinition, functions: inout Set<UUID>,
            modules: inout Set<UUID>, structs: inout Set<UUID>, errors: inout Set<UUID>
        ) -> Bool {
            guard errors.insert(definition.identity).inserted else { return true }
            return canPersist(
                .shape(definition.context), functions: &functions,
                modules: &modules, structs: &structs, errors: &errors
            )
        }

        func finishDefinitions() throws {
            for (id, function) in functionValues where functions[id] == nil {
                functions[id] = try encodeFunction(function)
            }
            for (id, module) in moduleValues where modules[id] == nil {
                modules[id] = try encodeModule(module)
            }
            for (id, definition) in structValues where structs[id] == nil {
                structs[id] = try encodeStruct(definition)
            }
            for (id, definition) in errorValues where errorTypes[id] == nil {
                errorTypes[id] = try encodeErrorType(definition)
            }
        }

        func encodeValues(_ values: [Value]) throws -> [[String: Any]] {
            try values.filter(canPersist).map(encodeValue)
        }

        func encodeBindings(_ bindings: [String: Value]) throws -> [String: Any] {
            try bindings.filter { canPersist($0.value) }.reduce(into: [:]) { result, entry in
                result[entry.key] = try encodeValue(entry.value)
            }
        }

        func encodeHandler(_ handler: RegisteredErrorHandler) throws -> [String: Any] {
            switch handler {
            case .callable(let function):
                return ["callable": try encodeFunctionReference(function)]
            case .value(let value):
                return ["value": try encodeValue(value)]
            }
        }

        func encodeValue(_ value: Value) throws -> [String: Any] {
            switch value {
            case .number(let number): return ["type": "number", "value": number]
            case .string(let text): return ["type": "string", "value": text]
            case .symbol(let name): return ["type": "symbol", "value": name]
            case .enumeration(let value):
                return [
                    "type": "enumeration",
                    "definition": encodeEnumDefinition(value.definition),
                    "case": value.caseName,
                ]
            case .bytes(let bytes):
                return ["type": "bytes", "value": bytes.data.base64EncodedString()]
            case .boolean(let boolean): return ["type": "boolean", "value": boolean]
            case .null: return ["type": "null"]
            case .taskState(let state): return ["type": "taskState", "value": state.rawValue]
            case .httpRequest(let request):
                return [
                    "type": "httpRequest", "url": request.url,
                    "method": request.method, "headers": request.headers,
                    "body": request.body,
                    "timeoutMilliseconds": request.timeoutMilliseconds,
                ]
            case .boundary: return ["type": "boundary"]
            case .regex(let regex):
                return ["type": "regex", "pattern": regex.pattern, "flags": regex.flags]
            case .array(let values):
                return ["type": "array", "values": try encodeValues(values)]
            case .tuple(let values):
                return ["type": "tuple", "values": try encodeValues(values)]
            case .record(let record):
                return ["type": "record", "entries": try record.entries.map {
                    ["key": try encodeValue($0.key), "value": try encodeValue($0.value)]
                }]
            case .function(let function):
                return try encodeFunctionReference(function)
            case .module(let module):
                let id = module.identity.uuidString
                moduleValues[id] = module
                return ["type": "module", "id": id]
            case .shape(let shape):
                return [
                    "type": "shape",
                    "fields": try shape.fields.map(encodeShapeField),
                    "captured": try encodeBindings(shape.captured),
                    "parentScope": shape.parentScope,
                ]
            case .fenceTemplate(let template):
                return [
                    "type": "fenceTemplate",
                    "id": template.identity.uuidString,
                    "name": template.name,
                    "constructor": try encodeFunctionReference(template.constructor),
                    "shape": try encodeValue(.shape(template.shape)),
                    "body": encodeBody(template.body),
                    "captured": try encodeBindings(template.captured),
                ]
            case .type(let type):
                return ["type": "languageType", "value": try encodeLanguageType(type)]
            case .errorType(let definition):
                let id = definition.identity.uuidString
                errorValues[id] = definition
                return ["type": "errorType", "id": id]
            case .structType(let definition):
                let id = definition.identity.uuidString
                structValues[id] = definition
                return ["type": "structType", "id": id]
            case .structure(let value):
                let id = value.definition.identity.uuidString
                structValues[id] = value.definition
                return [
                    "type": "structure", "definition": id,
                    "fields": try encodeValue(.record(value.fields)),
                ]
            case .error(let error):
                return ["type": "error", "error": try encodeError(error)]
            case .resource, .fileHandle, .stdioHandle, .task, .timer,
                 .tcpListener, .tcpStream:
                throw SessionSnapshotError.unsupportedValue(
                    "Session state contains a non-serializable resource, task, or I/O handle"
                )
            }
        }

        private func encodeFunctionReference(_ function: FunctionValue) throws -> [String: Any] {
            let id = function.identity.uuidString
            functionValues[id] = function
            return ["type": "function", "id": id]
        }

        private func encodeFunction(_ function: FunctionValue) throws -> [String: Any] {
            [
                "id": function.identity.uuidString,
                "name": function.name as Any? ?? NSNull(),
                "exported": function.exported,
                "isFenceConstructor": function.isFenceConstructor,
                "inputs": encodeFunctionInputs(function.inputs),
                "copiesInputs": function.copiesInputs,
                "outputs": encodeFunctionOutputs(function.outputs),
                "options": try function.options.map {
                    try $0.map(encodeOption)
                } as Any? ?? NSNull(),
                "optionsPrepared": function.optionsPrepared,
                "callback": function.callback.map { [
                    "name": $0.name,
                    "inputs": encodeFunctionInputs($0.inputs),
                    "outputs": encodeFunctionOutputs($0.outputs),
                ] as [String: Any] } as Any? ?? NSNull(),
                "dispatchGate": function.dispatchGate.map(encodeBody) as Any? ?? NSNull(),
                "body": encodeBody(function.body),
                "captured": try encodeBindings(function.captured),
                "parentScope": function.parentScope,
                "overloads": try function.overloads.map(encodeFunction),
            ]
        }

        private func encodeModule(_ module: ModuleValue) throws -> [String: Any] {
            [
                "id": module.identity.uuidString,
                "name": module.name,
                "table": try module.table.reduce(into: [:]) { result, entry in
                    result[entry.key] = try encodeValue(entry.value)
                },
            ]
        }

        private func encodeStruct(_ definition: StructDefinition) throws -> [String: Any] {
            [
                "id": definition.identity.uuidString,
                "name": definition.name,
                "fields": try definition.fields.map(encodeStructField),
                "seed": encodeBody(definition.seed),
                "methods": try definition.methods.mapValues { overloads in
                    try overloads.map { method in
                        [
                            "function": try encodeFunctionReference(method.function),
                            "options": try method.options.map {
                                try $0.map(encodeOption)
                            } as Any? ?? NSNull(),
                        ]
                    }
                },
                "captured": try encodeBindings(definition.captured),
                "parentScope": definition.parentScope,
            ]
        }

        private func encodeErrorType(_ definition: ErrorDefinition) throws -> [String: Any] {
            [
                "id": definition.identity.uuidString,
                "name": definition.name,
                "context": try encodeValue(.shape(definition.context)),
            ]
        }

        private func encodeShapeField(_ field: ShapeField) throws -> [String: Any] {
            [
                "name": field.name,
                "type": try encodeLanguageType(field.type),
                "optional": field.optional,
                "defaultValue": field.defaultValue.map(encodeBody) as Any? ?? NSNull(),
                "literalDefault": try field.literalDefault.map(encodeValue)
                    as Any? ?? NSNull(),
                "converter": field.converter.map(encodeBody) as Any? ?? NSNull(),
                "recovery": field.recovery.map(encodeBody) as Any? ?? NSNull(),
                "captured": try encodeBindings(field.captured),
                "parentScope": field.parentScope,
            ]
        }

        private func encodeStructField(_ field: StructField) throws -> [String: Any] {
            [
                "name": field.name,
                "type": try encodeLanguageType(field.type),
                "optional": field.optional,
                "defaultValue": field.defaultValue.map(encodeBody) as Any? ?? NSNull(),
                "literalDefault": try field.literalDefault.map(encodeValue)
                    as Any? ?? NSNull(),
                "converter": field.converter.map(encodeBody) as Any? ?? NSNull(),
                "recovery": field.recovery.map(encodeBody) as Any? ?? NSNull(),
                "captured": try encodeBindings(field.captured),
                "parentScope": field.parentScope,
            ]
        }

        private func encodeOption(_ option: StructOption) throws -> [String: Any] {
            [
                "name": option.name,
                "typeName": option.typeName,
                "type": try option.type.map(encodeLanguageType) as Any? ?? NSNull(),
                "optional": option.optional,
                "defaultValue": option.defaultValue.map(encodeBody) as Any? ?? NSNull(),
                "literalDefault": try option.literalDefault.map(encodeValue)
                    as Any? ?? NSNull(),
                "converter": option.converter.map(encodeBody) as Any? ?? NSNull(),
                "recovery": option.recovery.map(encodeBody) as Any? ?? NSNull(),
                "captured": try encodeBindings(option.captured),
                "parentScope": option.parentScope,
            ]
        }

        private func encodeLanguageType(_ type: LanguageType) throws -> [String: Any] {
            switch type {
            case .any: return ["name": "any"]
            case .string: return ["name": "string"]
            case .integer: return ["name": "integer"]
            case .boolean: return ["name": "boolean"]
            case .resource: return ["name": "resource"]
            case .capability(.readable): return ["name": "readable"]
            case .capability(.http): return ["name": "http"]
            case .structure(let definition):
                let id = definition.identity.uuidString
                structValues[id] = definition
                return ["name": "structure", "id": id]
            case .enumeration(let definition):
                return ["name": "enumeration", "definition": encodeEnumDefinition(definition)]
            }
        }

        private func encodeEnumDefinition(_ definition: EnumDefinition) -> [String: Any] {
            [
                "id": definition.identity.uuidString,
                "name": definition.name,
                "cases": definition.cases,
                "rawValues": definition.rawValues as Any? ?? NSNull(),
                "builtin": definition.builtin.map {
                    switch $0 {
                    case .boolean: "boolean"
                    case .null: "null"
                    case .taskState: "taskState"
                    }
                } as Any? ?? NSNull(),
            ]
        }

        private func encodeFunctionInputs(
            _ inputs: FunctionValue.FunctionInputs
        ) -> [String: Any] {
            switch inputs {
            case .shared: return ["kind": "shared"]
            case .fixed(let count): return ["kind": "fixed", "count": count]
            case .bounded: return ["kind": "bounded"]
            }
        }

        private func encodeFunctionOutputs(
            _ outputs: FunctionValue.FunctionOutputs
        ) -> [String: Any] {
            switch outputs {
            case .shared: return ["kind": "shared"]
            case .fixed(let count): return ["kind": "fixed", "count": count]
            case .collection: return ["kind": "collection"]
            }
        }

        private func encodeBody(_ body: FunctionBody) -> [String: Any] {
            [
                "source": String(body.characters),
                "locations": body.locations.map { ["line": $0.line, "column": $0.column] },
                "base": body.base?.path as Any? ?? NSNull(),
                "sourceURL": body.sourceURL?.path as Any? ?? NSNull(),
            ]
        }

        private func encodeError(_ error: LanguageError) throws -> [String: Any] {
            [
                "code": error.code.rawValue,
                "customIdentifier": error.customIdentifier as Any? ?? NSNull(),
                "line": error.line,
                "column": error.column,
                "message": error.message,
                "sourceURL": error.sourceURL?.path as Any? ?? NSNull(),
                "context": try encodeValue(.record(error.context)),
                "recoverable": error.recoverable,
            ]
        }
    }

    private final class Decoder {
        private let functions: [[String: Any]]
        private let modules: [[String: Any]]
        private let structs: [[String: Any]]
        private let errorTypes: [[String: Any]]
        private var decodedFunctions: [String: FunctionValue] = [:]
        private var decodedModules: [String: ModuleValue] = [:]
        private var decodedStructs: [String: StructDefinition] = [:]
        private var decodedErrorTypes: [String: ErrorDefinition] = [:]
        private var decodingFunctions: Set<String> = []
        private var decodingStructs: Set<String> = []

        init(_ root: [String: Any]) throws {
            functions = root["functions"] as? [[String: Any]] ?? []
            modules = root["modules"] as? [[String: Any]] ?? []
            structs = root["structs"] as? [[String: Any]] ?? []
            errorTypes = root["errorTypes"] as? [[String: Any]] ?? []
        }

        func decodeValues(_ object: Any?) throws -> [Value] {
            guard let values = object as? [[String: Any]] else {
                throw SessionSnapshotError.invalidSnapshot("Session stack is invalid")
            }
            return try values.map(decodeValue)
        }

        func decodeBindings(_ object: Any?) throws -> [String: Value] {
            guard let bindings = object as? [String: Any] else {
                throw SessionSnapshotError.invalidSnapshot("Session bindings are invalid")
            }
            return try bindings.reduce(into: [:]) { result, entry in
                guard let value = entry.value as? [String: Any] else {
                    throw SessionSnapshotError.invalidSnapshot("Session binding is invalid")
                }
                result[entry.key] = try decodeValue(value)
            }
        }

        func decodeHandler(_ object: Any?) throws -> RegisteredErrorHandler {
            guard let handler = object as? [String: Any] else {
                throw SessionSnapshotError.invalidSnapshot("Session handler is invalid")
            }
            if let value = handler["callable"] as? [String: Any],
               case .function(let function) = try decodeValue(value) {
                return .callable(function)
            }
            if let value = handler["value"] as? [String: Any] {
                return .value(try decodeValue(value))
            }
            throw SessionSnapshotError.invalidSnapshot("Session handler is invalid")
        }

        func decodeValue(_ object: [String: Any]) throws -> Value {
            guard let type = object["type"] as? String else {
                throw SessionSnapshotError.invalidSnapshot("Session value type is missing")
            }
            switch type {
            case "number":
                guard let value = object["value"] as? NSNumber else { break }
                return .number(value.doubleValue)
            case "string":
                guard let value = object["value"] as? String else { break }
                return .string(value)
            case "symbol":
                guard let value = object["value"] as? String else { break }
                return .symbol(value)
            case "enumeration":
                guard let definitionObject = object["definition"] as? [String: Any],
                      let caseName = object["case"] as? String,
                      let value = try decodeEnumDefinition(definitionObject).value(named: caseName) else {
                    break
                }
                return value
            case "bytes":
                guard let encoded = object["value"] as? String,
                      let data = Data(base64Encoded: encoded) else { break }
                return .bytes(BytesValue(data))
            case "boolean":
                guard let value = object["value"] as? Bool else { break }
                return .boolean(value)
            case "null": return .null
            case "taskState":
                guard let raw = object["value"] as? String,
                      let state = TaskState(rawValue: raw) else {
                    throw SessionSnapshotError.invalidSnapshot("Task state is invalid")
                }
                return .taskState(state)
            case "httpRequest":
                guard let url = object["url"] as? String,
                      let method = object["method"] as? String,
                      let headers = object["headers"] as? [String: String],
                      let body = object["body"] as? String,
                      let timeout = object["timeoutMilliseconds"] as? Int else {
                    throw SessionSnapshotError.invalidSnapshot("HTTP request is invalid")
                }
                return .httpRequest(HTTPRequestValue(
                    url: url, method: method, headers: headers,
                    body: body, timeoutMilliseconds: timeout
                ))
            case "boundary": return .boundary
            case "regex":
                guard let pattern = object["pattern"] as? String,
                      let flags = object["flags"] as? String else { break }
                return .regex(RegexValue(pattern: pattern, flags: flags))
            case "array": return .array(try decodeValues(object["values"]))
            case "tuple": return .tuple(try decodeValues(object["values"]))
            case "record":
                guard let entries = object["entries"] as? [[String: Any]] else { break }
                var fields: [Value: Value] = [:]
                var ordered: [(key: Value, value: Value)] = []
                for entry in entries {
                    guard let key = entry["key"] as? [String: Any],
                          let value = entry["value"] as? [String: Any] else { break }
                    let decodedKey = try decodeValue(key)
                    let decodedValue = try decodeValue(value)
                    fields[decodedKey] = decodedValue
                    ordered.append((decodedKey, decodedValue))
                }
                guard ordered.count == entries.count else { break }
                return .record(RecordValue(fields: fields, entries: ordered))
            case "function":
                guard let id = object["id"] as? String else { break }
                return .function(try decodeFunction(id))
            case "module":
                guard let id = object["id"] as? String else { break }
                return .module(try decodeModule(id))
            case "shape":
                guard let fields = object["fields"] as? [[String: Any]],
                      let captured = try? decodeBindings(object["captured"]),
                      let parentScope = object["parentScope"] as? Int else { break }
                return .shape(ShapeValue(
                    fields: try fields.map {
                        try decodeShapeField(
                            $0, captured: captured, parentScope: parentScope
                        )
                    },
                    captured: captured, parentScope: parentScope
                ))
            case "fenceTemplate":
                guard let idText = object["id"] as? String,
                      let identity = UUID(uuidString: idText),
                      let name = object["name"] as? String,
                      let constructor = object["constructor"] as? [String: Any],
                      case .function(let function) = try decodeValue(constructor),
                      let encodedShape = object["shape"] as? [String: Any],
                      case .shape(let shape) = try decodeValue(encodedShape),
                      let body = object["body"] as? [String: Any],
                      let captured = try? decodeBindings(object["captured"]) else {
                    break
                }
                return .fenceTemplate(FenceTemplateValue(
                    identity: identity, name: name, constructor: function,
                    shape: shape, body: try decodeBody(body), captured: captured
                ))
            case "languageType":
                guard let type = object["value"] as? [String: Any] else { break }
                return .type(try decodeLanguageType(type))
            case "errorType":
                guard let id = object["id"] as? String else { break }
                return .errorType(try decodeErrorType(id))
            case "structType":
                guard let id = object["id"] as? String else { break }
                return .structType(try decodeStruct(id))
            case "structure":
                guard let id = object["definition"] as? String,
                      let fields = object["fields"] as? [String: Any],
                      case .record(let record) = try decodeValue(fields) else { break }
                return .structure(StructValue(
                    definition: try decodeStruct(id), fields: record
                ))
            case "error":
                guard let error = object["error"] as? [String: Any] else { break }
                return .error(try decodeError(error))
            default:
                break
            }
            throw SessionSnapshotError.invalidSnapshot("Session value is invalid")
        }

        private func definition(_ id: String, in definitions: [[String: Any]]) throws -> [String: Any] {
            guard let value = definitions.first(where: { $0["id"] as? String == id }) else {
                throw SessionSnapshotError.invalidSnapshot("Session reference \(id) is missing")
            }
            return value
        }

        private func decodeFunction(_ id: String) throws -> FunctionValue {
            if let decoded = decodedFunctions[id] { return decoded }
            guard decodingFunctions.insert(id).inserted else {
                throw SessionSnapshotError.referenceCycle("Session contains cyclic function captures")
            }
            defer { decodingFunctions.remove(id) }
            let object = try definition(id, in: functions)
            let function = try decodeFunctionObject(object)
            decodedFunctions[id] = function
            return function
        }

        private func decodeFunctionObject(_ object: [String: Any]) throws -> FunctionValue {
            guard let id = object["id"] as? String,
                  let identity = UUID(uuidString: id),
                  let exported = object["exported"] as? Bool,
                  let copiesInputs = object["copiesInputs"] as? Bool,
                  let optionsPrepared = object["optionsPrepared"] as? Bool,
                  let body = object["body"] as? [String: Any],
                  let parentScope = object["parentScope"] as? Int else {
                throw SessionSnapshotError.invalidSnapshot("Session function is invalid")
            }
            let captured = try decodeBindings(object["captured"])
            let overloadObjects = object["overloads"] as? [[String: Any]] ?? []
            return FunctionValue(
                identity: identity,
                name: object["name"] as? String,
                isFenceConstructor: object["isFenceConstructor"] as? Bool ?? false,
                exported: exported,
                inputs: try decodeFunctionInputs(object["inputs"]),
                copiesInputs: copiesInputs,
                outputs: try decodeFunctionOutputs(object["outputs"]),
                options: try decodeOptions(
                    object["options"], captured: captured, parentScope: parentScope
                ),
                optionsPrepared: optionsPrepared,
                callback: try decodeCallback(object["callback"]),
                dispatchGate: try decodeOptionalBody(object["dispatchGate"]),
                body: try decodeBody(body),
                captured: captured,
                parentScope: parentScope,
                overloads: try overloadObjects.map(decodeFunctionObject)
            )
        }

        private func decodeModule(_ id: String) throws -> ModuleValue {
            if let decoded = decodedModules[id] { return decoded }
            let object = try definition(id, in: modules)
            guard let identity = UUID(uuidString: id), let name = object["name"] as? String else {
                throw SessionSnapshotError.invalidSnapshot("Session module is invalid")
            }
            let module = ModuleValue(
                identity: identity, name: name, table: try decodeBindings(object["table"])
            )
            decodedModules[id] = module
            return module
        }

        private func decodeStruct(_ id: String) throws -> StructDefinition {
            if let decoded = decodedStructs[id] { return decoded }
            guard decodingStructs.insert(id).inserted else {
                throw SessionSnapshotError.referenceCycle("Session contains cyclic struct types")
            }
            defer { decodingStructs.remove(id) }
            let object = try definition(id, in: structs)
            guard let identity = UUID(uuidString: id),
                  let name = object["name"] as? String,
                  let fields = object["fields"] as? [[String: Any]],
                  let seed = object["seed"] as? [String: Any],
                  let parentScope = object["parentScope"] as? Int else {
                throw SessionSnapshotError.invalidSnapshot("Session struct is invalid")
            }
            var methods: [String: [StructMethod]] = [:]
            guard let methodGroups = object["methods"] as? [String: Any] else {
                throw SessionSnapshotError.invalidSnapshot("Session struct methods are invalid")
            }
            for (name, group) in methodGroups {
                guard let entries = group as? [[String: Any]] else {
                    throw SessionSnapshotError.invalidSnapshot("Session struct method is invalid")
                }
                methods[name] = try entries.map { entry in
                    guard let reference = entry["function"] as? [String: Any],
                          case .function(let function) = try decodeValue(reference) else {
                        throw SessionSnapshotError.invalidSnapshot(
                            "Session struct method function is invalid"
                        )
                    }
                    return StructMethod(
                        function: function,
                        options: try decodeOptions(
                            entry["options"],
                            captured: function.captured,
                            parentScope: function.parentScope
                        )
                    )
                }
            }
            let definition = StructDefinition(
                identity: identity, name: name, fields: try fields.map {
                    try decodeStructField(
                        $0,
                        captured: try decodeBindings(object["captured"]),
                        parentScope: parentScope
                    )
                },
                seed: try decodeBody(seed), methods: methods,
                captured: try decodeBindings(object["captured"]), parentScope: parentScope
            )
            decodedStructs[id] = definition
            return definition
        }

        private func decodeErrorType(_ id: String) throws -> ErrorDefinition {
            if let decoded = decodedErrorTypes[id] { return decoded }
            let object = try definition(id, in: errorTypes)
            guard let identity = UUID(uuidString: id),
                  let name = object["name"] as? String,
                  let context = object["context"] as? [String: Any],
                  case .shape(let shape) = try decodeValue(context) else {
                throw SessionSnapshotError.invalidSnapshot("Session error type is invalid")
            }
            let definition = ErrorDefinition(identity: identity, name: name, context: shape)
            decodedErrorTypes[id] = definition
            return definition
        }

        private func decodeFunctionInputs(_ object: Any?) throws -> FunctionValue.FunctionInputs {
            guard let object = object as? [String: Any],
                  let kind = object["kind"] as? String else {
                throw SessionSnapshotError.invalidSnapshot("Session function inputs are invalid")
            }
            switch kind {
            case "shared": return .shared
            case "fixed":
                guard let count = object["count"] as? Int else { break }
                return .fixed(count)
            case "bounded": return .bounded
            default: break
            }
            throw SessionSnapshotError.invalidSnapshot("Session function inputs are invalid")
        }

        private func decodeFunctionOutputs(_ object: Any?) throws -> FunctionValue.FunctionOutputs {
            guard let object = object as? [String: Any],
                  let kind = object["kind"] as? String else {
                throw SessionSnapshotError.invalidSnapshot("Session function outputs are invalid")
            }
            switch kind {
            case "shared": return .shared
            case "fixed":
                guard let count = object["count"] as? Int else { break }
                return .fixed(count)
            case "collection": return .collection
            default: break
            }
            throw SessionSnapshotError.invalidSnapshot("Session function outputs are invalid")
        }

        private func decodeCallback(_ object: Any?) throws
            -> FunctionValue.CallbackContract? {
            guard !(object is NSNull) else { return nil }
            guard let object = object as? [String: Any],
                  let name = object["name"] as? String else {
                throw SessionSnapshotError.invalidSnapshot("Session callback is invalid")
            }
            return FunctionValue.CallbackContract(
                name: name,
                inputs: try decodeFunctionInputs(object["inputs"]),
                outputs: try decodeFunctionOutputs(object["outputs"])
            )
        }

        private func decodeOptions(
            _ object: Any?,
            captured fallbackCaptured: [String: Value] = [:],
            parentScope fallbackParentScope: Int = 0
        ) throws -> [StructOption]? {
            guard !(object is NSNull) else { return nil }
            guard let options = object as? [[String: Any]] else {
                throw SessionSnapshotError.invalidSnapshot("Session options are invalid")
            }
            return try options.map {
                try decodeOption(
                    $0, captured: fallbackCaptured, parentScope: fallbackParentScope
                )
            }
        }

        private func decodeOption(
            _ object: [String: Any],
            captured fallbackCaptured: [String: Value] = [:],
            parentScope fallbackParentScope: Int = 0
        ) throws -> StructOption {
            guard let name = object["name"] as? String,
                  let typeName = object["typeName"] as? String,
                  let optional = object["optional"] as? Bool else {
                throw SessionSnapshotError.invalidSnapshot("Session option is invalid")
            }
            return StructOption(
                name: name, typeName: typeName,
                type: try decodeOptionalLanguageType(object["type"]),
                optional: optional,
                defaultValue: try decodeOptionalBody(object["defaultValue"]),
                literalDefault: try decodeOptionalValue(object["literalDefault"]),
                converter: try decodeOptionalBody(object["converter"]),
                recovery: try decodeOptionalBody(object["recovery"]),
                captured: (try? decodeBindings(object["captured"])) ?? fallbackCaptured,
                parentScope: object["parentScope"] as? Int ?? fallbackParentScope
            )
        }

        private func decodeShapeField(
            _ object: [String: Any],
            captured fallbackCaptured: [String: Value] = [:],
            parentScope fallbackParentScope: Int = 0
        ) throws -> ShapeField {
            guard let name = object["name"] as? String,
                  let type = object["type"] as? [String: Any],
                  let optional = object["optional"] as? Bool else {
                throw SessionSnapshotError.invalidSnapshot("Session shape field is invalid")
            }
            let captured = (try? decodeBindings(object["captured"])) ?? fallbackCaptured
            let parentScope = object["parentScope"] as? Int ?? fallbackParentScope
            return ShapeField(
                name: name, type: try decodeLanguageType(type), optional: optional,
                defaultValue: try decodeOptionalBody(object["defaultValue"]),
                literalDefault: try decodeOptionalValue(object["literalDefault"]),
                converter: try decodeOptionalBody(object["converter"]),
                recovery: try decodeOptionalBody(object["recovery"]),
                captured: captured, parentScope: parentScope
            )
        }

        private func decodeStructField(
            _ object: [String: Any],
            captured fallbackCaptured: [String: Value] = [:],
            parentScope fallbackParentScope: Int = 0
        ) throws -> StructField {
            guard let name = object["name"] as? String,
                  let type = object["type"] as? [String: Any],
                  let optional = object["optional"] as? Bool else {
                throw SessionSnapshotError.invalidSnapshot("Session struct field is invalid")
            }
            return StructField(
                name: name, type: try decodeLanguageType(type), optional: optional,
                defaultValue: try decodeOptionalBody(object["defaultValue"]),
                literalDefault: try decodeOptionalValue(object["literalDefault"]),
                converter: try decodeOptionalBody(object["converter"]),
                recovery: try decodeOptionalBody(object["recovery"]),
                captured: (try? decodeBindings(object["captured"])) ?? fallbackCaptured,
                parentScope: object["parentScope"] as? Int ?? fallbackParentScope
            )
        }

        private func decodeLanguageType(_ object: [String: Any]) throws -> LanguageType {
            guard let name = object["name"] as? String else {
                throw SessionSnapshotError.invalidSnapshot("Session language type is invalid")
            }
            switch name {
            case "any": return .any
            case "string": return .string
            case "integer": return .integer
            case "boolean": return .boolean
            case "resource": return .resource
            case "readable": return .capability(.readable)
            case "http": return .capability(.http)
            case "structure":
                guard let id = object["id"] as? String else { break }
                return .structure(try decodeStruct(id))
            case "enumeration":
                guard let definition = object["definition"] as? [String: Any] else { break }
                return .enumeration(try decodeEnumDefinition(definition))
            default: break
            }
            throw SessionSnapshotError.invalidSnapshot("Session language type is invalid")
        }

        private func decodeEnumDefinition(_ object: [String: Any]) throws -> EnumDefinition {
            guard let idText = object["id"] as? String,
                  let identity = UUID(uuidString: idText),
                  let name = object["name"] as? String,
                  let cases = object["cases"] as? [String] else {
                throw SessionSnapshotError.invalidSnapshot("Session enum definition is invalid")
            }
            let builtin: BuiltinEnum?
            switch object["builtin"] {
            case is NSNull, nil:
                builtin = nil
            case let raw as String:
                switch raw {
                case "boolean": builtin = .boolean
                case "null": builtin = .null
                case "taskState": builtin = .taskState
                default:
                    throw SessionSnapshotError.invalidSnapshot(
                        "Session builtin enum kind is invalid"
                    )
                }
            default:
                throw SessionSnapshotError.invalidSnapshot(
                    "Session builtin enum kind is invalid"
                )
            }
            return EnumDefinition(
                identity: identity, name: name, cases: cases,
                rawValues: object["rawValues"] as? [String: String],
                builtin: builtin
            )
        }

        private func decodeOptionalLanguageType(_ object: Any?) throws -> LanguageType? {
            guard !(object is NSNull) else { return nil }
            guard let object = object as? [String: Any] else {
                throw SessionSnapshotError.invalidSnapshot("Session optional type is invalid")
            }
            return try decodeLanguageType(object)
        }

        private func decodeOptionalValue(_ object: Any?) throws -> Value? {
            guard !(object is NSNull) else { return nil }
            guard let object = object as? [String: Any] else {
                throw SessionSnapshotError.invalidSnapshot("Session optional value is invalid")
            }
            return try decodeValue(object)
        }

        private func decodeOptionalBody(_ object: Any?) throws -> FunctionBody? {
            guard !(object is NSNull) else { return nil }
            guard let object = object as? [String: Any] else {
                throw SessionSnapshotError.invalidSnapshot("Session optional body is invalid")
            }
            return try decodeBody(object)
        }

        private func decodeBody(_ object: [String: Any]) throws -> FunctionBody {
            guard let source = object["source"] as? String,
                  let locations = object["locations"] as? [[String: Any]] else {
                throw SessionSnapshotError.invalidSnapshot("Session function body is invalid")
            }
            let decodedLocations = try locations.map { location -> SourceLocation in
                guard let line = location["line"] as? Int,
                      let column = location["column"] as? Int else {
                    throw SessionSnapshotError.invalidSnapshot(
                        "Session source location is invalid"
                    )
                }
                return SourceLocation(line: line, column: column)
            }
            return FunctionBody(
                characters: Array(source), locations: decodedLocations,
                base: (object["base"] as? String).map { URL(fileURLWithPath: $0) },
                sourceURL: (object["sourceURL"] as? String).map {
                    URL(fileURLWithPath: $0)
                }
            )
        }

        private func decodeError(_ object: [String: Any]) throws -> LanguageError {
            guard let codeName = object["code"] as? String,
                  let code = ErrorCode(rawValue: codeName),
                  let line = object["line"] as? Int,
                  let column = object["column"] as? Int,
                  let message = object["message"] as? String,
                  let recoverable = object["recoverable"] as? Bool else {
                throw SessionSnapshotError.invalidSnapshot("Session error is invalid")
            }
            let context: RecordValue
            if let encoded = object["context"] as? [String: Any],
               case .record(let record) = try decodeValue(encoded) {
                context = record
            } else {
                context = RecordValue([:])
            }
            return LanguageError(
                code: code, line: line, column: column, message: message,
                sourceURL: (object["sourceURL"] as? String).map {
                    URL(fileURLWithPath: $0)
                },
                customIdentifier: object["customIdentifier"] as? String,
                context: context, recoverable: recoverable
            )
        }
    }
}
