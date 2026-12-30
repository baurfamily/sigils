import Foundation
import Sigils

public enum StudioModuleOrigin: String, Hashable, Sendable {
    case system
    case project
}

public struct StudioModuleExport: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let kind: StudioCompletionKind
    public let detail: String
    public let url: URL?
    public let line: Int?
    public let column: Int?

    public init(
        id: String, name: String, kind: StudioCompletionKind, detail: String,
        url: URL? = nil, line: Int? = nil, column: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.detail = detail
        self.url = url
        self.line = line
        self.column = column
    }
}

public struct StudioModule: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let importName: String
    public let origin: StudioModuleOrigin
    public let url: URL?
    public let exports: [StudioModuleExport]
    public let children: [StudioModule]

    public init(
        name: String, importName: String, origin: StudioModuleOrigin,
        url: URL?, exports: [StudioModuleExport], children: [StudioModule] = []
    ) {
        id = "\(origin.rawValue):\(importName)"
        self.name = name
        self.importName = importName
        self.origin = origin
        self.url = url
        self.exports = exports.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        self.children = children.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}

public struct ProjectModuleIndexResult: Sendable {
    public let modules: [StudioModule]
    public let errors: [String]
}

public enum ProjectModuleIndex {
    private static let ignoredDirectories: Set<String> = [
        ".git", ".build", "build", "DerivedData", "node_modules",
    ]

    public static func build(at importRoot: URL) -> ProjectModuleIndexResult {
        var modules: [StudioModule] = []
        var errors: [String] = []
        modules.append(contentsOf: projectModules(at: importRoot, errors: &errors))
        modules.append(contentsOf: systemModules(at: importRoot, errors: &errors))
        modules.sort {
            if $0.origin != $1.origin { return $0.origin == .system }
            return $0.importName.localizedStandardCompare($1.importName) == .orderedAscending
        }
        return ProjectModuleIndexResult(modules: modules, errors: errors)
    }

    public static func imports(in source: String) -> Set<String> {
        let characters = Array(source)
        var imports: Set<String> = []
        var cursor = 0
        var inString = false
        var escaped = false
        var inLineComment = false
        var inBlockComment = false

        while cursor < characters.count {
            let character = characters[cursor]
            if inLineComment {
                if character.isNewline { inLineComment = false }
                cursor += 1
                continue
            }
            if inBlockComment {
                if character == "*", cursor + 1 < characters.count,
                   characters[cursor + 1] == "/" {
                    inBlockComment = false
                    cursor += 2
                } else {
                    cursor += 1
                }
                continue
            }
            if inString {
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
                cursor += 1
                continue
            }
            if character == "\"" {
                inString = true
                cursor += 1
                continue
            }
            if character == "/", cursor + 1 < characters.count {
                if characters[cursor + 1] == "/" {
                    inLineComment = true
                    cursor += 2
                    continue
                }
                if characters[cursor + 1] == "*" {
                    inBlockComment = true
                    cursor += 2
                    continue
                }
            }
            guard character == "&",
                  cursor + 1 < characters.count,
                  characters[cursor + 1] != "&",
                  cursor == 0 || characters[cursor - 1].isWhitespace
                    || "([{;|".contains(characters[cursor - 1]) else {
                cursor += 1
                continue
            }

            cursor += 1
            var prefix = ""
            if cursor < characters.count, characters[cursor] == ":" {
                prefix = "&:"
                cursor += 1
            } else {
                prefix = "&"
            }
            guard cursor < characters.count,
                  characters[cursor].isSigilsIdentifierStart else {
                cursor += 1
                continue
            }
            var path = consumeIdentifier(characters, at: &cursor)
            while cursor < characters.count, characters[cursor] == "/" {
                cursor += 1
                guard cursor < characters.count,
                      characters[cursor].isSigilsIdentifierStart else { break }
                path += "/" + consumeIdentifier(characters, at: &cursor)
            }
            imports.insert(prefix + path)
        }
        return imports
    }

    private static func projectModules(at root: URL, errors: inout [String]) -> [StudioModule] {
        var modules: [StudioModule] = []
        discoverProjectModules(in: root, prefix: "", modules: &modules, errors: &errors)
        return modules
    }

