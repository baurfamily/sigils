import Foundation
import Sigils
import SigilsCLICore
import SigilsSpecRunner
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(WinSDK)
import WinSDK
#endif

struct CLIError: Error, CustomStringConvertible {
    let description: String
}

func writeError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

func writeOutput(_ message: String) {
    FileHandle.standardOutput.write(Data(message.utf8))
}

func runSource(
    _ source: String, importRoot: URL? = nil, sourceURL: URL? = nil,
    allowsFrontmatter: Bool = false,
    standardInput: String = "", interactive: Bool = false,
    processArguments: [String] = []
) throws {
    if allowsFrontmatter {
        do {
            _ = try RuneCatalog.metadata(in: source)
        } catch let metadataError as RuneMetadataError {
            throw CLIError(description: metadataError.description)
        }
    }
    var interpreter = Interpreter()
    interpreter.importRoot = importRoot
    interpreter.sourceURL = sourceURL
    interpreter.allowsFrontmatter = allowsFrontmatter
    interpreter.standardInput = standardInput
    interpreter.interactivePrelude = interactive
    interpreter.processArguments = processArguments
    interpreter.stdoutSupportsANSI = REPLTerminal.standardOutputSupportsColor()
    if interactive {
        interpreter.standardInputReader = { readLine() }
        interpreter.standardOutputFlusher = writeOutput
    }
    let result = interpreter.evaluate(source)
    if !result.diagnostics.isEmpty {
        FileHandle.standardError.write(Data(result.diagnostics.utf8))
    }
    if !result.standardError.isEmpty {
        FileHandle.standardError.write(Data(result.standardError.utf8))
    }
    writeOutput(result.output)
    if let error = result.error { throw error }
    while interpreter.hasPendingAsyncObservers {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        let asyncResult = interpreter.pumpTimers()
        if !asyncResult.output.isEmpty { writeOutput(asyncResult.output) }
        if !asyncResult.standardError.isEmpty {
            FileHandle.standardError.write(Data(asyncResult.standardError.utf8))
        }
        if let error = asyncResult.error { throw error }
    }
}

func readStandardInput() throws -> String {
    let data = try FileHandle.standardInput.readToEnd() ?? Data()
    guard let source = String(data: data, encoding: .utf8) else {
        throw CLIError(description: "STDIN must be UTF-8")
    }
    return source
}

func runREPL() {
    startREPL(.fresh)
}

enum REPLStartup {
    case fresh
    case resumeLast
    case named(String)
}

func startREPL(
    _ startup: REPLStartup, processArguments: [String] = [],
    stackVisible: Bool = true, stackWidth: Int = REPLStackSidebar.defaultWidth
) {
    let persistence: REPLPersistence
    do { persistence = try REPLPersistence() }
    catch {
        writeError("Unable to initialize REPL persistence: \(error)\n")
        return
    }
    var interpreter: Interpreter
    var sessionName: String?
    switch startup {
    case .fresh:
        interpreter = Interpreter()
        sessionName = nil
    case .resumeLast:
        do {
            guard let data = try persistence.loadLastSession() else {
                writeError("No last Sigils session is available.\n")
                return
            }
            interpreter = try Interpreter(restoringSession: data)
            sessionName = try Interpreter.sessionName(in: data)
        } catch {
            writeError("Unable to resume last session: \(error)\n")
            return
        }
    case .named(let name):
        sessionName = name
        do {
            interpreter = try Interpreter(restoringSession: persistence.loadSession(name: name))
        } catch let failure as REPLPersistence.Failure {
            if case .missingSession = failure {
                interpreter = Interpreter()
            } else {
                writeError("Unable to resume session \(name): \(failure)\n")
                return
            }
        } catch {
            writeError("Unable to resume session \(name): \(error)\n")
            return
        }
    }
    interpreter.processArguments = processArguments
    interpreter.stdoutSupportsANSI = REPLTerminal.standardOutputSupportsColor()
    if case .fresh = startup {
        for prelude in ["&:stack", "&:console"] {
            let loaded = interpreter.executeInteractive(prelude)
            if let error = loaded.error {
                writeError("Unable to load \(prelude): \(error.description)\n")
                return
            }
        }
    } else if case .named = startup {
        if interpreter.variables["stack"] == nil {
            let loaded = interpreter.executeInteractive("&:stack")
            if let error = loaded.error {
                writeError("Unable to preload stack helpers: \(error.description)\n")
                return
            }
        }
        if interpreter.variables["console"] == nil {
            let loaded = interpreter.executeInteractive("&:console")
            if let error = loaded.error {
                writeError("Unable to preload console helpers: \(error.description)\n")
                return
            }
        }
    }
    writeOutput(
        "Sigils REPL. Enter code; EOF exits.\n&:stack\n&:console\n"
    )
    if let terminal = REPLTerminal() {
        runTerminalREPL(
            using: terminal, interpreter: &interpreter,
            persistence: persistence, sessionName: &sessionName,
            stackVisible: stackVisible, stackWidth: stackWidth
        )
    } else {
        runSimpleREPL(interpreter: &interpreter)
    }
}

