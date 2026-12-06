# Standard libraries

System libraries are imported from the bundled Grimoire:

```sigils
&:collections
&:math
&:strings
```

All current library behavior is implemented in `.rune` source, not bespoke
Swift calls.

## `collections`

| Export | Contract |
| --- | --- |
| `length` | collection → number |
| `isEmpty` | collection → boolean |
| `reverse` | collection → same-shaped collection |
| `prepend` | collection, value → collection |
| `append` | collection, value → collection |
| `concat` | left, right → collection |
| `sum` | numeric collection → number |
| `product` | numeric collection → number |
| `min` | numeric collection → number or null when empty |
| `max` | numeric collection → number or null when empty |
| `range` | start, end → half-open numeric array |
| `map%transform<1>1` | collection → transformed collection |
| `filter%predicate<1>1` | collection → matching collection |
| `all%predicate<1>1` | collection → boolean |
| `any%predicate<1>1` | collection → boolean |

```sigils
| 1 2 3 4 |< !collections:map%{<1 2 * }>1
```

## `math`

| Export | Notes |
| --- | --- |
| `pi` | zero-input function returning π |
| `e` | zero-input function returning e |
| `abs` | numeric absolute value |
| `sign` | `-1`, `0`, or `1` |
| `square`, `cube` | powers |
| `min2`, `max2` | two-number comparison |
| `clamp` | value, lower, upper |
| `sum`, `product` | delegates to collections |
| `mean` | numeric collection mean |
| `factorial` | bounded recursive factorial |
| `sqrt` | Newton iteration; negative input returns null |
| `hypot` | two-dimensional hypotenuse |
| `dot3` | fixed three-element vector dot product |

Constants are callable functions for now:

```sigils
!math:pi
```

## `strings`

All indexing and length behavior is grapheme-aware.

| Export | Contract |
| --- | --- |
| `length` | string → grapheme count |
| `isEmpty` | string → boolean |
| `reverse` | string → reversed string |
| `join` | array of strings, separator → string |
| `startsWith` | source, prefix → boolean |
| `endsWith` | source, suffix → boolean |
| `contains` | source, needle → boolean |
| `index` | source, needle → first index or null |
| `lastIndex` | source, needle → last index or null |
| `indexes` | source, needle → array of all overlapping starts |
| `repeat` | source, whole nonnegative count → string |
| `split` | source, separator → string array |
| `slice` | source, start, signed width → string |

```sigils
"é" !strings:length
| "one" "two" |< "-" !strings:join
"hello" "ell" !strings:contains
"hello" "l" !strings:indexes
"-" 4 !strings:repeat
"a-b-c" "-" !strings:split
"hello" 1 3 !strings:slice
```

Search positions, split fields, and slices respect grapheme boundaries. Empty
needles match at every boundary, and split preserves empty leading/internal/trailing
fields. An empty separator decomposes the source into grapheme strings.

## Discovery and testing

```sh
sigils runes
sigils spec Sources/Sigils/Resources/Grimoire
sigils spec Sources/Sigils/Resources/Grimoire/strings.rune
```

An explicit `.rune` spec path resolves to sibling `name.spec.yml`.
