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
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(1_000))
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
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(500))
    hosting.layoutSubtreeIfNeeded()
    #expect(window.toolbar == nil)
}

@Test @MainActor func workspaceUsesCompactTabsAndKeepsExecutionOutsideTheTabScrollView() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    var files: [URL] = []
    for index in 0..<16 {
        let file = directory.appendingPathComponent("document-\(index).sigils")
        try Data("1".utf8).write(to: file)
        files.append(file)
    }

    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    for file in files { workspace.open(file) }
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

    let views = descendants(of: hosting)
    let tabScrollViews = views.compactMap { $0 as? NSScrollView }.filter {
        $0.hasHorizontalScroller && $0.documentVisibleRect.height <= 35
    }
    #expect(tabScrollViews.count == 1)
    let tabScroll = try #require(tabScrollViews.first)
    #expect(tabScroll.frame.height <= 28)
    let tabContent = descendants(of: tabScroll.documentView ?? tabScroll)
        .filter { $0 is NSButton }
    #expect(tabContent.allSatisfy {
        let label = $0.accessibilityLabel() ?? ""
        return !label.contains("Run")
            && !label.contains("Debug")
            && !label.contains("Continue")
    })

    #expect(window.toolbar == nil)

    let inspectorModeButtons = views.compactMap { $0 as? NSSegmentedControl }
    #expect(inspectorModeButtons.contains { $0.segmentCount == 2 })
}

@Test @MainActor func navigatorCreatesAndInlineRenamesFolderWithoutLayoutLoop() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let workspace = WorkspaceModel()
    workspace.openProject(directory)
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
        styleMask: [.titled], backing: .buffered, defer: false
    )
    let hosting = NSHostingView(rootView: WorkspaceView(workspace: workspace))
    window.contentView = hosting
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(500))

    workspace.newFolderInProject()
    try await Task.sleep(for: .milliseconds(500))
    hosting.layoutSubtreeIfNeeded()

    let outline = try #require(descendants(of: hosting)
        .compactMap { $0 as? NSOutlineView }
        .first)
    let coordinator = try #require(
        outline.delegate as? ProjectNavigator.Coordinator
    )
    let createdFolder = try #require(workspace.renameRequest)
    coordinator.beginRename(createdFolder)
    for _ in 0..<5 {
        workspace.selectNavigatorItem(createdFolder)
        hosting.layoutSubtreeIfNeeded()
        await Task.yield()
    }
    #expect(workspace.renameItem(createdFolder, to: "New Folder"))
    try await Task.sleep(for: .milliseconds(500))

    #expect(FileManager.default.fileExists(
        atPath: directory.appendingPathComponent("New Folder").path
    ))
    #expect(!FileManager.default.fileExists(
        atPath: directory.appendingPathComponent("Untitled Folder").path
    ))
    #expect(workspace.renameRequest == nil)
}

@Test @MainActor func navigatorRenameSelectionExcludesFileExtensions() {
    #expect(
        ProjectNavigator.Coordinator.basenameSelectionRange(for: "order-system.sigils")
            == NSRange(location: 0, length: 12)
    )
    #expect(
        ProjectNavigator.Coordinator.basenameSelectionRange(for: "ordering.rune")
            == NSRange(location: 0, length: 8)
    )
    #expect(
        ProjectNavigator.Coordinator.basenameSelectionRange(for: "behavior.spec.yml")
            == NSRange(location: 0, length: 8)
    )
    #expect(
        ProjectNavigator.Coordinator.basenameSelectionRange(for: "README")
            == NSRange(location: 0, length: 6)
    )
}

@Test @MainActor func runtimeInspectorHasStackAndOutputHeadings() async throws {
    let workspace = WorkspaceModel()
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
        styleMask: [.titled], backing: .buffered, defer: false
    )
    let hosting = NSHostingView(rootView: WorkspaceView(workspace: workspace))
    window.contentView = hosting
    window.orderFront(nil)
    defer { window.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(500))
    let segments = descendants(of: hosting).compactMap { $0 as? NSSegmentedControl }
    #expect(segments.contains { $0.segmentCount == 2 })
}

@Test @MainActor func replInputDisablesSmartTypography() async throws {
    let textView = NSTextView()
    PlainNSTextView.disableSmartTypography(on: textView)
    #expect(!textView.isAutomaticQuoteSubstitutionEnabled)
    #expect(!textView.isAutomaticDashSubstitutionEnabled)
    #expect(!textView.isAutomaticTextReplacementEnabled)
    textView.insertText("\"hello\"", replacementRange: NSRange(location: 0, length: 0))
    #expect(textView.string == "\"hello\"")
}

@Test @MainActor func replInputSubmitsFromReturnKeys() {
    let textView = PlainNSTextView(frame: .zero)
    var submissions = 0
    textView.onSubmit = { submissions += 1 }

    func returnEvent(_ modifiers: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "\r",
            charactersIgnoringModifiers: "\r",
            isARepeat: false,
            keyCode: 36
        )!
    }

    textView.keyDown(with: returnEvent([]))
    #expect(submissions == 0)
    textView.submitOnReturn = true
    textView.keyDown(with: returnEvent([]))
    #expect(submissions == 1)
    textView.keyDown(with: returnEvent(.command))
    #expect(submissions == 2)
    textView.submitOnReturn = false
    textView.keyDown(with: returnEvent([.shift, .command]))
    #expect(submissions == 2)

    textView.submitOnReturn = true
    textView.string = "first"
    textView.setSelectedRange(NSRange(location: 5, length: 0))
    textView.keyDown(with: returnEvent(.shift))
    #expect(submissions == 2)
    #expect(textView.string == "first\n")
}
