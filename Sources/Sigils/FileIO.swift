import Foundation

public struct ResourceLocation: Hashable, Sendable {
    public let uri: String
    public let baseURL: URL?

    public init(_ uri: String, baseURL: URL? = nil) {
        self.uri = uri
        self.baseURL = baseURL?.standardizedFileURL
    }
}

public enum FileHandleMode: String, Sendable {
    case read
    case write
    case append
}

public enum StandardStream: String, Hashable, Sendable {
    case input = "in"
    case output = "out"
    case error = "err"
}

internal final class StandardIOState: @unchecked Sendable {
    var input = ""
    var inputOffset = 0
    var error = ""
    var readLine: (() -> String?)?
    var flushOutput: ((String) -> Void)?
    var flushError: ((String) -> Void)?
    var isInputCancelled: (() -> Bool)?
}

public final class FileHandleValue: Hashable, @unchecked Sendable {
    public let identity = UUID()
    public let location: ResourceLocation
    public let mode: FileHandleMode
    private let lock = NSLock()
    private var data: Data
    private var offset: Int = 0
    private var isClosed = false
    private let fileURL: URL

    init(location: ResourceLocation, mode: FileHandleMode, fileURL: URL, data: Data) {
        self.location = location
        self.mode = mode
        self.fileURL = fileURL
        self.data = data
    }

    public var closed: Bool {
        lock.withLock { isClosed }
    }

    func close() throws {
        try lock.withLock {
            guard !isClosed else { throw FileIOError.invalidState }
            isClosed = true
        }
    }

    func read() throws -> String {
        try lock.withLock {
            try requireOpen()
            guard mode == .read else { throw FileIOError.invalidState }
            let slice = data[offset...]
            guard let text = String(data: slice, encoding: .utf8) else {
                throw FileIOError.invalidUTF8
            }
            offset = data.count
            return text
        }
    }

    func readBytes(maximum: Int? = nil) throws -> BytesValue {
        try lock.withLock {
            try requireOpen()
            guard mode == .read else { throw FileIOError.invalidState }
            let end = maximum.map { min(offset + $0, data.count) } ?? data.count
            let bytes = Data(data[offset..<end])
            offset = end
            return BytesValue(bytes)
        }
    }

    func readExactlyBytes(count: Int) throws -> BytesValue {
        try lock.withLock {
            try requireOpen()
            guard mode == .read else { throw FileIOError.invalidState }
            guard count <= data.count - offset else {
                throw FileIOError.unexpectedEndOfFile
            }
            let end = offset + count
            let bytes = Data(data[offset..<end])
            offset = end
            return BytesValue(bytes)
        }
    }

    func readLine() throws -> String? {
        try lock.withLock {
            try requireOpen()
            guard mode == .read else { throw FileIOError.invalidState }
            guard offset < data.count else { return nil }
            let start = offset
            var next = offset
            while next < data.count, data[next] != 0x0A { next += 1 }
            var end = next
            if end > start, data[end - 1] == 0x0D { end -= 1 }
            guard let text = String(data: data[start..<end], encoding: .utf8) else {
                throw FileIOError.invalidUTF8
            }

            offset = next < data.count ? next + 1 : next
            return text
        }
    }

    func readLines() throws -> [String] {
        try lock.withLock {
            try requireOpen()
            guard mode == .read else { throw FileIOError.invalidState }
            var cursor = offset
            var lines: [String] = []
            while cursor < data.count {
                let start = cursor
                while cursor < data.count, data[cursor] != 0x0A { cursor += 1 }
                var end = cursor
                if end > start, data[end - 1] == 0x0D { end -= 1 }
                guard let text = String(data: data[start..<end], encoding: .utf8) else {
                    throw FileIOError.invalidUTF8
                }
                lines.append(text)
                if cursor < data.count { cursor += 1 }
            }
            offset = cursor
            return lines
        }
    }

    func write(_ text: String) throws {
        try lock.withLock {
            try requireOpen()
            guard mode != .read else { throw FileIOError.invalidState }
            data.append(Data(text.utf8))
            try persist()
        }
    }

    func write(_ bytes: BytesValue) throws {
        try lock.withLock {
            try requireOpen()
            guard mode != .read else { throw FileIOError.invalidState }
            data.append(bytes.data)
            try persist()
        }
    }

    private func requireOpen() throws {
        guard !isClosed else { throw FileIOError.invalidState }
    }

    private func persist() throws {
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            throw FileIOError.system(error)
        }
    }

    public static func == (lhs: FileHandleValue, rhs: FileHandleValue) -> Bool {
        lhs.identity == rhs.identity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identity)
    }
}

enum FileIOError: Error {
    case invalidState
    case invalidUTF8
    case unexpectedEndOfFile
    case system(Error)
}

extension FileHandleValue {
    public var specMode: String { mode.rawValue }
}

internal func openFileHandle(
    _ location: ResourceLocation, mode: FileHandleMode, relativeTo base: URL?
) throws -> FileHandleValue {
    guard location.uri.hasPrefix("file://") else { throw FileIOError.invalidState }
    let path = String(location.uri.dropFirst("file://".count))
    guard !path.isEmpty else { throw FileIOError.invalidState }
    let expanded = (path as NSString).expandingTildeInPath
    let url: URL
    if expanded.hasPrefix("/") {
        url = URL(fileURLWithPath: expanded)
    } else {
        url = (location.baseURL ?? base
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
            .appendingPathComponent(expanded)
    }
    var data: Data
    switch mode {
    case .read, .append:
        do {
            data = try Data(contentsOf: url)
        } catch {
            let nsError = error as NSError
            if mode == .append,
               (nsError.domain == NSCocoaErrorDomain
                && (nsError.code == NSFileReadNoSuchFileError
                    || nsError.code == NSFileNoSuchFileError)) {
                data = Data()
                try data.write(to: url, options: .atomic)
            } else {
                throw FileIOError.system(error)
            }
        }
    case .write:
        data = Data()
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw FileIOError.system(error)
        }
    }
    return FileHandleValue(location: location, mode: mode, fileURL: url.standardizedFileURL, data: data)
}