func runTerminalREPL(
    using terminal: REPLTerminal, interpreter: inout Interpreter,
    persistence: REPLPersistence, sessionName: inout String?,
    stackVisible: Bool, stackWidth: Int
) {
    var editor = REPLLineEditor()
    var pendingLines: [String] = []
    do { editor.loadHistory(try persistence.loadHistory()) }
    catch { writeError("Unable to load REPL history: \(error)\n") }
    let sidebar = REPLStackSidebar(
        terminal: terminal, enabled: stackVisible, width: stackWidth
    )
    defer { terminal.restore() }
    defer { sidebar.clear() }
    defer {
        do { try saveCurrentSession(interpreter, name: sessionName, persistence: persistence) }
        catch { writeError("Unable to autosave REPL session: \(error)\n") }
    }
    redrawREPLLine(editor, sidebar: sidebar, interpreter: interpreter)
    while true {
        let input = terminal.readInput(timeoutMilliseconds: 50)
        if case .timeout = input {
            let result = interpreter.pumpTimers()
            if !result.output.isEmpty || result.error != nil {
                sidebar.clear()
                writeOutput("\r\u{1B}[2K")
                displayREPLResult(
                    result,
                    interpreter: &interpreter,
                    includeInlineStack: false,
                    colors: terminal.supportsColor()
                )
                redrawREPLLine(editor, sidebar: sidebar, interpreter: interpreter)
            }
            continue
        }
        guard case .command(let command) = input else {
            writeOutput("\n")
            return
        }
        if command == .endOfTransmission,
           !pendingLines.isEmpty, editor.text.isEmpty {
            pendingLines.removeAll()
            _ = editor.handle(.cancel)
            writeOutput("\n")
            redrawREPLLine(editor, sidebar: sidebar, interpreter: interpreter)
            continue
        }
        let result: REPLLineEditor.Result
        if command == .submit {
            result = .submitted(editor.takeSubmittedLine())
        } else {
            result = editor.handle(command)
        }
        switch result {
        case .updated:
            if command == .clear {
                writeOutput("\u{1B}[2J\u{1B}[H")
            }
            redrawREPLLine(
                editor, sidebar: sidebar, interpreter: interpreter,
                prompt: pendingLines.isEmpty ? "> " : "... "
            )
        case .cancelled:
            pendingLines.removeAll()
            writeOutput("^C\n")
            redrawREPLLine(editor, sidebar: sidebar, interpreter: interpreter)
        case .submitted(let source):
            if pendingLines.isEmpty, let parsed = REPLMetaCommand.parse(source) {
                editor.recordSubmission(source)
                do { try persistence.saveHistory(editor.history) }
                catch { writeError("Unable to save REPL history: \(error)\n") }
                switch parsed {
                case .success(.help):
                    writeOutput("\r\u{1B}[2K> \(source)\n\(REPLMetaCommand.helpText)\n")
                case .success(.bindings):
                    let entries = interpreter.variables.keys.sorted().map { name in
                        "\(name) = \(interpreter.variables[name]?.description ?? "null")"
                    }
                    writeOutput(
                        "\r\u{1B}[2K> \(source)\n"
                            + (entries.isEmpty ? "(no bindings)" : entries.joined(separator: "\n"))
                            + "\n"
                    )
                case .success(.tasks):
                    let entries = interpreter.taskSnapshots().map { task in
                        "\(task.id.uuidString)  \(task.kind)  \(task.state)  \(task.name)"
                    }
                    writeOutput(
                        "\r\u{1B}[2K> \(source)\n"
                            + (entries.isEmpty ? "(no tasks)" : entries.joined(separator: "\n"))
                            + "\n"
                    )
                case .success(.showStack(let requested)):
                    let visible = sidebar.setEnabled(requested ?? !sidebar.enabled)
                    writeOutput(
                        "\r\u{1B}[2K> \(source)\nStack sidebar \(visible ? "on" : "off").\n"
                    )
                case .success(.stackWidth(let requested)):
                    if let requested {
                        guard let value = REPLStackSidebar.width(from: requested) else {
                            writeError("Stack width must be an integer or small, medium, large.\n")
                            break
                        }
                        do {
                            _ = try sidebar.setWidth(value)
                            sidebar.setEnabled(true)
                            writeOutput(
                                "\r\u{1B}[2K> \(source)\nStack width \(sidebar.width); sidebar on.\n"
                            )
                        } catch {
                            writeError("\(error)\n")
                        }
                    } else {
                        writeOutput(
                            "\r\u{1B}[2K> \(source)\nStack width \(sidebar.width).\n"
                        )
                    }
                case .success(.modules(let scope)):
                    writeOutput(
                        "\r\u{1B}[2K> \(source)\n"
                            + formatModuleListings(
                                interpreter.availableModules(), scope: scope,
                                interpreter: &interpreter
                            )
                            + "\n"
                    )
                case .success(.module(let name)):
                    writeOutput(
                        "\r\u{1B}[2K> \(source)\n"
                            + inspectModule(name, interpreter: &interpreter, exports: false)
                            + "\n"
                    )
                case .success(.exports(let name)):
                    writeOutput(
                        "\r\u{1B}[2K> \(source)\n"
                            + inspectModule(name, interpreter: &interpreter, exports: true)
                            + "\n"
                    )
                case .success(.source(let name)):
                    loadModuleForSource(name, interpreter: &interpreter)
                    let description = interpreter.sourceDescription(named: name)
                        ?? "No source found for \(name)."
                    writeOutput(
                        "\r\u{1B}[2K> \(source)\n"
                            + REPLStackDisplay.highlightedCommand(
                                description, enabled: terminal.supportsColor()
                            )
                            + "\n"
                    )
                case .success(.save(let requestedName)):
                    let name = requestedName ?? sessionName
                    guard let name else {
                        writeError("/save requires a session name for an unnamed session.\n")
                        break
                    }
                    do {
                        try saveCurrentSession(
                            interpreter, name: name, persistence: persistence
                        )
                        sessionName = name
                        writeOutput("\r\u{1B}[2K> \(source)\nSaved session \(name).\n")
                    } catch {
                        writeError("Unable to save session \(name): \(error)\n")
                    }
                case .success(.sessions):
                    do {
                        let names = try persistence.listSessions()
                        let lastName = try persistence.loadLastSession().flatMap {
                            try Interpreter.sessionName(in: $0)
                        }
                        let list = names.map {
                            $0 == lastName ? "\($0) (last)" : $0
                        }.joined(separator: "\n")
                        writeOutput(
                            "\r\u{1B}[2K> \(source)\n"
                                + (list.isEmpty ? "(no named sessions)" : list) + "\n"
                        )
                    } catch {
                        writeError("Unable to list sessions: \(error)\n")
                    }
                case .success(.delete(let name)):
                    do {
                        try persistence.deleteSession(name: name)
                        if sessionName == name { sessionName = nil }
                        writeOutput(
                            "\r\u{1B}[2K> \(source)\nDeleted session \(name).\n"
                        )
                    } catch {
                        writeError("Unable to delete session \(name): \(error)\n")
                    }
                case .success(.resume(let name)):
                    do {
                        try saveCurrentSession(
                            interpreter, name: sessionName, persistence: persistence
                        )
                        let restored = try Interpreter(
                            restoringSession: persistence.loadSession(name: name)
                        )
                        interpreter = restored
                        sessionName = name
                        try saveCurrentSession(
                            interpreter, name: name, persistence: persistence
                        )
                        pendingLines.removeAll()
                        writeOutput(
                            "\r\u{1B}[2K> \(source)\nResumed session \(name).\n"
                        )
                    } catch {
                        writeError("Unable to resume session \(name): \(error)\n")
                    }
                case .failure(let message):
                    writeError("\(message)\n")
                }
                redrawREPLLine(editor, sidebar: sidebar, interpreter: interpreter)
                continue
            }
            let sourceLines = pendingLines + [source]
            let joined = sourceLines.joined(separator: "\n")
            let completeness = SourceCompletenessChecker.classify(joined)
            if case .incomplete = completeness {
                pendingLines = sourceLines
                writeOutput(
                    "\r\u{1B}[2K"
                        + (sourceLines.count > 1 ? "... " : "> ")
                        + REPLStackDisplay.highlightedCommand(
                            source, enabled: terminal.supportsColor()
                        )
                        + "\n"
                )
                redrawREPLLine(
                    editor, sidebar: sidebar, interpreter: interpreter, prompt: "... "
                )
                continue
            }
            pendingLines.removeAll()
            editor.recordSubmission(joined)
            do { try persistence.saveHistory(editor.history) }
            catch { writeError("Unable to save REPL history: \(error)\n") }
            sidebar.clear()
            writeOutput(
                "\r\u{1B}[2K"
                    + (sourceLines.count > 1 ? "... " : "> ")
                    + REPLStackDisplay.highlightedCommand(
                        source, enabled: terminal.supportsColor()
                    )
                    + "\n"
            )
            let result = interpreter.executeInteractive(joined)
            displayREPLResult(
                result,
                interpreter: &interpreter,
                includeInlineStack: !sidebar.isVisible,
                colors: terminal.supportsColor()
            )
            do {
                try saveCurrentSession(
                    interpreter, name: sessionName, persistence: persistence
                )
            } catch {
                writeError("Unable to autosave REPL session: \(error)\n")
            }
            redrawREPLLine(editor, sidebar: sidebar, interpreter: interpreter)
        case .exit:
            writeOutput("\n")
            return
        }

    }
}

