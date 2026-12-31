import Combine
import Foundation
import StudioCore
import Testing
@testable import SigilsStudio

@Test @MainActor func workspaceOpensDistinctTabsAndSavesToDisk() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let first = directory.appendingPathComponent("first.sigils")
    let second = directory.appendingPathComponent("second.rune")
    try Data("first".utf8).write(to: first)
    try Data("second".utf8).write(to: second)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(first)
    workspace.open(second)
    workspace.open(first)
    #expect(workspace.documents.count == 2)
    let document = try #require(workspace.activeDocument)
    document.text = "modified"
    #expect(document.isDirty)
    #expect(workspace.save(document))
    #expect(!document.isDirty)
    #expect(try String(contentsOf: first, encoding: .utf8) == "modified")
    #expect(workspace.documents[1].text == "second")
}

@Test @MainActor func workspacePreviewTabsReplaceUntilPinned() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let first = directory.appendingPathComponent("first.sigils")
    let second = directory.appendingPathComponent("second.sigils")
    let third = directory.appendingPathComponent("third.sigils")
    try Data("1".utf8).write(to: first)
    try Data("2".utf8).write(to: second)
    try Data("3".utf8).write(to: third)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.preview(first)
    #expect(workspace.documents.map(\.id) == [first])
    #expect(workspace.activeDocument?.isPreview == true)
    workspace.preview(second)
    #expect(workspace.documents.map(\.id) == [second])
    workspace.activeDocument?.text = "22"
    #expect(workspace.activeDocument?.isPreview == false)
    workspace.preview(third)
    #expect(workspace.documents.map(\.id) == [second, third])
    workspace.open(third, pinned: true)
    #expect(workspace.documents.last?.isPreview == false)
    workspace.preview(first)
    #expect(workspace.documents.map(\.id) == [second, third, first])
    #expect(workspace.documents.last?.isPreview == true)
}

@Test @MainActor func workspaceRestoresPreviousProjectAndDocuments() throws {
    let defaults = UserDefaults.standard
    let keys = [
        "SigilsStudio.projectURL",
        "SigilsStudio.openDocuments",
        "SigilsStudio.activeDocument",
    ]
    for key in keys { defaults.removeObject(forKey: key) }
    defer { for key in keys { defaults.removeObject(forKey: key) } }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let first = directory.appendingPathComponent("first.sigils")
    let second = directory.appendingPathComponent("second.sigils")
    try Data("1".utf8).write(to: first)
    try Data("2".utf8).write(to: second)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(first)
    workspace.preview(second)
    workspace.activate(second)
    let restored = WorkspaceModel()
    #expect(restored.root == directory.standardizedFileURL)
    #expect(restored.documents.map(\.id) == [first, second])
    #expect(restored.activeID == second)
    #expect(restored.documents.last?.isPreview == true)
}

@Test @MainActor func workspaceRejectsInvalidTextWithoutOpeningATab() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("binary.dat")
    try Data([0xff, 0x00]).write(to: file)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(file)
    #expect(workspace.documents.isEmpty)
    #expect(workspace.error != nil)
}

@Test @MainActor func workspaceDebugConsoleManipulatesTheRunState() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("main.sigils")
    try Data("1".utf8).write(to: file)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(file)
    let document = try #require(workspace.activeDocument)
    document.text = "42"
    workspace.runActive()
    document.text = "99"
    for await running in workspace.$isRunning.values where !running { break }
    let run = try #require(workspace.lastRun)
    #expect(run.source == "42")
    #expect(run.result.stack.map(\.text) == ["42"])
    #expect(document.isDirty)
    #expect(try String(contentsOf: file, encoding: .utf8) == "1")

    workspace.consoleInput = "8 +"
    workspace.submitConsole()
    for await running in workspace.$isConsoleRunning.values where !running { break }
    #expect(workspace.consoleResult?.stack.map(\.text) == ["50"])
    #expect(workspace.lastRun?.result.stack.map(\.text) == ["42"])
    workspace.resetConsole()
    for await running in workspace.$isConsoleRunning.values where !running { break }
    #expect(workspace.consoleResult?.stack.map(\.text) == ["42"])
}

