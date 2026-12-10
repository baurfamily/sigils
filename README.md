# Sigils

An experimental, symbol-oriented language implemented in Swift. Confirmed behavior
lives in `Spec/TestCases`; `Spec/brainstorming.md` is design discussion, not a finished
language definition.

For curated language documentation, use the
[compact quick reference](Docs/Reference/README.md) or the
[human-oriented tutorial](Docs/Tutorial/README.md).

## Running

Requires Swift 6.0 or newer. Run these commands from the project directory:

```sh
swift build
swift run sigils repl
swift run sigils run program.sigils
printf '"hello" !print\n' | swift run sigils run -
printf '1 4 + !print\n' | swift run sigils
swift run sigils spec
swift run sigils runes
swift test
```

The executable is also available at `.build/debug/sigils`. `sigils program.sigils`
and `sigils -` are shortcuts for file and STDIN execution. With no arguments, a
terminal starts the REPL; redirected input executes as one program.

The REPL retains its stack and variable bindings between lines and displays the
stack bottom-to-top after each line. EOF (usually Ctrl-D on Unix) exits. Files and
STDIN start with an empty stack and bindings and emit only explicitly printed output.
Errors go to STDERR; noninteractive execution stops and exits unsuccessfully.

`sigils runes [paths ...]` discovers `.rune` files below the current
directory, the local `Grimoire/`, any `SIGILS_GRIMOIRE` path, and the
package-bundled Grimoire. Supplied paths add more roots. It prints file paths
plus optional YAML-frontmatter metadata without executing any library.

Each submission stops at its first error. Successful instructions before it retain
their state and output; failed primitive instructions leave their operands and
bindings unchanged. Function calls have the ownership and side-effect rules
described below. In the REPL, a structured error value is appended to the stack and the
next prompt remains available. Its display is `err:<category, line>`; the diagnostic
also includes a column and message. Scripts do not append the REPL-only error value.
No try/rescue or automatic continuation is implemented yet.

## Experimental desktop workspace

An optional native macOS Studio app lives in `Apps/SigilsStudio`. The current
rewrite targets **macOS 14+** and uses SwiftUI with CodeEditorView 0.16.1.
Studio is intentionally not cross-platform. The CLI does not depend on GUI
libraries.

From the repository root:

```sh
Apps/SigilsStudio/build-app.sh
# Open bin/Sigils Studio.app in Finder, or:
open "bin/Sigils Studio.app"
# Test the workspace:
swift test --package-path Apps/SigilsStudio --build-system native
```

The build script creates an ad-hoc-signed development app with an application
icon and file associations; rerun it after changing Studio. Apple Developer
signing and notarization are still required for public distribution.

The current workspace includes:

- a project folder navigator and document tabs;
- saving UTF-8 files, dirty indicators, and external-change warnings;
- Run for the active `.sigils` or `.rune` file, an interactive debug console
  sharing the latest run state, output console, and top-first stack, bindings,
  and definition inspectors;
- instruction-boundary debugging with Step, Step Into, Step Out, Continue,
  Run to Cursor, Stop, call-stack display, and execution-line highlighting;
- background project symbol indexing, project-aware completion and semantic
  highlighting, definition navigation, and a symbol browser;
- a native CodeEditorView-backed Sigils document;
- wrapped editor lines and a light or dark theme matching macOS;
- baseline lexical and semantic-token highlighting for Sigils source;
- incremental document state with dirty/saved tracking;
- standard macOS editor interaction and cursor/scroll state;
- a Studio-owned language service for inline diagnostics;
- initial keyword, operator, binding, and declaration completion;
- execution-line message decoration.

Studio prompts before overwriting a file changed outside the app. Run uses the
active editor text, including unsaved edits; imports use files on disk. The debug
console shares the completed Run interpreter, so it can inspect and manipulate the
stack and call definitions from that run. The console resets when a project
opens or when Reset to Run is selected. Output appears when execution finishes.
Debugger commands pause at immutable instruction boundaries, including inside
functions, methods, imported runes, and loop bodies. File creation, project
restoration, and richer scope visualization remain future work.
Interactive editor and workspace acceptance testing is still pending.
See [`Apps/SigilsStudio/PROPOSAL.md`](Apps/SigilsStudio/PROPOSAL.md) and
[`Apps/SigilsStudio/EDITOR_INTEGRATION_SPEC.md`](Apps/SigilsStudio/EDITOR_INTEGRATION_SPEC.md)
for the approved architecture and acceptance criteria.

The previous prototype's instruction stepping behavior remains available in
StudioCore as reference for the upcoming debugger, but is no longer connected
to the active editor. The quick terminal REPL remains unchanged; history
navigation and the approved `!stack:clear` operation are still pending.

## Supported language

| Syntax | Behavior |
| --- | --- |
| `5`, `12.2`, `-8`, `0.1` | Push a number onto the stack. |
| `"hello, world"` | Push a single-line, double-quoted string. |
| `"Hello, {{name}}"` | Interpolate one private result into a string. |
| `"""` newline-delimited text `"""` | Push an indentation-normalized multiline string. |
| `.true`, `.false`, `.null` | Push a boolean or the existing null value. |
| `1 4 +` | Push both numbers; `+` consumes them and pushes their sum. |
| `4 1 -`, `2 3 *`, `8 2 /` | Subtract, multiply, or divide the top two stack values. |
| `"hello" " " + "world" +` | Concatenate strings, leaving the result on the stack without printing. |
| `"hello" !print` | Consume the top value and print it with a newline. |
| `5 ->x` | Consume the top value and store it in variable `x`. |
| `5 ?->x` | Inspect the top value and store it in `x` without removing it. |
| `x` | Push the current stored value without consuming or modifying the binding. |
| `@(1, 3)` | Consume an indexed stack slice in selector traversal order. |
| `|` | Put a structural boundary on the stack. |
| `| 1 2 |<` | Consume the segment and boundary, pushing one array `[1, 2]`. |
| `| 1 2 |>items` | Consume the segment and boundary, storing the array directly in `items`. |
| `items <|` | Consume the top array and expand its elements one level onto the stack. |
| `(1, "two")` | Push one immutable tuple value. `()` and `(1)` are valid. |
| `#(name: "Ada")` | Push one immutable anonymous record value. |
| `Pet#(name: "Ada")` | Construct a named struct from a record. |
| `person.name` | Read an existing named field; a missing field is an error. |
| `person^@"name"` | Read a record key, producing null if it is missing. |
| `1 2 ,` | Consume and splice two values into a tuple. |
| `| 1 2 |!method` | Call a private-input function with explicitly selected stack segments. |
| `"hello"^` | Decompose a string into an array of extended-grapheme strings. |
| `"hello"^@1` | Select sequence element 1 from the left; arrays use the same syntax. |
| `"hello"^@(1, 3)` | Select a sequence slice as one array. |
| Spaces and newlines | Separate instructions; `1 4+` also works. |

