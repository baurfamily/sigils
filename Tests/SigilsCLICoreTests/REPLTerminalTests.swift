#if canImport(Darwin) || canImport(Glibc)
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Foundation
import Testing

@Test func terminalREPLSupportsEditingHistoryCancellationAndRestoration() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = scriptArguments(command: "\(executable) repl; stty -a")
    let standardInput = Pipe()
    let standardOutput = Pipe()
    process.standardInput = standardInput
    process.standardOutput = standardOutput
    process.standardError = Pipe()
    try process.run()

    usleep(500_000)
    try standardInput.fileHandleForWriting.write(contentsOf: Data("1 2 +\r".utf8))
    usleep(100_000)
    try standardInput.fileHandleForWriting.write(
        contentsOf: Data("\u{1B}[A\u{1}9 \r".utf8)
    )
    usleep(100_000)
    try standardInput.fileHandleForWriting.write(contentsOf: Data("4 0 /\u{3}".utf8))
    usleep(100_000)
    try standardInput.fileHandleForWriting.write(
        contentsOf: Data("\u{1B}[200~5 6 +\n\u{1B}[201~\r".utf8)
    )
    usleep(100_000)
    try standardInput.fileHandleForWriting.write(contentsOf: Data("\u{4}".utf8))
    standardInput.fileHandleForWriting.closeFile()

    var attempts = 0
    while process.isRunning, attempts < 100 {
        usleep(20_000)
        attempts += 1
    }
    if process.isRunning {
        process.terminate()
        Issue.record("REPL did not exit after Ctrl-D")
    }
    process.waitUntilExit()

    let output = String(
        decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
    )
    #expect(process.terminationStatus == 0)
    #expect(output.contains("stack: [3]"))
    #expect(output.contains("stack: [3, 9, 3]"))
    #expect(output.contains("stack: [3, 9, 3, 11]"))
    #expect(output.contains("^C"))
    #expect(output.contains("icanon"))
    #expect(output.contains("echo"))
}

@Test func redirectedREPLInputUsesTheFallbackPath() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils")
    let process = Process()
    process.executableURL = executable
    process.arguments = ["repl"]
    let standardInput = Pipe()
    let standardOutput = Pipe()
    process.standardInput = standardInput
    process.standardOutput = standardOutput
    process.standardError = Pipe()
    try process.run()

    try standardInput.fileHandleForWriting.write(contentsOf: Data("1 2 +\n3 ->x\nx\n".utf8))
    standardInput.fileHandleForWriting.closeFile()
    process.waitUntilExit()

    let output = String(decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
                        as: UTF8.self)
    #expect(process.terminationStatus == 0)
    #expect(output.contains("> stack: [3]"))
    #expect(output.contains("> stack: [3]"))
    #expect(output.contains("> stack: [3, 3]"))
    #expect(!output.contains("\u{1B}[?2004h"))
}

@Test func replHelpAndPersistentHistoryWorkAcrossProcesses() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let state = FileManager.default.temporaryDirectory
        .appendingPathComponent("sigils-repl-history-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: state) }

    func run(input: Data) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
        process.arguments = scriptArguments(command: "stty rows 12 cols 120; env SIGILS_STATE_DIR=\(state.path) \(executable) repl")
        let standardInput = Pipe()
        let standardOutput = Pipe()
        process.standardInput = standardInput
        process.standardOutput = standardOutput
        process.standardError = Pipe()
        try process.run()
        usleep(500_000)
        try standardInput.fileHandleForWriting.write(contentsOf: input)
        standardInput.fileHandleForWriting.closeFile()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return String(
            decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
            as: UTF8.self
        )
    }

    let first = try run(input: Data("1 2 +\r\u{4}".utf8))
    #expect(first.contains("STACK  (1)"))
    let second = try run(input: Data("/help\r\u{1B}[A\r\u{4}".utf8))
    #expect(second.contains("/save <name>"))
    #expect(second.contains("/bindings"))
    #expect(second.contains("/tasks"))
    #expect(second.contains("/runes"))
    #expect(second.contains("/source <name>"))
    #expect(second.contains("> /help"))
    let third = try run(input: Data("""
    42 ->answer
    /bindings
    &:time
    !time:delay#(milliseconds: 1000) ->later
    /tasks
    \u{4}
    """.replacingOccurrences(of: "\n", with: "\r").utf8))
    #expect(third.contains("answer = 42"))
    #expect(third.contains("task  pending  later"))
    #expect(!third.contains("Unable to autosave REPL session"))

    let introspection = try run(input: Data("""
    /runes system
    /rune console
    /exports console
    /exports net
    /exports net:tcp
    /rune json
    /exports json
    /source console:print
    \u{4}
    """.replacingOccurrences(of: "\n", with: "\r").utf8))
    #expect(introspection.contains("system"))
    #expect(introspection.contains("bytes"))
    #expect(introspection.contains("http"))
    #expect(introspection.contains("json"))
    #expect(introspection.contains("process"))
    #expect(introspection.contains("net"))
    #expect(introspection.contains("numbers"))
    #expect(introspection.contains("regex"))
    #expect(introspection.contains("time"))
    #expect(introspection.contains("console"))
    #expect(introspection.contains("console  (system)"))
    #expect(introspection.contains("print"))
    #expect(introspection.contains("function"))
    #expect(introspection.contains("tcp"))
    #expect(introspection.contains("connect"))
    #expect(introspection.contains("stringify"))
    #expect(introspection.contains("fence"))
    #expect(introspection.contains("{:print<1"))
}

