# Sigils command-line interface

Sigils requires Swift 6 or newer. The tracked `bin/sigils` launcher points to
the debug executable, so build before using it:

```sh
swift build
bin/sigils repl
```

CI exercises the full package and interactive PTY REPL tests on macOS and
Linux. Windows compilation and terminal behavior are still manual acceptance
until a supported Swift Windows runner is available.

## Commands

| Command | Purpose |
| --- | --- |
| `bin/sigils repl [stack options] [-- args ...]` | Start the persistent interactive REPL |
| `bin/sigils program.sigils [-- args ...]` | Execute a source file |
| `bin/sigils run program.sigils [-- args ...]` | Explicit long form for file execution |
| `bin/sigils - [-- args ...]` | Execute one program from standard input |
| `bin/sigils run - [-- args ...]` | Explicit long form for standard-input execution |
| `bin/sigils spec [paths ...]` | Run YAML behavior cases |
| `bin/sigils runes [paths ...]` | Discover rune libraries and metadata |
| `bin/sigils --version` | Print separate language and tooling versions |
| `bin/sigils --help` | Print the command summary |

Examples:

```sh
bin/sigils Samples/Fibonacci/fibonacci.sigils
bin/sigils run Samples/Interactive/number-guess.sigils
bin/sigils greet.rune -- --name Ada
bin/sigils repl -- --profile development
printf '"hello" !print\n' | bin/sigils -
printf '1 4 + !print\n' | bin/sigils run -
```

`bin/sigils` with no arguments starts the REPL when stdin is a terminal.
Redirected input without arguments is executed as one program.

Import `&:process` to inspect the invocation. `process:argv` contains the source
name at index 0 followed by its arguments. For standard input, index 0 is `-`.
For `repl`, the separator is retained at index 0 as a source-name sentinel, so
argument counts and indexing match script execution. `process:env` is a record
containing the process environment.

Use `--` before script arguments to reserve future Sigils command-line options.
For Unix shebang compatibility, script arguments are also accepted when `--` is
omitted; the operating system cannot insert the separator automatically.

```sigils
&:process
&:console
process:argv !console:print
process:env^@"HOME" !console:print
```

The terminal REPL stack sidebar can be configured at startup:

```sh
bin/sigils repl --hide-stack
bin/sigils repl --stack-width large
bin/sigils repl --show-stack --stack-width 48
```

During the session, `/show-stack` toggles it, `/show-stack on|off` sets it
explicitly, and `/stack-width` reports or changes the width. Width changes
implicitly show the sidebar. Valid sizes are 20–80, with aliases `small` (24),
`medium` (32), and `large` (48).

## REPL sessions

The REPL evaluates one submission at a time. It retains the stack and bindings
between submissions and displays the resulting stack bottom-to-top after each
line. EOF—usually Ctrl-D on Unix—exits.

Interactive terminals provide normal line editing:

| Key | Action |
| --- | --- |
| Left / Right | Move one extended grapheme cluster |
| Home / Ctrl-A | Move to the beginning of the line |
| End / Ctrl-E | Move to the end of the line |
| Up / Down | Browse session history and restore the current draft |
| Backspace / Delete | Delete before or at the cursor |
| Ctrl-C | Cancel the current line without leaving the REPL |
| Ctrl-L | Clear and redraw the terminal |
| Ctrl-D | Exit on an empty primary line; cancel an empty continuation; otherwise delete at the cursor |

Consecutive duplicate submissions are suppressed. Pasted newlines are
normalized to spaces for this single-line editing slice rather than being
evaluated as multiple submissions. Redirected standard input continues to use
the existing simple line-at-a-time fallback.

History is persisted under the platform state directory and loaded into later
REPL sessions. `SIGILS_STATE_DIR` can override the state root. History stores
source only; it never replays commands or restores interpreter state.

Lines beginning with `/` are terminal REPL commands rather than Sigils source.
Run `/help` to list them. `/bindings` lists current bindings, and `/tasks`
lists active task/timer handles with state and binding aliases.
`/runes [system|local]` discovers available runes, `/rune <name>` shows rune
metadata, and `/exports <name>` lists its exported bindings.
`/source <name>` prints retained source for functions, struct methods/types, and
shapes; qualified names such as `/source console:print` select module exports.
Module and export listings use `console:table`; source output is
syntax-highlighted when terminal color is available.

The REPL autosaves the single last-session snapshot after successful
submissions and clean exit. Resume it with `bin/sigils repl --resume`. Named
state is durable:

```sh
bin/sigils repl --session design
bin/sigils session list
bin/sigils session delete design
```

Inside an interactive REPL, `/save design`, `/sessions`, `/resume design`, and
`/delete design` manage named snapshots. Restores are direct state loads—source
is not replayed and side effects are not repeated. Sessions containing live
file/stdio handles, tasks, timers, or other transient resources omit those
values and save the remaining serializable state. Resume does not claim that
external work or open handles survived.

The interactive terminal supports multiline submissions. A structurally open
function, loop, record, tuple, bracket, block comment, regex, or triple-quoted
string continues at the `... ` prompt. Enter preserves a newline between lines,
and complete source is evaluated once. Malformed complete input reports its
error immediately. Ctrl-C discards all pending lines; Ctrl-D on an empty
continuation cancels back to `> `.

Completed multiline submissions are one history item with embedded newlines.
Diagnostics use line numbers from the complete joined submission. The editor
remains single-line per interaction, so editing earlier continuation lines is
not yet supported.

On terminals at least 100 columns wide, the REPL shows the stack as a
32-column sidebar. Entries are top-first and include their index, runtime type,
and a truncated display value. A short terminal shows a `+N more` row for
entries that do not fit. The sidebar is noninteractive and is redrawn after
changes; the ordinary inline stack output returns on narrow terminals.
Interactive stack displays use ANSI colors matching Studio's semantic type
hints when stdout supports color. Submitted command lines use matching syntax
colors in the terminal transcript. Set `NO_COLOR=1` or `CLICOLOR=0` to disable
them. Redirected output and saved history remain uncolored.

A script or standard-input run starts with an empty stack and bindings and emits
only explicitly produced output. Imports resolve relative to the executing file;
REPL and standard-input imports resolve from the working directory.

## Errors and output

Normal program output goes to standard output and diagnostics go to standard
error. Execution stops at the first error and exits unsuccessfully for file and
standard-input programs.

Successful instructions before the failure retain their output and state.
Failed primitive instructions retain their operands and bindings. Private
function, loop, and cast failures follow the ownership rules described in the
tutorial and quick reference.

The REPL remains available after an error and appends a structured error value
to the stack. Its compact display is `err:<category, line>`; the diagnostic
includes the column and message. Scripts do not append this REPL-only value.

## Rune discovery

`bin/sigils runes` searches:

- the directory provided on the command line, when any;
- the working directory;
- a local `Grimoire/`;
- paths in `SIGILS_GRIMOIRE`;
- the package-bundled Grimoire.

It prints discovered `.rune` paths and optional YAML-frontmatter metadata
without executing the libraries.

For import syntax and library behavior, see
[Tutorial chapter 8](Docs/Tutorial/08-libraries.md) and the
[standard-library reference](Docs/Reference/libraries.md).

## Build output

`bin/sigils` is a tracked symlink to `.build/debug/sigils`. You can also invoke
that executable directly, but the `bin/` launcher is the repository's concise
entry point.