Outside bracketed expressions, binary operators are postfix and consume only the top two existing stack values:
the top is the right operand, and the value below it is the left operand. Deeper
entries are untouched. Operands can come from earlier REPL lines; an operator never
reads ahead for a value. Fewer than two stack values is an error unless an open
boundary supplies null for the missing operands (see below).

There is no unbracketed infix syntax or precedence system. `1 2 3 * +` produces `7`, while
`1 2 + 3 *` and `3 2 1 + *` produce `9`. `1 + 2` fails on an empty starting stack.
`-` directly followed by a digit starts a signed literal: `4 -1` pushes two numbers,
whereas `4 1 -` subtracts. Type mismatches, missing operands, unsupported syntax, and
unknown functions are errors with line/column locations. Adding a number to a string
does not implicitly convert the number to text.

### Variables

Destination names must be attached: `->x` is valid; `-> x` and bare `->` are errors,
not discard instructions. Names are case-sensitive ASCII identifiers: a letter or
underscore followed by letters, digits, or underscores. For example, `_result2`
is valid. There is one binding namespace per lexical scope, with rebinding allowed;
function names share it with other variables.
Each spec case starts with fresh bindings.

```text
10 3 ->right ->left
left right - !print
```

This prints `7`. Reads push values rather than live binding references:
`5 ->x x 8 ->x !print` prints the earlier `5` and leaves `x` bound to `8`.
Undefined reads are errors, whereas reading a stored null succeeds. Storing with
an empty stack is currently an underflow error; this remains a medium-confidence
rule pending loop design. Live stack references and forward storage are deferred.

### Functions and lexical closures

Definitions create callable values without executing their bodies. The colon in
`{:name ...}` registers the callable in the **current** scope, not its parent.
`!name` invokes it; bare `name` pushes its value for storage or passing as an input.
Standalone postfix `!` invokes a callable value from the top of the stack.
Anonymous `{ ... }` definitions push their value directly:

```text
{:sum +}
2 3 !sum !print

{<2 + }>1 ->add
99 2 3 !add
```

The first call prints `5`. The second leaves `99 5` on the stack.

| Definition | Stack behavior |
| --- | --- |
| `{:name ...}` or `{ ... }` | Share the caller's stack. No output annotation. |
| `{:name<N ...}>M` or `{<N ...}>M` | Consume N inputs into a private stack; return its top M values. Plain `!` takes N values, while `|!` packages N segments as N arrays. |
| `{:name<N %callback<I>O ...}>M` | Require an attached callback with input/output signature `I`/`O`. |
| `{:name?<N ...}>M` or `{?<N ...}>M` | Copy the same N inputs, preserving the caller's values or segments. |
| `{:name<| ...}>M` or `{<| ...}>M` | Receive an array's elements or a scalar singleton with `!`; receive the nearest segment's elements with `|!`. |
| `{:name?<| ...}>M` or `{?<| ...}>M` | Copy the same collection input, preserving the caller's top value or segment. |

Counts are attached nonnegative integers, not indices. Private functions require
an attached output count or `}>|`; zero inputs and zero outputs are supported. Inputs and
returned values keep their bottom-to-top order. Returned values append to the
caller stack; remaining private values are discarded. For example,
`2 3 !{?<2 + }>1` leaves `2 3 5`. `!{ ... }` directly invokes an anonymous function.
All calls are synchronous.

Functions can require one callback with `%name<inputs>outputs` in the declaration:

```text
{:apply<1 %operation<1>1 !operation }>1
5 !apply%{<1 2 * }>1
```

The call-site callback is not a stack input. It may be a named callable, a
module-qualified export, or an anonymous function. It is bound in the invoked
function's local scope and invoked normally as `!operation`. Required callbacks
must be supplied, while callbacks passed to functions that do not declare one
are errors. The attached callable's fixed or collection input/output signature
must match the declaration. Callback validation happens before private inputs
transfer. Result types remain ordinary runtime checks at their use sites.

The call site chooses the input source. Plain `!` with `<|` consumes only the top
value: an array is unpacked one level, while a non-array supplies one private
value. Nested arrays remain single elements. An empty array is valid zero-element
input; an absent top value fails before entering the body.

Attached `|!` with `<|` selects values above the nearest boundary and removes that
marker. Without a marker it selects the whole stack, which may be empty. For example:

```text
{:addPair<| + }>1
99 | 10 20 |!addPair
```

This leaves `99 30`. Using `?<|` instead leaves `99 | 10 20 30`: the returned
value appends above the retained marker. The same body accepts
`| 10 20 |< !addPair`, returning scalar `30`. Bounded input does not automatically
reduce a segment: with no marker, `99 10 20 |!addPair` returns only `30`, discarding
the private `99`.

With `<N`, marked calls collect N segments into N array arguments, preserving
bottom-to-top order. Each live marker supplies a segment, plus one implicit bottom
segment (which can be empty). Too few segments fail before any transfer:

```text
{:collectTwo<2 }>2
99 | 1 2 3 |!collectTwo
```

This leaves two arrays: `[99]` and `[1, 2, 3]`. `<1` packages one segment;
`<0` selects none. Plain `!` with `<N` still takes N ordinary values without
packaging and cannot cross a marker.

`}>M` always returns M values directly, regardless of calling form. `}>|` returns
the entire remaining private stack: plain `!` packages one array; marked `|!`
returns a bounded segment, including a marker for empty results. For example,
`1 !{<| ->x x }>|` leaves one array `[1]`, while
`99 | 1 |!{<| ->x x }>|` leaves `99 | 1`. Result boundaries make marked calls
safe to chain without accidentally including earlier caller values.

Copied marked calls with `}>|` leave the source intact and put results behind a
separate new boundary. Fixed outputs still append directly above any retained
source marker. Explicitly collecting the private stack with `|<` and returning
`}>1` forces one array result even for a marked call.

Shared-stack marked calls and collection returns with unclosed private boundaries
are unsupported and report `type-error`. Fixed private output counts cannot
return a structural marker or values below one.

Variables obtain data from the **defining** scope, while stack inputs obtain data
from the **calling** scope. A definition snapshots its defining scope's bindings.
Each invocation starts with fresh local bindings from that snapshot; ordinary
reads and writes are local, and writes do not change later invocations' defaults.

