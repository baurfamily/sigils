import Foundation

private final class BytesStorage: @unchecked Sendable {
    let data: Data

    init(_ data: Data) {
        self.data = data
    }
}

public struct BytesValue: Hashable, Sendable {
    private let storage: BytesStorage

    public init(_ data: Data) {
        storage = BytesStorage(data)
    }

    public init(_ octets: [UInt8]) {
        storage = BytesStorage(Data(octets))
    }

    public var data: Data { storage.data }
    public var octets: [UInt8] { Array(data) }

    public static func == (lhs: BytesValue, rhs: BytesValue) -> Bool {
        lhs.storage.data == rhs.storage.data
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(storage.data)
    }

    public var description: String {
        let previewLimit = 16
        let preview = data.prefix(previewLimit).map {
            String(format: "%02x", $0)
        }.joined(separator: " ")
        let suffix = data.count > previewLimit ? " …" : ""
        return "<bytes \(data.count): \(preview)\(suffix)>"
    }
}
