# 8. Imports and libraries

## Overview

This chapter covers relative and system imports, aliases, module qualification,
library isolation, rune exports, comments, metadata, and the bundled Grimoire.

## `&` reaches for a library

The ampersand visually joins the current program to another source:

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

## Go deeper

- [08.00 imports](../../Spec/TestCases/08.00-imports.yml)
- [08.01 comments](../../Spec/TestCases/08.01-comments.yml)
- [08.02 rune metadata](../../Spec/TestCases/08.02-rune-metadata.yml)

Next: [working with strings](09-strings.md).