Use `:x` / `->:x` to read/write the immediate lexical defining parent, and `::x` /
`->::x` for the lexical root, regardless of the caller. `?->:x` and `?->::x`
preserve the stored stack value. Scoped calls use `!:name` or `!::name`.
Marked scoped calls use `|!:name` or `|!::name`.
There is no implicit lookup fallback to an outer scope.

```text
10 ->x
{:snapshot<0 x }>1
{:live<0 :x }>1
20 ->x
!snapshot !live
```

This leaves `10 20`: bare `x` uses the definition-time snapshot, while `:x`
reads the live defining binding. Escaping functions retain their lexical scope:

```text
{:makeCounter<1
  ->count
  {<0 :count 1 + ->:count :count }>1
}>1
10 !makeCounter ->counter
!counter !counter
```

This leaves `11 12`. Each factory call has independent live bindings; aliases of
the same returned callable share those bindings. Closures and function bindings
remain usable across REPL submissions. Nested named definitions stay local unless
their callable value is explicitly returned or stored in an outer binding.
No separate capture list or closure marker is needed.

Insufficient inputs fail before transfer. After transfer, consuming inputs remain
consumed even if the body fails. A failure preserves output and explicit outer
writes; shared-stack prefix changes remain, but private working values are
discarded. Too few declared outputs is an underflow error with no partial return.
Body diagnostics retain the original definition's line and column.

Calling an absent name is `unknown-function`; calling a non-callable binding is
`type-error`. Built-in `!print` takes precedence over a local binding of that name.
Calls are limited to 128 active frames, with an additional recursive re-entry
limit described below. Async
execution, mutable-object copy rules, and function-aware stepping remain deferred.

#### Recursion

`!!` invokes the **currently executing function by identity**, without looking up
a name. It works for named and anonymous functions, including escaped closures
and aliases whose original name has since been rebound. Each invocation gets
fresh locals and uses the function's normal input/output and failure contracts.
It is an ordinary nested call: execution resumes after it returns, not at a loop
restart point.

```text
{:sum<1
  ->n
  n
  (? [n > 0] n 1 - !! +)
}>1
4 !sum
```

This leaves `10`. Direct conditionals and loops do not change which function
`!!` targets. Inside an invoked helper, however, `!!` targets that helper.
An explicitly invoked conditional branch closure is also a function; unbraced
gates do not introduce one.
`|!!` uses the ordinary segment-input rules, and `~!!` uses the isolated, empty
working stack of a computed fallback. `!!` outside a function raises `invalid-context`;
an unused fallback such as `5 ~!!` does not require an active function.

Ordinary lookup is unchanged: no implicit local self-name is installed.
Named direct or mutual recursion can use live defining-scope references such as
`!:other`. A lexical parent is a scope, not an implicit containing-function
binding: if root-bound `outer` defines `inner`, `!:outer` inside `inner` searches
the invocation locals of `outer`, not root. Use `!::outer` for the root binding,
or explicitly place a callable alias in the parent's locals before defining the
helper and use `!:alias`.

For native-stack safety, an already-active function cannot be re-entered when
**16 or more function frames** are active. This includes helper frames and applies
equally to `!!`, aliases, and named mutual calls; the check happens before input
transfer. The general 128-frame ceiling still applies to non-recursive calls.
Exceeding either limit raises `type-error`. There is no tail-call optimization.

### Booleans and bracketed expressions

`.true` and `.false` are boolean literals, displayed and printed with their dot.
`.null` pushes the existing null value; it still displays as `null` and prints
nothing. Bare `true`, `false`, and `null` are ordinary variable names.
Other attached dot names, such as `.maybe`, are valid syntax but produce
`name-lookup-error`; general enum declarations are not implemented.

Postfix `<`, `<=`, `>`, `>=`, `==`, and `<>` consume two operands and push a boolean.
Ordering requires numbers. Equality supports matching number, string, boolean,
or null types; mismatched types and function/error comparisons are type errors.
`<>` is inequality, the inverse of `==` for supported types; `!=` is not an alias.
This keeps `!` exclusively for invocation.
Failed operations preserve their operands.

```text
10 20 < ->smaller
[10 < 20] ->alsoSmaller
[[3 * 3] / [1 + 2]]
```

Both variables hold `.true`; the last expression pushes `3`.
Brackets allow exactly one binary operation, with explicit nesting for compound
expressions and no precedence rules. Operands may be literals, scoped variable
reads, nested expressions, or non-consuming `?@index` stack peeks. Calls and
consuming `@index` movement inside brackets are not supported.

`#` reports cardinality without consuming its source. Bare `#` counts the
nearest bounded stack segment, while `#name` counts a named array, tuple,
record, struct instance, struct type, or string. Strings count graphemes.
`#(...)` remains record construction, so count a constructed record as
`#(...) #`; `##(...)` is intentionally invalid.
Parsed binary expressions share the postfix operation evaluator without exposing
intermediate values on the caller stack; source text is not arbitrarily reordered.

A single operand `[value]` explicitly coerces to boolean: zero, empty string,
and null are false; other numbers and nonempty strings are true; booleans remain
unchanged. Functions and error values cannot coerce.

Logical `&&` and `||` require boolean operands, with no implicit coercion.
Bracketed expressions short-circuit: `[.false && missing]` is `.false`, and
`[.true || missing]` is `.true`, without looking up `missing`. A required operand
must evaluate to a boolean; skipped operands must still have valid expression
syntax. Continue using explicit nesting instead of precedence:

```text
[[x <> 5] && [x <> 3]]
```

Postfix `.true .false &&` combines already-evaluated values; it cannot skip
instructions that produced them. Both operands are validated before consumption.
User-defined infix calls and operator overloading are not implemented.

### Conditional execution

`(? ... )` selects the first matching branch, with an optional final default.
Conditions require booleans; use `[value]` for explicit coercion. Later conditions
and bodies are not evaluated after a match. No match without a default produces
no values, not `.null`.

```text
10 ->value
!(?
  [value < 0] { "negative" !print }
  [value == 10] { "ten" !print }
  { "other" !print }
)
```

This prints `ten`. `{ ... }` constructs a closure, and the leading `!` invokes the
selected callable. Alternatively, invoke within the selected branch:

```text
(? [value == 10] !{ "ten" !print } !{ "other" !print })
```

Both invocation forms use normal function scope and stack rules: fresh locals,
shared stack by default, and explicit `->:name` for parent writes. Bare closures
can instead be selected, stored, and called later:

```text
(? .true { 7 }) ->saved
!saved
```

An unbraced single-branch gate executes all remaining instructions through `)`
directly in the surrounding scope, without introducing a hidden closure:

```text
0 ->x
(? .true 1 ->x x !print)
```