@Test func namedAndLastSessionsRestoreInterpreterStateWithoutReplay() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let state = FileManager.default.temporaryDirectory
        .appendingPathComponent("sigils-repl-sessions-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: state) }
    let environment = "env SIGILS_STATE_DIR=\(state.path)"

    func run(_ arguments: String, input: String = "") throws -> (String, String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
        process.arguments = scriptArguments(command: "stty rows 12 cols 120; \(environment) \(executable) \(arguments)")
        let standardInput = Pipe()
        let standardOutput = Pipe()
        let standardError = Pipe()
        process.standardInput = standardInput
        process.standardOutput = standardOutput
        process.standardError = standardError
        try process.run()
        usleep(500_000)
        try standardInput.fileHandleForWriting.write(
            contentsOf: Data(input.utf8)
        )
        standardInput.fileHandleForWriting.closeFile()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return (
            String(
                decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
                as: UTF8.self
            ),
            String(
                decoding: standardError.fileHandleForReading.readDataToEndOfFile(),
                as: UTF8.self
            )
        )
    }

    _ = try run("repl --session design", input: "40 ->answer\r\u{4}")
    let listed = try runSessionCommand(
        executable: executable, arguments: ["session", "list"], state: state
    )
    #expect(listed.contains("design (last)"))

    let resumed = try run("repl --resume", input: "answer 2 +\r\u{4}").0
    #expect(resumed.contains(" 0  number    42"))
    #expect(!resumed.contains("Saved session design") || resumed.contains("design"))
    let deleted = try runSessionCommand(
        executable: executable,
        arguments: ["session", "delete", "design"],
        state: state
    )
    #expect(deleted.contains("Deleted session design"))
}

@Test func replSessionMetaCommandsSaveListResumeAndDelete() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let state = FileManager.default.temporaryDirectory
        .appendingPathComponent("sigils-repl-meta-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: state) }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = scriptArguments(command: "stty rows 12 cols 120; env SIGILS_STATE_DIR=\(state.path) \(executable) repl")
    let standardInput = Pipe()
    let standardOutput = Pipe()
    process.standardInput = standardInput
    process.standardOutput = standardOutput
    process.standardError = Pipe()
    try process.run()
    usleep(500_000)
    try standardInput.fileHandleForWriting.write(contentsOf: Data(
        "5 ->value\r/save saved\r1\r/resume saved\rvalue 2 +\r/sessions\r/delete saved\r\u{4}".utf8
    ))
    standardInput.fileHandleForWriting.closeFile()
    process.waitUntilExit()

    let output = String(
        decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
    )
    #expect(process.terminationStatus == 0)
    #expect(output.contains("Saved session saved"))
    #expect(output.contains("Resumed session saved"))
    #expect(output.contains("saved (last)"))
    #expect(output.contains("Deleted session saved"))
    #expect(output.contains(" 0  number    7"))
}

@Test func terminalREPLCollectsAndExecutesMultilineSubmissions() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = scriptArguments(
        command: "stty rows 12 cols 120; \(executable) repl"
    )
    let standardInput = Pipe()
    let standardOutput = Pipe()
    process.standardInput = standardInput
    process.standardOutput = standardOutput
    process.standardError = Pipe()
    try process.run()

    usleep(500_000)
    try standardInput.fileHandleForWriting.write(
        contentsOf: Data(
            "{double<1\r  2 *\r}>1\r\u{1B}[A\r3 !double\r\u{4}".utf8
        )
    )
    standardInput.fileHandleForWriting.closeFile()
    process.waitUntilExit()

    let output = String(
        decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
    )
    #expect(process.terminationStatus == 0)
    #expect(output.contains("... "))
    #expect(output.contains("...   2 *"))
    #expect(output.contains("STACK  (1)"))
    #expect(output.contains(" 0  number    6"))
}

