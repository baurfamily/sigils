# Quick reference

Sigils is an experimental, symbol-oriented, stack-based language. Instructions
are evaluated left to right. Arithmetic and calls are postfix. Values are
stored in lexical bindings or held on the stack.

```sigils
10 3 ->right ->left
left right -
!print
```

Result: `7`.

## Value model

- `5`, `12.2`, `-8` — finite `Double`-backed numbers
- `"text"` — single-line string with `{{...}}` interpolation
- `"""` text `"""` — indentation-normalized multiline string
- Three-backtick `tag` fence — custom literal; `tag#Shape` creates a reusable template
- `/pattern/flags` — compiled regular-expression value
- `.true`, `.false`, `.null` — boolean/null values
- `| 1 2 |<` — array
- `(1, "two")` — immutable tuple
- `#(name: "Ada")` — immutable anonymous record
- `{ ... }` — closure/function value
- `file://path` — local resource location
- `stdio://in`, `stdio://out`, `stdio://err` — persistent standard-stream handles
- imported modules are opaque namespaced values
- `|` is structural stack data, not a storable language value

Field contracts can type local resource locations as `resource`. Open read-mode
files and `stdio://in` satisfy the `readable` capability:

```sigils
#<(menu_file:resource) ->MenuFields
#<(input:readable) ->InputFields
```

`readable` is a capability check, not a file class: additional value kinds can
satisfy it later without changing field contracts.

Strings are opaque scalar values until sequence access with `^`. `^` decomposes
a string into extended-grapheme-cluster strings; there is no separate character
type.

Interpolation executes an isolated mini-program with lexical access but no caller
stack inputs. It must return exactly one value. Triple braces insert literal
handlebars.

Numbers are finite IEEE-754 `Double` values. Decimal arithmetic may round, and
integers above `2^53` are not all exactly representable. Whole-number output
omits a `.0` suffix.

Division is true floating-point division. Division or floor modulo by zero
consumes the operands and pushes null rather than infinity or an error. Other
numeric overflow reports `numeric-overflow`. Numeric null propagation and using
null as empty text during string concatenation remain provisional; `!print`
consumes null without emitting bytes, including a newline.

## Execution model

- New script, REPL submission, function, and spec execution starts from the
  applicable empty or captured state.
- A script stops at its first error.
- Successful prefix output/state remains.
- Failed primitive instructions preserve their operands.
- Private function failures discard private working values; transferred inputs
  are not restored.
- Calls are synchronous.
- `!print` consumes one value (except arrays) and appends a newline unless it is null.

## Core operators

| Syntax | Meaning |
| --- | --- |
| `+ - * / %` | postfix arithmetic; `+` also concatenates strings; `%` is floor modulo |
| `< <= > >= == <>` | numeric ordering or same-type scalar equality |
| `&& \|\|` | strict boolean operators |
| `[left op right]` | isolated infix expression |
| `[value]` | existence-oriented boolean coercion |
| `#` / `#name` | count the active stack segment or a named composite/string |
| `->name` | consume/store |
| `?->name` | copy/store |
| `@index` | move stack entry to top; `0` is the top |
| `?@index` | copy stack entry to top |
| `<-` in a value expression | sequentially consume and supply the current top |
| `@index` in a value expression | snapshot-select a value and consume its source position |
| `?@index` in a value expression | snapshot-copy a value without consuming its source position |
| `^` | materialize string/array as a sequence array |
| `^@index` | select sequence element left-to-right; `0` is first |
| `^@key` | select a record field by key; missing keys produce null |
| `record.field` | read a named record field; missing fields raise `undefined-field` |
| `#(key: value)` | construct an anonymous record |
| `#<(key:type)` | construct a reusable record shape |
| `...value` inside `#(...)` or `#<(...)` | spread a record/struct or shape |
| `@(start, width)` | move stack slice using signed width |
| `^@(start, width)` | materialize a sequence slice as one array |
| `,` | splice two values into an immutable tuple |

## Collections and sequences

```sigils
99 | 1 2 3 |<       # 99 [1, 2, 3]
| 1 2 3 |>items     # stores [1, 2, 3]
items^@1            # 2
"é"^                # ["é"]
```