func saveCurrentSession(
    _ interpreter: Interpreter, name: String?,
    persistence: REPLPersistence
) throws {
    let data = try interpreter.sessionSnapshotData(name: name)
    if let name { try persistence.saveSession(data, name: name) }
    try persistence.saveLastSession(data)
}

func runSimpleREPL(interpreter: inout Interpreter) {
    while true {
        writeOutput("> ")
        guard let line = readLine() else {
            writeOutput("\n")
            return
        }
        if let parsed = REPLMetaCommand.parse(line) {
            switch parsed {
            case .success(.modules(let scope)):
                writeOutput(
                    formatModuleListings(
                        interpreter.availableModules(), scope: scope, interpreter: &interpreter
                    ) + "\n"
                )
            case .success(.module(let name)):
                writeOutput(inspectModule(name, interpreter: &interpreter, exports: false) + "\n")
            case .success(.exports(let name)):
                writeOutput(inspectModule(name, interpreter: &interpreter, exports: true) + "\n")
            case .success(.source(let name)):
                loadModuleForSource(name, interpreter: &interpreter)
                writeOutput(
                    (interpreter.sourceDescription(named: name) ?? "No source found for \(name).")
                        + "\n"
                )
            case .success(.showStack):
                writeOutput("The stack sidebar is available only on an interactive terminal.\n")
            case .success(.stackWidth):
                writeOutput("The stack sidebar is available only on an interactive terminal.\n")
            default:
                displayREPLResult(interpreter.executeInteractive(line), interpreter: &interpreter)
            }
            continue
        }
        displayREPLResult(interpreter.executeInteractive(line), interpreter: &interpreter)
    }
}

