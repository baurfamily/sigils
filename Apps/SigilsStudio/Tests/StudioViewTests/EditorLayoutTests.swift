import AppKit
@preconcurrency import CodeEditorView
import SwiftUI
import Testing
@testable import SigilsStudio

@MainActor
private func descendants(of view: NSView) -> [NSView] {
    [view] + view.subviews.flatMap { descendants(of: $0) }
}

@Test @MainActor func editorWrapsLongLinesWithoutScrollingTextUnderTheGutter() async throws {
    let source = String(repeating: "long source code ", count: 40) + "\nsecond line"
    let document = try OpenDocument(url: URL(fileURLWithPath: "/sample.sigils"), data: Data(source.utf8))
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 650, height: 300),
        styleMask: [.titled], backing: .buffered, defer: false
    )
    let hosting = NSHostingView(rootView: DocumentEditor(document: document).environment(\.colorScheme, .dark))
    window.contentView = hosting
    window.orderFront(nil)
    defer { window.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(500))
    hosting.layoutSubtreeIfNeeded()
    let scroll = try #require(descendants(of: hosting).compactMap { $0 as? NSScrollView }.first {
        $0.documentView is NSTextView
    })
    let editor = try #require(scroll.documentView as? NSTextView)
    let gutter = try #require(scroll.subviews.lazy.flatMap(\.subviews).first {
        String(describing: type(of: $0)) == "GutterView"
    })
    #expect(!scroll.hasHorizontalScroller)
    #expect(!editor.isHorizontallyResizable)
    #expect(editor.textContainerOrigin.x >= gutter.frame.width)
    #expect(editor.backgroundColor == Theme.defaultDark.backgroundColour)
    let layout = try #require(editor.textLayoutManager)
    let fragment = try #require(layout.textLayoutFragment(for: layout.documentRange.location))
    #expect(fragment.textLineFragments.count > 1)
}

@Test @MainActor func workspaceInitiallyGivesConsoleLessSpaceAndKeepsItResizable() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("main.sigils")
    try Data("1 2 +".utf8).write(to: file)
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    workspace.open(file)
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
        styleMask: [.titled], backing: .buffered, defer: false
    )
    let hosting = NSHostingView(rootView: WorkspaceView(workspace: workspace))
    window.contentView = hosting
    window.orderFront(nil)
    defer { window.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(500))
    hosting.layoutSubtreeIfNeeded()
    let split = try #require(descendants(of: hosting).compactMap { $0 as? NSSplitView }.first { !$0.isVertical })
    let initialConsoleHeight = split.subviews[1].frame.height
    #expect(initialConsoleHeight <= split.bounds.height * 0.3)
    #expect(initialConsoleHeight >= 150)
    split.setPosition(split.bounds.height * 0.5, ofDividerAt: 0)
    split.layoutSubtreeIfNeeded()
    #expect(split.subviews[1].frame.height > initialConsoleHeight + 50)
}
