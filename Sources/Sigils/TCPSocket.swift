import Dispatch
import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public struct NetworkEndpoint: Hashable, Sendable {
    public let address: String
    public let port: Int

    fileprivate init(address: String, port: Int) {
        self.address = address
        self.port = port
    }
}

internal enum TCPError: Error {
    case system(Int32)
    case invalidAddress
    case invalidUTF8
    case unexpectedEndOfFile
    case closed
}

public final class TCPStreamValue: Hashable, @unchecked Sendable {
    public let identity = UUID()
    public let localEndpoint: NetworkEndpoint
    public let remoteEndpoint: NetworkEndpoint

    private let lock = NSLock()
    private var socket: Int32
    private var closedState = false
    private var readBuffer = Data()

    internal init(
        socket: Int32, localEndpoint: NetworkEndpoint, remoteEndpoint: NetworkEndpoint
    ) {
        self.socket = socket
        self.localEndpoint = localEndpoint
        self.remoteEndpoint = remoteEndpoint
    }

    public var closed: Bool { lock.withLock { closedState } }

    internal func read(maximum: Int? = nil) throws -> BytesValue {
        try lock.withLock {
            try requireOpen()
            let capacity = maximum ?? 65_536
            if !readBuffer.isEmpty {
                let count = min(capacity, readBuffer.count)
                let result = Data(readBuffer.prefix(count))
                readBuffer.removeFirst(count)
                return BytesValue(result)
            }
            var buffer = [UInt8](repeating: 0, count: capacity)
            let count = DarwinRead(socket, &buffer, capacity)
            if count == 0 { return BytesValue(Data()) }
            guard count > 0 else { throw TCPError.system(errno) }
            return BytesValue(Data(buffer[..<count]))
        }
    }

    internal func readAll() throws -> Data {
        var result = Data()
        while true {
            let chunk = try read(maximum: 65_536)
            if chunk.data.isEmpty { return result }
            result.append(chunk.data)
        }
    }

    internal func readLine() throws -> String? {
        try lock.withLock {
            try requireOpen()
            while true {
                if let newline = readBuffer.firstIndex(of: 0x0A) {
                    var lineData = Data(readBuffer[..<newline])
                    readBuffer.removeSubrange(...newline)
                    if lineData.last == 0x0D { lineData.removeLast() }
                    guard let line = String(data: lineData, encoding: .utf8) else {
                        throw TCPError.invalidUTF8
                    }
                    return line
                }
                var buffer = [UInt8](repeating: 0, count: 4096)
                let count = DarwinRead(socket, &buffer, buffer.count)
                if count == 0 {
                    guard !readBuffer.isEmpty else { return nil }
                    let lineData = readBuffer
                    readBuffer.removeAll()
                    guard let line = String(data: lineData, encoding: .utf8) else {
                        throw TCPError.invalidUTF8
                    }
                    return line
                }
                guard count > 0 else { throw TCPError.system(errno) }
                readBuffer.append(contentsOf: buffer[..<count])
            }
        }
    }

    internal func readExactly(count: Int) throws -> BytesValue {
        var result = Data()
        while result.count < count {
            let chunk = try read(maximum: count - result.count)
            if chunk.data.isEmpty { throw TCPError.unexpectedEndOfFile }
            result.append(chunk.data)
        }
        return BytesValue(result)
    }

    internal func write(_ bytes: BytesValue) throws {
        try bytes.data.withUnsafeBytes { pointer in
            var remaining = pointer.count
            var offset = 0
            try lock.withLock {
                try requireOpen()
                while remaining > 0 {
                    let count = DarwinWrite(
                        socket, pointer.baseAddress!.advanced(by: offset), remaining
                    )
                    guard count > 0 else {
                        if count < 0, errno == EINTR { continue }
                        throw TCPError.system(errno)
                    }
                    offset += count
                    remaining -= count
                }
            }
        }
    }

    internal func close() throws {
        try lock.withLock {
            try requireOpen()
            DarwinClose(socket)
            socket = -1
            closedState = true
        }
    }

    private func requireOpen() throws {
        guard !closedState, socket >= 0 else { throw TCPError.closed }
    }

    public static func == (lhs: TCPStreamValue, rhs: TCPStreamValue) -> Bool {
        lhs.identity == rhs.identity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identity)
    }

    deinit {
        let descriptor = lock.withLock {
            guard !closedState, socket >= 0 else { return Int32(-1) }
            closedState = true
            return socket
        }
        if descriptor >= 0 { DarwinClose(descriptor) }
    }
}

public final class TCPListenerValue: Hashable, @unchecked Sendable {
    public let identity = UUID()
    public let localEndpoint: NetworkEndpoint