This updates `x` and prints `1`. An unbraced sequence of calls is not then/else;
use explicit `{ ... }` or `!{ ... }` boundaries for multi-branch forms.
Parentheses do not introduce a lexical scope; invoking a closure does.

`!(? ... )` requires exactly one newly produced callable on top when a branch
matches. It never invokes an unrelated value already on the stack. No match is a
no-op, but a selected branch producing no callable, a non-callable, or multiple
results is a type error. A selected branch can run a factory first:

```text
!(? .true !{ { "returned function" !print } })
```

The inner call returns a closure; the outer call invokes it.
Successful prefix output and side effects survive failures, following existing
shared/private function rules. Conditions and definition boundaries are parsed,
but ordinary instructions inside function bodies remain lazy until invocation;
skipped names are not resolved. Braces and quoted strings must still be delimited.
Expression and direct conditional nesting are limited to 128 levels.
Debugger stepping executes each complete conditional as one instruction.

### Stack boundaries and arrays

`|` marks a live runtime stack boundary; it is not null data and creates no
variable scope. `|<` collects back to the nearest marker and pushes one array.
`|>name` collects the same segment directly into a binding, equivalent to
`|< ->name`. Destinations must be attached and accept the existing `:name` and
`::name` lexical prefixes.

`<|` expands one top array value onto the surrounding stack. Expansion preserves
element order, is only one level deep, and does not recreate a structural
boundary consumed by an earlier collection. Open a fresh boundary before
expansion when a separate segment is required. Empty arrays are consumed without
adding values; non-array values and missing operands produce errors without
changing the current segment.

Collection preserves bottom-to-top order and consumes its marker. Without a
marker it collects the entire stack; an empty source produces an empty array.
Arrays are single values, can contain mixed values and closures, and retain
value-snapshot behavior when read or rebound. An inner `|<` leaves an array
in the outer segment, while an inner `|>name` removes it into storage:

```text
99 | 1 | 2 3 |< 4 |<
```

This leaves `99 [1, [2, 3], 4]`. Use spaces between bare markers: `| |` opens
two boundaries, whereas `||` remains logical OR.

Ordinary top reads at a boundary observe null without removing the marker or
reaching earlier values. Both `->name` and `?->name` store that null without
pushing a value; `!print` emits nothing. Arithmetic can produce actual null
above the marker: `99 | 2 + |<` leaves `99 [null]`. Explicit `.null` and null
results remain array data, not structural markers.

Open boundaries persist across REPL submissions. Indexed operations touching
or crossing a marker currently report `type-error` without changing the stack;
marker movement is deferred, not permanently prohibited. Ordinary storage cannot
store a marker as data.

Arrays and markers have readable REPL/Studio displays, and YAML expectations
use nested sequences (for example, `stack: [99, [1, 2]]`). Language-level array
printing, equality, boolean coercion, and element indexing are not implemented.
Unsupported array printing/operators report `type-error` without consuming their
operands. Collection and bounded calls use the same runtime in the REPL,
file/STDIN execution, YAML cases, and the step-over debugger.

Postfix `^` provides sequence access for strings and arrays. Bare `^` consumes
one sequence and pushes its components as an array; `^@index` consumes the
source and pushes one selected component. Sequence indexes start at zero from
the left, unlike live-stack `@index`, which starts at the stack top. Strings
decompose into ordinary one-grapheme strings using extended grapheme clusters,
so combining marks and multi-scalar emoji remain together. Arrays retain their
element order. Invalid indexes and non-sequence operands leave the source
unchanged.

The standard `strings` library adds grapheme-aware `index`, `lastIndex`,
`indexes`, `repeat`, `split`, and `slice` alongside the existing
`length`, `isEmpty`, `reverse`, `join`, `startsWith`, `endsWith`, and `contains`.
Absent searches return `.null`; split preserves empty fields.

### Loops and carried state

Ordinary `(body)` consumes one array or scalar value. Arrays iterate left-to-right;
a scalar supplies one iteration. Marked `|(body)` consumes the nearest stack
segment, including its boundary, or the whole stack if no boundary exists.
Segments iterate top-to-bottom. The complete source is consumed before execution;
unread elements are isolated from the loop's private working stack.

```text
| 1 2 3 |< (0; +)>1
| 1 2 3 |(?->element element *)>|
```

The first example returns `6`. The second returns the bounded segment `| 9 4 1`.
Each next element is pushed above the retained working values. After each step,
`)>N` keeps only the top N values; `)>|` keeps everything. With no annotation
(or `)>0`), nothing is retained. These are carried values, not separate outputs
emitted each iteration. At completion:

- `)>N` returns N ordinary values directly; insufficient values cause underflow.
- `)>|` packages the working values as an array for ordinary loops, or a bounded
  segment for marked loops, including when empty.

A top-level `;` separates once-only initialization from the repeated body.
Initialization runs after source selection, before the first element is supplied,
even for empty input. Thus `| |< (0; +)>1` returns `0`; without the seed, empty
input with `)>1` underflows. Missing ordinary input prevents initialization.

#### Batched collection input

Attach `<N` to the opening parenthesis to supply **up to |N| raw source values**
per iteration: `(<5 body)` for an array/scalar, or `|(<5 body)` for a segment.
N must be a nonzero integer; `<0` and `<-0` are syntax errors. Omitting the width means
`<1`. This syntax is for collection loops only, not repetition loops or optional
function arguments; function `<N` still requires exactly N inputs.

Widths can also be attached variable names: `(<batch_size ...)` or
`|(<batch_size ...)`. Ordinary lexical lookup applies, including captured values
and explicit parent/root forms `<:width` and `<::width`. Resolve and validate the
value **once per loop entry**, before consuming the source or running initialization.
Rebinding it during initialization or the body does not resize the current loop;
a later loop entry resolves it again using the usual lexical rules.

A named width must contain a nonzero whole number exactly representable as an
integer count. Negative values reverse traversal just like negative literal
widths. Invalid values produce `type-error`, and missing names produce
`undefined-variable`, without consuming the selected source or running initialization.
This does not add header expressions or named counts to function declarations.

Seven elements with `<5` execute the body twice, with five values then two.
The last batch is not padded. Empty sources execute no body iterations, but
still run an initializer. Traversal order is unchanged: array batches arrive
left-to-right; segment batches arrive top-to-bottom. Values are pushed in that
sequence, so a marked batch from `1 2 3 4 5 6 7` produces working values
`7 6 5 4 3`, with `3` on top, followed by a batch `2 1`.

Negative widths reverse the **whole source's normal traversal before batching**,
not just the values within each forward batch:

