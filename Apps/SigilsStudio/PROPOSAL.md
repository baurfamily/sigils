# Sigils Studio: Native macOS Application Proposal

## Summary

Rebuild Sigils Studio as a native macOS application with SwiftUI. The new Studio
should feel like a purpose-built Sigils development environment rather than a
GUI wrapped around an embedded Neovim session.

Studio will use `CodeEditorView` for the editing surface and keep all
Sigils-specific behavior—execution, debugging, symbol indexing, completion, and
inspection—in Studio-owned components.

The initial target is macOS 14 or later, with standard macOS editing behavior.
Cross-platform Studio support is intentionally out of scope for this project.
The Sigils command-line tools and core language package will remain
platform-independent.

## Goals

1. Open and edit a project folder containing `.sigils` programs and `.rune`
   libraries.
2. Provide a project file navigator and familiar macOS document behavior.
3. Create Sigils programs, rune libraries, and executable YAML specifications.
4. Run programs and project specifications, and inspect their output and stack.
5. Debug with Run to Cursor, Step Over, Step Into, Step Out, Continue, and
   Stop.
6. Inspect the stack, bindings, lexical scopes, types, functions, structs, and
   methods.
7. Provide a console with an integrated, persistent REPL.
8. Provide incremental syntax highlighting.
9. Provide useful symbol and keyword completion.
10. Preserve the existing Sigils language behavior and CLI interface.

## Non-goals

The first native Studio project will not:

- preserve Neovim modes, plugins, or configuration;
- provide a cross-platform GUI;
- implement a general-purpose Language Server Protocol server;
- attempt arbitrary edit-time mutation of a paused debug session;
- provide a full IDE refactoring system;
- promise complete static type inference or semantic analysis;
- add breakpoint support unless the editor integration supports it cleanly.

## Product defaults

- **Platform:** macOS 14 or later.
- **Editing model:** standard macOS editing and keyboard behavior.
- **Editor component:** `mchakravarty/CodeEditorView`.
- **Source editor framework:** SwiftUI and TextKit 2 through CodeEditorView.
- **Debugger Step command:** Step Over, with Step Into and Step Out available
  separately.
- **Type inspection:** live runtime definitions plus project-wide indexed
  definitions.
- **Initial completion:** keywords, visible bindings, functions, structs,
  methods, and indexed project symbols.

## Why CodeEditorView

Implementing a source editor directly with `NSTextView` would make the Studio
team own too much editor infrastructure. `CodeEditorView` already provides:

- a native SwiftUI code editor based on TextKit 2;
- syntax highlighting and configurable themes;
- current-line highlighting and bracket behavior;
- line numbers, minimap, and standard editing operations;
- inline diagnostic messages;
- completion and semantic token integration;
- hover-style type or documentation information;
- cursor, selection, and scroll-position state;
- support for document-specific language services.

Its `LanguageConfiguration` and `LanguageService` APIs closely match the needs
of Sigils:

- the configuration supplies lexical rules and baseline token colors;
- the language service receives document changes;
- the language service provides diagnostics, semantic tokens, completions,
  entity information, and language-specific actions.

Studio will wrap this dependency behind Studio-owned protocols where practical.
Sigils tokenization, completion data, symbols, and debug information must not
depend directly on CodeEditorView outside the UI integration layer.

`CodeEditorView` is still pre-release software. Studio should pin a tested
version—initially `0.16.1`—and validate the dependency through a focused
integration spike before committing to the rest of the rewrite.

## Architecture

```text
Sigils Studio
├── SwiftUI shell
│   ├── project navigator
│   ├── documents and tabs
│   ├── toolbar and menus
│   ├── stack inspector
│   ├── bindings inspector
│   ├── type inspector
│   └── console and REPL
├── CodeEditorView integration
│   ├── document binding
│   ├── Sigils language configuration
│   ├── diagnostic presentation
│   ├── completion presentation
│   └── execution-position decoration
├── Studio language services
│   ├── Sigils tokenizer and semantic tokens
│   ├── project symbol index
│   ├── completion provider
│   └── diagnostic adapter
├── Studio execution services
│   ├── run coordinator
│   ├── debug coordinator
│   ├── REPL session
│   └── immutable result snapshots
└── Sigils package
    ├── parser and interpreter
    ├── resumable execution sessions
    ├── values and functions
    ├── imports and modules
    └── existing CLI and specs
```