    private let lock = NSLock()
    private var state = "running"
    private var socket: Int32
    private var accepts: [TaskValue] = []
    private var callbacks: [TaskCallback] = []
    private var readyCallbacks: [(TaskCallback, TCPStreamValue)] = []
    private var source: DispatchSourceRead?
    private let completionTask = TaskValue(external: true)

    internal init(socket: Int32, localEndpoint: NetworkEndpoint) {
        self.socket = socket
        self.localEndpoint = localEndpoint
        let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: .global())
        self.source = source
        source.setEventHandler { [weak self] in self?.drain() }
        source.setCancelHandler { [weak self] in self?.closeDescriptor() }
        source.resume()
    }

    public var status: String { lock.withLock { state } }
    internal var completion: TaskValue { completionTask }
    internal var hasAsyncObservers: Bool {
        lock.withLock { state == "running" && (!accepts.isEmpty || !callbacks.isEmpty) }
    }

    internal func accept() -> TaskValue {
        let task = TaskValue(external: true)
        let running = lock.withLock {
            if state == "running" {
                accepts.append(task)
                return true
            } else {
                return false
            }
        }
        if running {
            task.onCancel { [weak self] in self?.remove(task) }
            DispatchQueue.global(qos: .utility).async { [weak self] in self?.drain() }
        } else {
            task.cancel()
        }
        return task
    }

    internal func attach(_ callback: TaskCallback) {
        let running = lock.withLock {
            if state == "running" { callbacks.append(callback) }
            return state == "running"
        }
        if running {
            DispatchQueue.global(qos: .utility).async { [weak self] in self?.drain() }
        }
    }

    internal func consumeCallbacks() -> [(TaskCallback, Value)] {
        lock.withLock {
            let ready = readyCallbacks
            readyCallbacks = []
            return ready.map { ($0.0, .tcpStream($0.1)) }
        }
    }

    internal func stop() {
        var completion: TaskValue?
        var pending: [TaskValue] = []
        lock.withLock {
            guard state == "running" else { return }
            state = "stopped"
            pending = accepts
            accepts = []
            callbacks = []
            readyCallbacks = []
            completion = completionTask
        }
        pending.forEach { $0.cancel() }
        source?.cancel()
        completion?.completeExternally(.taskState(.stopped))
    }

    internal func fail(_ error: LanguageError) {
        var pending: [TaskValue] = []
        lock.withLock {
            guard state == "running" else { return }
            state = "failed"
            pending = accepts
            accepts = []
            callbacks = []
            readyCallbacks = []
        }
        pending.forEach { _ = $0.failExternally(error) }
        _ = completionTask.failExternally(error)
        source?.cancel()
    }

    internal func references() -> [Value] {
        lock.withLock {
            var values = callbacks.map { Value.function($0.plan.function) }
            values.append(contentsOf: callbacks.flatMap {
                $0.plan.capturedScopes.flatMap(\.values)
            })
            values.append(.task(completionTask))
            values.append(contentsOf: accepts.map(Value.task))
            return values
        }
    }

    private func remove(_ task: TaskValue) {
        lock.withLock { accepts.removeAll { $0 == task } }
    }

    private func drain() {
        let hasConsumer = lock.withLock {
            !accepts.isEmpty || !callbacks.isEmpty
        }
        guard hasConsumer else { return }
        while true {
            var address = sockaddr_storage()
            var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let client = withUnsafeMutablePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    DarwinAccept(socket, $0, &length)
                }
            }
            if client < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { return }
                if errno != EBADF {
                    failPending()
                }
                return
            }
            do {
                let stream = try makeStream(
                    client, address: &address, length: length,
                    listenerSocket: socket
                )
                let target = lock.withLock {
                    let task = accepts.isEmpty ? nil : accepts.removeFirst()
                    return (task, callbacks)
                }
                if let task = target.0 {
                    if !task.completeExternally(.tcpStream(stream)) {
                        try? stream.close()
                    }
                } else {
                    lock.withLock {
                        readyCallbacks.append(contentsOf: target.1.map {
                            ($0, stream)
                        })
                    }
                }
            } catch {
                DarwinClose(client)
            }
        }
    }

    private func failPending() {
        let pending = lock.withLock {
            let values = accepts
            accepts = []
            callbacks = []
            readyCallbacks = []
            state = "failed"
            return values
        }
        let failure = LanguageError(
            code: .invalidContext, line: 1, column: 1,
            message: "TCP accept failed"
        )
        pending.forEach { _ = $0.failExternally(failure) }
        _ = completionTask.failExternally(failure)
        source?.cancel()
    }

    private func closeDescriptor() {
        lock.withLock {
            if socket >= 0 {
                DarwinClose(socket)
                socket = -1
            }
        }
    }

    public static func == (lhs: TCPListenerValue, rhs: TCPListenerValue) -> Bool {
        lhs.identity == rhs.identity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identity)
    }

    deinit {
        stop()
    }
}

