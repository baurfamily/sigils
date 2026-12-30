import Foundation
import Testing

@Test func cliReportsSeparateLanguageAndToolingVersions() throws {
    let executable = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("bin/sigils")
    let process = Process()
    process.executableURL = executable
    process.arguments = ["--version"]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = Pipe()
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    let text = String(
        decoding: output.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
    )
    #expect(text.range(
        of: #"^Sigils language [0-9]+\.[0-9]+\.[0-9]+\nSigils tooling [0-9]+\.[0-9]+\.[0-9]+\n$"#,
        options: .regularExpression
    ) != nil)
}

@Test func cliPassesScriptArgumentsAndEnvironmentIntoProcessRune() throws {
    let executable = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("bin/sigils")
    let fixture = FileManager.default.temporaryDirectory
        .appendingPathComponent("sigils-process-\(UUID().uuidString).rune")
    try """
    &:process
    &:console
    process:argv !console:print
    process:env^@"SIGILS_PROCESS_TEST" !console:print
    """.write(to: fixture, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: fixture) }

    func run(_ arguments: [String], stdin: String? = nil) throws -> String {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["SIGILS_PROCESS_TEST"] = "visible"
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        if let stdin {
            let input = Pipe()
            process.standardInput = input
            try process.run()
            try input.fileHandleForWriting.write(contentsOf: Data(stdin.utf8))
            try input.fileHandleForWriting.close()
        } else {
            try process.run()
        }
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return String(
            decoding: output.fileHandleForReading.readDataToEndOfFile(),
            as: UTF8.self
        )
    }

    let fileArguments = [fixture.path, "--name", "Ada"]
    let expectedFile = "[\(fileArguments.map { "\"\($0)\"" }.joined(separator: ", "))]\nvisible\n"
    #expect(try run(fileArguments) == expectedFile)
    #expect(try run(["run"] + fileArguments) == expectedFile)
    #expect(try run([fixture.path, "--", "--name", "Ada"]) == expectedFile)
    #expect(try run(["run", fixture.path, "--", "--name", "Ada"]) == expectedFile)

    let stdinProgram = """
    &:process
    &:console
    process:argv !console:print
    """
    #expect(try run([], stdin: stdinProgram) == "[\"-\"]\n")
    #expect(try run(["-", "--stdin"], stdin: stdinProgram) == "[\"-\", \"--stdin\"]\n")
    #expect(try run(["run", "-", "--stdin"], stdin: stdinProgram) == "[\"-\", \"--stdin\"]\n")
    #expect(try run(["-", "--", "--stdin"], stdin: stdinProgram) == "[\"-\", \"--stdin\"]\n")
    #expect(try run(["run", "-", "--", "--stdin"], stdin: stdinProgram) == "[\"-\", \"--stdin\"]\n")

    let replOutput = try run(
        ["repl", "--", "-f", "1", "--foo", "bar"],
        stdin: "&:process\nprocess:argv !console:print\n"
    )
    #expect(replOutput.contains("[\"--\", \"-f\", \"1\", \"--foo\", \"bar\"]\n"))
}
