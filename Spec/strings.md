# String processing design

This document records implemented behavior and open discussion. Confirmed
behavior lives in `TestCases/03.03-sequence-access.yml` and library-local
`Grimoire/*.spec.yml` files; examples here do not become specifications until
the designer reviews and approves cases.

## Implemented foundation

Strings remain ordinary scalar values. `^` introduces general sequence
access:

```sigils
"hello"^         # ["h", "e", "l", "l", "o"]
"hello"^@1       # "e"
| 10 20 30 |<^@1 # 20
```

- Bare `^` materializes an array.
- `^@index` selects one element directly.
- Sequence indexes start at zero from the left.
- String decomposition uses extended grapheme clusters.
- Array access preserves element order and existing value semantics.
- There is no separate grapheme runtime value.

The initial `strings` Grimoire is implemented in Sigils and supplies:

- `length`
- `isEmpty`
- `reverse`
- `join`
- `startsWith`
- `endsWith`
- `contains`

Most higher-level behavior should continue to be implemented in Sigils using
sequence access, loops, callbacks, and collection functions.

## Search positions

Sequence selection supports direct lookup by a known index:

```sigils
"hello"^@1
// "e"
```

There is no inverse operation yet for finding the index of a grapheme sequence.
The preferred future API is:

```sigils
"hello" "e" !strings:index
// 1
```

Indexes are grapheme-based and zero-based from the left, matching `^@index`.
`index` should return the first match. The proposed not-found result is `.null`,
so ordinary default syntax remains useful:

```sigils
"hello" "x" !strings:index ~-1
```

Related forms remain open:

```sigils
"hello" "l" !strings:lastIndex  // 3
"hello" "l" !strings:indexes    // [2, 3]
```

Spec work should settle:

- whether an empty needle matches at index zero;
- whether indexes may overlap (`"aaa" "aa"` gives `[0, 1]` or only `[0]`);
- whether `indexes` reports every matching pattern start;
- whether `lastIndex` reports the final whole-pattern start;
- null versus an error for an absent match;
- whether the search remains entirely in Sigils over `^` and collection loops.

## Generalized sequence selection

`^` is intentionally a sequence operation rather than a string-specific split
operation. It may eventually support other sequence values such as arrays,
ranges, tuples, and future iterable collections.

### Slice access

A two-part tuple selector extends the existing `@` family:

```sigils
"hello"^@(2, 2)  # ["l", "l"]
"hello"^@(2, -2) # ["l", "e"]
| 1 2 3 4 |<^@(1, 2)
```

The start and signed width interpretation is implemented:

- the start index is sequence-local and zero-based from the left;
- a positive width increases the sequence index;
- a negative width decreases the sequence index;
- zero width returns an empty array;
- crossing a sequence boundary reports an error rather than
  clamping silently.
- tuple selectors may be written inline or supplied from a binding;
- `^@(start, width)` consumes the source sequence and pushes one array.

## Repetition and typed operator reuse

Sequence/string repetition fits existing `*` visually:

```sigils
"-" 3 * == "---"
"ab" 0 * == ""
```

Preferred initial rules:

- repetition uses `string * number`;
- the count is finite, whole, and nonnegative;
- invalid type, negative, or fractional counts report `type-error`;
- empty strings remain empty;
- `number * string` remains invalid unless commutative typed operator dispatch
  is deliberately added.

Alternative: keep multiplication numeric-only and provide
`strings:repeat`/`collections:repeat`. The named form is easy to implement in
Sigils; operator support requires the language to establish polymorphic
operator dispatch rather than another bespoke Swift branch.

## Splitting and typed operator reuse

Sequence division is a possible spelling for splitting:

```sigils
"hello" "e" / == ["h", "llo"]
"hello" "l" / == ["he", "", "o"]
```

Preserving empty fields is the preferred direction because it retains enough
information to reconstruct the source through `join`:

```sigils
"hello " " " / == ["hello", ""]
```

Alternative return policies:

- omit empty fields;
- return null for empty fields;
- stop after the first match;
- return the tail only.

Omitting empties and using null both lose either positional or type
information. They should not be the default without a separate explicit
operation.

An empty separator could mean grapheme decomposition:

```sigils
"hello" "" / == "hello"^
```

That is a useful consistency rule, but remains open because splitting by an
empty pattern is defined differently across common languages.

Using `string / string` would establish typed operator dispatch alongside
`number / number`. Alternative: keep `/` numeric-only and implement
`strings:split`; this is less syntactically ambitious and is the safer first
library implementation.

## Remainder and `%`

One proposal uses `%` for the portion after a separator:

```sigils
"hello" "e" % == "llo"
```

This is currently the weakest operator proposal:

- `%` already means callback attachment after a call;
- `%` is a likely spelling for numeric modulo;
- “text after the first separator” is policy rather than a general inverse of
  split.

A named operation such as `strings:after` or `strings:removePrefix` is clearer
unless future typed-dispatch work establishes a broader remainder model.

## Interpolation and multiline strings

All ordinary strings support `{{...}}` interpolation:

```sigils
"Hello, {{name}}."
```

The body is ordinary Sigils executing on a fresh private stack. It can read
lexical bindings, push values, call functions, and span lines, but cannot consume
the caller's stack. Exactly one result is required:

```sigils
"Result: {{[1 + 2]}}."
"Result: {{1 2 +}}."
```

Strings, numbers, booleans, null, arrays, and tuples use their normal display
forms; null inserts empty text. Functions, modules, errors, and structural
boundaries report `type-error`. Evaluation is atomic with respect to the
constructed string, while explicit output and binding effects already performed
by the body survive an eventual error.

Triple braces insert literal handlebars:

```sigils
"literal: {{{name}}}"  # literal: {{name}}
```

Triple-quoted strings provide multiline text:

```sigils
    """
    first
      indented
    last
    """
```

The opener must be followed by a newline, and the closer aligns with the
opener's source column. The opener and closer newlines are excluded, the common
indentation is removed, additional indentation is retained, and interpolation
works identically inside the content.

Backslash escapes, raw strings, custom formatting, and additional alternate
delimiters remain deferred.

## Suggested evaluation order

1. Finalize signed-width versus endpoint slice semantics.
2. Decide tuple/group syntax or a selector-specific argument grammar.
3. Specify named string-library `repeat`, `split`, and `slice` independently of
   operator sugar.
4. Evaluate typed operator clauses for `string * number` and `string / string`.
5. Add interpolation only after ordinary construction and failure behavior are
   stable.