@Test @MainActor func workspaceRunAcceptsInteractiveInput() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("interactive.sigils")
    try Data("&:console\n\"Your guess: \" !console:prompt ->guess\nguess !console:print".utf8)
        .write(to: file)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(file)
    workspace.runActive()
    while !workspace.isAwaitingRunInput { await Task.yield() }
    #expect(workspace.consoleTranscript.contains("Your guess: "))
    workspace.consoleInput = "42"
    workspace.submitConsole()
    while workspace.isRunning { await Task.yield() }
    #expect(workspace.lastRun?.result.output == "Your guess: 42\n")
    #expect(workspace.lastRun?.result.diagnostic == nil)
    #expect(workspace.consoleTranscript.contains("Your guess: 42\n"))
    workspace.consoleInput = "1 +"
    workspace.submitConsole()
    while workspace.isConsoleRunning { await Task.yield() }
    workspace.resetConsole()
    while workspace.isConsoleRunning { await Task.yield() }
    #expect(workspace.consoleResult?.output == "Your guess: 42\n")
    #expect(workspace.consoleResult?.diagnostic == nil)
}

@Test @MainActor func workspaceRunsProjectInvokeWithoutSwitchingActiveTab() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let main = directory.appendingPathComponent("invoke.sigils")
    let other = directory.appendingPathComponent("other.sigils")
    try Data("20 22 +".utf8).write(to: main)
    try Data("99".utf8).write(to: other)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(other)

    #expect(workspace.canRunProject)
    workspace.runProject()
    while workspace.isRunning { await Task.yield() }

    #expect(workspace.activeID == other)
    #expect(workspace.lastRun?.url == main)
    #expect(workspace.lastRun?.result.stack.map(\.text) == ["42"])
}

@Test @MainActor func workspaceRunsUnsavedProjectInvokeContent() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let main = directory.appendingPathComponent("invoke.sigils")
    try Data("1".utf8).write(to: main)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(main)
    workspace.activeDocument?.text = "40 2 +"

    workspace.runProject()
    while workspace.isRunning { await Task.yield() }

    #expect(workspace.lastRun?.result.stack.map(\.text) == ["42"])
}

@Test @MainActor func workspaceCanStopAWaitingRun() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("interactive.sigils")
    try Data("&:console\n\"> \" !console:prompt".utf8).write(to: file)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(file)
    workspace.runActive()
    while !workspace.isAwaitingRunInput { await Task.yield() }
    workspace.stopRun()
    #expect(workspace.canRun)
    for _ in 0..<100 where !workspace.consoleTranscript.contains("[Run stopped]") {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(!workspace.isAwaitingRunInput)
    #expect(workspace.consoleTranscript.contains("[Run stopped]"))
}

@Test @MainActor func workspaceOpensImportedErrorAtDiagnosticLocation() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let main = directory.appendingPathComponent("main.sigils")
    let broken = directory.appendingPathComponent("broken.rune")
    try Data("&broken\n!broken:run".utf8).write(to: main)
    try Data("{:run<0\n  !missing\n}>1".utf8).write(to: broken)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(main)
    workspace.runActive()
    while workspace.isRunning { await Task.yield() }
    let result = try #require(workspace.lastRun?.result)
    #expect(result.diagnosticURL == broken.standardizedFileURL)
    #expect(result.diagnosticLine == 2)
    #expect(result.diagnosticColumn == 3)

    workspace.navigateToDiagnostic(result)
    let document = try #require(workspace.activeDocument)
    #expect(document.id == broken.standardizedFileURL)
    #expect(document.position.selections.first == NSRange(location: 10, length: 0))
    #expect(document.position.verticalScrollPosition == 0)

    document.text = String(repeating: "line\n", count: 30)
    let deepResult = ScriptRun.snapshot(
        stack: [], output: "", diagnostic: "deep error",
        diagnosticURL: broken, diagnosticLine: 28, diagnosticColumn: 1
    )
    workspace.navigateToDiagnostic(deepResult)
    #expect(document.position.verticalScrollPosition > 0)
}

