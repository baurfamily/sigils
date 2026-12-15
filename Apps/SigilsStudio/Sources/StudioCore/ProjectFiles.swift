import Foundation

public struct ProjectEntry: Identifiable, Hashable {
    public let url: URL
    public let children: [ProjectEntry]?
    public var id: URL { url }

    public init(url: URL, children: [ProjectEntry]?) {
        self.url = url
        self.children = children
    }
}

public enum ProjectFileError: LocalizedError {
    case notText(URL)
    case changed(URL)
    case missing(URL)
    case alreadyExists(URL)
    case invalidName(String)
    case invalidMove(URL, URL)

    public var errorDescription: String? {
        switch self {
        case .notText(let url): "\(url.lastPathComponent) is not a UTF-8 text file."
        case .changed(let url): "\(url.lastPathComponent) changed outside Studio."
        case .missing(let url): "\(url.lastPathComponent) no longer exists."
        case .alreadyExists(let url): "\(url.lastPathComponent) already exists."
        case .invalidName(let name): "\(name) is not a valid file name."
        case .invalidMove(let source, let destination):
            "Cannot move \(source.lastPathComponent) to \(destination.lastPathComponent)."
        }
    }
}

public enum ProjectFiles {
    private static let excludedDirectories: Set<String> = ["build", "DerivedData", "node_modules"]
    private static let byteOrderMark = Data([0xef, 0xbb, 0xbf])