### Editor boundary

Studio must not attempt to replace CodeEditorView's editing implementation.
CodeEditorView owns:

- text input and undo/redo;
- selection and cursor behavior;
- text layout;
- line numbers and minimap;
- baseline syntax presentation;
- inline diagnostics;
- completion presentation.

Studio owns:

- project and document state;
- Sigils language configuration;
- semantic token classification;
- completion candidates and replacement ranges;
- symbol indexing;
- diagnostics;
- execution position and debugger state;
- commands and menus.

### Execution boundary

Normal Run, Debug, and REPL execution must remain driven by the shared Sigils
interpreter rather than duplicating language behavior in the app.

Each UI-facing execution result should be an immutable snapshot containing the
information required for:

- final or paused stack state;
- output produced so far;
- diagnostics;
- current source identity and location;
- failure location;
- active call frames;
- visible bindings and scopes;
- live function, struct, and method definitions.

The UI must not observe mutable parser internals directly.

## Native workspace

### Project folders

Opening a folder establishes the Studio project root. The project navigator:

- lists files and directories under the root;
- highlights `.sigils` and `.rune` files;
- supports create, reveal, duplicate, rename, move, and Move to Trash through
  native macOS conventions, as detailed in `FILE_MANAGEMENT_SPEC.md`;
- opens files into document tabs or equivalent document switching;
- excludes common build and hidden metadata directories by default;
- reacts to file-system additions, removals, and external renames.

Relative imports resolve from the active source file's directory, matching the
existing Sigils execution rules.

### Documents

Each open document tracks:

- file URL;
- source text;
- saved text;
- dirty state;
- cursor and scroll position;
- diagnostics;
- related symbol-index results;
- execution and debug snapshots associated with that source version.

Open, Close, Save, Undo/Redo, Find, and file-system conflict behavior use
standard macOS expectations. Studio may restore the last project and open
documents between launches.

## Syntax and language services

### Lexical highlighting

A `SigilsLanguageConfiguration` will provide baseline highlighting for:

- strings;
- string interpolation boundaries and bodies;
- numbers and booleans;
- null;
- comments;
- identifiers and binding destinations;
- invocation and namespace operators;
- brackets and grouping syntax;
- struct, function, and method declaration syntax;
- module and frontmatter syntax.

Highlighting must be tolerant of incomplete source while the user is typing.

### Semantic highlighting

A `SigilsLanguageService` can refine lexical classifications using the symbol
index and live debugger state:

- function and method names;
- struct types;
- parameters and local bindings;
- captured bindings;
- module exports and references;
- unresolved names.

Semantic work must be incremental and must not block editing.

### Diagnostics

Runtime diagnostics will include their line, column, category, summary, and
longer explanation. The editor presents them inline through CodeEditorView's
message model.

Editing a line retracts stale diagnostics associated with that line. Run or
debug of an edited document creates a new diagnostic set for the new source
snapshot.

## Run and console

### Run

Run executes the active document with a fresh stack and root bindings.

- The UI remains responsive while execution runs.
- Output streams or batches into the console.
- Stack and inspector state update from immutable snapshots.
- A language error stops execution at the failed instruction.
- Successful prefix output and state remain inspectable.
- Editing during or after Run does not silently change the displayed source
  association.

### Console

The bottom console supports:

- program output;
- live prompts and line-oriented standard input;
- execution diagnostics;
- an explicit EOF action and stoppable pending input;
- copy and clear;
- navigation from an error to its source location;
- switching between Run output and the REPL.

Interactive Run flushes output before blocking for stdin, focuses the console
input field, submits on Enter or Command-Enter, preserves newlines on
Shift-Enter, and supports EOF and Stop. Studio
retains the submitted lines for the current Run so Reset to Run can reconstruct
the same runtime state. Output from a prompt and ordinary stdout remain in one
transcript; stderr is kept separately in execution snapshots.

