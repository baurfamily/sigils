# Sigils Studio Editor Integration Specification

## Purpose

This specification defines the first implementation slice of native Sigils
Studio. The slice proves that CodeEditorView can host an editable Sigils
document and integrate with Studio-owned highlighting, diagnostics, and
completion behavior.

The slice is complete when all acceptance criteria below pass. It does not yet
include a project navigator, REPL, resumable debugger, or runtime inspectors.

## Product boundary

- The app launches as a native macOS 14 or later SwiftUI application.
- CodeEditorView owns text layout, input, selection, scrolling, undo/redo, line
  numbers, minimap, completion presentation, and inline message presentation.
- Studio owns Sigils language rules, semantic categories, diagnostics,
  completion candidates, document state, and execution-related decoration.
- No Neovim process, embedded grid, MessagePack connection, or
  SwiftCrossUI-backed view is used by the new editor surface.

## Language metadata

The Studio editor has a Sigils language configuration distinct from other
CodeEditorView language configurations.

### Acceptance criteria

1. The language is identified as `Sigils`.
2. `.sigils` and `.rune` files use the Sigils configuration.
3. Round brackets, square brackets, and curly brackets participate in bracket
   matching.
4. The initial configuration supports the current Sigils literal and operator
   vocabulary without requiring a tree-sitter grammar.
5. Incomplete or invalid source remains editable and receives best-effort
   highlighting; highlighting never blocks text input.

## Document editing

The editor displays the current in-memory source and reports edits through a
Studio document model.

### Acceptance criteria

1. Text entered in the editor updates the document model.
2. An external assignment to document text updates the editor once without
   creating a duplicate text-change callback or undo entry.
3. Standard macOS clipboard, selection, cursor movement, Find, and keyboard
   editing remain available.
4. Undo and redo operate on user edits.
5. Selection and vertical scroll state are represented in the document model
   and restored when an editor is recreated.
6. A document starts clean and becomes dirty after a user edit.
7. Explicitly marking a document saved makes it clean without changing its
   text, selection, scroll position, or undo history.
8. Editor update failures are surfaced to the UI rather than silently replacing
   the document or discarding input.

## Sigils lexical highlighting

The first slice provides source-stable lexical token categories.

### Token categories

- string literals;
- numbers;
- booleans and null;
- single-line comments;
- identifiers;
- declaration and binding operators;
- invocation and namespace operators;
- structural operators and brackets;
- unresolved or otherwise plain tokens.

### Acceptance criteria

1. Complete strings and strings containing escaped characters highlight as a
   single string category.
2. Unterminated strings highlight as a string through the end of the active
   line without causing a tokenizer failure.
3. String interpolation delimiters and their enclosed expressions remain
   editable and receive a distinguishable category.
4. Numeric tokens include the integer, decimal, and attached negative forms
   accepted by Sigils.
5. Comments begin at the language's comment delimiter and extend to the end of
   the line.
6. Function, struct, binding, invocation, and namespace punctuation receive
   appropriate operator categories.
7. Highlighting is recomputed for edited ranges and does not reorder or alter
   source text.
8. A malformed token does not prevent later valid tokens on the same line or
   on following lines from being highlighted.

## Diagnostics

The editor accepts Studio-owned diagnostics and translates them into
CodeEditorView inline messages.

### Acceptance criteria

1. A diagnostic has a source identity, line, column, category, summary, and
   optional detail.
2. The line and column use one-based Sigils source coordinates at the Studio
   boundary and are translated to the editor's zero-based coordinates exactly
   once.
3. Errors, warnings, and informational messages use distinct editor message
   categories.
4. Multiple diagnostics may be displayed at different locations.
5. Multiple diagnostics on the same line remain individually addressable.
6. Editing a line retracts diagnostics associated with that line.
7. Replacing the active diagnostic set retracts diagnostics from the previous
   run or validation.
8. A diagnostic outside the document is not displayed and is reported as a
   Studio diagnostic-adapter error.

## Completion