@Test @MainActor func workspaceTracksDebugCursorAndInvalidatesAfterEdits() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("main.sigils")
    try Data("1\n2\n3".utf8).write(to: file)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(file)
    let document = try #require(workspace.activeDocument)
    workspace.startDebug()
    while workspace.debugSnapshot == nil { await Task.yield() }
    #expect(workspace.debugSnapshot?.nextLine == 1)
    workspace.stepDebug()
    while workspace.isDebugRunning { await Task.yield() }
    #expect(workspace.debugSnapshot?.nextLine == 2)
    #expect(!workspace.debugIsStale)
    document.text = "99\n2\n3"
    #expect(workspace.debugIsStale)
    #expect(!workspace.canStepDebug)
    workspace.stopDebug()
    #expect(workspace.debugSnapshot != nil)
    #expect(!workspace.canStopDebug)
    #expect(!workspace.canStepDebug)
}

@Test @MainActor func workspaceDebugConsoleEvaluatesACopyOfPausedState() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("main.sigils")
    try Data("1\n2\n+".utf8).write(to: file)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(file)

    workspace.startDebug()
    while workspace.debugSnapshot == nil { await Task.yield() }
    workspace.stepDebug()
    while workspace.isDebugRunning { await Task.yield() }
    #expect(workspace.debugSnapshot?.result.stack.map(\.text) == ["1"])
    #expect(workspace.canSubmitConsole)

    workspace.consoleInput = "10 +"
    workspace.submitConsole()
    while workspace.isConsoleRunning { await Task.yield() }
    #expect(workspace.consoleResult?.stack.map(\.text) == ["11"])
    #expect(workspace.debugSnapshot?.result.stack.map(\.text) == ["1"])

    workspace.stepDebug()
    while workspace.isDebugRunning { await Task.yield() }
    #expect(workspace.debugSnapshot?.result.stack.map(\.text) == ["2", "1"])
    #expect(workspace.consoleMode == .run)
}

@Test @MainActor func workspaceConsoleAcceptsStandaloneCommandsBeforeRun() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("main.sigils")
    try Data("1".utf8).write(to: file)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(file)

    #expect(workspace.lastRun == nil)
    #expect(workspace.canSubmitConsole)
    workspace.consoleInput = "20 22 +"
    workspace.submitConsole()
    while workspace.isConsoleRunning { await Task.yield() }

    #expect(workspace.consoleResult?.stack.map(\.text) == ["42"])
    #expect(workspace.consoleTranscript.contains("> 20 22 +"))
}

@Test @MainActor func workspaceEnablesStepOutOnlyInsideCalls() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("main.sigils")
    try Data("{:double<1 2 * }>1\n4 !double".utf8).write(to: file)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(file)
    workspace.startDebug()
    while workspace.debugSnapshot == nil { await Task.yield() }
    workspace.stepDebug()
    while workspace.isDebugRunning { await Task.yield() }
    workspace.stepDebug()
    while workspace.isDebugRunning { await Task.yield() }
    #expect(!workspace.canStepOutDebug)
    workspace.stepIntoDebug()
    while workspace.isDebugRunning { await Task.yield() }
    #expect(workspace.canStepOutDebug)
    #expect(workspace.debugSnapshot?.callStack == ["double"])
    workspace.stepOutDebug()
    while workspace.isDebugRunning { await Task.yield() }
    #expect(!workspace.canStepOutDebug)
    #expect(workspace.debugSnapshot?.isFinished == true)
}

