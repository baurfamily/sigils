# 10. Working with strings

## Overview

This chapter shows grapheme-aware sequence access, interpolation, multiline
strings, and the complete `strings` library.

Strings remain ordinary values. Grapheme decomposition is provided by the
sequence family:

```sigils
"hello"^       // ["h", "e", "l", "l", "o"]
"hello"^@1     // "e"
"hello"^@(1, 3) // ["e", "l", "l"]
```

The first consumes the string and pushes an array of grapheme strings. The
second selects one grapheme directly without leaving the full array on the
stack. The array elements are ordinary strings, each containing one extended
grapheme cluster; Sigils has no separate character or grapheme runtime type:

```text
"hello"^@1
  source: "hello"
  index 1: "e"
  result stack: "e"
```

Quoted and multiline strings support `\\`, `\"`, `\n`, `\r`, `\t`, `\0`, and
`\e` escapes. `\e` is the escape control character (U+001B), useful for
terminal protocols:

```sigils
"\e[31mwarning\e[0m"
```

Prefer `console:paint` for terminal styling because it automatically emits no
escape sequence when the host reports that ANSI output is unsafe.

## Library helpers

Examples from this point use the standard string library:

```sigils
&:strings
```

### Inspect and transform

```sigils
"hello" !strings:length
"hello" !strings:reverse
"hello" "he" !strings:startsWith
"hello" "lo" !strings:endsWith
"hello" "ell" !strings:contains
"hello" "l" !strings:index
"hello" "l" !strings:lastIndex
"hello" "l" !strings:indexes
```

The receiver is first on the stack. Additional positional inputs follow it.

### Join a collection

```sigils
| "one" "two" "three" |>parts
parts "-" !strings:join    // "one-two-three"
```

`join` requires an array whose elements are strings. A type mismatch is an
error rather than an ignored value.

### Search, repeat, split, and slice

```sigils
"hello" "l" !strings:index       // 2
"hello" "l" !strings:lastIndex   // 3
"hello" "l" !strings:indexes     // [2, 3]
"ab" 3 !strings:repeat            // "ababab"
"a-b--c-" "-" !strings:split     // ["a", "b", "", "c", ""]
"hello" 1 3 !strings:slice       // "ell"
"hello" 3 -3 !strings:slice      // "lle"
```

Absent searches return `.null`. `indexes` includes overlapping matches, and an
empty needle matches every grapheme boundary. `repeat` accepts a finite whole
nonnegative count. `split` preserves empty fields; an empty separator
decomposes the string into graphemes.

## Unicode boundaries

All string indexing and matching is grapheme-based:

```sigils
"é" !strings:length
```

returns `1`. The base and combining mark remain together in matching and
reversal.

```sigils
"👨‍👩‍👧‍👦" !strings:length
```

also returns `1`.

## Compose with collections

```sigils
&:collections
| "level" "Sigils" "élan" |>words

words !collections:filter%{<1
  ->word
  word "S" !strings:startsWith
}>1
```

## Interpolation and multiline strings

Every quoted string supports private interpolation:

```sigils
"Ada" ->name
"Hello, {{name}}."
"Sum: {{1 2 +}}"
```

The body executes with a fresh private stack and lexical binding access. It must
leave exactly one value. Use triple braces for literal handlebars:

```sigils
"literal: {{{name}}}"  // literal: {{name}}
```

Triple quotes create normalized multiline text:

```sigils
    """
    first
      indented
    last
    """
```

This produces `"first\n  indented\nlast"`. Interpolation works inside both forms.

The standard `strings` rune also exports a plain `string` fence:

````sigils
&:strings

```string
ordinary text
```
````

It returns the normalized or rendered text unchanged and supports the same
shape-attached template behavior as any other fence.

Regular expressions are available through `/pattern/flags` literals and the
`regex` system library; see the [library reference](../Reference/libraries.md#regex).
Escape sequences and alternate raw delimiters remain deferred.

## Fenced literals and templates

A fenced literal delegates construction of embedded text to a Sigils-defined
fence constructor. The constructor receives the normalized source text and must
return one value:

````sigils
{`quoted
  ->text
  "[" text "]" + +
}

```quoted
hello
```
````

This produces `"[hello]"`. Constructors infer one input and one output; `<1`
and `>1` may still be written explicitly. The declaration marker is a backtick,
and exported constructors use the normal export position:

````sigils
{`:quoted
  ->text
  text
}
````

Fenced contents retain comment spellings and remove the opener's indentation
baseline, like triple-quoted strings.

An attached shape makes the fence a reusable template:

````sigils
#<(method:string) ->RequestShape

```quoted#RequestShape
Method: {{method}}
```
->template

template#(method: "GET")
template#(method: "POST")
````

With no shape, interpolation and construction happen immediately. With a
shape, the text is freeze-dried as a template and construction happens only
when a record is applied. Named and inline shapes are both accepted. Template
application hydrates the record, evaluates interpolation, calls the same fence
constructor, and returns its constructed value.

Exported fences are selected through their module:

````sigils
&formats

```formats:html
<p>Hello</p>
```
````

## Challenge: preserve the grapheme

Predict the results:

```sigils
"é"^
"é" !strings:length
"éx" "́" !strings:startsWith
```

<details>
<summary>Reveal the Unicode boundary behavior</summary>

```text
["é"]
1
.false
```

The combining mark belongs to its base character as one extended grapheme.
Matching cannot begin in the middle of that grapheme, even though the mark is
a separate Unicode scalar.

</details>

## Go deeper

- [03.03 sequence access](../../Spec/TestCases/03.03-sequence-access.yml)
- [10.00 string basics](../../Spec/TestCases/10.00-strings.yml)
- [10.01 string interpolation](../../Spec/TestCases/10.01-string-interpolation.yml)
- [10.02 multiline strings](../../Spec/TestCases/10.02-multiline-strings.yml)
- [strings library specs](../../Sources/Sigils/Resources/Grimoire/strings.spec.yml)
- [string design notes](../../Spec/Brainstorming/strings.md)

Next: [composite values and upcoming forms](11-composite-values.md).