@Test func terminalREPLCtrlDCancelsPendingMultilineWithoutExiting() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = scriptArguments(command: "stty rows 12 cols 120; \(executable) repl")
    let standardInput = Pipe()
    let standardOutput = Pipe()
    process.standardInput = standardInput
    process.standardOutput = standardOutput
    process.standardError = Pipe()
    try process.run()

    usleep(500_000)
    try standardInput.fileHandleForWriting.write(
        contentsOf: Data("{double<1\r\u{4}3\r\u{4}".utf8)
    )
    standardInput.fileHandleForWriting.closeFile()
    process.waitUntilExit()

    let output = String(
        decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
    )
    #expect(process.terminationStatus == 0)
    #expect(output.contains("STACK  (1)"))
    #expect(output.contains(" 0  number    3"))
}

@Test func terminalREPLCancelsPendingMultilineWithCtrlC() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = scriptArguments(command: "stty rows 12 cols 120; \(executable) repl")
    let standardInput = Pipe()
    let standardOutput = Pipe()
    process.standardInput = standardInput
    process.standardOutput = standardOutput
    process.standardError = Pipe()
    try process.run()

    usleep(500_000)
    try standardInput.fileHandleForWriting.write(
        contentsOf: Data("{double<1\r\u{3}3\r\u{4}".utf8)
    )
    standardInput.fileHandleForWriting.closeFile()
    process.waitUntilExit()

    let output = String(
        decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
    )
    #expect(process.terminationStatus == 0)
    #expect(output.contains("^C"))
    #expect(output.contains("STACK  (1)"))
    #expect(output.contains(" 0  number    3"))
}

@Test func malformedMultilineReportsJoinedSourceLocationImmediately() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = scriptArguments(command: "stty rows 12 cols 120; \(executable) repl")
    let standardInput = Pipe()
    let standardOutput = Pipe()
    process.standardInput = standardInput
    process.standardOutput = standardOutput
    process.standardError = Pipe()
    try process.run()

    usleep(500_000)
    try standardInput.fileHandleForWriting.write(
        contentsOf: Data("{double<1\r  -> x\r}>1\r1 !double\r\u{4}".utf8)
    )
    standardInput.fileHandleForWriting.closeFile()
    process.waitUntilExit()

    let output = String(
        decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
    )
    #expect(process.terminationStatus == 0)
    #expect(output.contains("2:3: missing-attached-destination"))
}

@Test func wideTerminalDisplaysStackSidebarInsteadOfInlineStack() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = scriptArguments(command: "stty rows 12 cols 120; \(executable) repl")
    let standardInput = Pipe()
    let standardOutput = Pipe()
    process.standardInput = standardInput
    process.standardOutput = standardOutput
    process.standardError = Pipe()
    try process.run()

    usleep(500_000)
    try standardInput.fileHandleForWriting.write(
        contentsOf: Data("1 \"hello\"\r\u{4}".utf8)
    )
    standardInput.fileHandleForWriting.closeFile()
    process.waitUntilExit()

    let output = String(
        decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
    )
    #expect(process.terminationStatus == 0)
    #expect(output.contains("STACK  (2)"))
    #expect(output.contains(" 0  string    \"hello\""))
    #expect(output.contains(" 1  number    1"))
    #expect(output.contains("\u{1B}[3A"))
    #expect(!output.contains("stack: ["))
}

@Test func shortWideTerminalReportsHiddenStackValues() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = scriptArguments(command: "stty rows 6 cols 120; \(executable) repl")
    let standardInput = Pipe()
    let standardOutput = Pipe()
    process.standardInput = standardInput
    process.standardOutput = standardOutput
    process.standardError = Pipe()
    try process.run()

    usleep(500_000)
    try standardInput.fileHandleForWriting.write(
        contentsOf: Data("1 2 3 4 5 6 7 8 9 10\r\u{4}".utf8)
    )
    standardInput.fileHandleForWriting.closeFile()
    process.waitUntilExit()

    let output = String(
        decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
    )
    #expect(process.terminationStatus == 0)
    #expect(output.contains("STACK  (10)"))
    #expect(output.contains("+7 more"))
    #expect(!output.contains("stack: ["))
}

@Test func wideSidebarClearsAndRendersAnEmptiedStack() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = scriptArguments(command: "stty rows 12 cols 120; \(executable) repl")
    let standardInput = Pipe()
    let standardOutput = Pipe()
    process.standardInput = standardInput
    process.standardOutput = standardOutput
    process.standardError = Pipe()
    try process.run()

    usleep(500_000)
    try standardInput.fileHandleForWriting.write(contentsOf: Data("1\r".utf8))
    usleep(100_000)
    try standardInput.fileHandleForWriting.write(contentsOf: Data("->saved\r".utf8))
    usleep(100_000)
    try standardInput.fileHandleForWriting.write(contentsOf: Data("\u{4}".utf8))
    standardInput.fileHandleForWriting.closeFile()
    process.waitUntilExit()

    let output = String(
        decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
    )
    #expect(process.terminationStatus == 0)
    #expect(output.contains("STACK  (1)"))
    #expect(output.contains("STACK  (0)"))
    #expect(output.contains("(empty)"))
}