    public static func entries(in directory: URL) throws -> [ProjectEntry] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        )
        return try urls.compactMap { url -> ProjectEntry? in
            let values = try url.resourceValues(forKeys: keys)
            guard values.isSymbolicLink != true else { return nil }
            if values.isDirectory == true {
                guard !excludedDirectories.contains(url.lastPathComponent) else { return nil }
                return ProjectEntry(url: url, children: try entries(in: url))
            }
            guard values.isRegularFile == true else { return nil }
            return ProjectEntry(url: url, children: nil)
        }.sorted {
            if ($0.children != nil) != ($1.children != nil) { return $0.children != nil }
            return $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending
        }
    }

    public static func decode(_ data: Data, from url: URL) throws -> (text: String, hasBOM: Bool) {
        let hasBOM = data.starts(with: byteOrderMark)
        let content = hasBOM ? data.dropFirst(byteOrderMark.count) : data[...]
        guard !content.contains(0), let text = String(data: content, encoding: .utf8) else {
            throw ProjectFileError.notText(url)
        }
        return (text, hasBOM)
    }

    public static func encode(_ text: String, hasBOM: Bool) -> Data {
        var data = hasBOM ? byteOrderMark : Data()
        data.append(contentsOf: text.utf8)
        return data
    }

    public static func save(_ data: Data, to url: URL, expected: Data?) throws {
        var coordinationError: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
            result = Result {
                let current: Data?
                if FileManager.default.fileExists(atPath: coordinatedURL.path) {
                    current = try Data(contentsOf: coordinatedURL)
                } else {
                    current = nil
                }
                guard current == expected else {
                    if current == nil { throw ProjectFileError.missing(url) }
                    throw ProjectFileError.changed(url)
                }
                try data.write(to: coordinatedURL, options: .atomic)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else {
            throw CocoaError(.fileWriteUnknown)
        }
        try result.get()
    }

    public static func uniqueURL(
        in directory: URL,
        name: String,
        pathExtension: String? = nil
    ) throws -> URL {
        let contents = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        )
        let existing = Set(contents.map { $0.lastPathComponent.lowercased() })
        var index = 1
        while true {
            let suffix = index == 1 ? "" : " \(index)"
            let fileName = pathExtension.map { "\(name)\(suffix).\($0)" }
                ?? "\(name)\(suffix)"
            if !existing.contains(fileName.lowercased()) {
                return directory.appendingPathComponent(fileName)
            }
            index += 1
        }
    }

    public static func createFile(at url: URL, contents: Data = Data()) throws {
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw ProjectFileError.alreadyExists(url)
        }
        try contents.write(to: url, options: .withoutOverwriting)
    }

    public static func createDirectory(at url: URL) throws {
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw ProjectFileError.alreadyExists(url)
        }
        try FileManager.default.createDirectory(
            at: url, withIntermediateDirectories: false
        )
    }

    public static func rename(_ url: URL, to name: String) throws -> URL {
        let standardized = url.standardizedFileURL
        let destination = standardized.deletingLastPathComponent()
            .appendingPathComponent(try validatedName(name))
            .standardizedFileURL
        if destination == standardized { return standardized }
        if destination.path.lowercased() != standardized.path.lowercased(),
           try containsCaseInsensitive(destination.lastPathComponent, in: destination.deletingLastPathComponent()) {
            throw ProjectFileError.alreadyExists(destination)
        }
        if destination.path.lowercased() == standardized.path.lowercased() {
            let temporary = standardized.deletingLastPathComponent()
                .appendingPathComponent(".\(UUID().uuidString).studio-rename")
            try FileManager.default.moveItem(at: standardized, to: temporary)
            do {
                try FileManager.default.moveItem(at: temporary, to: destination)
            } catch {
                try? FileManager.default.moveItem(at: temporary, to: standardized)
                throw error
            }
            return destination
        }
        try FileManager.default.moveItem(at: standardized, to: destination)
        return destination
    }

    public static func move(_ url: URL, to directory: URL) throws -> URL {
        let source = url.standardizedFileURL
        let destinationDirectory = directory.standardizedFileURL
        let destination = destinationDirectory.appendingPathComponent(source.lastPathComponent)
            .standardizedFileURL
        guard destination != source,
              destinationDirectory != source,
              !isDescendant(destinationDirectory, of: source),
              try !containsCaseInsensitive(
                destination.lastPathComponent, in: destinationDirectory
              ) else {
            throw ProjectFileError.invalidMove(source, destinationDirectory)
        }
        try FileManager.default.moveItem(at: source, to: destination)
        return destination
    }

    public static func duplicate(_ url: URL) throws -> URL {
        let source = url.standardizedFileURL
        let lowercaseName = source.lastPathComponent.lowercased()
        let pathExtension = lowercaseName.hasSuffix(".spec.yaml")
            ? "spec.yaml"
            : lowercaseName.hasSuffix(".spec.yml") ? "spec.yml" : source.pathExtension
        let baseName = pathExtension.isEmpty
            ? source.lastPathComponent
            : String(source.lastPathComponent.dropLast(pathExtension.count + 1))
        var index = 1
        while true {
            let suffix = index == 1 ? " copy" : " copy \(index)"
            let name = "\(baseName)\(suffix)"
                + (pathExtension.isEmpty ? "" : ".\(pathExtension)")
            let destination = source.deletingLastPathComponent().appendingPathComponent(name)
            if try !containsCaseInsensitive(
                destination.lastPathComponent, in: destination.deletingLastPathComponent()
            ) {
                try FileManager.default.copyItem(at: source, to: destination)
                return destination
            }
            index += 1
        }
    }

    @discardableResult
    public static func trash(_ url: URL) throws -> URL {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ProjectFileError.missing(url)
        }
        var resultingURL: NSURL?
        try FileManager.default.trashItem(
            at: url.standardizedFileURL, resultingItemURL: &resultingURL
        )
        return resultingURL as URL? ?? url
    }

    public static func isDescendant(_ possibleDescendant: URL, of ancestor: URL) -> Bool {
        let descendantPath = possibleDescendant.standardizedFileURL.pathComponents
        let ancestorPath = ancestor.standardizedFileURL.pathComponents
        return descendantPath.count > ancestorPath.count
            && Array(descendantPath.prefix(ancestorPath.count)) == ancestorPath
    }

    public static func validatedName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != ".",
              trimmed != "..",
              !trimmed.contains("/"),
              !trimmed.contains(":") else {
            throw ProjectFileError.invalidName(name)
        }
        return trimmed
    }

    private static func containsCaseInsensitive(
        _ name: String, in directory: URL
    ) throws -> Bool {
        try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        ).contains { $0.lastPathComponent.lowercased() == name.lowercased() }
    }
}