    private static func discoverProjectModules(
        in directory: URL,
        prefix: String,
        modules: inout [StudioModule],
        errors: inout [String]
    ) {
        let entries: [URL]
        do {
            entries = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            errors.append("\(directory.lastPathComponent): \(error.localizedDescription)")
            return
        }

        for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let isDirectory = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            let childName = entry.deletingPathExtension().lastPathComponent
            let name = prefix.isEmpty ? childName : "\(prefix)/\(childName)"
            if isDirectory {
                guard !ignoredDirectories.contains(entry.lastPathComponent) else { continue }
                let siblingFile = directory
                    .appendingPathComponent(entry.lastPathComponent)
                    .appendingPathExtension("rune")
                if !FileManager.default.fileExists(atPath: siblingFile.path),
                   let module = module(at: entry, name: name, origin: .project) {
                    modules.append(module)
                }
                discoverProjectModules(
                    in: entry, prefix: name, modules: &modules, errors: &errors
                )
            } else if entry.pathExtension.lowercased() == "rune",
                      let module = module(at: entry, name: name, origin: .project) {
                modules.append(module)
            }
        }
    }

    private static func systemModules(
        at importRoot: URL, errors: inout [String]
    ) -> [StudioModule] {
        var modules = [
            StudioModule(
                name: "numbers",
                importName: "&:numbers",
                origin: .system,
                url: nil,
                exports: [
                    nativeExport("parse", detail: "… → 1"),
                    nativeExport("tryParse", detail: "… → 1"),
                    nativeExport("randomInt", detail: "min, max → 1"),
                ]
            ),
            StudioModule(
                name: "regex",
                importName: "&:regex",
                origin: .system,
                url: nil,
                exports: [
                    nativeExport("compile", detail: "1 input → 1"),
                    nativeExport("isMatch", detail: "2 inputs → 1"),
                    nativeExport("firstMatch", detail: "2 inputs → 1"),
                    nativeExport("matches", detail: "2 inputs → 1"),
                    nativeExport("split", detail: "2 inputs → 1"),
                    nativeExport("replace", detail: "3 inputs → 1"),
                    nativeExport("replaceAll", detail: "3 inputs → 1"),
                ]
            ),
        ]
        var roots: [URL] = []
        if let override = ProcessInfo.processInfo.environment["SIGILS_GRIMOIRE"] {
            roots.append(URL(fileURLWithPath: override))
        }
        roots.append(importRoot.appendingPathComponent("Grimoire"))
        if let bundled = StandardLibrary.grimoireURL { roots.append(bundled) }

        var seenRoots: Set<String> = []
        var seenNames = Set(modules.map(\.name))
        for root in roots {
            let canonical = root.resolvingSymlinksInPath().standardizedFileURL.path
            guard seenRoots.insert(canonical).inserted,
                  FileManager.default.fileExists(atPath: root.path) else { continue }
            let entries: [URL]
            do {
                entries = try FileManager.default.contentsOfDirectory(
                    at: root, includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                )
            } catch {
                errors.append("\(root.lastPathComponent): \(error.localizedDescription)")
                continue
            }
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let name = entry.deletingPathExtension().lastPathComponent
                guard seenNames.insert(name).inserted,
                      let catalogModule = module(at: entry, name: name, origin: .system) else {
                    continue
                }
                modules.append(catalogModule)
            }
        }
        return modules
    }

    private static func module(
        at location: URL, name: String, origin: StudioModuleOrigin,
        importName qualifiedImport: String? = nil
    ) -> StudioModule? {
        let importName = qualifiedImport
            ?? (origin == .system ? "&:\(name)" : "&\(name)")
        let file = location.pathExtension.lowercased() == "rune"
            ? location
            : location.appendingPathExtension("rune")
        let isDirectory = (try? location.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        if FileManager.default.fileExists(atPath: file.path) {
            guard let data = FileManager.default.contents(atPath: file.path),
                  let source = String(data: data, encoding: .utf8) else { return nil }
            let exports = ProjectSymbolIndex.scan(source, url: file)
                .filter { $0.isExported && $0.isTopLevel }
                .map { symbol in
                    StudioModuleExport(
                        id: "\(importName):\(symbol.id)",
                        name: symbol.name,
                        kind: symbol.kind,
                        detail: moduleExportDetail(for: symbol),
                        url: symbol.url,
                        line: symbol.line,
                        column: symbol.column
                    )
                }
            return StudioModule(
                name: name, importName: importName, origin: origin,
                url: file, exports: exports
            )
        }
        guard isDirectory,
              let entries = try? FileManager.default.contentsOfDirectory(
                at: location, includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
              ) else { return nil }
        let children = entries.compactMap { entry -> StudioModule? in
            let entryIsDirectory =
                (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            guard entry.pathExtension.lowercased() == "rune" || entryIsDirectory else {
                return nil
            }
            let childName = entry.deletingPathExtension().lastPathComponent
            let root = importName.hasPrefix("&:")
                ? String(importName.dropFirst(2))
                : String(importName.dropFirst())
            return module(
                at: entry, name: childName, origin: origin,
                importName: "\(root):\(childName)"
            )
        }
        let exports = children.map { child in
            StudioModuleExport(
                id: "\(importName):\(child.name)",
                name: child.name,
                kind: .module,
                detail: child.importName,
                url: child.url
            )
        }
        guard !exports.isEmpty else { return nil }
        return StudioModule(
            name: name, importName: importName, origin: origin,
            url: location, exports: exports, children: children
        )
    }

    private static func nativeExport(_ name: String, detail: String) -> StudioModuleExport {
        StudioModuleExport(
            id: "native:\(name):\(detail)",
            name: name,
            kind: .function,
            detail: detail
        )
    }

    private static func moduleExportDetail(for symbol: StudioSymbol) -> String {
        var detail = "Line \(symbol.line), column \(symbol.column)"
        if !symbol.thrownErrors.isEmpty {
            detail += " · Raises \(symbol.thrownErrors.joined(separator: ", "))"
        }
        return detail
    }

    private static func consumeIdentifier(_ characters: [Character], at cursor: inout Int) -> String {
        let start = cursor
        cursor += 1
        while cursor < characters.count, characters[cursor].isSigilsIdentifierPart {
            cursor += 1
        }
        return String(characters[start..<cursor])
    }
}