| Source containing `1 2 3 4 5 6 7` | `<5` batches | `<-5` batches |
| --- | --- | --- |
| Array | `[1, 2, 3, 4, 5]`, `[6, 7]` | `[7, 6, 5, 4, 3]`, `[2, 1]` |
| Segment | `[7, 6, 5, 4, 3]`, `[2, 1]` | `[1, 2, 3, 4, 5]`, `[6, 7]` |

`<-1` provides reverse element-at-a-time processing. The sign affects only
source traversal, never initialization or carried values.

There is no automatic batch array, count binding, or separator between carry
and incoming values. Carry remains at the bottom of the private stack.
Use negative indexing to reach it even when the last batch is short:

```text
| 1 2 3 4 5 6 7 |< (<5
  0 0;
  @-1 ->sum
  @-1 ->passes
  |< (0; +)>1
  sum +
  passes 1 +
)>2
```

This returns `28 2`. Each step moves the two initial/carried values from the
bottom, sums only the incoming batch, then reconstructs `[sum, passes]`.
The usual carry contract applies once per batch; unretained values are discarded.
Early exit and failure still consume the entire selected source, not just the
current batch. The [batch-five sample](Samples/Batching/batch-five.sigils) uses the same
negative-index technique with an array accumulator.

The [batcher factory](Samples/Batching/batcher-factory.sigils) captures a different width
in each returned function:

```text
{:makeBatcher<1
  ->batch_size
  {<1
    (<batch_size
      | |<;
      @-1 ->batches
      |< ->batch
      batches !{<| batch }>|
    )>1
  }>1
}>1
```

`2 !makeBatcher ->batch2` and `5 !makeBatcher ->batch5` create independent
batchers. Each consumes one array and returns an array of batches. `<1` keeps
that source array intact until the loop selects it; `)>1` carries the accumulator,
and `}>1` returns it directly rather than adding another array wrapper.

#### Scope and control flow

Parentheses introduce **no lexical scope**: bindings and writes use the surrounding
scope and remain visible afterward. Invoke a closure inside the body for fresh
per-iteration locals, or wrap the entire loop in a closure for one enclosing scope.

`(*body)` repeats without a collection source. Within any loop, `?[test]`
continues when true and exits the innermost loop when false. Tests can occur at
the start, middle, or end of the body and must produce a boolean, which is not
pushed onto the working stack. `?[[1 + 2]]` explicitly coerces the number to true.

```text
0 ->count
(*:again
  count 1 + ->count
  ?[count < 3]:again
  ?[.false]
)
count
```

This leaves `3`. An attached `:label` names a repetition loop;
`?[test]:label` restarts that enclosing loop when true and falls through when
false. An outer restart skips the rest of intervening bodies. A normal stop
applies the current carry contract before returning.

Early stops discard unread source elements. Failures discard private working
values and return nothing, but preserve prior output and surrounding binding
writes. Caller values outside the selected source remain untouched.

Direct loop nesting within a function is limited to 32 as a runtime stack-safety guard.
Source-preserving loops, labeled collection restarts, initialization-time control
transfers, and multiple initialization separators are not supported.
Repetition initialization runs once before the repeated body; restart transfers
do not rerun the seed. Unknown/duplicate active labels and cross-function jumps are
syntax errors; labels cannot cross function calls. Collection carry cannot
contain unclosed private boundaries.

### Defaults

`~fallback` preserves the current top value unless it is null or the current
segment is empty. In those cases it supplies the fallback, replacing an explicit
null rather than adding another value above it. A boundary is preserved: defaulting
`99 |` with `~8` leaves `99 | 8`, without inspecting the earlier `99`.
Likewise, `.null .null ~8 ~8` leaves `.null 8`: once the top is nonnull, another
default does not search for nulls below it.

Zero, false, empty strings, empty arrays, and stored error values are present
values, not reasons to use a default. Only null and absence trigger defaulting.

```text
~0 ->count
.null ~7 !print
count~10 !print
```

This prints `7` and `0`. Reads and storage are unchanged: `value~otherVar`
means the same thing as `value ~otherVar`. An undefined `value` still raises
`undefined-variable` before `~` executes. Defaulting does not rebind `value`;
use `value~otherVar ->value` to store the chosen result.

Fallbacks are lazy single scalar literals, variable reads, bracketed expressions,
or explicit function calls. `5 ~missing` preserves `5` without resolving `missing`; scoped reads use
the normal captured/local, `:parent`, and `::root` rules. A stored function
chosen by `~handler` remains a function value rather than being invoked.

Bracketed fallbacks can compute a starting value or a boolean from existing
bindings: `start~[last + step]` and `enabled~[attempts < limit]`. An explicit
false `enabled` remains false. Expressions read bindings without consuming caller
values and are evaluated only when needed: `5 ~[missing + 1]` leaves `5`.
Existing bracket rules still apply, including nested expressions and `[value]`
boolean coercion; function calls inside brackets remain unsupported.

Use `~!makeDefault` or `~!{<0 7 }>1` to compute a value only when needed.
Named/scoped calls, immediate anonymous calls, and `~!!` self calls inside a
function are supported. Each runs on an
**isolated, initially empty working stack**. Unannotated calls select the top
ordinary result and discard private leftovers, effectively applying `<0 ... }>1`
for this use. Thus `~!{ 7 8 }` supplies `8`, and named unannotated functions follow
the same rule. Explicit declarations are honored and must return exactly one
value; arrays and null count as one value, but structural boundaries do not.
The call cannot consume the null being replaced or other caller values.
Existing function declarations still apply: `{ 7 }` is shared-stack syntax;
`{<0 7 }>1` declares private zero-input/one-output behavior.

```text
99 .null ~!{<0 2 3 + }>1
```

This leaves `99 5`. Unused fallback calls are not looked up or invoked.
Malformed fallback syntax is still rejected, even when unused; function bodies
retain their usual lazy instruction parsing.

On fallback failure, caller values and boundaries remain unchanged. Output
already printed and explicit binding writes survive, following ordinary function
failure rules. An empty result segment raises `stack-underflow`. Explicit
multi-result declarations, such as `}>2`, raise `type-error` in fallback position;
errors within a called function retain their normal categories and source locations.
Computed defaults are stepped over as one debugger instruction.

Defaults do not weaken required function input counts or make empty loops run.
Use explicit loop initialization, such as `(0; +)>1`, for a reduction seed.
Initialization starts with an empty working stack, so `(~0; +)>1` is equivalent
there. To make a conditional choice, first read an existing nullable binding,
as in `(seed~0; +)>1`.
General conditional-call forms remain outside default syntax; a function call
can wrap more involved computation.
For native-stack safety, a computed fallback cannot start when 16 or more function
calls are already active. Recursive fallbacks also obey the recursion limit above.

