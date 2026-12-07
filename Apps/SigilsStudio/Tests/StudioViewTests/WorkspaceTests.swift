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
