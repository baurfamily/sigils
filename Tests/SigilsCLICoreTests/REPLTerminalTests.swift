#if canImport(Darwin)
import Darwin
import Foundation
import Testing

@Test func terminalREPLSupportsEditingHistoryCancellationAndRestoration() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = [
        "-q",
        "/dev/null",
        "/bin/sh",
        "-c",
        "\(executable) repl; stty -a",
    ]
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
        process.arguments = [
            "-q",
            "/dev/null",
            "/bin/sh",
            "-c",
            "stty rows 12 cols 120; env SIGILS_STATE_DIR=\(state.path) \(executable) repl",
        ]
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
    #expect(second.contains("> 1 2 +"))
}

@Test func terminalREPLCollectsAndExecutesMultilineSubmissions() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = [
        "-q",
        "/dev/null",
        "/bin/sh",
        "-c",
        "stty rows 12 cols 120; \(executable) repl",
    ]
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
    process.arguments = [
        "-q",
        "/dev/null",
        "/bin/sh",
        "-c",
        "stty rows 12 cols 120; \(executable) repl",
    ]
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
    process.arguments = [
        "-q",
        "/dev/null",
        "/bin/sh",
        "-c",
        "stty rows 12 cols 120; \(executable) repl",
    ]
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
    process.arguments = [
        "-q",
        "/dev/null",
        "/bin/sh",
        "-c",
        "stty rows 12 cols 120; \(executable) repl",
    ]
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
    process.arguments = [
        "-q",
        "/dev/null",
        "/bin/sh",
        "-c",
        "stty rows 12 cols 120; \(executable) repl",
    ]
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
    process.arguments = [
        "-q",
        "/dev/null",
        "/bin/sh",
        "-c",
        "stty rows 6 cols 120; \(executable) repl",
    ]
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
    process.arguments = [
        "-q",
        "/dev/null",
        "/bin/sh",
        "-c",
        "stty rows 12 cols 120; \(executable) repl",
    ]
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

@Test func wideSidebarUsesStudioValueColorsOnColorTerminals() throws {
    let executable = try repositoryRoot().appendingPathComponent("bin/sigils").path
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = [
        "-q",
        "/dev/null",
        "/bin/sh",
        "-c",
        "stty rows 12 cols 120; env -u NO_COLOR -u CLICOLOR FORCE_COLOR=1 TERM=xterm-256color \(executable) repl",
    ]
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
    process.arguments = [
        "-q",
        "/dev/null",
        "/bin/sh",
        "-c",
        "stty rows 12 cols 120; env NO_COLOR=1 FORCE_COLOR=1 TERM=xterm-256color \(executable) repl",
    ]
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

#endif
