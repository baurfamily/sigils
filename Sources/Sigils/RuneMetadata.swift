import Foundation
import Yams

public struct RuneMetadata: Equatable, Sendable {
    public let author: String?
    public let description: String?
    public let usage: [String]

    public init(author: String? = nil, description: String? = nil, usage: [String] = []) {
        self.author = author
        self.description = description
        self.usage = usage
    }
}

public struct RuneDescription: Equatable, Sendable {
    public let url: URL
    public let metadata: RuneMetadata
    public let hasFrontmatter: Bool
}

public struct RuneMetadataError: Error, CustomStringConvertible, Equatable {
    public let description: String
}

public enum RuneCatalog {
    public static func metadata(in source: String) throws -> (RuneMetadata, Bool) {
        guard let range = try yamlFrontmatter(in: source) else {
            return (RuneMetadata(), false)
        }
        let header = String(source[range])
        do {
            guard let node = try Yams.compose(yaml: header) else {
                throw RuneMetadataError(description: "Rune frontmatter must be a YAML mapping")
            }
            guard let mapping = node.mapping else {
                throw RuneMetadataError(description: "Rune frontmatter must be a YAML mapping")
            }
            let allowed: Set<String> = ["author", "description", "usage"]
            var author: String?
            var description: String?
            var usage: [String] = []
            for pair in mapping {
                guard pair.key.tag == Tag(.str), let key = pair.key.string,
                      allowed.contains(key) else {
                    throw RuneMetadataError(
                        description: "Unknown rune metadata field \(pair.key.string ?? "<unknown>")"
                    )
                }
                switch key {
                case "author", "description":
                    guard pair.value.tag == Tag(.str), let value = pair.value.string else {
                        throw RuneMetadataError(description: "\(key) must be a string")
                    }
                    if key == "author" { author = value }
                    else { description = value }
                case "usage":
                    if pair.value.tag == Tag(.str), let value = pair.value.string {
                        usage = [value]
                    } else if let sequence = pair.value.sequence {
                        usage = try sequence.map {
                            guard $0.tag == Tag(.str), let text = $0.string else {
                                throw RuneMetadataError(description: "usage entries must be strings")
                            }
                            return text
                        }
                    } else {
                        throw RuneMetadataError(
                            description: "usage must be a string or a list of strings"
                        )
                    }
                default:
                    throw RuneMetadataError(description: "Unknown rune metadata field \(key)")
                }
            }
            return (RuneMetadata(author: author, description: description, usage: usage), true)
        } catch let error as RuneMetadataError {
            throw error
        } catch {
            throw RuneMetadataError(description: "Invalid rune YAML frontmatter: \(error)")
        }
    }

    public static func discover(at roots: [URL]) throws -> [RuneDescription] {
        var paths: Set<URL> = []
        for root in roots {
            let standardized = root.resolvingSymlinksInPath().standardizedFileURL
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDirectory)
            else { continue }
            if isDirectory.boolValue {
                guard let enumerator = FileManager.default.enumerator(
                    at: standardized,
                    includingPropertiesForKeys: [.isRegularFileKey]
                ) else { continue }
                for case let file as URL in enumerator
                where file.pathExtension.lowercased() == "rune" {
                    if try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                        paths.insert(file.resolvingSymlinksInPath().standardizedFileURL)
                    }
                }
            } else if standardized.pathExtension.lowercased() == "rune" {
                paths.insert(standardized)
            }
        }

        return try paths.sorted { $0.path < $1.path }.map { file in
            let source = try String(contentsOf: file, encoding: .utf8)
            do {
                let (metadata, present) = try metadata(in: source)
                return RuneDescription(url: file, metadata: metadata, hasFrontmatter: present)
            } catch let error as RuneMetadataError {
                throw RuneMetadataError(
                    description: "\(file.path): \(error.description)"
                )
            }
        }
    }
}

private func yamlFrontmatter(in source: String) throws -> Range<String.Index>? {
    var cursor = source.startIndex
    if source.hasPrefix("\u{FEFF}") { cursor = source.index(after: cursor) }
    guard let firstLineEnd = source[cursor...].firstIndex(of: "\n"),
          source[cursor..<firstLineEnd].trimmingCharacters(in: CharacterSet(charactersIn: "\r")) == "---"
    else { return nil }
    var lineStart = source.index(after: firstLineEnd)
    while lineStart < source.endIndex {
        let lineEnd = source[lineStart...].firstIndex(of: "\n") ?? source.endIndex
        let line = source[lineStart..<lineEnd].trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
        if line == "---" { return source.index(after: firstLineEnd)..<lineStart }
        guard lineEnd < source.endIndex else { break }
        lineStart = source.index(after: lineEnd)
    }
    throw RuneMetadataError(description: "Unterminated rune frontmatter")
}
