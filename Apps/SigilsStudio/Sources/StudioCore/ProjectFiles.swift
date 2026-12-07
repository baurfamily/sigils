import Foundation

public struct ProjectEntry: Identifiable, Equatable {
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

    public var errorDescription: String? {
        switch self {
        case .notText(let url): "\(url.lastPathComponent) is not a UTF-8 text file."
        case .changed(let url): "\(url.lastPathComponent) changed outside Studio."
        case .missing(let url): "\(url.lastPathComponent) no longer exists."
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
}