internal enum TCP {
    static func listen(host: String, port: Int) throws -> TCPListenerValue {
        var result: UnsafeMutablePointer<addrinfo>?
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_flags = AI_PASSIVE
        let info = DarwinGetAddrInfo(host, String(port), &hints, &result)
        guard info == 0, let result else { throw TCPError.invalidAddress }
        defer { freeaddrinfo(result) }
        var candidate: UnsafeMutablePointer<addrinfo>? = result
        var lastError: Int32 = EINVAL
        while let address = candidate {
            let descriptor = DarwinSocket(
                address.pointee.ai_family,
                address.pointee.ai_socktype,
                address.pointee.ai_protocol
            )
            if descriptor >= 0 {
                var enabled: Int32 = 1
                setsockopt(
                    descriptor, SOL_SOCKET, SO_REUSEADDR,
                    &enabled, socklen_t(MemoryLayout.size(ofValue: enabled))
                )
                let flags = fcntl(descriptor, F_GETFL)
                _ = fcntl(descriptor, F_SETFL, flags | O_NONBLOCK)
                if DarwinBind(
                    descriptor, address.pointee.ai_addr, address.pointee.ai_addrlen
                ) == 0, DarwinListen(descriptor, 128) == 0 {
                    let endpoint = try endpoint(for: descriptor, peer: false)
                    return TCPListenerValue(socket: descriptor, localEndpoint: endpoint)
                }
                lastError = errno
                DarwinClose(descriptor)
            } else {
                lastError = errno
            }
            candidate = address.pointee.ai_next
        }
        throw TCPError.system(lastError)
    }

    static func connect(
        host: String, port: Int, timeoutMilliseconds: Int,
        task: TaskValue, sourceURL: URL?
    ) {
        DispatchQueue.global(qos: .utility).async {
            do {
                let stream = try connectStream(
                    host: host, port: port, timeoutMilliseconds: timeoutMilliseconds
                )
                _ = task.completeExternally(.tcpStream(stream))
            } catch {
                let code: ErrorCode
                let message: String
                switch error {
                case TCPError.invalidAddress:
                    code = .nameLookupError
                    message = "Cannot resolve TCP host \(host)"
                case TCPError.system(let underlying):
                    code = underlying == ETIMEDOUT ? .timeout : .invalidContext
                    message = String(cString: strerror(underlying))
                default:
                    code = .invalidContext
                    message = "TCP connection failed"
                }
                _ = task.failExternally(LanguageError(
                    code: code, line: 1, column: 1,
                    message: message, sourceURL: sourceURL
                ))
            }
        }
    }

    private static func connectStream(
        host: String, port: Int, timeoutMilliseconds: Int
    ) throws -> TCPStreamValue {
        var result: UnsafeMutablePointer<addrinfo>?
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        let info = DarwinGetAddrInfo(host, String(port), &hints, &result)
        guard info == 0, let result else { throw TCPError.invalidAddress }
        defer { freeaddrinfo(result) }
        var candidate: UnsafeMutablePointer<addrinfo>? = result
        var lastError: Int32 = EINVAL
        while let address = candidate {
            let descriptor = DarwinSocket(
                address.pointee.ai_family,
                address.pointee.ai_socktype,
                address.pointee.ai_protocol
            )
            if descriptor >= 0 {
                var timeout = timeval(
                    tv_sec: timeoutMilliseconds / 1000,
                    tv_usec: Int32((timeoutMilliseconds % 1000) * 1000)
                )
                setsockopt(
                    descriptor, SOL_SOCKET, SO_SNDTIMEO,
                    &timeout, socklen_t(MemoryLayout.size(ofValue: timeout))
                )
                if DarwinConnect(
                    descriptor, address.pointee.ai_addr, address.pointee.ai_addrlen
                ) == 0 {
                    return TCPStreamValue(
                        socket: descriptor,
                        localEndpoint: try endpoint(for: descriptor, peer: false),
                        remoteEndpoint: try endpoint(for: descriptor, peer: true)
                    )
                }
                lastError = errno
                DarwinClose(descriptor)
            } else {
                lastError = errno
            }
            candidate = address.pointee.ai_next
        }
        throw TCPError.system(lastError)
    }
}

private func makeStream(
    _ client: Int32, address: inout sockaddr_storage, length: socklen_t,
    listenerSocket: Int32
) throws -> TCPStreamValue {
    let flags = fcntl(client, F_GETFL)
    guard flags >= 0, fcntl(client, F_SETFL, flags & ~O_NONBLOCK) == 0 else {
        throw TCPError.system(errno)
    }
    return TCPStreamValue(
        socket: client,
        localEndpoint: try endpoint(for: listenerSocket, peer: false),
        remoteEndpoint: try endpoint(from: &address, length: length)
    )
}