@Test @MainActor func workspaceOpensImportedSourceWhileDebugging() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let library = directory.appendingPathComponent("mathy.rune")
    try Data("{:double<1 2 * }>1".utf8).write(to: library)
    let main = directory.appendingPathComponent("main.sigils")
    try Data("&mathy\n5 !mathy:double".utf8).write(to: main)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(main)
    workspace.startDebug()
    while workspace.debugSnapshot == nil { await Task.yield() }
    workspace.stepDebug()
    while workspace.isDebugRunning { await Task.yield() }
    workspace.stepDebug()
    while workspace.isDebugRunning { await Task.yield() }
    workspace.stepIntoDebug()
    while workspace.isDebugRunning { await Task.yield() }
    #expect(workspace.debugSnapshot?.sourceURL == library)
    #expect(workspace.activeID == library)
    #expect(workspace.documents.contains { $0.id == library })
}

@Test @MainActor func workspaceIndexesProjectSymbolsAndNavigatesDefinitions() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let main = directory.appendingPathComponent("main.sigils")
    let library = directory.appendingPathComponent("math.rune")
    try Data("1".utf8).write(to: main)
    try Data("{:double<1 2 * }>1".utf8).write(to: library)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    while workspace.isIndexing { await Task.yield() }
    let symbol = try #require(workspace.projectSymbols.first { $0.name == "double" })
    #expect(workspace.projectSymbols.contains { $0.name == "math" && $0.kind == .module })
    workspace.navigate(to: symbol)
    #expect(workspace.activeID == library)
    #expect(workspace.activeDocument?.position.selections.first == symbol.range)
}

@Test @MainActor func workspaceRefreshesProjectSymbolsAfterSaving() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("main.sigils")
    try Data("{:before .null }".utf8).write(to: file)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    while workspace.isIndexing { await Task.yield() }
    workspace.open(file)
    let document = try #require(workspace.activeDocument)
    document.text = "{:after .null }"
    #expect(workspace.save(document))
    #expect(!workspace.projectSymbols.contains { $0.name == "before" })
    #expect(workspace.projectSymbols.contains { $0.name == "after" })
}

@Test @MainActor func workspaceRefreshesIndexAfterExternalFileChanges() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("library.rune")
    try Data("{:before .null }".utf8).write(to: file)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    while workspace.isIndexing { await Task.yield() }
    try Data("{:after .null }".utf8).write(to: file)
    let modified = Date(timeIntervalSinceNow: 60)
    try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
    workspace.refresh()
    while workspace.isIndexing { await Task.yield() }
    #expect(workspace.projectSymbols.contains { $0.name == "after" })
    #expect(!workspace.projectSymbols.contains { $0.name == "before" })
}

@Test @MainActor func workspaceExposesStaticDefinitionsBeforeRun() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("""
    {:greet "hello" }
    {#Person<#(name:string);
      {:name name}
    }
    """.utf8).write(to: directory.appendingPathComponent("main.sigils"))
    try Data("{:double<1 2 * }>1".utf8).write(
        to: directory.appendingPathComponent("math.rune")
    )
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    while workspace.isIndexing { await Task.yield() }
    #expect(workspace.lastRun == nil)
    #expect(workspace.definitionSymbols.contains { $0.name == "greet" && $0.kind == .function })
    #expect(workspace.definitionSymbols.contains { $0.name == "Person" && $0.kind == .struct })
    #expect(workspace.definitionSymbols.contains { $0.name == "name" && $0.kind == .method })
    #expect(workspace.definitionSymbols.contains { $0.name == "math" && $0.kind == .module })
    #expect(workspace.definitionSymbols.contains { $0.name == "double" && $0.kind == .function })
}

