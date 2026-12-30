import Foundation
import Sigils
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(WinSDK)
import WinSDK
#endif

struct REPLPersistence {
    enum Failure: Error, CustomStringConvertible {
        case invalidStateDirectory(String)
        case invalidHistory
        case missingSession(String)
        case invalidSession(String)

        var description: String {
            switch self {
            case .invalidStateDirectory(let path):
                return "Unable to use Sigils state directory \(path)"
            case .invalidHistory:
                return "Persistent REPL history is not valid UTF-8 JSON"
            case .missingSession(let message):
                return message
            case .invalidSession(let message):
                return message
            }
        }
    }

    let root: URL
    let historyURL: URL
    let replDirectory: URL
    var lastSessionURL: URL { replDirectory.appendingPathComponent("last-session.json") }
    var sessionsDirectory: URL { replDirectory.appendingPathComponent("sessions", isDirectory: true) }

    init(environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        let override = environment["SIGILS_STATE_DIR"].map { URL(fileURLWithPath: $0) }
        let platform = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first?.appendingPathComponent("Sigils", isDirectory: true)
        let fallback = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".sigils", isDirectory: true)
        let root = override ?? platform ?? fallback
        self.root = root
        replDirectory = root.appendingPathComponent("repl", isDirectory: true)
        historyURL = replDirectory.appendingPathComponent("history.json")
    }

    func loadHistory() throws -> [String] {
        guard FileManager.default.fileExists(atPath: historyURL.path) else { return [] }
        let data = try Data(contentsOf: historyURL)
        let decoded = try JSONSerialization.jsonObject(with: data)
        guard let values = decoded as? [String] else { throw Failure.invalidHistory }
        return values
    }

    func saveHistory(_ history: [String]) throws {
        let data = try JSONSerialization.data(
            withJSONObject: history, options: [.prettyPrinted, .sortedKeys]
        )
        try writeAtomically(data, to: historyURL)
    }

    func saveLastSession(_ data: Data) throws {
        try writeAtomically(data, to: lastSessionURL)
    }

    func saveSession(_ data: Data, name: String) throws {
        try writeAtomically(data, to: sessionURL(name: name))
    }

    func loadLastSession() throws -> Data? {
        guard FileManager.default.fileExists(atPath: lastSessionURL.path) else {
            return nil
        }
        return try Data(contentsOf: lastSessionURL)
    }

    func loadSession(name: String) throws -> Data {
        let url = try sessionURL(name: name)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw Failure.missingSession("No named Sigils session named \(name)")
        }
        return try Data(contentsOf: url)
    }

    func listSessions() throws -> [String] {
        guard FileManager.default.fileExists(atPath: sessionsDirectory.path) else {
            return []
        }
        return try FileManager.default.contentsOfDirectory(
            at: sessionsDirectory, includingPropertiesForKeys: nil
        ).compactMap { url in
            guard url.pathExtension == "json" else { return nil }
            return url.deletingPathExtension().lastPathComponent
        }.sorted()
    }

    func deleteSession(name: String) throws {
        let url = try sessionURL(name: name)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw Failure.missingSession("No named Sigils session named \(name)")
        }
        try FileManager.default.removeItem(at: url)
        if let last = try loadLastSession(),
           let lastName = try? Interpreter.sessionName(in: last),
           lastName == name {
            try FileManager.default.removeItem(at: lastSessionURL)
        }
    }

    func ensureDirectories() throws {
        try FileManager.default.createDirectory(
            at: replDirectory, withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: sessionsDirectory, withIntermediateDirectories: true
        )
    }

    private func sessionURL(name: String) throws -> URL {
        guard !name.isEmpty,
              name.unicodeScalars.allSatisfy({
                  $0.properties.isAlphabetic || CharacterSet.decimalDigits.contains($0)
                    || "-_.".contains(String($0))
              }),
              name != ".", name != ".." else {
            throw Failure.invalidSession("Invalid session name \(name)")
        }
        return sessionsDirectory.appendingPathComponent(name).appendingPathExtension("json")
    }

    func writeAtomically(_ data: Data, to destination: URL) throws {
        try ensureDirectories()
        let temporary = destination
            .appendingPathExtension("tmp-\(UUID().uuidString)")
        do {
            try data.write(to: temporary, options: .atomic)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: temporary.path
            )
            #if canImport(Darwin) || canImport(Glibc)
            let result = temporary.withUnsafeFileSystemRepresentation { source in
                destination.withUnsafeFileSystemRepresentation { target in
                    rename(source, target)
                }
            }
            guard result == 0 else {
                throw POSIXError(
                    POSIXErrorCode(rawValue: errno) ?? .EIO
                )
            }
            #else
            if FileManager.default.fileExists(atPath: destination.path) {
                _ = try FileManager.default.replaceItemAt(
                    destination, withItemAt: temporary
                )
            } else {
                try FileManager.default.moveItem(at: temporary, to: destination)
            }
            #endif
        } catch {
            if FileManager.default.fileExists(atPath: temporary.path) {
                try? FileManager.default.removeItem(at: temporary)
            }
            throw error
        }
    }
}