func formatModuleListings(
    _ listings: [REPLModuleListing], scope: String?,
    interpreter: inout Interpreter
) -> String {
    let selected = listings.filter { scope == nil || $0.origin == scope }
    guard !selected.isEmpty else { return "(no runes)" }
    return renderConsoleTable(
        headers: ["origin", "name"], rows: selected.map { [$0.origin, $0.name] },
        interpreter: &interpreter
    )
}

func inspectModule(
    _ name: String, interpreter: inout Interpreter, exports: Bool
) -> String {
    if interpreter.moduleInfo(named: name) == nil {
        let rootName = name.split(separator: ":").first.map(String.init) ?? name
        let available = interpreter.availableModules().filter { $0.name == rootName }
        let listing = available.first { $0.origin == "system" } ?? available.first
        guard let listing else { return "Rune \(name) is not available." }
        let command = listing.origin == "system" ? "&:\(rootName)" : "&\(rootName)"
        let result = interpreter.evaluate(command)
        if let error = result.error { return error.description }
    }
    guard let info = interpreter.moduleInfo(named: name) else {
        return "Rune \(name) is unavailable."
    }
    if !exports {
        return [
            "\(info.name)  (\(info.origin))",
            "location: \(info.location)",
            "exports: \(info.exports.count)"
        ].joined(separator: "\n")
    }
    if info.exports.isEmpty { return "\(info.name) has no exports." }
    return renderConsoleTable(
        headers: ["name", "kind", "summary"],
        rows: info.exports.map { [$0.name, $0.kind, $0.summary] },
        interpreter: &interpreter
    )
}