@Test @MainActor func workspaceCatalogsAvailableModulesAndActiveImports() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let main = directory.appendingPathComponent("main.sigils")
    try Data("&:math".utf8).write(to: main)
    try Data("{:double<1 2 * }>1".utf8).write(
        to: directory.appendingPathComponent("geometry.rune")
    )

    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(main)
    for _ in 0..<100
        where !workspace.modules.contains(where: { $0.importName == "&geometry" }) {
        try await Task.sleep(for: .milliseconds(10))
    }

    #expect(workspace.modules.contains { $0.importName == "&geometry" })
    #expect(workspace.modules.contains { $0.importName == "&:math" })
    #expect(
        workspace.modules.first { $0.importName == "&geometry" }?
            .exports.map(\.name) == ["double"]
    )
    #expect(workspace.importedModules == ["&:math"])
}

@Test @MainActor func workspaceIndentsAndOutdentsSelectedLines() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let main = directory.appendingPathComponent("main.sigils")
    try Data("one\ntwo\nthree".utf8).write(to: main)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(main)
    let document = try #require(workspace.activeDocument)
    #expect(workspace.canRun)
    document.position.selections = [NSRange(location: 2, length: 6)]

    workspace.indentActiveDocument()
    #expect(workspace.canRun)
    #expect(document.text == "  one\n  two\nthree")
    #expect(document.position.selections == [NSRange(location: 4, length: 8)])

    workspace.outdentActiveDocument()
    #expect(workspace.canRun)
    #expect(document.text == "one\ntwo\nthree")
    #expect(document.position.selections == [NSRange(location: 2, length: 6)])
}

@Test func studioIndentationTracksSigilsNesting() {
    let openFunction = "  {:example<1"
    #expect(
        StudioIndentation.indentation(
            in: openFunction, at: (openFunction as NSString).length
        ) == "  "
    )
    let closedNesting = "  (\n    (1, 2)\n  )"
    #expect(
        StudioIndentation.indentation(
            in: closedNesting, at: (closedNesting as NSString).length
        ) == ""
    )
    let retainedIndent = "  | 1 2 |< (\n    ->value"
    #expect(
        StudioIndentation.indentation(
            in: retainedIndent, at: (retainedIndent as NSString).length
        ) == "    "
    )
}

@Test func studioSmartBackspaceUsesTwoColumnTabStops() {
    #expect(
        StudioIndentation.backspaceRange(in: "    value", at: 4)
            == NSRange(location: 2, length: 2)
    )
    #expect(
        StudioIndentation.backspaceRange(in: "   value", at: 3)
            == NSRange(location: 2, length: 1)
    )
    #expect(
        StudioIndentation.backspaceRange(in: "\t  value", at: 3)
            == NSRange(location: 1, length: 2)
    )
    #expect(StudioIndentation.backspaceRange(in: "  value", at: 7) == nil)
}

@Test func studioClosingDelimiterAlignsWithOpeningDelimiter() {
    let function = "  {:example<1\n    value\n    "
    #expect(
        StudioIndentation.closingIndentation(
            in: function, at: (function as NSString).length, closing: "}"
        ) == "  "
    )
    let nested = "  {:example<1\n    #(name:\n      \"Ada\"\n    "
    #expect(
        StudioIndentation.closingIndentation(
            in: nested, at: (nested as NSString).length, closing: ")"
        ) == "    "
    )
    #expect(
        StudioIndentation.closingIndentation(
            in: "  (value)    ", at: 13, closing: ")"
        ) == nil
    )
    #expect(
        StudioIndentation.closingIndentation(
            in: "  (\n    [value\n    ",
            at: 20,
            closing: ")"
        ) == nil
    )
}

@Test @MainActor func workspaceInsertsIndentedNewlineAtCursor() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let main = directory.appendingPathComponent("main.sigils")
    try Data("  (1, 2)".utf8).write(to: main)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(main)
    let document = try #require(workspace.activeDocument)
    document.position.selections = [NSRange(location: 8, length: 0)]

    workspace.insertIndentedNewlineInActiveDocument()

    #expect(document.text == "  (1, 2)\n")
    #expect(document.position.selections.first == NSRange(location: 9, length: 0))
}