The first slice uses a Studio-owned completion provider through
CodeEditorView's language service interface.

### Initial candidate sources

- Sigils keywords;
- language operators and built-ins exposed by the completion provider;
- declarations from the active document;
- explicitly injected visible bindings;
- explicitly injected project symbols.

### Acceptance criteria

1. Completion requests include the current document text and cursor position.
2. Candidates are filtered by the identifier prefix at the cursor.
3. Candidates have a stable identifier and a kind:
   `keyword`, `operator`, `variable`, `function`, `struct`, `method`, or
   `module`.
4. Completion items provide a label, sort text, filter text, insertion text,
   replacement range, optional signature detail, and optional documentation.
5. Selecting a completion replaces only the identifier prefix, including no
   preceding namespace punctuation.
6. Re-requesting completion after additional typing uses the updated prefix.
7. Completion never inserts executable Sigils syntax merely by opening the
   candidate list.
8. Empty or invalid cursor positions produce no candidates and do not crash
   the editor.

## Debug decoration seam

The first slice must establish how later execution and error positions will be
represented without yet adding the debugger.

### Acceptance criteria

1. Studio can translate a one-based source line into the editor's current-line
   or line-highlight API.
2. Moving the execution position redraws the intended editor line without
   changing text or selection.
3. Clearing the execution position removes the decoration.
4. The spike records whether native CodeEditorView message/current-line
   facilities are sufficient or whether an overlay/fork is required.
5. No breakpoints or breakpoint gutter controls are required in this slice.

## State and error handling

1. The active editor state can be cleared when its document closes.
2. Language-service failures are surfaced as nonfatal Studio errors and do not
   terminate the application or corrupt document text.
3. Completion cancellation leaves the most recent accepted document text and
   selection intact.
4. Highlighting and completion operate asynchronously where CodeEditorView
   permits, without mutating the model from an unauthorized task.
5. The editor integration does not log or retain document contents beyond the
   active process except through normal document save behavior.

## Automated tests

The first slice includes focused Swift Testing coverage for:

- Sigils language identity and extension selection;
- lexical tokenization of complete, incomplete, escaped, and malformed source;
- stable highlighting ranges across edits;
- document dirty and saved transitions;
- diagnostics coordinate translation, categorization, and replacement;
- completion filtering, prefix replacement, and invalid cursor positions;
- execution-position decoration updates and clearing.

Tests should prefer Studio-owned services and models over visual assertions.
One macOS integration test verifies that CodeEditorView can be constructed and
receive document updates, subject to the package's supported host
configuration.

## Manual acceptance

1. Launch the app on macOS 14 or later.
2. Type representative Sigils source and confirm strings, numbers, operators,
   declarations, bindings, calls, comments, and incomplete strings highlight.
3. Confirm standard text editing, Find, clipboard behavior, undo, redo,
   scrolling, and selection behave like a native macOS text editor.
4. Inject one diagnostic and confirm its line, summary, category, and detail
   appear correctly.
5. Request completion in the middle of an identifier and confirm only the
   prefix replacement range is changed.
6. Exercise an external text update and confirm the editor synchronizes without
   adding an undo entry.
7. Demonstrate execution-line display and clearing without moving the cursor.

## Out of scope

The following are explicitly deferred to later specifications:

- project file discovery and file-system watching;
- tabs and multi-document management;
- Run, console output, and REPL behavior;
- imports and project symbol indexing;
- resumable execution and stepping;
- stack, bindings, scope, and type inspectors;
- breakpoints and gutter clicks;
- save conflicts and state restoration;
- release packaging and signing.

## Completion gate

Implementation may proceed after this specification is reviewed and approved.
The editor spike may not be merged as complete until:

1. all automated acceptance tests pass;
2. the macOS manual acceptance steps pass;
3. the CodeEditorView integration limitation from the debug-decoration check is
   documented;
4. existing Sigils package tests continue to pass;
5. no Neovim or SwiftCrossUI dependency is required by the new editor surface.