func loadModuleForSource(_ reference: String, interpreter: inout Interpreter) {
    guard let name = reference.split(separator: ":").first.map(String.init),
          interpreter.moduleInfo(named: name) == nil else { return }
    _ = inspectModule(name, interpreter: &interpreter, exports: false)
}

func renderConsoleTable(
    headers: [String], rows: [[String]], interpreter: inout Interpreter
) -> String {
    guard !rows.isEmpty else { return "(no rows)" }
    let result = interpreter.renderConsoleTable(headers: headers, rows: rows)
    if let error = result.error { return error.description }
    return result.output.trimmingCharacters(in: .newlines)
}

func redrawREPLLine(
    _ editor: REPLLineEditor, sidebar: REPLStackSidebar, interpreter: Interpreter,
    prompt: String = "> "
) {
    writeOutput("\r\u{1B}[2K\(prompt)")
    writeOutput(editor.displayTextBeforeCursor)
    writeOutput("\u{1B}7")
    writeOutput(editor.displayTextAfterCursor)
    writeOutput("\u{1B}[K\u{1B}8")
    sidebar.render(interpreter.stack)
}

func displayREPLResult(
    _ result: ExecutionResult, interpreter: inout Interpreter, includeInlineStack: Bool = true,
    colors: Bool = false
) {
    if !result.diagnostics.isEmpty {
        FileHandle.standardError.write(Data(result.diagnostics.utf8))
    }
    if !result.standardError.isEmpty {
        FileHandle.standardError.write(Data(result.standardError.utf8))
    }
    writeOutput(result.output)
    let values = interpreter.stack.map { value in
        let text = if case .string(let string) = value {
            String(reflecting: string)
        } else {
            value.description
        }
        return REPLStackDisplay.style(
            text, kind: REPLStackDisplay.colorKind(of: value), enabled: colors
        )
    }
    if includeInlineStack {
        writeOutput("stack: [\(values.joined(separator: ", "))]\n")
    }
    if let error = result.error { writeError(error.description) }
}