@Test @MainActor func workspaceDedentsClosingDelimiterOnOwnLine() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let main = directory.appendingPathComponent("main.sigils")
    try Data("  {:example<1\n    value\n    ".utf8).write(to: main)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(main)
    let document = try #require(workspace.activeDocument)
    document.position.selections = [
        NSRange(location: (document.text as NSString).length, length: 0),
    ]

    #expect(workspace.insertClosingDelimiterInActiveDocument("}"))
    #expect(document.text == "  {:example<1\n    value\n  }")
    #expect(document.position.selections.first == NSRange(location: 27, length: 0))
}

@Test @MainActor func commandLeftMovesBetweenLineTextAndLineStart() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let main = directory.appendingPathComponent("main.sigils")
    try Data("one\n    value".utf8).write(to: main)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(main)
    let document = try #require(workspace.activeDocument)
    document.position.selections = [NSRange(location: 13, length: 0)]

    #expect(workspace.moveToBeginningOfLineTextInActiveDocument())
    #expect(document.position.selections.first == NSRange(location: 8, length: 0))
    #expect(workspace.moveToBeginningOfLineTextInActiveDocument())
    #expect(document.position.selections.first == NSRange(location: 4, length: 0))
}

@Test @MainActor func workspaceCyclesDocumentTabsAndWraps() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let first = directory.appendingPathComponent("first.sigils")
    let second = directory.appendingPathComponent("second.sigils")
    try Data("1".utf8).write(to: first)
    try Data("2".utf8).write(to: second)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(first)
    workspace.open(second)

    workspace.activateNextDocument()
    #expect(workspace.activeID == first)
    workspace.activatePreviousDocument()
    #expect(workspace.activeID == second)
}

@Test func definitionGroupingPreservesFileCountsAndSourceOrder() {
    let root = URL(fileURLWithPath: "/project")
    let symbols = [
        StudioSymbol(
            name: "later", kind: .function, url: root.appendingPathComponent("b.sigils"),
            line: 8, column: 2, range: NSRange(location: 0, length: 1)
        ),
        StudioSymbol(
            name: "first", kind: .struct, url: root.appendingPathComponent("a.sigils"),
            line: 2, column: 3, range: NSRange(location: 0, length: 1)
        ),
        StudioSymbol(
            name: "second", kind: .function, url: root.appendingPathComponent("a.sigils"),
            line: 4, column: 1, range: NSRange(location: 0, length: 1)
        ),
    ]
    let groups = WorkspaceDataGroups.group(symbols)
    #expect(groups.map { $0.url.lastPathComponent } == ["a.sigils", "b.sigils"])
    #expect(groups[0].symbols.map(\.name) == ["first", "second"])
    #expect(groups.map { $0.symbols.count } == [2, 1])
}

@Test @MainActor func workspaceAcceptsFinderFileAndFolderURLs() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("main.sigils")
    try Data("1".utf8).write(to: file)
    let workspace = WorkspaceModel()
    workspace.openFromFinder(file)
    #expect(workspace.root == directory.standardizedFileURL)
    #expect(workspace.activeID == file.standardizedFileURL)
    let sibling = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: sibling) }
    workspace.openFromFinder(sibling)
    #expect(workspace.root == sibling.standardizedFileURL)
    #expect(workspace.documents.isEmpty)
}

@Test @MainActor func workspacePersistsEditorFontSize() {
    let defaults = UserDefaults.standard
    defaults.removeObject(forKey: "SigilsStudio.editorFontSize")
    defer {
        defaults.removeObject(forKey: "SigilsStudio.editorFontSize")
    }
    var workspace = WorkspaceModel()
    workspace.increaseEditorFont()
    #expect(workspace.editorFontSize == 14)
    workspace = WorkspaceModel()
    #expect(workspace.editorFontSize == 14)
}