### Peeking

`?` is a modifier meaning inspect without consuming, not a standalone duplication
instruction. For variable storage, use `?->name`. The name
follows the same rules as `->name`, and an empty stack is an underflow error.
The modifier and destination must be attached; `? ->x`, `?-> x`, and bare `?` fail.

```text
5 ?->copy ->original
copy original + !print
```

This prints `10`: peeking leaves `5` available for the consuming storage. It does
not push an extra value. The binding captures a value, not a live stack reference.
Strings, null, arrays, functions, and REPL error values can also be inspected this way.

Inspection modifiers on arithmetic, printing, or comparisons are not
implemented. `_` remains an ordinary variable name, not a special stack destination.
Use `?@0` to duplicate the top entry.

### Random stack access

`@index` moves an entry to the top; `?@index` copies it to the top, preserving the
original. Indices refer to the current stack: `0` is the top, `1` the next entry,
`-1` the bottom, and `-2` the next entry from the bottom. Other entries keep their
relative order. An attached variable can supply the index: `@depth` or `?@depth`.
Indices must be finite whole numbers; strings, null, and fractional indices fail.

Indexed storage resolves its destination **before** consuming the top source.
`->@index` replaces the destination and removes the source from its old position;
`?->@index` preserves the source. Writing the top back to itself is a no-op.

Each example below independently starts with `10 20 30`:

| Operation | Resulting stack |
| --- | --- |
| `@1` | `10 30 20` |
| `?@0` | `10 20 30 30` |
| `->@1` | `10 30` |
| `?->@1` | `10 30 30` |
| `->?@2` | `10 30 20` |
| `->?@3` | `30 10 20` |

**Experimental insertion:** `->?@index` moves the top value into a gap without
discarding any destination entry. Gaps are resolved against the original stack:
`0` is above the top, `1` immediately below it, and `count` below the bottom.
Negative gap indices count upward from the bottom: `-1` is the bottommost gap.
Removing the source adjusts the gap as necessary; inserting into gap `0` or `1`
therefore leaves the original stack unchanged.

Insertion syntax and gap rules remain low confidence but are available in the REPL.
Combining source preservation and insertion (`?->?@index`) is not supported yet.
The behavior files are `02.02-stack-reading.yml`, `02.03-stack-replacement.yml`,
and `02.04-stack-insertion.yml`; all now execute, with low-confidence results
reported separately and non-blocking.

Invalid or out-of-bounds access leaves stack entries untouched. Reads from an empty
stack are out of bounds; indexed writes without a source report stack underflow.

Tuple selectors use `(start, width)` for stack and sequence access. Stack starts
follow scalar `@` coordinates; positive widths move toward deeper indices and
negative widths move toward shallower ones. All positions resolve against the
original stack before any values move, and selected values append in traversal
order. `?@(start, width)` copies instead of consuming. Zero width selects nothing.

Sequence slices use the source's ordinary left-based indexes and `^@` returns one
array. Width sign determines whether indexes increase or decrease, including for
strings, arrays, and tuples. Crossing an edge reports `stack-index-out-of-bounds`
atomically.

Tuples are immutable, ordered value snapshots. Parentheses construct tuples
directly; commas separate their expressions, and both `()` and `(1)` are valid.
Postfix comma consumes two values and splices tuples one level while treating
other values as singleton elements. At an empty or singleton boundary, comma uses
the boundary position to construct `()` or `(1)`, respectively; otherwise an
unused boundary remains in place.

Tuple values support printing, recursive equality, and sequence access. `^`
materializes their elements as an array, and `<|` remains array-only.
Tuple arithmetic treats equal-arity `+` as recursive elementwise addition.
Scalar `*` scales recursively, while tuple `*` tuple computes a flat numeric dot
product. Shape and component failures are atomic `type-error`s.

Anonymous records are immutable keyed snapshots. `#(name: "Ada", age: 36)`
constructs one record; `#(name)` uses a matching binding for its value.
Identifier keys are strings. Duplicate keys are errors, and records compare and
hash by fields independent of order. Field order is not guaranteed. Keys may
include numeric, boolean, null, tuple, or record literals, including records
containing arrays and nested records.

`person.name` reads the string key `"name"` and reports `undefined-field` if it
is missing. `person^@"name"` selects by key and returns null if missing;
`person^@"name" ~"unknown"` defaults both an absent key and a stored null.
Record `^@` is keyed rather than positional: a tuple is an exact key, not a
slice. Bare `^` is not supported on records, and key-existence checking remains
undesigned.

Named structs describe typed field contracts:

```sigils
{#Mammal<#(sound:string, legs:integer~4, ~paws:integer)
  paws~legs ->paws
;
  {:report sound !print paws !print}
}
"Bark" ->sound
Mammal#(sound) ->animal
animal !report
```

`~paws:integer` permits the `paws` key to be omitted, while
`legs:integer~4` permits omission and supplies `4` as its initial value. The
seed initializes omitted inputs before a struct is usable. Field types are
`string`, `integer`, and `boolean`; supplied null or incorrectly typed values
raise `argument-error`, and fields left unset by the seed raise
`initialization-error`. Explicit casts (`#(sound: "Bark") !Mammal`) drop
additional keys, while direct method dispatch preserves them in `.self`.
Method field bindings are read-only; `.type` identifies the declaring type,
and `!!method` calls a sibling method on the current receiver. Functions and
methods may use ordinary input contracts and attached option records.
`Mammal#attributes` casts a bound record. Struct equality compares fields of
the same type. Factories, static methods, and collision rules remain deferred.

Local file locations are values written as interpolated URIs:

```sigils
file://input.txt !open#(mode: "read") ->input
input !readLine ->line
input !close

file://output.txt !open#(mode: "write") ->output
"hello" output !write
output !close
```

The location receiver opens a shared runtime handle. Copies of a handle share
position and closed state. `!read` consumes the remaining UTF-8 text, `!readLine`
returns one line or `.null` at EOF, and `!readLines` returns the remaining lines
as an array. `!write` writes exact text without a result. A marked method call
such as `| "one" "two" output |!writeLines` writes the selected values with line
endings and returns no value. Relative paths resolve against the executing file
or REPL working directory.

Standard streams are persistent, unclosable handles:

```sigils
"hello" stdio://out !print
stdio://in !readLine
"warning" stdio://err !write
```

Receiver `!write` emits exact strings, while receiver `!print` applies the
standard display conversion and appends LF. `!toString` provides the reusable
runtime conversion; the `console` rune implements qualified `!console:print`
from `!toString` plus the output handle. `!console:prompt` writes its question
without a newline and reads one line from standard input.

