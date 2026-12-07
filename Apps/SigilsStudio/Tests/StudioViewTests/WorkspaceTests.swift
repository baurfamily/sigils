import Combine
import Foundation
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

@Test @MainActor func workspaceRunsAnUnsavedSnapshotAndKeepsREPLSeparate() async throws {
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

    workspace.replInput = "7 ->x"
    workspace.submitREPL()
    for await running in workspace.$isREPLRunning.values where !running { break }
    workspace.replInput = "x"
    workspace.submitREPL()
    for await running in workspace.$isREPLRunning.values where !running { break }
    #expect(workspace.replResult?.stack.map(\.text) == ["7"])
    #expect(workspace.lastRun?.result.stack.map(\.text) == ["42"])
    workspace.resetREPL()
    #expect(workspace.replResult == nil)
}
