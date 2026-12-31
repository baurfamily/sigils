# 8. Imports and libraries

## Overview

This chapter covers relative and system imports, aliases, module qualification,
library isolation, rune exports, comments, metadata, and the bundled Grimoire.

## `&` reaches for a library

Read `&` as “and this file”: continue this program by bringing in another
source:

```sigils
&mathy
&lib/helpers
&:collections
```

- bare/path imports are relative to the importing file;
- `&:name` reaches system Grimoire libraries;
- `=>alias` changes only the local binding name.

```sigils
&:math =>m
!m:pi
```

## Names stay qualified

Imports do not spill names into the current scope:

```sigils
&:collections
| 1 2 3 |< !collections:sum
```

Colon paths descend through modules. Folder imports collect `.rune` files into
nested tables.

## Runes

A `.rune` is a library file. Public functions use the root export form:

```sigils
{helper<1 1 + }>1

{:double<1
  !helper
  !helper
}>1
```

The importer can call `double` but cannot see `helper`.

Libraries run once per canonical path in an empty root scope. Values left on
their execution stack are discarded.

## Inline scripts

Use `&!name` to execute `name.sigils` inline in the caller's current program:

```sigils
&!setup
&!scripts/client
```

Unlike `&name`, this does not create a module binding or isolated scope.
Bindings and stack values produced by the script continue in the caller, and
output is emitted normally. A script may be executed repeatedly, and nested
imports resolve relative to the included file's directory.

```sigils
// setup.sigils
40 ->count

// invoke.sigils
&!setup
count 2 +
```

`&!` requires a `.sigils` file and never falls back to a same-named `.rune`.
Direct and indirect execution cycles are errors.

## Root execution context

`?::` reports whether code belongs to the original execution document:

```sigils
?:: // .true at the CLI/Studio entrypoint
```

Imported `.rune` files and `.sigils` files run with `&!` report `.false`. A
directly executed `.rune` reports `.true`, so a reusable library can protect
standalone diagnostics or examples:

```sigils
{:value<0 42 }>1

(?:: !value !console:pp)
```

`(?:: body)` is shorthand for executing `body` only when `?::` is true.

## Standard set

```sigils
&:collections
&:math
&:strings
```

See the [library reference](../Reference/libraries.md) for all current exports.

## Try it

```sigils
&:collections
&:strings

| "one" "two" "three" |>words
words !collections:map%{<1 !strings:reverse }>1
```

## Challenge: choose the module boundary

This helper is useful to callers of a rune. What is wrong with this
definition if it is meant to be public?

```sigils
{normalize<1
  ->word
  word !strings:reverse
}>1
```

<details>
<summary>Reveal the visibility issue</summary>

The bare `normalize` definition is local to the rune. Exporting requires the
root library form:

```sigils
{:normalize<1
  ->word
  word !strings:reverse
}>1
```

The public caller can then use `!yourModule:normalize`; any private helpers
used by it can remain bare.

</details>

## Go deeper

- [08.00 imports](../../Spec/TestCases/08.00-imports.yml)
- [08.01 comments](../../Spec/TestCases/08.01-comments.yml)
- [08.02 rune metadata](../../Spec/TestCases/08.02-rune-metadata.yml)

Next: [files and interactive I/O](09-io.md).
