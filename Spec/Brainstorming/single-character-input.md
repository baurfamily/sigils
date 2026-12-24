# Single-character input

## Summary

Add a blocking standard-input operation that returns control to a Sigils
program after one input event instead of waiting for a line terminator:

```sigils
stdio://in !readInput
```

The proposed operation supports:

- one printable Unicode character;
- special keys, such as Return, arrows, and function keys;
- an option controlling whether the input is echoed.

This is a standard-stream capability first. A `console:prompt` convenience
could be added later if the underlying behavior proves useful and consistent.

## Motivation

`console:prompt` and `stdio://in !readLine` currently require a complete line.
That makes simple menus, keyboard navigation, confirmations, and interactive
games need unnecessary input and ceremony.

Immediate input should allow a program to resume as soon as the user enters
one meaningful event:

```sigils
"Choose (a/b/q): " stdio://out !write
stdio://in !readInput ->input
```

## Proposed behavior

`readInput` blocks until:

1. one printable Unicode character is complete;
2. one special-key sequence is recognized;
3. EOF is reached; or
4. the run is cancelled.

It then returns immediately without requiring Return.

Printable input should use extended grapheme clusters. For example, a composed
emoji should be returned as one character rather than as several code points
or UTF-8 bytes.

EOF returns `.null`. Cancellation stops execution consistently with existing
interactive input.

## Result shape

Strings alone cannot distinguish printable input from arrow keys and other
special input without introducing ambiguous escape spellings. The proposed
result is therefore a record:

```sigils
#(kind: "character", text: "a")
#(kind: "key", name: "left")
#(kind: "key", name: "enter")
```

Modifier keys can be represented in the key result when supported:

```sigils
#(kind: "key", name: "left", modifiers: ["shift"])
```

The exact field names and supported modifier names remain open.

## Echo

Echo should be caller-selectable:

```sigils
stdio://in !readInput#(echo: true)
stdio://in !readInput#(echo: false)
```

The default remains to be decided. Echoing is familiar for ordinary terminal
input, while non-echoing input is useful for menus, games, and hidden choices.

For Studio, echoed input should be appended to the program transcript. A
non-echoing event should unblock the program without adding the entered value.

## Standard input

The same abstraction should work with:

- an interactive terminal;
- piped or redirected stdin;
- Sigils spec fixtures; and
- the Sigils Studio Program Console.

For non-interactive input, events are derived from the available text rather
than from terminal key events. Such input cannot contain terminal metadata
such as arrows or modifier keys unless a future fixture format explicitly
supplies events.

## Control and terminal details

The CLI terminal must leave canonical line mode while waiting for `readInput`,
restore it immediately afterward, and also restore it on EOF, error,
cancellation, and process interruption.

Escape-prefixed key sequences introduce a policy question: a standalone Escape
key must be distinguished from the beginning of an arrow/function-key
sequence. The implementation will need a bounded timeout or equivalent
terminal-input strategy before special keys can be supported reliably.

Studio already blocks the interpreter while waiting for input, but its console
currently accepts and submits whole lines. It will need an event-oriented input
state and controls that submit a key event immediately when one is requested.

## Scope

Initial scope:

- `stdio://in !readInput`;
- printable Unicode grapheme input;
- selected special keys;
- configurable echo;
- EOF and cancellation behavior;
- CLI, Studio, and spec-runner input adapters;
- public documentation and executable specs.

Deferred:

- `!console:promptInput` or similar convenience;
- pointer or mouse events;
- full terminal key-reporting protocols;
- debugger/live-input support.

## Estimate

- **Full proposal:** roughly 5-8 engineering days.
- **Character-only first phase:** roughly 3-5 engineering days.

The largest work item is not the Sigils method itself. It is coordinating
terminal raw mode, key-sequence decoding, Studio's event input, deterministic
fixture input, and reliable cleanup/restoration.

## Open questions

1. What name best fits the operation: `readInput`, `readChar`, or `readKey`?
2. What is the default echo mode?
3. Should modifiers be returned for ordinary character events as well as
   special-key events?
4. Which special keys are required initially?
5. How much terminal state should the record expose beyond kind, name, text,
   and modifiers?
6. Should line-oriented methods remain unaware of buffered input left after an
   input event, or share one ordered stream with it?
7. What happens to a later newline in the terminal after reading the last
   printable character of a line?

These decisions should be resolved in executable specs before implementation.