@Test @MainActor func workspaceCreatesUntitledDocumentsWithFormatTemplates() throws {
    let workspace = WorkspaceModel()
    let existingIDs = Set(workspace.documents.map(\.id))
    workspace.newUntitledSigilsFile()
    let sigils = try #require(workspace.activeDocument)
    #expect(sigils.url == nil)
    #expect(sigils.isDirty)
    #expect(sigils.text == "")

    workspace.newUntitledRuneFile()
    let rune = try #require(workspace.activeDocument)
    #expect(rune.displayName == "Untitled")
    #expect(rune.format == .rune)
    #expect(rune.text.contains("description: Describe this rune."))
    #expect(rune.text.contains("{:identity<1"))

    workspace.newUntitledSpecFile()
    let spec = try #require(workspace.activeDocument)
    #expect(spec.format == .spec)
    #expect(spec.text.contains("commentary: |"))
    #expect(spec.text.contains("stack: [3]"))
    #expect(Set(workspace.documents.map(\.id)).subtracting(existingIDs).count == 3)
}

@Test @MainActor func workspaceSaveAsRetargetsUntitledDocumentAndFormat() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.newUntitledRuneFile()
    let document = try #require(workspace.activeDocument)
    let stableID = document.id
    let selection = document.position
    let text = document.text
    let destination = directory.appendingPathComponent("library.sigils")

    #expect(workspace.saveAs(document, to: destination, format: .rune))
    #expect(document.id == stableID)
    #expect(document.url == directory.appendingPathComponent("library.rune"))
    #expect(document.format == .rune)
    #expect(document.text == text)
    #expect(document.position == selection)
    #expect(!document.isDirty)
    #expect(workspace.activeDocument === document)
}

@Test @MainActor func workspaceFormatSelectionReplacesCompoundSpecExtension() throws {
    let document = try OpenDocument(
        url: URL(fileURLWithPath: "/example.spec.yaml"),
        data: Data("name: example".utf8)
    )
    let url = StudioDocumentFormat.sigils.replacingExtension(in: document.url!)
    #expect(url.lastPathComponent == "example.sigils")
}

@Test @MainActor func workspaceRunsNewRuneTemplate() async throws {
    let workspace = WorkspaceModel()
    workspace.newUntitledRuneFile()
    #expect(workspace.canRun)
    workspace.runActive()
    while workspace.isRunning { await Task.yield() }
    #expect(workspace.lastRun?.result.diagnostic == nil)
}

@Test @MainActor func workspaceCreatesAndRenamesProjectItemsWithOpenDirtyState() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let workspace = WorkspaceModel()
    workspace.openProject(directory)

    workspace.newRuneFileInProject()
    let document = try #require(workspace.activeDocument)
    let original = try #require(document.url)
    #expect(original.lastPathComponent == "Untitled.rune")
    #expect(!document.isDirty)
    document.text += "\n// edited"
    #expect(document.isDirty)
    #expect(workspace.renameItem(original, to: "library.rune"))
    #expect(document.url == directory.appendingPathComponent("library.rune"))
    #expect(document.isDirty)
    #expect(workspace.activeDocument === document)
    #expect(workspace.renameRequest == nil)

    let folder = directory.appendingPathComponent("Library")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    #expect(workspace.moveItem(
        directory.appendingPathComponent("library.rune"), to: folder
    ))
    #expect(document.url == folder.appendingPathComponent("library.rune"))
    #expect(document.text.hasSuffix("// edited"))
    #expect(document.isDirty)
}

@Test @MainActor func workspaceRetargetsOpenDocumentsWhenRenamingFolders() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let source = directory.appendingPathComponent("Sources")
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = source.appendingPathComponent("main.sigils")
    try Data("1".utf8).write(to: file)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(file)
    let document = try #require(workspace.activeDocument)
    document.text = "2"

    #expect(workspace.renameItem(source, to: "Library"))
    #expect(document.url == directory.appendingPathComponent("Library/main.sigils"))
    #expect(document.text == "2")
    #expect(document.isDirty)
}