The `numbers` system rune provides strict native conversion from strings:

```sigils
&:numbers
"12.5e2" !numbers:parse
"not a number" !numbers:tryParse
```

`parse` accepts a complete finite decimal number, including an optional sign
and exponent, and reports `argument-error` for invalid text. `tryParse` follows
the same grammar but returns `.null` for invalid or out-of-range text.
`randomInt` requires inclusive `min` and `max` integer options and returns a
random value in that range.

Numbers currently use finite IEEE-754 `Double` values. Decimal arithmetic may round,
and integers beyond 2^53 are not all exactly representable. Whole-number output omits
the `.0` suffix. Numeric equality in specs is exact, not tolerance-based.

Division is true floating-point division: `5 2 /` produces `2.5`. Dividing by zero
(including `0 0 /` and negative zero) consumes the operands and pushes null instead
of infinity or an error. Detached `%` is floor modulo, so the result has the
divisor's sign: `-17 5 %` produces `3`, while `17 -5 %` produces `-3`.
Modulo by zero also produces null. Attached `%callback` remains callback syntax.
Other numeric overflow remains an error.

**Provisional null behavior:** numeric arithmetic propagates null, and string
concatenation treats it as empty text. `!print` consumes null without emitting any
bytes, including a newline. The REPL displays null stack entries as `null`; this is
a display label; use `.null` for an explicit null literal.

All quoted strings support `{{...}}` interpolation. The body executes as ordinary
Sigils on a fresh private stack with the current lexical bindings. It must leave
exactly one value; caller stack values are not available as body inputs. Numbers,
strings, booleans, null, arrays, tuples, records, and structs have display forms. A failed body
leaves no partial string, though explicit output from the body survives. Use
`{{{` and `}}}` to insert literal braces.

Triple-quoted strings begin and end on their own aligned indentation. The opening
and closing newlines are structural, and the opener's indentation is removed from
every content line while additional indentation remains. Interpolation and literal
brace escaping work in both string forms. Ordinary text is still single-line, but
an interpolation body may span lines. Backslash escapes, smart quotes, single
quotes, and other alternate delimiters remain unimplemented. Other arithmetic
operators remain pending.

## Samples

Runnable scripts live in [Samples](Samples):

- [Records and structs](Samples/RecordsAndStructs) includes an invoice with
  structurally dispatched methods and a service directory keyed by records.

```sh
swift run sigils run Samples/Fibonacci/fibonacci.sigils
swift run sigils run Samples/Factorial/factorial.sigils
swift run sigils run Samples/Fibonacci/fibonacci-loop.sigils
swift run sigils run Samples/Factorial/factorial-loop.sigils
swift run sigils run Samples/FeaturePlaygrounds/defaults.sigils
swift run sigils run Samples/Math/vector-dot-product.sigils
swift run sigils run Samples/Math/three-reading-statistics.sigils
swift run sigils run Samples/Math/moving-average.sigils
# Open a sample in the editor/debugger:
swift run --package-path Apps/SigilsStudio --build-system native sigils-studio Samples/Fibonacci/fibonacci.sigils
```

- [Fibonacci](Samples/Fibonacci/fibonacci.sigils) prints F(0) through F(9):
  `0, 1, 1, 2, 3, 5, 8, 13, 21, 34`, one number per line.
- [Factorial](Samples/Factorial/factorial.sigils) prints 0! through 6!:
  `1, 1, 2, 6, 24, 120, 720`, one number per line.
- [Loop Fibonacci](Samples/Fibonacci/fibonacci-loop.sigils) and
  [loop factorial](Samples/Factorial/factorial-loop.sigils) print the same sequences using
  reusable `!fibonacci` and `!factorial` functions, each consuming one nonnegative
  integer and returning its result. Both computation and printing use guarded
  repetition loops. The zero-input cases return `0` and `1` respectively,
  without entering the computation body. Change the driver's upper bound to
  print more terms; these examples do not validate inputs outside their domain.
- [Recursive Fibonacci](Samples/Fibonacci/fibonacci-recursive.sigils) and
  [recursive factorial](Samples/Factorial/factorial-recursive.sigils) print the same
  sequences using `!!` and fresh locals on each call. Their drivers still use
  loops. Recursive Fibonacci deliberately uses the simple two-branch algorithm,
  which repeats work exponentially; use the loop version for larger inputs.
  Both examples accept nonnegative integers without validating other inputs
  and remain subject to the recursive re-entry limit.
- [Defaults](Samples/FeaturePlaygrounds/defaults.sigils) exercises empty/null defaults, preserved
  zero and false values, variable fallbacks, lazy named and anonymous calls,
  and boundary isolation. It prints `8`, `fallback`, `0`, `.false`, `7`, `kept`,
  `computing default`, `42`, `5`, `9`, `12`, `.true`, `8`, and `99`, one entry per line.
  The `9` comes from an unannotated fallback discarding an earlier private value.
  The `12` and `.true` demonstrate arithmetic and boolean expression defaults.
  The diagnostic-style `computing default` line appears only for the needed call.
- [3D dot product](Samples/Math/vector-dot-product.sigils) accepts two arrays with `!`
  or two segments with `|!`, printing `32, 32, 14, 0`. The first two results
  compare the same vectors through both call forms; the others show squared
  vector length and perpendicular vectors.
- [Three-reading statistics](Samples/Math/three-reading-statistics.sigils) computes
  mean and range using conditional min/max updates. Array input returns an array
  summary; segment input returns a bounded summary segment. The same printing
  helper handles both, printing labeled mean/range pairs `7, 6` and `5, 6`.
- [Moving average](Samples/Math/moving-average.sigils) creates a stateful three-reading
  window stored as an array. Each new reading drops the oldest, appends the new
  value, and returns the updated mean. Its seed is packaged by `|!` with `<1`;
  a stored seed array with plain `!` works too. It prints `14, 16, 18, 20`.

- [Head and tail](Samples/Batching/head-and-tail.sigils) leaves `[[3], [1, 2]]` on
  the stack, splitting the top element from a nonempty segment into two arrays.
- [Batch ten](Samples/Batching/batch-ten.sigils) leaves
  `[[3, 4, 5, 6, 7, 8, 9, 10, 11, 12], [1, 2]]` on the stack. A nested
  `<10` function collects ten values without ten temporary variables; the outer
  function packages the remainder separately. At least ten inputs are required.
- [Batch five](Samples/Batching/batch-five.sigils) uses `(<5 ...)`, `(<-5 ...)`, and an array accumulator
  accessed with `@-1`. Seven values form two batches; the last contains only two.
  The first two results are `[[1, 2, 3, 4, 5], [6, 7]]` for an array source
  and `[[7, 6, 5, 4, 3], [2, 1]]` for a segment source. The next two reverse
  those traversals using `<-5`; the fifth result is `[]` for an empty source.
