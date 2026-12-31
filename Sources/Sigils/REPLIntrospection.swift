import Foundation

public struct REPLModuleListing: Hashable, Sendable {
    public let name: String
    public let origin: String
    public let location: String
}

public struct REPLModuleExport: Hashable, Sendable {
    public let name: String
    public let kind: String
    public let summary: String
}

public struct REPLModuleInfo: Hashable, Sendable {
    public let name: String
    public let origin: String
    public let location: String
    public let exports: [REPLModuleExport]
}

public extension Interpreter {
    func availableModules() -> [REPLModuleListing] {
        var listings = [
            "bytes", "http", "json", "net", "numbers", "process", "regex", "time",
        ].map {
            REPLModuleListing(name: $0, origin: "system", location: "native")
        }
        var seen = Set(listings.map(\.name))
        for root in systemModuleRoots() {
            for name in moduleNames(in: root) where seen.insert(name).inserted {
                listings.append(REPLModuleListing(
                    name: name, origin: "system", location: moduleLocation(name, root: root)
                ))
            }
        }
        let localRoot = importRoot ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        for name in moduleNames(in: localRoot) {
            listings.append(REPLModuleListing(
                name: name, origin: "local",
                location: moduleLocation(name, root: localRoot)
            ))
        }
        return listings.sorted {
            if $0.name != $1.name { return $0.name < $1.name }
            return $0.origin < $1.origin
        }
    }

    func moduleInfo(named name: String) -> REPLModuleInfo? {
        let segments = name.split(separator: ":").map(String.init)
        guard let rootName = segments.first,
              var module = variables[rootName].flatMap(moduleValue) else { return nil }
        for segment in segments.dropFirst() {
            guard let child = module.table[segment].flatMap(moduleValue) else { return nil }
            module = child
        }
        let listing = availableModules().first {
            $0.name == rootName
        }
        return REPLModuleInfo(
            name: name,
            origin: listing?.origin ?? "loaded",
            location: listing?.location ?? "(runtime)",
            exports: module.table.keys.sorted().compactMap { exportName in
                guard let value = module.table[exportName] else { return nil }
                return REPLModuleExport(
                    name: exportName, kind: introspectionKind(value), summary: value.description
                )
            }
        )
    }

    func sourceDescription(named reference: String) -> String? {
        let values = resolveIntrospectionReference(reference)
        guard !values.isEmpty else { return nil }
        return values.map { describeSource($0, reference: reference) }.joined(separator: "\n\n")
    }

    private func systemModuleRoots() -> [URL] {
        var roots: [URL] = []
        if let override = ProcessInfo.processInfo.environment["SIGILS_GRIMOIRE"] {
            roots.append(URL(fileURLWithPath: override))
        }
        let base = importRoot ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        roots.append(base.appendingPathComponent("Grimoire"))
        if let bundled = StandardLibrary.grimoireURL { roots.append(bundled) }
        return roots
    }