@Test @MainActor func workspaceRunsProjectSpecsAndReportsResults() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.newSpecFileInProject()
    while workspace.isIndexing { await Task.yield() }

    workspace.runProjectTests()
    while workspace.isTesting { await Task.yield() }

    #expect(workspace.consoleMode == .tests)
    #expect(workspace.testReport?.passed == 1)
    #expect(workspace.testReport?.failed == 0)
    #expect(workspace.projectTests.count == 1)
    #expect(workspace.projectTests.first?.name == "describes the behavior")
    #expect(workspace.projectTests.first?.status == .passed)
    #expect(workspace.projectTests.first?.line == 1)
    #expect(workspace.projectTests.map { $0.url.lastPathComponent }.first?.hasSuffix(".spec.yml") == true)
    let test = try #require(workspace.projectTests.first)
    workspace.openProjectTest(test)
    #expect(workspace.activeDocument?.position.selections.first?.location == 0)
    #expect(workspace.testTranscript.contains("1 passed, 0 failed"))
    #expect(workspace.lastRun == nil)
}

@Test @MainActor func workspaceAutomaticallyRunsProjectSpecsAfterSave() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let spec = directory.appendingPathComponent("example.spec.yml")
    let source = directory.appendingPathComponent("main.sigils")
    try Data("""
    name: saved changes are tested
    code: |
      1 2 +
    output:
    stack: [3]
    """.utf8).write(to: spec)
    try Data("1".utf8).write(to: source)
    let workspace = WorkspaceModel(automaticTestsOnSave: true)
    workspace.setTestsNavigatorVisible(true)
    workspace.openProject(directory)
    workspace.open(source)
    let document = try #require(workspace.activeDocument)
    document.text = "2"

    #expect(workspace.save(document))
    for _ in 0..<200 where workspace.testReport == nil {
        try await Task.sleep(for: .milliseconds(10))
    }

    #expect(workspace.consoleMode == .tests)
    #expect(workspace.testReport?.passed == 1)
    #expect(workspace.testTranscript.contains("saved changes are tested"))
}

@Test @MainActor func workspaceDoesNotAutomaticallyRunTestsWhenDisabled() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = directory.appendingPathComponent("main.sigils")
    try Data("1".utf8).write(to: source)
    let workspace = WorkspaceModel(automaticTestsOnSave: false)
    workspace.openProject(directory)
    workspace.open(source)
    let document = try #require(workspace.activeDocument)
    document.text = "2"

    #expect(workspace.save(document))
    try await Task.sleep(for: .milliseconds(400))

    #expect(!workspace.isTesting)
    #expect(workspace.testReport == nil)
}

@Test @MainActor func workspaceDoesNotAutomaticallyRunTestsOutsideTestsTab() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = directory.appendingPathComponent("main.sigils")
    try Data("1".utf8).write(to: source)
    let workspace = WorkspaceModel(automaticTestsOnSave: true)
    workspace.setTestsNavigatorVisible(false)
    workspace.openProject(directory)
    workspace.open(source)
    let document = try #require(workspace.activeDocument)
    document.text = "2"

    #expect(workspace.save(document))
    try await Task.sleep(for: .milliseconds(400))

    #expect(!workspace.isTesting)
    #expect(workspace.testReport == nil)
}

@Test @MainActor func workspaceReportsProjectsWithoutSpecs() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.runProjectTests()
    while workspace.isTesting { await Task.yield() }
    #expect(workspace.testReport == nil)
    #expect(workspace.testTranscript.lowercased().contains("no yaml spec files found"))
    #expect(workspace.error != nil)
}

@Test @MainActor func consoleAcceptsInputAfterTestsFinish() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("main.sigils")
    try Data("1".utf8).write(to: file)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(file)
    workspace.consoleMode = .tests

    #expect(workspace.canSubmitConsole)
}