- [Batcher factory](Samples/Batching/batcher-factory.sigils) captures named widths `2` and
  `5`, then applies both functions to the same stored source array. It leaves
  `[[1, 2], [3, 4], [5, 6], [7]]` and `[[1, 2, 3, 4, 5], [6, 7]]`.

These last four samples leave arrays on the stack rather than printing them,
because array printing is not implemented. Inspect them in Studio, for example:

```sh
swift run --package-path Apps/SigilsStudio --build-system native sigils-studio Samples/Batching/head-and-tail.sigils
```

The original Fibonacci and factorial factories return a stateful anonymous function.
Each call returns the current
term and advances live bindings in its retained defining scope. The computation
is reusable, not a list of hardcoded answers: add calls to produce more terms or
call the factory again to create an independent sequence.

The original driver calls remain explicitly repeated to illustrate closures;
the separate loop and recursive examples instead compute each requested term from
scratch, without retained state between calls. Values use
`Double`; sufficiently large terms lose integer precision or overflow.
The collection examples intentionally use exactly three numeric elements per
vector, reading group, or seed window; they are not general-length algorithms.
Loops support variable-length reductions and collection processing.
Scripts support `//` line comments and `/* ... */` block comments. Markers
inside quoted strings remain literal; [the comments
playground](Samples/FeaturePlaygrounds/comments.sigils) shows both forms.

### Splitting with loops

[Split on five](Samples/Batching/split-on-five.sigils) splits a numeric array
on every `5`, using a collection loop and existing closure/array
operations. It returns one array of groups and preserves empty groups:

- `[1, 2, 5, 3, 4, 5, 6]` becomes `[[1, 2], [3, 4], [6]]`.
- `[5, 1, 5, 5, 2, 5]` becomes `[[], [1], [], [2], []]`.
- `[]` becomes `[[]]`.

The script leaves these three result arrays on the stack. It deliberately
processes the entire source, switching groups rather than stopping at a separator.
Run it with `swift run sigils run Samples/Batching/split-on-five.sigils`, or open it in
Studio to inspect the numeric grouping arrays. This sample groups array values;
string separators use `!strings:split`.

## YAML behavior cases

```sh
swift run sigils spec                         # recursively reads Spec/TestCases
swift run sigils spec Spec/TestCases/01.00-scalars-on-the-stack.yml
swift run sigils spec path/to/cases another/case.yaml
swift run sigils spec Sources/Sigils/Resources/Grimoire/strings.rune
```

Explicit rune paths resolve to a sibling `name.spec.yml` file. Directories are
searched recursively for `.yml` and `.yaml` files, so a Grimoire directory can
be passed directly to run all of its library specifications.

Each nonempty YAML document is an independent case with an empty starting stack
and variable bindings:

```yaml
---
name: addition and output
code: |
  1 4 + !print
output: "5"
stack: []
```

Successful cases require `name`, `code`, `output`, and `stack`. An optional `commentary`
field is documentation only. Optional `confidence` is `low`, `medium`, or `high`.
Low-confidence cases are executed and asserted, but their behavioral failures do
not fail the suite or its exit status. Their results are marked non-blocking and
counted separately in the summary.
Medium/high cases and cases without confidence are enforced normally.
Malformed YAML or case schemas still fail, even at low confidence.
Null `output` means no output, and null `stack` means
an empty stack. Stack sequences are bottom-to-top and distinguish numbers from
strings; quote numeric-looking expected strings.

A null entry *inside* a stack sequence is a null value: `stack: [null]` expects one
entry, unlike `stack: []` or a null `stack` field, which expect no entries.
Boolean expectations use YAML `true`/`false`, not `.true`/`.false`:
`stack: [true, false, null, "true"]` distinguishes both booleans from the string.
Tuples are distinguished from arrays with a one-field mapping. For example,
`stack: [{tuple: [1, "two", {tuple: [3]}]}]` expects an outer tuple whose third
element is another tuple.
Records use a `record` mapping, such as `stack: [{record: {name: "Ada"}}]`;
mapping order is ignored. YAML explicit keys support tuple and record keys.
Struct expectations use `stack: [{"struct:Mammal": {sound: "Bark"}}]`, matching
the struct name and fields independently of field order.

For ordinary scalar output, comparison ignores at most one final newline on each
side, never other whitespace. YAML block scalars (`|`, `|-`, `|+`, or `>`) compare
exactly after YAML's own folding/chomping, so they can assert precise newlines.
Expected output must be text or null; quote numeric output such as `"5"`.

An `error` field expects the first failure's category, not an exact diagnostic:

```yaml
name: detached destination
code: |
  8 ->x
  5 -> x
error: missing-attached-destination
stack: [5]
```

For error cases, `output` and `stack` are optional; if present they assert output
and data stack state at failure, before the REPL-only error value would be appended.
An unexpected, absent, or different error fails the case. Error categories currently
include `undefined-variable`, `missing-attached-destination`, `invalid-destination`,
`stack-underflow`, `type-error`, `syntax-error`, `numeric-overflow`, and `unknown-function`.
`invalid-context` means an operation requires an execution context that is absent,
currently self invocation outside a function.
Index failures use `invalid-stack-index` or `stack-index-out-of-bounds`.
Unknown dot values use `name-lookup-error`, distinct from malformed syntax.
The structured error's line/column are tested in Swift; YAML location assertions
and error values inside expected stacks are not supported yet.

The runner discovers `.yml` and `.yaml` files recursively on every invocation,
deduplicates paths, and reports each case's file, document, name, and mismatches.
Empty documents from trailing `---` are ignored. Unknown/duplicate fields,
unsupported expected values, malformed YAML, unreadable paths, no cases, and failed
cases cause a nonzero exit. `swift test` also discovers the current repository
cases, without hardcoding their names or count.

The interpreter uses Swift and cross-platform Foundation; the CLI adds
[Yams](https://github.com/jpsim/Yams) for YAML. Terminal detection is
conditionally compiled for Unix and Windows. Builds, the current cases, and CLI
modes have been verified on macOS; Linux and Windows verification is still pending.

## Development rules

Run the existing behavior cases before adding features. If a case fails, fix the
implementation before expanding the language. Do not change cases to make code
pass; spec changes require explicit permission. Re-read the cases and `PLAN.md`
each development session, since either may be changed independently.

Confirm behavior decisions and deviations from the specs or brainstorming notes
before implementing them. `PLAN.md` records a suggested sequence, not a commitment.
