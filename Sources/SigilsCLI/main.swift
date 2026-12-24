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
    standardInput: String = "", interactive: Bool = false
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
}

func readStandardInput() throws -> String {
    let data = try FileHandle.standardInput.readToEnd() ?? Data()
    guard let source = String(data: data, encoding: .utf8) else {
        throw CLIError(description: "STDIN must be UTF-8")
    }
    return source
}

func runREPL() {
    var interpreter = Interpreter()
    let preload = interpreter.executeInteractive("&:stack")
    if let error = preload.error {
        writeError("Unable to preload stack helpers: \(error.description)\n")
        return
    }
    writeOutput("Sigils REPL. Enter code; EOF exits.\n")
    if let terminal = REPLTerminal() {
        runTerminalREPL(using: terminal, interpreter: &interpreter)
    } else {
        runSimpleREPL(interpreter: &interpreter)
    }
}

func runTerminalREPL(using terminal: REPLTerminal, interpreter: inout Interpreter) {
    var editor = REPLLineEditor()
    var pendingLines: [String] = []
    var persistence: REPLPersistence?
    do {
        persistence = try REPLPersistence()
        if let history = try persistence?.loadHistory() {
            editor.loadHistory(history)
        }
    } catch {
        persistence = nil
        writeError("Unable to load REPL history: \(error)\n")
    }
    let sidebar = REPLStackSidebar(terminal: terminal)
    defer { terminal.restore() }
    defer { sidebar.clear() }
    redrawREPLLine(editor, sidebar: sidebar, interpreter: interpreter)
    while true {
        let input = terminal.readInput()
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
                switch parsed {
                case .success(.help):
                    writeOutput("\r\u{1B}[2K> \(source)\n\(REPLMetaCommand.helpText)\n")
                case .success:
                    writeOutput(
                        "\r\u{1B}[2K> \(source)\nSession persistence is not available yet.\n"
                    )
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
            if let persistence {
                do { try persistence.saveHistory(editor.history) }
                catch { writeError("Unable to save REPL history: \(error)\n") }
            }
            sidebar.clear()
            writeOutput(
                "\r\u{1B}[2K"
                    + (sourceLines.count > 1 ? "... " : "> ")
                    + REPLStackDisplay.highlightedCommand(
                        source, enabled: terminal.supportsColor()
                    )
                    + "\n"
            )
            displayREPLResult(
                interpreter.executeInteractive(joined),
                interpreter: &interpreter,
                includeInlineStack: !sidebar.isVisible,
                colors: terminal.supportsColor()
            )
            redrawREPLLine(editor, sidebar: sidebar, interpreter: interpreter)
        case .exit:
            writeOutput("\n")
            return
        }
    }
}

func runSimpleREPL(interpreter: inout Interpreter) {
    while true {
        writeOutput("> ")
        guard let line = readLine() else {
            writeOutput("\n")
            return
        }
        displayREPLResult(interpreter.executeInteractive(line), interpreter: &interpreter)
    }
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
  sigils repl                  Interactive, persistent stack
  sigils run <file|->           Execute a UTF-8 file or STDIN
  sigils <file>                 Execute a UTF-8 file
  sigils -                     Execute STDIN
  sigils spec [paths ...]       Run YAML cases (default: Spec/TestCases)
  sigils runes [paths ...]      List runes below the current directory and Grimoire
  sigils --help

Without arguments, start a REPL on a terminal, otherwise execute STDIN.
Spec paths may be YAML files, rune files with sibling .spec.yml files, or
directories; directories are searched recursively.
"""

func main() throws -> Bool {
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard let command = arguments.first else {
        if standardInputIsTerminal() { runREPL() }
        else { try runSource(readStandardInput()) }
        return true
    }
    switch command {
    case "--help", "-h":
        guard arguments.count == 1 else { throw CLIError(description: usage) }
        writeOutput(usage + "\n")
    case "repl":
        guard arguments.count == 1 else { throw CLIError(description: usage) }
        runREPL()
    case "spec":
        let report = try SpecRunner.run(paths: arguments.count == 1
                                       ? ["Spec/TestCases"] : Array(arguments.dropFirst()))
        for result in report.results { writeOutput(result + "\n") }
        writeOutput("\(report.passed) passed, \(report.failed) failed; "
                    + "low confidence: \(report.lowPassed) passed, \(report.lowFailed) failed (non-blocking)\n")
        return report.failed == 0
    case "runes":
        try listRunes(extraPaths: Array(arguments.dropFirst()))
    case "run":
        guard arguments.count == 2 else { throw CLIError(description: usage) }
        try runFile(arguments[1])
    default:
        guard arguments.count == 1 else { throw CLIError(description: usage) }
        try runFile(command)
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

func runFile(_ path: String) throws {
    if path == "-" { try runSource(readStandardInput()) }
    else {
        let file = URL(fileURLWithPath: path)
        try runSource(
            String(contentsOf: file, encoding: .utf8),
            importRoot: file.deletingLastPathComponent(),
            sourceURL: file.standardizedFileURL,
            allowsFrontmatter: file.pathExtension.lowercased() == "rune",
            standardInput: standardInputIsTerminal() ? "" : readStandardInput(),
            interactive: standardInputIsTerminal()
        )
    }
}

do {
    exit(try main() ? 0 : 1)
} catch {
    writeError(String(describing: error))
    exit(1)
}