    private func moduleNames(in root: URL) -> [String] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ) else { return [] }
        return entries.compactMap { entry in
            let isDirectory = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            if isDirectory {
                let children = try? FileManager.default.contentsOfDirectory(atPath: entry.path)
                return children?.contains(where: { $0.hasSuffix(".rune") }) == true
                    ? entry.lastPathComponent : nil
            }
            return entry.pathExtension == "rune" ? entry.deletingPathExtension().lastPathComponent : nil
        }.sorted()
    }

    private func moduleLocation(_ name: String, root: URL) -> String {
        let base = root.appendingPathComponent(name)
        let file = base.appendingPathExtension("rune")
        return FileManager.default.fileExists(atPath: file.path) ? file.path : base.path
    }

    private func moduleValue(_ value: Value) -> ModuleValue? {
        if case .module(let module) = value { return module }
        return nil
    }

    private func introspectionKind(_ value: Value) -> String {
        switch value {
        case .function(let function): function.isFenceConstructor ? "fence" : "function"
        case .module: "module"
        case .structType: "struct"
        case .shape: "shape"
        case .errorType: "error"
        default: "value"
        }
    }

    private func resolveIntrospectionReference(_ reference: String) -> [Value] {
        let segments = reference.split(separator: ":").map(String.init)
        guard let first = segments.first else { return [] }
        let initial = variables[first].map { [$0] } ?? variables.values
            .compactMap(moduleValue)
            .compactMap { $0.table[first] }
        guard initial.count == 1, var current = initial.first else { return [] }
        for (index, segment) in segments.dropFirst().enumerated() {
            switch current {
            case .module(let module):
                guard let child = module.table[segment] else { return [] }
                current = child
            case .structType(let definition):
                guard let methods = definition.methods[segment], !methods.isEmpty else { return [] }
                if index == segments.count - 2 {
                    return methods.map { .function($0.function) }
                }
                guard methods.count == 1 else { return [] }
                current = .function(methods[0].function)
            default:
                return []
            }
        }
        return [current]
    }

    private func describeSource(_ value: Value, reference: String) -> String {
        switch value {
        case .function(let function):
            if !function.overloads.isEmpty {
                return function.dispatchCandidates.map(functionSource).joined(separator: "\n\n")
            }
            return functionSource(function)
        case .structType(let definition):
            var lines = [
                "{#:\(definition.name)<#("
                    + definition.fields.map { field in
                        let prefix = field.optional ? "~" : ""
                        return "\(prefix)\(field.name):\(field.type.description)"
                    }.joined(separator: ", ")
                    + ")"
            ]
            if !String(definition.seed.characters).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines[0] += "\n  \(String(definition.seed.characters).trimmingCharacters(in: .whitespacesAndNewlines))"
            }
            for methods in definition.methods.keys.sorted() {
                for method in definition.methods[methods] ?? [] {
                    lines.append("  " + functionSource(method.function))
                }
            }
            lines.append("}")
            return lines.joined(separator: "\n")
        case .structure(let structure):
            return describeSource(.structType(structure.definition), reference: reference)
        case .type(.enumeration(let definition)):
            return "{.:\(definition.name)<(" + definition.cases.map { caseName in
                let raw = definition.rawValues?[caseName].map { ": \(String(reflecting: $0))" } ?? ""
                return ".\(caseName)\(raw)"
            }
                .joined(separator: ", ") + ")}"
        case .shape(let shape):
            let fields = shape.fields.map { field in
                let optional = field.optional ? "~" : ""
                let type = field.type.description.isEmpty ? "any" : field.type.description
                return "\(optional)\(field.name): \(type)"
            }
            return "#<(\(fields.joined(separator: ", ")))"
        case .module(let module):
            return "Module \(module.name)\n" + module.table.keys.sorted().map {
                "  \($0)  \(module.table[$0].map(introspectionKind) ?? "value")"
            }.joined(separator: "\n")
        default:
            return "\(reference) = \(value.description)"
        }
    }

    private func functionSource(_ function: FunctionValue) -> String {
        guard !function.source.isEmpty else {
            return "// native or source-less function\n{\(function.displayName ?? "anonymous")\(function.signature)}"
        }
        let name = function.name.map { $0.isEmpty ? "" : ":\($0)" } ?? ""
        let input = switch function.inputs {
        case .shared: ""
        case .fixed(let count): "<\(count)"
        case .bounded: "<|"
        }
        let output = switch function.outputs {
        case .shared: ""
        case .fixed(let count): ">\(count)"
        case .collection: ">|"
        }
        let gate = function.dispatchGate.map {
            "#/ " + String($0.characters).trimmingCharacters(
                in: .whitespacesAndNewlines
            ) + " /\n"
        } ?? ""
        let body = function.source
        if let marker = function.body.sourceURL {
            return "// \(marker.path)\n{\(name)\(input)\n\(gate)\(body) }\(output)"
        }
        return "{\(name)\(input)\n\(gate)\(body) }\(output)"
    }
}
