import Foundation
import Testing
@testable import StudioCore

@Test func projectFilesListsNestedVisibleFilesWithoutFollowingLinks() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let nested = root.appendingPathComponent("src")
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: root.appendingPathComponent(".build"), withIntermediateDirectories: true)
    try Data().write(to: nested.appendingPathComponent("main.sigils"))
    try Data().write(to: root.appendingPathComponent(".hidden"))
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: nested)

    let entries = try ProjectFiles.entries(in: root)
    #expect(entries.map(\.url.lastPathComponent) == ["src"])
    #expect(entries[0].children?.map(\.url.lastPathComponent) == ["main.sigils"])
}

@Test func projectFilesPreservesUTF8BOMAndRejectsBinary() throws {
    let url = URL(fileURLWithPath: "/sample.sigils")
    let bytes = Data([0xef, 0xbb, 0xbf]) + Data("one\r\ntwo\r\n".utf8)
    let decoded = try ProjectFiles.decode(bytes, from: url)
    #expect(decoded.hasBOM)
    #expect(ProjectFiles.encode(decoded.text, hasBOM: decoded.hasBOM) == bytes)
    #expect(throws: ProjectFileError.self) {
        try ProjectFiles.decode(Data([0xff, 0x00]), from: url)
    }
}

@Test func projectFilesDetectsExternalChangesAndMissingFilesBeforeSaving() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("main.sigils")
    let original = Data("original".utf8)
    let external = Data("external".utf8)
    let edited = Data("edited".utf8)
    try original.write(to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    try external.write(to: file)
    #expect(throws: ProjectFileError.self) {
        try ProjectFiles.save(edited, to: file, expected: original)
    }
    #expect(try Data(contentsOf: file) == external)
    try ProjectFiles.save(edited, to: file, expected: external)
    #expect(try Data(contentsOf: file) == edited)
    let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
    #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o755)
    try FileManager.default.removeItem(at: file)
    #expect(throws: ProjectFileError.self) {
        try ProjectFiles.save(original, to: file, expected: edited)
    }
    try ProjectFiles.save(original, to: file, expected: nil)
    #expect(try Data(contentsOf: file) == original)
}

@Test func projectFilesCreatesCollisionSafeFilesAndFolders() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let firstSpec = try ProjectFiles.uniqueURL(
        in: root, name: "Untitled", pathExtension: "spec.yml"
    )
    try ProjectFiles.createFile(at: firstSpec, contents: Data("one".utf8))
    let secondSpec = try ProjectFiles.uniqueURL(
        in: root, name: "Untitled", pathExtension: "spec.yml"
    )
    #expect(secondSpec.lastPathComponent == "Untitled 2.spec.yml")
    let duplicateSpec = try ProjectFiles.duplicate(firstSpec)
    #expect(duplicateSpec.lastPathComponent == "Untitled copy.spec.yml")
    try ProjectFiles.createDirectory(at: root.appendingPathComponent("Untitled Folder"))
    let secondFolder = try ProjectFiles.uniqueURL(in: root, name: "Untitled Folder")
    #expect(secondFolder.lastPathComponent == "Untitled Folder 2")
}

@Test func projectFilesRenamesMovesDuplicatesAndRejectsCycles() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let sourceDirectory = root.appendingPathComponent("source")
    let child = root.appendingPathComponent("child")
    try FileManager.default.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
    let file = sourceDirectory.appendingPathComponent("main.sigils")
    try Data("1".utf8).write(to: file)

    let renamed = try ProjectFiles.rename(file, to: "renamed.rune")
    #expect(!FileManager.default.fileExists(atPath: file.path))
    #expect(FileManager.default.fileExists(atPath: renamed.path))
    let moved = try ProjectFiles.move(renamed, to: child)
    #expect(moved == child.appendingPathComponent("renamed.rune"))
    let duplicate = try ProjectFiles.duplicate(moved)
    #expect(duplicate.lastPathComponent == "renamed copy.rune")
    #expect(try String(contentsOf: duplicate, encoding: .utf8) == "1")
    let recased = try ProjectFiles.rename(duplicate, to: "Renamed Copy.rune")
    #expect(recased.lastPathComponent == "Renamed Copy.rune")
    let trashed = try ProjectFiles.trash(recased)
    #expect(!FileManager.default.fileExists(atPath: recased.path))
    try FileManager.default.removeItem(at: trashed)
    #expect(throws: ProjectFileError.self) {
        try ProjectFiles.move(sourceDirectory, to: sourceDirectory.appendingPathComponent("missing"))
    }
    #expect(throws: ProjectFileError.self) {
        try ProjectFiles.rename(moved, to: "../escape.sigils")
    }
}