private func endpoint(for socket: Int32, peer: Bool) throws -> NetworkEndpoint {
    var address = sockaddr_storage()
    var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
    let result = withUnsafeMutablePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { pointer in
            peer ? getpeername(socket, pointer, &length)
                : getsockname(socket, pointer, &length)
        }
    }
    guard result == 0 else { throw TCPError.system(errno) }
    return try endpoint(from: &address, length: length)
}

private func endpoint(
    from address: inout sockaddr_storage, length: socklen_t
) throws -> NetworkEndpoint {
    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
    var service = [CChar](repeating: 0, count: Int(NI_MAXSERV))
    let result = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { pointer in
            getnameinfo(
                pointer, length, &host, socklen_t(host.count),
                &service, socklen_t(service.count), NI_NUMERICHOST | NI_NUMERICSERV
            )
        }
    }
    guard result == 0, let port = Int(decodeCBuffer(service)) else {
        throw TCPError.invalidAddress
    }
    return NetworkEndpoint(address: decodeCBuffer(host), port: port)
}

private func decodeCBuffer(_ buffer: [CChar]) -> String {
    String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) },
           as: UTF8.self)
}

#if canImport(Darwin)
private func DarwinRead(_ fd: Int32, _ buffer: UnsafeMutableRawPointer!, _ count: Int) -> Int {
    read(fd, buffer, count)
}
private func DarwinWrite(_ fd: Int32, _ buffer: UnsafeRawPointer!, _ count: Int) -> Int {
    write(fd, buffer, count)
}
private func DarwinClose(_ fd: Int32) { _ = Darwin.close(fd) }
private func DarwinSocket(_ domain: Int32, _ type: Int32, _ protocol: Int32) -> Int32 {
    socket(domain, type, `protocol`)
}
private func DarwinBind(_ fd: Int32, _ address: UnsafePointer<sockaddr>!, _ length: socklen_t) -> Int32 {
    bind(fd, address, length)
}
private func DarwinListen(_ fd: Int32, _ backlog: Int32) -> Int32 {
    listen(fd, backlog)
}
private func DarwinAccept(
    _ fd: Int32, _ address: UnsafeMutablePointer<sockaddr>?, _ length: inout socklen_t
) -> Int32 {
    accept(fd, address, &length)
}
private func DarwinConnect(
    _ fd: Int32, _ address: UnsafePointer<sockaddr>!, _ length: socklen_t
) -> Int32 {
    connect(fd, address, length)
}
private func DarwinGetAddrInfo(
    _ host: UnsafePointer<CChar>!, _ service: UnsafePointer<CChar>!,
    _ hints: UnsafePointer<addrinfo>!,
    _ result: UnsafeMutablePointer<UnsafeMutablePointer<addrinfo>?>!
) -> Int32 {
    getaddrinfo(host, service, hints, result)
}
#else
private func DarwinRead(_ fd: Int32, _ buffer: UnsafeMutableRawPointer!, _ count: Int) -> Int {
    Glibc.read(fd, buffer, count)
}
private func DarwinWrite(_ fd: Int32, _ buffer: UnsafeRawPointer!, _ count: Int) -> Int {
    Glibc.write(fd, buffer, count)
}
private func DarwinClose(_ fd: Int32) { _ = Glibc.close(fd) }
private func DarwinSocket(_ domain: Int32, _ type: Int32, _ protocol: Int32) -> Int32 {
    Glibc.socket(domain, type, `protocol`)
}
private func DarwinBind(
    _ fd: Int32, _ address: UnsafePointer<sockaddr>!, _ length: socklen_t
) -> Int32 {
    Glibc.bind(fd, address, length)
}
private func DarwinListen(_ fd: Int32, _ backlog: Int32) -> Int32 {
    Glibc.listen(fd, backlog)
}
private func DarwinAccept(
    _ fd: Int32, _ address: UnsafeMutablePointer<sockaddr>?,
    _ length: inout socklen_t
) -> Int32 {
    Glibc.accept(fd, address, &length)
}
private func DarwinConnect(
    _ fd: Int32, _ address: UnsafePointer<sockaddr>!, _ length: socklen_t
) -> Int32 {
    Glibc.connect(fd, address, length)
}
private func DarwinGetAddrInfo(
    _ host: UnsafePointer<CChar>!, _ service: UnsafePointer<CChar>!,
    _ hints: UnsafePointer<addrinfo>!,
    _ result: UnsafeMutablePointer<UnsafeMutablePointer<addrinfo>?>!
) -> Int32 {
    Glibc.getaddrinfo(host, service, hints, result)
}
#endif
