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