The first interactive slice applies to ordinary Run. Debug replay must not
prompt repeatedly or consume a different input sequence on each step. Interactive
debugging therefore requires a later input-recording layer or persistent
execution frames.

### REPL

The REPL maintains its own persistent stack and bindings. It uses the current
project as its import root and shares the language engine with Run and Debug.
REPL errors retain the existing REPL structured-error behavior rather than
terminating the session.

The REPL input supports multiline definitions, history, and normal macOS text
editing.

## Debugger

The principal interpreter work for Studio is making execution resumable across
complete instructions and calls.

### Debug state

A debug run begins from an immutable source snapshot and fresh runtime state.
Edits invalidate the debug session. Studio must clearly label paused results as
stale and require a restart before stepping edited source.

### Commands

The debugger provides:

- **Start Debug / Restart:** capture active source and pause before the first
  instruction.
- **Run to Cursor:** execute until the first instruction at or after the
  selected source line, then pause.
- **Step Over:** execute one complete instruction, treating any call as part of
  that instruction.
- **Step Into:** enter a user-defined function, method, callback, loop body,
  struct seed, or default expression when a resumable child frame exists.
- **Step Out:** complete the active callable and pause in its caller.
- **Continue:** run until completion, error, or a future breakpoint.
- **Stop:** terminate between instructions, retaining the last completed
  snapshot.

Instructions remain the atomic execution boundary. Stop must not interrupt an
instruction halfway through.

### Source locations

Debug locations must include:

- canonical file URL;
- line and column;
- source span;
- callable/frame identity where applicable.

Imported `.rune` files and their source locations must be navigable from call
stacks and diagnostics.

### Resumable execution

The current interpreter executes nested function and method bodies recursively.
True Step Into and Step Out therefore require explicit resumable call frames.
The refactor should preserve:

- uninterrupted execution results;
- stepped execution results;
- first-error stopping;
- successful-prefix stack and output;
- failed-instruction behavior;
- import resolution;
- callbacks and recursion limits;
- struct initialization and method semantics;
- REPL persistence.

This refactor is an interpreter-level prerequisite, not a SwiftUI feature.

## Inspectors

### Stack inspector

Preserve the current top-first stack presentation:

- index zero is the top of the stack;
- values and runtime types are separate columns;
- arrays, tuples, records, modules, structs, and errors can be expanded;
- the inspector supports an empty-stack state;
- stale snapshots are visibly distinguished from current results.

### Bindings inspector

The bindings inspector displays:

- the active call frame;
- lexical scopes from local to root;
- local versus captured bindings;
- current values and runtime types;
- immutable bindings and struct fields;
- declaration locations where available.

Binding and scope IDs may appear in advanced details, but the primary labels
should use source-oriented names.

### Type and symbol inspector

The inspector combines:

1. definitions live in the current or paused runtime session; and
2. definitions indexed from the open project.

It displays:

- functions and signatures;
- callback contracts;
- structs and fields;
- methods and options;
- declaring source file and location;
- module/export origin;
- references and callers where available.

## Autocomplete

Initial completion is intentionally modest:

- Sigils keywords and operators;
- visible bindings;
- functions and callbacks;
- structs and methods;
- fields appropriate to the visible receiver;
- imported module members;
- indexed project symbols.

The completion list should include a label, kind, signature or detail,
documentation when available, and a precise replacement range. A selected
completion is accepted with the editor's standard macOS completion keys.

Full semantic inference, snippet placeholders, and project-wide refactoring
can follow later.

## Testing and acceptance

### Dependency integration spike

Before full implementation, validate:

- two-way document binding and undo/redo;
- standard selection, clipboard, IME, and keyboard behavior;
- large and incrementally edited documents;
- lexical highlighting for incomplete Sigils source;
- inline diagnostics;
- completion filtering and insertion;
- cursor and scroll restoration;
- execution-line and failure-line presentation;
- whether a debug overlay can be added without forking the gutter;
- Swift 6 and macOS 14 builds.

### Automated coverage

Add focused tests for:

