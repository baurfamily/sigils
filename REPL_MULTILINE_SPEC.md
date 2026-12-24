# Sigils REPL Multiline Specification

## Purpose

The terminal REPL collects structurally incomplete submissions across Enter
presses, evaluates once when the joined source is complete, and preserves joined
source locations and history.

## Completeness result

Sigils exposes a non-executing source classification:

```text
complete
incomplete(expected: <description>)
invalid(error)
```

Classification must not mutate an interpreter's stack, bindings, or standard
I/O state.

`incomplete` is limited to missing closing structure where a valid continuation
can still complete the source:

- function, conditional, loop, recovery, struct, or contract delimiters;
- tuple and record delimiters;
- bracketed expressions;
- triple-quoted strings;
- regex literals;
- line interpolation;
- block comments.

Mismatched delimiters, malformed attachments, invalid separators, and other
irreversible syntax errors are `invalid`, not `incomplete`.

## Prompts and submission

- The primary prompt remains `> `.
- Continuation uses `... `.
- Enter appends the current line and a newline to the pending submission.
- `complete` evaluates the joined source exactly once.
- `incomplete` redraws with `... ` and awaits another line.
- `invalid` is not continued; the REPL evaluates or reports the normal error
  immediately.
- Empty lines are valid continuation lines and remain in the joined source.

## Cancellation

- Ctrl-C discards every pending line and returns to a fresh `> ` prompt.
- Ctrl-D with an empty primary line exits.
- Ctrl-D with an empty continuation line cancels the pending submission and
  returns to `> ` rather than exiting.
- Ctrl-D with text retains the existing character-deletion behavior.

## History and locations

- One completed multiline submission becomes one history item.
- History stores embedded newlines.
- Duplicate suppression compares the complete joined source.
- Recalling the item displays the multiline source safely in the one-line
  editor.
- Recalling and submitting it preserves the joined source exactly.
- Diagnostics use line and column positions relative to the complete joined
  submission.

## Editor boundary

The first slice keeps the editor single-line per interaction. Left/right,
Home/End, and deletion operate on only the current `... ` line. Editing prior
continuation lines and moving between visual lines are deferred.

Bracketed-paste newlines remain normalized to spaces in this slice. Enter,
not paste, requests a continuation line.

## Acceptance cases

### Continued construction

```sigils
> {double<1
...   2 *
... }>1
> 3 !double
```

The first three lines are one submission, leave the function binding installed,
and the next submission leaves `6`.

```sigils
> #(
...   name: "Ada",
...   age: 42
... )
```

This produces one record.

### Immediate invalid input

```sigils
> #(name: "Ada",,)
```

This reports `syntax-error` immediately and does not display `... `.

```sigils
> (1 2]
```

The mismatched closer is `invalid`, not `incomplete`.

```sigils
> 1 2 -> x
```

The malformed attachment is `invalid` and retains the ordinary error state.

### String and comment continuation

```sigils
> """hello
... world
... """
```

This completes one triple-quoted string.

An unfinished ordinary quoted string is `invalid` when Enter is pressed,
because ordinary strings are single-line:

```sigils
> "hello
syntax-error: Unterminated string
```

```sigils
> /* comment
... continued */ 1
```

This completes as source containing a block comment followed by `1`.

### History and cancellation

After cancelling:

```sigils
> {double<1
... 
... <Ctrl-C>
^C
> 3
```

Only `3` executes.

After completing a multiline function, Up recalls:

```text
{double<1\n  2 *\n}>1
```

as one item. The editor may render the embedded newlines safely as spaces only
for display, provided resubmission uses the original multiline history text.

### Source locations

```sigils
> {double<1
...   -> x
... }>1
```

The detached destination diagnostic reports line 2.

## Non-goals

- editing earlier continuation lines;
- multiline visual cursor movement;
- alternate-screen input;
- persistent history;
- multiline bracketed paste;
- multiline continuation in redirected standard input.