Arrays contain mixed `Value`s, retain value snapshots, and remain single stack
entries. Nested arrays are explicit. Array values cannot be passed to `!print`;
indexing a sequence first still produces an ordinary printable scalar.

Tuples preserve fixed ordered snapshots and can be constructed inline or with
postfix comma. Their elements may include anonymous function values, such as
`(1, {<1 2 * }>1)`. `^` and `^@` treat them as sequences. Equal-arity tuples
add elementwise, scalar multiplication scales recursively, and tuple
multiplication computes a flat numeric dot product.

Records are immutable keyed snapshots. Bare identifier keys are strings;
`#(name)` reads the matching binding. Duplicate keys are errors. Record equality
and hashing ignore field order, and records can be keys, including records
containing arrays or nested records. Field order is not guaranteed. Unlike
sequence selection, `^@` uses the selector as a record key, not a position or
slice. Bare `^` does not accept records.

Dot access requires an existing string key; `^@` returns null for a missing key.
`~` defaults both a missing computed key and a stored null; it does not catch
an error from missing dot access. Key existence checking is not yet provided.

Shapes are immutable first-class contracts. `field:type` requires a typed
field, `~field:type` permits omission, and a trailing `field:` accepts any
present value. A bound shape can supply function options with
`{process#OptionsShape ...}` or a struct contract with
`{#Record<FieldsShape ...}`. An attached `~#(...)` default overlay belongs to
the declaration rather than the reusable shape.

At the root of a rune, `#<(...) ->:ExportedShape` exports the shape through the
module table. The unscoped form `->LocalShape` remains private. Exported shapes
are ordinary values and can be selected with a qualified reference such as
`http:server:RequestShape`.

Shapes can also hydrate ordinary records with the same syntax used for structs:

```sigils
#<(name:string, age:integer~21) ->PersonFields
PersonFields#(name: "Ada")
#(name: "Ada", age: "21") !PersonFields
#(name: "Ada", age: 21) ?#PersonFields
```

Shape hydration runs its field defaults and converters but does not execute a
struct seed or attach methods. Undeclared source fields are dropped, and a
prefix-optional omitted field remains absent. The result is an ordinary record.
`value ?#Shape` only checks conformance and returns a boolean; `!Shape` performs
hydration and can raise a type, initialization, or conversion error.
The same predicate is valid inside a bracketed expression, for example
`[value ?#Shape]`.

Record literals and shape literals support comma-separated spread entries:
`#(...record, replacement: 1)` and `#<(...BaseShape, replacement:string)`.
Composition runs left to right, so later spreads and explicit entries replace
earlier values. Record spread accepts records and struct values and always
produces ordinary record fields. Shape spread accepts shapes and preserves each
field's hydration policies and defining scope.

Shape fields accept primitive types and named struct types. A shape is not
itself a field type: use `field:` for an unconstrained record or other value.
Type references are resolved when the shape literal is evaluated, so imports
and struct declarations must appear before a shape that uses them.

Structs declare named contracts with `string`, `integer`, and `boolean`
fields. In `{#Mammal<#(sound:string, legs:integer~4); }`, `sound` is required
and `legs` may be omitted and defaults to `4`. An omitted typed field without a
default uses prefix notation, as in `~paws:integer`; the field remains absent
unless the constructor or seed initializes it. A bare trailing `~` is invalid.
`Mammal#(sound: "Bark")` and `#(sound: "Bark") !Mammal` construct the same
typed value; a bound record also works as `Mammal#attributes`. Explicit casts
drop extra keys, while direct method dispatch preserves them in `.self`.
Struct values support keyed access and equality within the same struct type.
Struct fields are immutable in methods. `.type` identifies the declaring type;
`!!method` invokes a sibling method on the current receiver. Methods can use
ordinary input contracts and attached `#(...)` option records.

## Functions

```sigils
{:square<1
  ->x
  x x *
}>1

5 !square
```

- `{body}` — anonymous closure; pushes a value.
- `{name body}` — private named function.
- `{:name body}` — exported only when defined at a rune's root.
- `<N` — consume N private inputs.
- `?<N` — copy N private inputs.
- `>M` — return M values from a private stack.
- `<|` — receive an array/scalar or selected segment into the private stack.
- `>|` — package all remaining private values.
- `%callback<I>O` — require an attached callable with that signature.
- `!!` — invoke the active function by identity.