enum REPLMetaCommand: Equatable {
    case help
    case bindings
    case tasks
    case modules(String?)
    case module(String)
    case exports(String)
    case source(String)
    case save(String?)
    case sessions
    case delete(String)
    case resume(String)
    case showStack(Bool?)
    case stackWidth(String?)

    enum ParseResult {
        case success(REPLMetaCommand)
        case failure(String)
    }

    static func parse(_ source: String) -> ParseResult? {
        guard source.first == "/" else { return nil }
        let parts = source.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        let name = parts.first.map(String.init) ?? "/"
        let argument = parts.count == 2 ? String(parts[1]).trimmingCharacters(in: .whitespaces)
            : ""
        switch name {
        case "/help":
            return argument.isEmpty ? .success(.help) : .failure("/help accepts no argument")
        case "/bindings":
            return argument.isEmpty ? .success(.bindings)
                : .failure("/bindings accepts no argument")
        case "/tasks":
            return argument.isEmpty ? .success(.tasks)
                : .failure("/tasks accepts no argument")
        case "/runes":
            let command = name
            guard argument.isEmpty || argument == "system" || argument == "local" else {
                return .failure("\(command) accepts system or local")
            }
            return .success(.modules(argument.isEmpty ? nil : argument))
        case "/rune":
            return argument.isEmpty ? .failure("\(name) requires a rune name")
                : .success(.module(argument))
        case "/exports":
            return argument.isEmpty ? .failure("/exports requires a module name")
                : .success(.exports(argument))
        case "/source":
            return argument.isEmpty ? .failure("/source requires a symbol name")
                : .success(.source(argument))
        case "/save":
            return .success(.save(argument.isEmpty ? nil : argument))
        case "/sessions":
            return argument.isEmpty ? .success(.sessions)
                : .failure("/sessions accepts no argument")
        case "/delete":
            return argument.isEmpty ? .failure("/delete requires a session name")
                : .success(.delete(argument))
        case "/resume":
            return argument.isEmpty ? .failure("/resume requires a session name")
                : .success(.resume(argument))
        case "/show-stack":
            guard argument.isEmpty || argument == "on" || argument == "off" else {
                return .failure("/show-stack accepts on or off")
            }
            let visible = argument.isEmpty ? nil : argument == "on"
            return .success(.showStack(visible))
        case "/stack-width":
            return .success(.stackWidth(argument.isEmpty ? nil : argument))
        default:
            return .failure("Unknown REPL command \(name); use /help")
        }
    }

    static let helpText = """
    REPL commands:
      /help             Show this command list
      /bindings         List active bindings
      /tasks            List task and timer handles
      /runes [scope]    List available runes (system, local, or all)
      /rune <name>      Describe an available rune
      /exports <name>   List a rune's exported bindings
      /source <name>    Show source for a function, method, struct, or shape
      /save <name>      Save the current state as a named session
      /sessions         List named sessions
      /delete <name>    Delete a named session
      /resume <name>    Save current state, then restore a named session
      /show-stack [on|off]
                        Toggle or explicitly set the floating stack sidebar
      /stack-width [size]
                        Show or set width (20-80, small, medium, or large)
    """
}