func standardInputIsTerminal() -> Bool {
    #if canImport(Darwin) || canImport(Glibc)
    return isatty(STDIN_FILENO) != 0
    #elseif canImport(WinSDK)
    var mode: DWORD = 0
    return GetConsoleMode(GetStdHandle(STD_INPUT_HANDLE), &mode) != 0
    #else
    return false
    #endif
}

let usage = """
Usage:
  sigils repl [--show-stack|--hide-stack] [--stack-width VALUE] [-- args ...]
  sigils repl --resume [options] [-- args ...]
  sigils repl --session NAME [options] [-- args ...]
  sigils session list          List named sessions
  sigils session delete NAME   Delete a named session
  sigils run <file|-> [-- args ...] Execute a UTF-8 file or STDIN
  sigils <file> [-- args ...]  Execute a UTF-8 file
  sigils - [-- args ...]        Execute STDIN
  sigils spec [paths ...]       Run YAML cases (defaults to language and bundled rune specs)
  sigils runes [paths ...]      List runes below the current directory and Grimoire
  sigils --version             Print the Sigils version
  sigils --help

Without arguments, start a REPL on a terminal, otherwise execute STDIN.
Spec paths may be YAML files, rune files with sibling .spec.yml files, or
directories; directories are searched recursively.
"""

func main() throws -> Bool {
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard let command = arguments.first else {
        if standardInputIsTerminal() { runREPL() }
        else { try runSource(readStandardInput(), processArguments: ["-"]) }
        return true
    }
    switch command {
    case "--help", "-h":
        guard arguments.count == 1 else { throw CLIError(description: usage) }
        writeOutput(usage + "\n")
    case "--version":
        guard arguments.count == 1 else { throw CLIError(description: usage) }
        writeOutput(
            "Sigils language \(SigilsVersion.language)\n"
                + "Sigils tooling \(SigilsVersion.tooling)\n"
        )
    case "repl":
        let separator = arguments.firstIndex(of: "--")
        var replOptions = separator.map { Array(arguments[..<$0]) } ?? arguments
        let processArguments = separator.map { ["--"] + Array(arguments[($0 + 1)...]) } ?? []
        var stackVisible = true
        var stackWidth = REPLStackSidebar.defaultWidth
        var cursor = 1
        while cursor < replOptions.count {
            switch replOptions[cursor] {
            case "--show-stack":
                stackVisible = true
                replOptions.remove(at: cursor)
            case "--hide-stack":
                stackVisible = false
                replOptions.remove(at: cursor)
            case "--stack-width":
                guard cursor + 1 < replOptions.count,
                      let value = REPLStackSidebar.width(from: replOptions[cursor + 1]),
                      (REPLStackSidebar.minimumWidth...REPLStackSidebar.maximumWidth)
                        .contains(value) else {
                    throw CLIError(
                        description: "--stack-width requires 20-80, small, medium, or large"
                    )
                }
                stackWidth = value
                replOptions.removeSubrange(cursor...cursor + 1)
            default:
                cursor += 1
            }
        }
        switch replOptions.count {
        case 1:
            startREPL(
                .fresh, processArguments: processArguments,
                stackVisible: stackVisible, stackWidth: stackWidth
            )
        case 2 where replOptions[1] == "--resume":
            startREPL(
                .resumeLast, processArguments: processArguments,
                stackVisible: stackVisible, stackWidth: stackWidth
            )
        case 3 where replOptions[1] == "--session":
            startREPL(
                .named(replOptions[2]), processArguments: processArguments,
                stackVisible: stackVisible, stackWidth: stackWidth
            )
        default:
            throw CLIError(description: usage)
        }
    case "session":
        guard arguments.count >= 2 else { throw CLIError(description: usage) }
        let persistence = try REPLPersistence()
        switch (arguments[1], arguments.count) {
        case ("list", 2):
            let names = try persistence.listSessions()
            let lastName = try persistence.loadLastSession().flatMap {
                try Interpreter.sessionName(in: $0)
            }
            for name in names {
                writeOutput(name + (name == lastName ? " (last)\n" : "\n"))
            }
        case ("delete", 3):
            try persistence.deleteSession(name: arguments[2])
            writeOutput("Deleted session \(arguments[2]).\n")
        default:
            throw CLIError(description: usage)
        }
    case "spec":
        let report = try SpecRunner.run(paths: arguments.count == 1
            ? ["Spec/TestCases", "Sources/Sigils/Resources/Grimoire"]
            : Array(arguments.dropFirst()))
        for result in report.results { writeOutput(result + "\n") }
        writeOutput("\(report.passed) passed, \(report.failed) failed; "
                    + "low confidence: \(report.lowPassed) passed, \(report.lowFailed) failed (non-blocking)\n")
        return report.failed == 0
    case "runes":
        try listRunes(extraPaths: Array(arguments.dropFirst()))
    case "run":
        guard arguments.count >= 2 else { throw CLIError(description: usage) }
        var argv = Array(arguments.dropFirst(2))
        if let separator = argv.firstIndex(of: "--") {
            argv.remove(at: separator)
        }
        try runFile(
            arguments[1],
            processArguments: [arguments[1]] + argv
        )
    default:
        var argv = Array(arguments.dropFirst())
        if let separator = argv.firstIndex(of: "--") {
            argv.remove(at: separator)
        }
        try runFile(command, processArguments: [command] + argv)
    }
    return true
}