`#/ ... /` after a callable's complete signature adds dispatch criteria.
`?@N` peeks private inputs, bare names inspect attached options, and `.self`
inspects a struct receiver during method selection. Matching gates with more
criteria take precedence; equal matches are ambiguous. Gate evaluation uses an
immutable stack probe and never runs callable expressions.
Option criteria see supplied values and literal declaration defaults; converters
and computed defaults run only after dispatch selects a candidate.

```sigils
{:apply<1 %operation<1>1
  !operation
}>1

5 !apply%{<1 2 * }>1
```

Functions capture defining-scope values. `:name` and `::name` explicitly access
the defining parent and lexical root; `->:name` and `->::name` write there.

## Control flow

```sigils
!(?
  [value < 0] { "negative" !print }
  [value == 0] { "zero" !print }
  { "positive" !print }
)
```

Conditions are strict booleans. Bracketed logical expressions short-circuit.
Unchosen conditional bodies are not executed.

```sigils
| 1 2 3 |< (->x x x *)>|       # array [1, 4, 9]
(* ?[counter < limit] ...)        # repetition
```

Loops use isolated working state. `>N` carries and finally returns top N values;
`>|` retains/package the complete working state. Initialization before `;`
runs once, including for empty sources.

## Defaults

```sigils
.null ~7
value ~[expression]
```

`~` replaces explicit null or fills an empty current segment. Zero, false,
empty strings, and empty arrays are present values. Computed calls on the right
run only when needed and on an isolated empty stack.

## Imports

```sigils
&local                 # relative local.rune
&lib/helpers           # relative path
&:collections          # system Grimoire
&:math =>m             # alias

5 !collections:length
```

Libraries execute once per canonical path in a fresh scope. Definitions marked
with `{:name`, structures marked with `{#:Name`, and root values stored with
`->:name` are visible through the module table. Unmarked definitions and values
stored with `->name` remain private. Folder imports create nested module tables.

The interactive CLI can inspect module contracts without reading source:
`/exports http:server` lists the module's public values, and
`/source http:server:RequestShape` renders a shape declaration. Shapes and
other exports retain the same qualified lookup syntax used by calls, for
example `http:server:RequestShape`.

## Standard libraries

See [Standard libraries](libraries.md).

## Files and standard streams

```sigils
file://input.txt !open#(mode: "read") ->input
input !readLine
input !close

"hello" stdio://out !write
stdio://in !readLine
"warning" stdio://err !write
```

File handles share position and closed state across aliases. `!read` consumes
the remaining text; `!readLine` returns `.null` at EOF; `!readLines` returns an
array. `!readBytes` consumes the remaining octets, or up to a positive `max`;
`!readExactlyBytes` reads a positive `count` or fails at EOF. Standard streams
are persistent and cannot be closed. `!print` converts one scalar and appends a
newline, while `!write` emits text or exact file bytes.

```sigils
&:console
&:numbers

"Guess? " !console:prompt
!numbers:randomInt#(min: 1, max: 100)
```

`!console:prompt` writes without an added newline and reads one line. It returns
`.null` at EOF. `randomInt` uses inclusive integer bounds. The `numbers` library
also provides strict `parse` and `.null`-returning `tryParse` conversion.

## Errors and invariants

Important categories:

- `syntax-error`
- `stack-underflow`
- `stack-index-out-of-bounds`
- `invalid-stack-index`
- `type-error`
- `argument-error`
- `dispatch-match-error`
- `initialization-error`
- `undefined-variable`
- `undefined-field`
- `unknown-function`
- `name-lookup-error`
- `invalid-context`
- `numeric-overflow`

Preserve first-error behavior and operand ownership when writing new library
functions. A private function with `<N` must not consume caller inputs until all
preconditions, including callbacks, validate.

## Deferred surfaces

- ordinary string escapes
- networking and asynchronous I/O
- ordinary string escaping and raw/alternate string forms
- struct factories, static methods, and method collision rules
- multiple/optional callbacks
- module spill/selective imports
- tail-call optimization and arbitrary recursion depth

## Reading order

The tutorial is the recommended human learning order. Executable spec groups
use the same chapter numbers; see the
[specification map](../../Spec/README.md) for the exact file grouping.

## Full glyph index

See [Sigil glossary](sigils.md).
