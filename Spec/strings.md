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

### Slice proposal

An attached two-part sequence selector could extend the existing `@` family:

```sigils
"hello"^@(2, 2)  # ["l", "l"]
"hello"^@(2, -2) # ["l", "e"]
| 1 2 3 4 |<^@(1, 2)
```

The currently preferred interpretation is a start index and signed width:

- the start index is sequence-local and zero-based from the left;
- a positive width advances right;
- a negative width advances left;
- zero width returns an empty array;
- crossing a sequence boundary initially reports an error rather than
  clamping silently.

Alternatives to retain for discussion:

1. Start and exclusive-end indexes:

   ```sigils
   "hello"^@(1, 4)
   ```

   This resembles ranges in several languages but requires explicit rules for
   descending ranges and endpoint inclusion.

2. Start and inclusive-end indexes. This is readable for direct index notation
   but makes empty ranges and reversal less regular.

3. Width as the established loop convention, with selectors outside strings
   sharing the same signed-direction model.

4. Parenthesized arguments replaced by a future tuple value or structured
   selection object if general tuple/group syntax lands first.

The comma syntax in `@(start, width)` is not currently part of the language.
Whether it becomes a special selector grammar or ordinary tuple construction
is unresolved.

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

## Interpolation

The brainstorming direction uses a `$`-prefixed string:

```sigils
$"Hello, {name}."
```

The intended lowering is ordinary string construction: literal segments plus
evaluated expressions plus concatenation. Nothing in interpolation should add
a second string runtime type.

### Questions before spec work

1. **Embedded grammar**

   ```sigils
   $"Hello, {name}."
   $"Result: {[1 + 2]}."
   ```

   Are braces limited to variable reads and bracketed expressions, or can they
   contain calls and other instructions?

2. **Delimiting braces**

   Decide how literal `{` and `}` appear inside an interpolated string.
   Candidate rules include `{{`/`}}`, a backslash escape, or a separate
   explicit escape sigil.

3. **Value formatting**

   Specify which values interpolate and how:

   - strings insert unchanged;
   - numbers use the existing display representation;
   - booleans use `.true`/`.false`;
   - null likely inserts an empty string, matching current string
     concatenation null behavior;
   - arrays, functions, modules, and errors either use an explicit display
     form or fail with `type-error`.

4. **Evaluation and side effects**

   Should embedded calls be evaluated before the first literal output, or can
   interpolation produce side effects incrementally? A one-shot value
   construction is simpler and should not output text until the enclosing
   interpolation succeeds.

5. **Failure atomicity**

   A failed embedded expression should preserve the caller's operands and
   leave no partial interpolated string. Prior side effects from explicitly
   allowed calls remain to be decided under existing first-error rules.

6. **Escaping and raw strings**

   Current strings have no escape syntax. Interpolation should not invent
   unrelated escape behavior unless ordinary strings adopt the same model.

7. **Custom formatting**

   Formatting configuration, precision, alignment, and locale are deferred.
   A future structured-argument form may pass options without embedding a
   formatting mini-language in `$"..."`.

8. **`$` reserve**

   If `$"..."` is accepted, decide whether detached `$` remains syntax error
   and whether `$` is reserved for other text/data transformations. This is
   important because sequence operators already consume limited symbol space.

Interpolation should follow repeat/join/split/slice work: by then, construction,
Unicode behavior, and display policies will be exercised before adding another
literal grammar.

## Suggested evaluation order

1. Finalize signed-width versus endpoint slice semantics.
2. Decide tuple/group syntax or a selector-specific argument grammar.
3. Specify named string-library `repeat`, `split`, and `slice` independently of
   operator sugar.
4. Evaluate typed operator clauses for `string * number` and `string / string`.
5. Add interpolation only after ordinary construction and failure behavior are
   stable.