func listRunes(extraPaths: [String]) throws {
    let manager = FileManager.default
    let cwd = URL(fileURLWithPath: manager.currentDirectoryPath, isDirectory: true)
    var roots = [cwd]
    if let environment = ProcessInfo.processInfo.environment["SIGILS_GRIMOIRE"] {
        roots.append(URL(fileURLWithPath: environment))
    }
    roots.append(cwd.appendingPathComponent("Grimoire", isDirectory: true))
    if let bundled = StandardLibrary.grimoireURL {
        roots.append(bundled)
    }
    roots += extraPaths.map { URL(fileURLWithPath: $0) }
    let runes = try RuneCatalog.discover(at: roots)
    guard !runes.isEmpty else {
        writeOutput("No runes found.\n")
        return
    }
    for rune in runes {
        let displayPath: String
        if rune.url.path.hasPrefix(cwd.path + "/") {
            displayPath = String(rune.url.path.dropFirst(cwd.path.count + 1))
        } else {
            displayPath = rune.url.path
        }
        writeOutput(displayPath + "\n")
        if let author = rune.metadata.author {
            writeOutput("  author: \(author)\n")
        }
        if let description = rune.metadata.description {
            writeOutput("  description: \(description)\n")
        }
        for usage in rune.metadata.usage {
            writeOutput("  usage: \(usage)\n")
        }
        if !rune.hasFrontmatter {
            writeOutput("  (no metadata)\n")
        }
    }
}

func runFile(_ path: String, processArguments: [String]) throws {
    if path == "-" {
        try runSource(readStandardInput(), processArguments: processArguments)
    }
    else {
        let file = URL(fileURLWithPath: path)
        try runSource(
            String(contentsOf: file, encoding: .utf8),
            importRoot: file.deletingLastPathComponent(),
            sourceURL: file.standardizedFileURL,
            allowsFrontmatter: file.pathExtension.lowercased() == "rune",
            standardInput: standardInputIsTerminal() ? "" : readStandardInput(),
            interactive: standardInputIsTerminal(),
            processArguments: processArguments
        )
    }
}

do {
    exit(try main() ? 0 : 1)
} catch {
    writeError(String(describing: error))
    exit(1)
}
