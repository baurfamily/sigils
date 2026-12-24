# Sigils REPL Line Editing Specification

## Purpose

This specification improves the interactive terminal REPL while preserving its
current execution semantics. The first implementation slice provides predictable
line editing and session-local command history on supported terminals.

Multiline submissions are specified as a boundary and follow-up milestone, but
are not part of this slice.

## Product boundary

- The REPL remains an interactive mode of the `sigils` CLI.
- Redirected standard input without an explicit `repl` command remains
  noninteractive script input.
- Script execution and interactive program input are not changed by this slice.
- The interpreter remains responsible for evaluation, state, diagnostics, stack
  display, and structured REPL errors.
- The terminal input layer is responsible only for reading and editing a
  submission.
- Command history is retained in memory for the current REPL process only.
- No external process, shell, or new runtime dependency is required unless a
  platform backend cannot otherwise meet this specification. Any such dependency
  requires discussion before implementation.

## Supported interaction

The primary interactive environments are:

- macOS Terminal and other terminals that provide the standard Unix TTY input
  model;
- Linux terminals with the same input model;
- Windows Terminal and PowerShell consoles with console input enabled.

Unsupported or degraded terminal environments must fall back to simple
line-at-a-time input when that can be done safely. They must not corrupt
evaluation or terminal state.

## Submission and evaluation

The REPL displays the primary prompt `> ` while waiting for a submission.

- Enter or Return submits the complete current line.
- A submitted line, including an empty line, is evaluated by the current
  interpreter.
- A completed submission that is neither empty nor identical to the immediately
  previous history item is appended to history.
- The existing stack and bindings remain persistent between submissions.
- Output, diagnostics, errors, and the bottom-to-top stack display retain their
  current ordering and formats.
- Failed submissions leave the REPL available for another submission.

EOF behavior:

- Ctrl-D with an empty line exits successfully.
- Ctrl-D with nonempty input deletes the character at the cursor when one is
  present; otherwise it has no effect.
- On Windows, Ctrl-Z followed by Enter retains the platform's conventional EOF
  behavior.

## Editing

The input buffer is a sequence of Unicode characters. A cursor position divides
the buffer into characters before and after the cursor.

Required operations are:

| Input | Operation |
| --- | --- |
| printable input | insert at the cursor |
| pasted text without newlines | insert at the cursor |
| Left / Right | move one Unicode character |
| Home / Ctrl-A | move to the beginning |
| End / Ctrl-E | move to the end |
| Backspace | delete the character before the cursor |
| Delete | delete the character at the cursor |
| Ctrl-L | clear the terminal and redraw the prompt and current line |
| Ctrl-C | cancel the current line and display a fresh prompt |

Unicode cursor movement is by extended grapheme cluster. Combining marks and
emoji must not split into corrupted or inaccessible cursor positions.

The implementation may redraw the complete input line after each edit rather
than updating only the changed terminal cells. Redrawing must not alter the
stored buffer or insert display escape sequences into a submission.

Bracketed-paste mode is desirable but optional for this slice. Whether it is
enabled must not change the value of single-line pasted input. Pasted newlines
are outside this slice and must not accidentally evaluate as multiple
submissions; they may be rejected, flattened, or safely retained for the later
multiline milestone.

## History

History navigation operates in submission order from oldest to newest.

- Up on the newest item browses older submissions.
- Down browses newer submissions.
- Up at the oldest item remains at the oldest item.
- Down at the newest history item returns to the draft captured before history
  navigation began.
- Editing the current line after selecting a history item modifies a copy. It
  does not change the stored history item.
- Submitting a selected history item adds it only when the normal
  duplicate-suppression rule permits it.
- Beginning a new history browse captures the currently entered line as a
  one-time draft.
- The draft is restored even if it is empty.

History duplicates:

- identical consecutive submissions are represented once;
- identical submissions separated by another submission are retained.

History is not persisted to disk and is cleared when the REPL exits.

## Responsive stack sidebar

When the interactive terminal is wide enough, the REPL displays a stack
snapshot in a panel on the right side of the current terminal view.

- The sidebar is enabled at or above 100 terminal columns.
- The sidebar reserves 32 columns, including its border.
- The main input line remains in the columns to the left of the sidebar.
- The sidebar's lower edge aligns with the active input prompt.
- Values are shown top-first, with their stack index and runtime description.
- Long values are truncated to fit the panel.
- The panel shows as many values as fit vertically, followed by a `+N more`
  row when entries are omitted.
- The empty stack has an explicit empty state.

The sidebar is a responsive snapshot, not an application pane or alternate
screen:

- it is redrawn after each accepted submission;
- its previous panel area is erased before a stack change is rendered;
- it does not enter alternate-screen mode or discard terminal scrollback;
- it remains a snapshot while program output is written;
- terminal resizing recomputes width and height on the next render;
- resizing below the width threshold disables the sidebar without changing
  interpreter state.

When the sidebar is disabled, unavailable, or too narrow, the REPL retains the
existing inline bottom-to-top `stack: [...]` display. Sidebar rendering must
not otherwise change output, diagnostics, or evaluator behavior.

The sidebar does not add interactive selection, scrolling, filtering, or stack
mutation. Those capabilities require a later proposal.

## Terminal lifecycle

Interactive terminal configuration is process-scoped and must be restored:

- after a successful EOF exit;
- after Ctrl-C cancellation;
- after evaluation returns;
- after an input or output failure;
- when the application exits normally after an error.

Signal-initiated termination must restore terminal state where the supported
platform permits cleanup.

The fallback input path must remain usable when stdin is not a terminal, the
terminal mode cannot be configured, or required terminal capabilities are
unavailable. Falling back must never silently reinterpret redirected input as
interactive REPL input in the no-argument command path.

## Multiline follow-up

This slice deliberately does not execute multiline REPL submissions. The
follow-up must define all of the following before implementation:

1. a syntax completeness API supplied by the Sigils parser or evaluator;
2. the constructs that request continuation, including incomplete functions,
   loops, structured values, comments, and triple-quoted strings;
3. how malformed-but-complete input is distinguished from incomplete input;
4. a continuation prompt and cancellation behavior;
5. history storage for a completed multiline submission;
6. preservation of source locations across joined continuation lines.

The first multiline slice defines:

- the primary prompt remains `> `;
- continuation uses `... `;
- Enter appends a newline to the accumulated source and asks for completion;
- `complete` executes once and stores the full joined submission in history;
- `incomplete` displays `... ` and awaits another line;
- `invalid` executes far enough to produce its normal syntax diagnostic
  immediately rather than requesting another line;
- Ctrl-C discards every accumulated line and returns to a fresh `> `;
- Ctrl-D with an empty continuation buffer cancels the pending submission and
  returns to `> ` without exiting, while Ctrl-D with text retains normal cursor
  behavior;
- pasted newlines remain normalized within an editor line for this slice;
- history recalls the completed submission as one string with embedded newlines;
- diagnostics retain original joined line and column locations.

The first completeness slice recognizes unfinished structural delimiters,
triple-quoted strings, regex literals, and block comments. Unfinished ordinary
strings are invalid because they cannot cross a newline.
Mismatched delimiters and malformed attachments are invalid immediately. The
line editor remains single-line per interaction; multiline cursor navigation
and editing prior continuation lines are deferred.

## Automated acceptance

### Pure line editor tests

Focused Swift tests cover:

- insertion, replacement-by-position, and deletion at every buffer boundary;
- Left, Right, Home, End, Ctrl-A, and Ctrl-E;
- insertion and deletion adjacent to combining marks, emoji, and non-ASCII
  characters;
- oldest/newest history boundaries;
- draft preservation and restoration;
- duplicate suppression;
- independent editing of selected history items;
- clearing and redrawing requests;
- Ctrl-C cancellation;
- responsive stack-sidebar drawing and inline fallback;
- a tall stack showing top values and a `+N more` row;
- empty and nonempty Ctrl-D behavior.
- multiline submission completion and cancellation;
- continuation prompt rendering;
- one-item multiline history storage;
- source completeness classification for delimiters, strings, regexes, and
  comments.

### CLI and platform tests

The automated suite covers:

- interactive submissions preserve interpreter state;
- redirected stdin remains script execution;
- narrow terminals retain inline stack output;
- terminals at the sidebar width threshold render and clear the panel;
- terminal size failures fall back to the existing inline display;
- a submitted line reaches the interpreter exactly once;
- output and diagnostics retain the current stream and ordering;
- a Unix pseudo-terminal can enter, edit, navigate history, and exit;
- terminal settings are restored after a pseudo-terminal session;
- Windows console compilation remains conditional and is currently verified
  manually; interactive Windows behavior remains a manual acceptance
  requirement until a supported Swift Windows runner is available.
- a completed multiline submission is evaluated once;
- multiline diagnostics retain joined source line numbers.

Where the continuous-integration environment cannot run a platform TTY test,
the pure input-model coverage remains required and the omitted TTY case is
listed as manual acceptance.

### Regression tests

Existing interpreter, specification-runner, and Studio tests continue to pass.
No terminal input behavior is required inside Studio's debug console by this
specification.

## Manual acceptance

On macOS and one Linux terminal:

1. Start `bin/sigils repl`.
2. Enter several submissions and navigate them with Up and Down.
3. Edit a recalled submission without changing the original history.
4. Move the cursor with arrows, Home/End, Ctrl-A, and Ctrl-E.
5. Enter accented text, combining characters, and emoji, then move through
   and edit the line without splitting grapheme clusters.
6. Cancel with Ctrl-C and confirm a fresh prompt appears.
7. Clear the display with Ctrl-L and confirm the current draft remains.
8. Widen the terminal beyond the sidebar threshold and confirm the stack table
   appears after a submission.
9. Narrow the terminal and confirm the inline stack display remains available.
10. Exit with Ctrl-D and confirm the shell prompt is immediately usable.
11. Run a file and pipe source through the CLI to confirm noninteractive behavior
   is unchanged.

On Windows Terminal with PowerShell:

1. Complete the same editing and history checks.
2. Confirm Ctrl-C and Ctrl-Z/Enter behavior.
3. Confirm the prompt, cursor, and shell are usable after exit.

## Completion gate

The specification is reviewable before implementation. The first implementation
slice may be merged only after:

1. all required pure line-editor and available CLI integration tests pass;
2. macOS terminal manual acceptance passes;
3. terminal state restoration is verified;
4. redirected-stdin behavior remains unchanged;
5. narrow-terminal inline stack output is preserved;
6. existing Sigils package tests pass;
7. multiline behavior remains explicitly deferred and is not represented as
   complete.
