import Foundation
import Testing
@testable import StudioCore

@Test func symbolScannerFindsDefinitionsBindingsAndRuneModules() {
    let url = URL(fileURLWithPath: "/project/math.rune")
    let symbols = ProjectSymbolIndex.scan(
        """
        {:double<1 2 * }>1
        {.:RequestMethod<(.get, .post)}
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
    #expect(symbols.contains { $0.name == "RequestMethod" && $0.kind == .enum && $0.isExported })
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

@Test func symbolScannerDistinguishesModuleExportsFromPrivateDefinitions() {
    let url = URL(fileURLWithPath: "/project/orders.rune")
    let symbols = ProjectSymbolIndex.scan(
        """
        {:total<1 1}
        {private .null}
        {#:Account<#{name:string} }
        {#private<#{name:string} }
        7 ->:limit
        8 ->value
        {#Container<#{name:string};
          {:method .null}
        }
        """,
        url: url
    )

    #expect(symbols.first { $0.name == "total" }?.isExported == true)
    #expect(symbols.first { $0.name == "total" }?.isTopLevel == true)
    #expect(symbols.first { $0.name == "private" }?.isExported == false)
    #expect(symbols.first { $0.name == "Account" }?.isExported == true)
    #expect(symbols.first { $0.name == "limit" }?.isExported == true)
    #expect(symbols.first { $0.name == "value" }?.isExported == false)
    #expect(symbols.first { $0.name == "method" }?.isTopLevel == false)
}

@Test func symbolScannerIndexesDeclaredAndRaisedErrors() {
    let url = URL(fileURLWithPath: "/project/reservations.rune")
    let symbols = ProjectSymbolIndex.scan(
        ##"""
        {$room-not-found<#(room:string)}
        {$capacity-exceeded<#(room:string)}
        {:reserve<2
          !$room-not-found#(room: "Pine")
          !$capacity-exceeded#(room: "Oak")
        }>1
        {:schedule<2 !reserve }>1
        """##,
        url: url
    )

    #expect(symbols.contains { $0.kind == .error && $0.name == "room-not-found" })
    #expect(symbols.contains { $0.kind == .error && $0.name == "capacity-exceeded" })
    #expect(
        symbols.first { $0.name == "reserve" }?.thrownErrors
            == ["capacity-exceeded", "room-not-found"]
    )
    #expect(
        symbols.first { $0.name == "schedule" }?.thrownErrors
            == ["capacity-exceeded", "room-not-found"]
    )
}

@Test func moduleCatalogListsNativeBundledAndProjectExports() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try Data(
        ##"""
        {$unavailable<#()}
        {:fail<0 !$unavailable#() }>1
        {:visible .null }
        {hidden .null}
        """##.utf8
    ).write(to: root.appendingPathComponent("greeting.rune"))

    let result = ProjectModuleIndex.build(at: root)

    #expect(result.modules.contains { $0.importName == "&greeting" })
    #expect(
        result.modules.first { $0.importName == "&greeting" }?.exports.map(\.name)
            == ["fail", "visible"]
    )
    #expect(
        result.modules.first { $0.importName == "&greeting" }?
            .exports.first { $0.name == "fail" }?.detail.contains("Raises unavailable") == true
    )
    #expect(result.modules.contains { $0.importName == "&:numbers" })
    #expect(result.modules.contains { $0.importName == "&:regex" })
    #expect(result.modules.contains { $0.importName == "&:math" })
    let http = try #require(result.modules.first { $0.importName == "&:http" })
    let server = try #require(http.children.first { $0.name == "server" })
    #expect(server.importName == "http:server")
    #expect(server.exports.contains { $0.name == "RequestShape" })
}

@Test func moduleImportScannerIgnoresCommentsStringsAndAliases() {
    let imports = ProjectModuleIndex.imports(
        in: """
        &:collections
        &ordering/OrderParser =>parser
        // &:ignored
        "&&:alsoIgnored"
        /&regexIgnored/
        /* &ignored */
        """
    )

    #expect(imports == ["&:collections", "&ordering/OrderParser"])
}
