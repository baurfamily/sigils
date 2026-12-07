import AppKit
import CodeEditorView
import Combine
import SwiftUI
import StudioCore

@main
struct StudioApp: App {
    @NSApplicationDelegateAdaptor(StudioAppDelegate.self) private var appDelegate
    @StateObject private var workspace = WorkspaceModel()

    var body: some Scene {
        Window("Sigils Studio", id: "studio") {
            WorkspaceView(workspace: workspace)
                .onAppear { appDelegate.workspace = workspace }
        }
        .defaultSize(width: 1100, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Project...") { workspace.chooseProject() }
                    .keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save") {
                    if let document = workspace.activeDocument { workspace.save(document) }
                }
                .keyboardShortcut("s")
                .disabled(workspace.activeDocument == nil)
            }
        }
    }
}

@MainActor
final class StudioAppDelegate: NSObject, NSApplicationDelegate {
    var workspace: WorkspaceModel?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        workspace?.resolveUnsavedDocuments() == false ? .terminateCancel : .terminateNow
    }
}

struct WorkspaceView: View {
    @ObservedObject var workspace: WorkspaceModel
    private let refreshTimer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        HSplitView {
            navigator
                .frame(minWidth: 180, idealWidth: 240, maxWidth: 400)
            VStack(spacing: 0) {
                tabs
                Divider()
                if workspace.documents.isEmpty {
                    ContentUnavailableView(
                        workspace.root == nil ? "Open a Project" : "Select a File",
                        systemImage: workspace.root == nil ? "folder" : "doc.text",
                        description: Text(workspace.root == nil
                            ? "Choose a project folder to get started."
                            : "Select a file in the project navigator.")
                    )
                } else {
                    ZStack {
                        ForEach(workspace.documents) { document in
                            DocumentEditor(document: document)
                                .opacity(workspace.activeID == document.id ? 1 : 0)
                                .allowsHitTesting(workspace.activeID == document.id)
                                .accessibilityHidden(workspace.activeID != document.id)
                        }
                    }
                }
                Divider()
                footer
            }
            .frame(minWidth: 400)
        }
        .frame(minWidth: 720, minHeight: 480)
        .onReceive(refreshTimer) { _ in workspace.refresh() }
    }

    private var navigator: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(workspace.root?.lastPathComponent ?? "Project")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Button(action: workspace.chooseProject) {
                    Image(systemName: "folder.badge.plus")
                }
                .help("Open Project")
            }
            .padding(12)
            Divider()
            List {
                OutlineGroup(workspace.entries, children: \.children) { entry in
                    if entry.children != nil {
                        Label(entry.url.lastPathComponent, systemImage: "folder")
                    } else {
                        Button {
                            workspace.open(entry.url)
                        } label: {
                            Label(entry.url.lastPathComponent, systemImage: "doc.text")
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }

    private var tabs: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(workspace.documents) { document in
                    DocumentTab(
                        document: document,
                        active: document.id == workspace.activeID,
                        select: { workspace.activeID = document.id },
                        close: { workspace.close(document) }
                    )
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 36)
    }

    private var footer: some View {
        HStack {
            if let error = workspace.error {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Text(error).textSelection(.enabled)
                Spacer()
                Button("Dismiss") { workspace.error = nil }
            } else {
                Text(workspace.root?.path ?? "No project open")
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
            }
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

private struct DocumentTab: View {
    @ObservedObject var document: OpenDocument
    let active: Bool
    let select: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: select) {
                HStack(spacing: 5) {
                    if document.isDirty {
                        Circle().fill(.orange).frame(width: 7, height: 7)
                            .accessibilityLabel("Unsaved changes")
                    }
                    Text(document.id.lastPathComponent)
                    if !document.diskStatus.isEmpty {
                        Image(systemName: "exclamationmark.triangle")
                            .help(document.diskStatus)
                    }
                }
            }
            .buttonStyle(.plain)
            .help(document.id.path)
            Button(action: close) { Image(systemName: "xmark") }
                .buttonStyle(.plain)
                .help("Close")
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(active ? Color.accentColor.opacity(0.15) : Color.clear)
    }
}

private struct DocumentEditor: View {
    @ObservedObject var document: OpenDocument

    var body: some View {
        CodeEditor(
            text: $document.text,
            position: $document.position,
            messages: $document.messages,
            language: document.language
        )
        .environment(
            \.codeEditorLayoutConfiguration,
            CodeEditor.LayoutConfiguration(showMinimap: true, wrapText: false)
        )
    }
}
