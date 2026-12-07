import Foundation
import Testing
@testable import StudioCore

@Test func symbolScannerFindsDefinitionsBindingsAndRuneModules() {
    let url = URL(fileURLWithPath: "/project/math.rune")
    let symbols = ProjectSymbolIndex.scan(
        """
        {:double<1 2 * }>1
        {#Account<#(name:string);
          {:describe name !print}
        }
        5 ->amount
        6 ->?optional
        "->ignored"
        """,
        url: url
    )
    #expect(symbols.contains { $0.name == "math" && $0.kind == .module })
    #expect(symbols.contains { $0.name == "double" && $0.kind == .function })
    #expect(symbols.contains { $0.name == "Account" && $0.kind == .struct })
    #expect(symbols.contains { $0.name == "describe" && $0.kind == .method })
    #expect(symbols.contains { $0.name == "amount" && $0.kind == .variable })
    #expect(symbols.contains { $0.name == "optional" && $0.kind == .variable })
    #expect(!symbols.contains { $0.name == "ignored" })
    #expect(symbols.first { $0.name == "double" }?.line == 1)
}

@Test func projectIndexSkipsUnsupportedFilesAndReportsInvalidText() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try Data("{:greet .null }".utf8).write(to: root.appendingPathComponent("main.sigils"))
    try Data([0xff, 0x00]).write(to: root.appendingPathComponent("binary.rune"))
    try Data("ignored".utf8).write(to: root.appendingPathComponent("notes.txt"))

    let result = ProjectSymbolIndex.build(at: root)
    #expect(result.symbols.contains { $0.name == "greet" })
    #expect(!result.symbols.contains { $0.name == "ignored" })
    #expect(result.errors.count == 1)
    #expect(result.errors[0].contains("binary.rune"))
}

@Test func projectCandidatesIncludeStableDefinitionLocations() {
    let root = URL(fileURLWithPath: "/project")
    let symbol = StudioSymbol(
        name: "double", kind: .function,
        url: root.appendingPathComponent("Sources/math.rune"),
        line: 4, column: 3, range: NSRange(location: 20, length: 6)
    )
    let candidate = symbol.completionCandidate(relativeTo: root)
    #expect(candidate.label == "double")
    #expect(candidate.kind == .function)
    #expect(candidate.detail == "Sources/math.rune:4")
    #expect(candidate.documentation?.contains("line 4") == true)
}