- project file discovery and external file changes;
- dirty, saved, and conflict states;
- tokenization and highlighting ranges;
- incremental symbol indexing;
- completion filtering and replacement ranges;
- Run and REPL state separation;
- normal, stepped, and call-stepped execution equivalence;
- functions, recursion, callbacks, loops, imports, struct initialization,
  defaults, and methods;
- diagnostics and source-location navigation;
- source edits invalidating debug snapshots;
- stale versus live inspector state.

All existing Sigils package tests and language specs must remain green.

### Manual acceptance

Run Studio as a packaged macOS application and verify:

- project open and document switching;
- native editing and Find;
- syntax highlighting while typing;
- Run, diagnostics, and stack inspection;
- persistent REPL behavior;
- all debugger step commands;
- binding, scope, and type inspectors;
- completion from project and runtime symbols;
- save conflicts and external file changes;
- app relaunch and state restoration.

## Milestones

### Milestone 1: Proposal and specifications

- Review this proposal.
- Resolve remaining product behavior questions.
- Write acceptance specifications and examples.
- Review and commit the specifications before implementation.

### Milestone 2: Editor integration spike

- Add and pin CodeEditorView.
- Embed a working source editor in a minimal SwiftUI window.
- Implement initial Sigils lexical highlighting.
- Prove inline diagnostics and completion delegation.
- Document gutter or debug-decoration limitations.

### Milestone 3: Native project workspace

- Add project opening, file navigation, and document state.
- Add Save, dirty tracking, Find, tabs, and state restoration.
- Remove SwiftCrossUI, Neovim, and MessagePack dependencies from Studio.

### Milestone 4: Run, REPL, and inspectors

- Integrate Run with the shared Sigils interpreter.
- Add output console and persistent REPL.
- Retain and improve the current stack inspector.
- Add initial binding and type inspectors.

### Milestone 5: Resumable execution

- Refactor the interpreter around resumable frames.
- Add source-file-aware call stacks and immutable snapshots.
- Verify uninterrupted and stepped equivalence across language features.

### Milestone 6: Debugger UI

- Add Run to Cursor, Step Over, Step Into, Step Out, Continue, and Stop.
- Show the active execution position and call stack.
- Invalidate state after source edits.

### Milestone 7: Project intelligence

- Add incremental symbol indexing.
- Add semantic highlighting and definition navigation.
- Add keyword, binding, function, struct, method, and module completion.
- Enrich the type inspector with project references.

### Milestone 8: Packaging and release

- Add application metadata, icon, menus, shortcuts, and accessibility.
- Produce a signed-release-ready `.app`.
- Update user and development documentation.
- Run the complete automated and manual acceptance suite.

## Risks

### Pre-release editor dependency

CodeEditorView is marked pre-release. Studio should pin a version, test the
specific integrations it depends on, isolate editor-specific code, and avoid
forking unless a required feature cannot be layered or upstreamed.

### Debuggable interpreter architecture

Resumable calls are a more significant change than the editor rewrite. The
interpreter refactor must be driven by behavioral equivalence tests and should
not duplicate or bypass existing execution semantics.

### Gutter customization

CodeEditorView's internal gutter is not currently a public extension surface.
Basic execution highlighting can use document decoration. Breakpoints and
custom gutter controls should remain optional until a clean integration is
demonstrated.

### Regex versus parser-based highlighting

CodeEditorView's baseline highlighting is regex/state based. It is a good
initial fit for Sigils, but parser- or index-driven semantic highlighting may
be required for declarations, scopes, and methods. Studio should keep lexical
and semantic highlighting as separate concerns.

### UI responsiveness

Project indexing, parsing, run state, and completion requests must remain
incremental and asynchronous. No language analysis should block the main
editing path.

## Recommended first slice

After the specifications are approved and committed, implement only:

1. a macOS SwiftUI shell;
2. one CodeEditorView-backed Sigils document;
3. baseline Sigils syntax highlighting;
4. cursor and document state;
5. one simple inline diagnostic;
6. one simple completion source.

That slice proves the highest-risk Studio/editor assumptions without coupling
the dependency evaluation to project navigation or interpreter refactoring.
