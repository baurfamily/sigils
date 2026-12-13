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

The `strings` Grimoire is implemented in Sigils and supplies:

- `length`
- `isEmpty`
- `reverse`
- `join`
- `startsWith`
- `endsWith`
- `contains`
- `index`
- `lastIndex`
- `indexes`
- `repeat`
- `split`
- `slice`

Most higher-level behavior should continue to be implemented in Sigils using
sequence access, loops, callbacks, and collection functions.

## Search positions

Sequence selection supports direct lookup by a known index:

```sigils
"hello"^@1
// "e"
```

Search operations are available through the `strings` library:

```sigils
"hello" "e" !strings:index
// 1
```

Indexes are grapheme-based and zero-based from the left, matching `^@index`.
`index` returns the first match. Not-found results are `.null`, so ordinary
default syntax remains useful:

```sigils
"hello" "x" !strings:index ~-1
```

Related forms return the final whole-pattern start and every overlapping match:

```sigils
"hello" "l" !strings:lastIndex  // 3
"hello" "l" !strings:indexes    // [2, 3]
```

An empty needle matches every boundary, so `"ab" "" !strings:indexes` returns
`[0, 1, 2]`. Search is implemented entirely in Sigils over `^` and collection
loops.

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

## Repetition

Named string repetition is implemented:

```sigils
"-" 3 !strings:repeat  # "---"
"ab" 0 !strings:repeat # ""
```

Rules:

- the named form uses `string count !strings:repeat`;
- the count is finite, whole, and nonnegative;
- invalid type, negative, or fractional counts report `type-error`;
- empty strings remain empty;
- `number * string` remains invalid unless commutative typed operator dispatch
  is deliberately added.

Operator sugar for `string * number` remains deferred because it requires
broader polymorphic operator dispatch.

## Splitting

The named split form is implemented:

```sigils
"hello" "e" !strings:split # ["h", "llo"]
"hello" "l" !strings:split # ["he", "", "o"]
```

Empty fields are preserved because that retains enough information to
reconstruct the source through `join`:

```sigils
"hello " " " !strings:split # ["hello", ""]
```

An empty separator could mean grapheme decomposition:

```sigils
"hello" "" !strings:split # "hello"^
```

That is the implemented consistency rule. Operator sugar for `string / string`
remains deferred.

## Named slicing

`strings:slice` uses the same signed-width semantics as sequence selection but
returns a joined string:

```sigils
"hello" 1 3 !strings:slice  # "ell"
"hello" 3 -3 !strings:slice # "lle"
```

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

1. Evaluate typed operator clauses for `string * number` and `string / string`.
2. Design backslash escaping and any raw/alternate delimiters.
3. Revisit `%` or other remainder-style operations separately from `split`.
Regex behavior is specified in `Spec/TestCases/12.00-regex.yml` and implemented
through the `regex` system library.
