import CodeEditorView
import LanguageSupport
import SwiftUI

@main
struct StudioApp: App {
    var body: some Scene {
        WindowGroup("Sigils Studio") {
            WorkspaceView()
        }
        .defaultSize(width: 1100, height: 760)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Mark Document Saved") {
                    NotificationCenter.default.post(name: .markStudioDocumentSaved, object: nil)
                }
                .keyboardShortcut("s", modifiers: .command)
            }
        }
    }
}

struct WorkspaceView: View {
    @StateObject private var workspace = WorkspaceModel()

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            CodeEditor(
                text: Binding(
                    get: { workspace.document.source },
                    set: workspace.sourceDidChange
                ),
                position: Binding(
                    get: { workspace.editorPosition },
                    set: workspace.editorPositionDidChange
                ),
                messages: $workspace.editorMessages,
                language: workspace.language
            )
            .environment(
                \.codeEditorLayoutConfiguration,
                CodeEditor.LayoutConfiguration(showMinimap: true, wrapText: false)
            )
            Divider()
            footer
        }
        .frame(minWidth: 720, minHeight: 480)
        .onReceive(
            NotificationCenter.default.publisher(for: .markStudioDocumentSaved)
        ) { _ in
            workspace.markSaved()
        }
    }

    private var toolbar: some View {
        HStack {
            Text(workspace.document.id.uuidString.prefix(8))
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            Text("untitled.sigils")
                .fontWeight(.medium)
            if workspace.document.isDirty {
                Circle()
                    .fill(.orange)
                    .frame(width: 7, height: 7)
                    .accessibilityLabel("Unsaved changes")
            }
            Spacer()
            Button(workspace.executionLine == nil ? "Show Execution Line" : "Clear Execution Line") {
                workspace.toggleExecutionLine()
            }
            Button("Show Diagnostic") {
                workspace.showSampleDiagnostic()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var footer: some View {
        HStack {
            if let error = workspace.error {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(error)
            } else {
                Text("Sigils · CodeEditorView")
            }
            Spacer()
            Text(workspace.document.isDirty ? "Modified" : "Saved")
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

private extension Notification.Name {
    static let markStudioDocumentSaved = Notification.Name(
        "SigilsStudio.markStudioDocumentSaved"
    )
}