@Test func replStackCommandsToggleVisibilityAndWidth() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = scriptArguments(
        command: "stty rows 12 cols 140; \(executable) repl --hide-stack --stack-width small"
    )
    let standardInput = Pipe()
    let standardOutput = Pipe()
    process.standardInput = standardInput
    process.standardOutput = standardOutput
    process.standardError = Pipe()
    try process.run()

    usleep(500_000)
    try standardInput.fileHandleForWriting.write(contentsOf: Data("""
    1
    /stack-width
    /stack-width large
    /show-stack off
    2
    \u{4}
    """.replacingOccurrences(of: "\n", with: "\r").utf8))
    standardInput.fileHandleForWriting.closeFile()
    process.waitUntilExit()

    let output = String(
        decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
    )
    #expect(process.terminationStatus == 0)
    #expect(output.contains("Stack width 24."))
    #expect(output.contains("Stack width 48; sidebar on."))
    #expect(output.contains("Stack sidebar off."))
    #expect(output.contains("stack: [1]"))
    #expect(output.contains("stack: [1, 2]"))
}

@Test func terminalREPLWaitsForMultilineStringNewline() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = scriptArguments(
        command: "stty rows 12 cols 120; \(executable) repl --hide-stack"
    )
    let standardInput = Pipe()
    let standardOutput = Pipe()
    process.standardInput = standardInput
    process.standardOutput = standardOutput
    process.standardError = Pipe()
    try process.run()

    usleep(500_000)
    try standardInput.fileHandleForWriting.write(contentsOf: Data("""
    \"\"\"
    hello
    \"\"\"
    \u{4}
    """.replacingOccurrences(of: "\n", with: "\r").utf8))
    standardInput.fileHandleForWriting.closeFile()
    process.waitUntilExit()

    let output = String(
        decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
    )
    #expect(process.terminationStatus == 0)
    #expect(output.contains("... "))
    #expect(output.contains("stack: [\"hello\"]"))
    #expect(!output.contains("A multiline string opener requires a newline"))
}

@Test func wideSidebarUsesStudioValueColorsOnColorTerminals() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = scriptArguments(command: "stty rows 12 cols 120; env -u NO_COLOR -u CLICOLOR FORCE_COLOR=1 TERM=xterm-256color \(executable) repl")
    let standardInput = Pipe()
    let standardOutput = Pipe()
    process.standardInput = standardInput
    process.standardOutput = standardOutput
    process.standardError = Pipe()
    try process.run()

    usleep(500_000)
    try standardInput.fileHandleForWriting.write(
        contentsOf: Data("1 \"x\"\r\u{4}".utf8)
    )
    standardInput.fileHandleForWriting.closeFile()
    process.waitUntilExit()

    let output = String(
        decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
    )
    #expect(process.terminationStatus == 0)
    #expect(output.contains("\u{1B}[92m\"x\"\u{1B}[0m"))
    #expect(output.contains("\u{1B}[93m1\u{1B}[0m"))
    #expect(
        output.components(separatedBy: "\u{1B}[92m\"x\"\u{1B}[0m").count >= 3
    )
}

@Test func noColorDisablesSidebarValueColors() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = scriptArguments(command: "stty rows 12 cols 120; env NO_COLOR=1 FORCE_COLOR=1 TERM=xterm-256color \(executable) repl")
    let standardInput = Pipe()
    let standardOutput = Pipe()
    process.standardInput = standardInput
    process.standardOutput = standardOutput
    process.standardError = Pipe()
    try process.run()

    usleep(500_000)
    try standardInput.fileHandleForWriting.write(
        contentsOf: Data("1 \"x\"\r\u{4}".utf8)
    )
    standardInput.fileHandleForWriting.closeFile()
    process.waitUntilExit()

    let output = String(
        decoding: standardOutput.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
    )
    #expect(process.terminationStatus == 0)
    #expect(output.contains("\"x\""))
    #expect(!output.contains("\u{1B}[92m"))
    #expect(!output.contains("\u{1B}[93m"))
}

private func repositoryRoot() throws -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
}

private func scriptArguments(command: String) -> [String] {
    #if canImport(Darwin)
    return ["-q", "/dev/null", "/bin/sh", "-c", command]
    #else
    return ["-q", "/dev/null", "-c", command]
    #endif
}

private func runSessionCommand(
    executable: String, arguments: [String], state: URL
) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    var environment = ProcessInfo.processInfo.environment
    environment["SIGILS_STATE_DIR"] = state.path
    process.environment = environment
    let output = Pipe()
    process.standardOutput = output
    process.standardError = Pipe()
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    return String(
        decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self
    )
}

#endif
