# Sigils Studio

Sigils Studio is the native macOS workspace for editing, running, and debugging
Sigils projects. It targets macOS 14 or newer and uses SwiftUI with CodeEditorView.
The Studio app is intentionally macOS-only; the command-line interpreter and
language package remain platform-independent.

## Build and open

From the repository root:

```sh
Apps/SigilsStudio/build-app.sh
open "bin/Sigils Studio.app"
```

The build script creates an ad-hoc-signed development app, installs its icon,
embeds the Grimoire resources, and registers Sigils file associations. Rerun it
after changing the Studio application.

To run its automated tests:

```sh
swift test --package-path Apps/SigilsStudio --build-system native
```

## Workspace

Studio provides:

- a project navigator and document tabs for `.sigils` and `.rune` files;
- Command-Shift-`[`/`]` document-tab switching and Command-`[`/`]` indentation;
- UTF-8 editing and saving, dirty indicators, and external-change protection;
- a native CodeEditorView editor with lexical and semantic highlighting;
- diagnostics, completion, symbol navigation, and a project symbol browser;
- a module browser for available system and project imports and their exports;
- a light or dark interface matching macOS;
- Run, project-entry-point, output, stack, binding, and definition views;
- a debug console connected to the latest run state;
- resumable instruction stepping and source-aware call stacks.

Run uses the active editor text, including unsaved edits. Imports still resolve
against files on disk, so save imported libraries before testing changes to
them.

Run Project executes `invoke.sigils` at the project root, using its unsaved editor
text when that file is open. The active document and tab remain unchanged.

The debug console shares the completed Run interpreter. It can inspect and
manipulate the active execution state, including its stack and methods. It
resets when a new project opens or when Reset to Run is selected.

## Interactive programs

Run supports the line-oriented standard-input operations used by
`console:prompt`, `stdio://in !readLine`, and `stdio://in !readLines`.

When a program requests input, the bottom Program Console shows the prompt,
focuses its input field, and waits for a line. Enter or Command-Enter submits
the line; Shift-Enter inserts a newline. EOF closes stdin for the run. Output
and stderr produced before the request are displayed immediately.

Run can be stopped while waiting for input. Starting another run or opening a
different project cancels any pending wait. Submitted stdin is retained for the
current run so Reset to Run can reproduce the same execution state.

Interactive stdin is currently a Run feature. Debug execution uses replay-based
stepping, so live input is deferred until debugger input can be recorded and
replayed deterministically.

## Debugging

Studio pauses at real instruction boundaries, including instructions inside
functions, methods, imported runes, and loop bodies. The debugger supports:

- Step Instruction and Step Line;
- Step Into and Step Out;
- Continue, Run to Cursor, and Stop;
- execution-line decoration;
- stack, binding, definition, and call-stack inspection.

A debug run uses an immutable source snapshot. Editing the document invalidates
the paused state; restart rather than continuing against changed source.

## Platform and packaging notes

The build script produces a development application. Public distribution still
requires Apple Developer signing and notarization.

Studio's detailed architecture and acceptance criteria live in:

- [Studio proposal](Apps/SigilsStudio/PROPOSAL.md)
- [Editor integration specification](Apps/SigilsStudio/EDITOR_INTEGRATION_SPEC.md)
- [Editor integration notes](Apps/SigilsStudio/EDITOR_INTEGRATION_NOTES.md)

Current interactive workspace acceptance and future Studio milestones are
tracked in [PLAN.md](PLAN.md).
