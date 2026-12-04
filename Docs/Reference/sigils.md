# Sigil glossary

Compact index for reading and writing Sigils. Attachment matters: many symbols
change meaning when separated or combined.

| Sigil | Example | Meaning / mnemonic |
| --- | --- | --- |
| `!` | `!square` | invoke; “make the named function happen” |
| `!print` | `"hello" !print` | consume and print one scalar |
| `!!` | `n 1 - !!` | recurse into the currently active callable |
| `->` | `5 ->x` | arrow pushes the top value into a binding |
| `?->` | `5 ?->x` | question asks to inspect/store without consuming |
| `@` | `@1` | access “at” a live-stack position from the top |
| `?@` | `?@1` | copy from an “at” position |
| `|` | `99 | 1 2` | a wall/boundary on the stack |
| `|<` | `| 1 2 |<` | collect/compress values left against the wall |
| `|>` | `| 1 2 |>items` | collect directly into storage |
| `|!` | `| 1 2 |!sum` | call with a stack segment |
| `^` | `"hello"^` | expose/raise a value into its sequence components |
| `^@` | `"hello"^@1` | select within the exposed sequence |
| `{}` | `{ 1 2 + }` | capture executable text as a callable value |
| `{:name` | `{:double<1 2 * }>1` | exported root definition |
| `<N` | `{<2 + }>1` | take N private inputs |
| `?<N` | `{?<2 + }>1` | copy N private inputs |
| `>|` / `>N` | `}>|`, `}>1` | collection return / fixed return count |
| `<|` | `{<| ... }>|` | private collection input |
| `%` | `!map%{...}` | attached “per-item” callback |
| `%name<I>O` | `%predicate<1>1` | callback declaration and arity contract |
| `:` | `:x`, `!:f` | one lexical scope outward |
| `::` | `::x` | lexical root |
| `&` | `&:math` | import a rune/module |
| `=>` | `&:math =>m` | alias the imported module binding |
| `.` | `.true`, `.null` | attached literal-value name |
| `~` | `.null ~5` | default/fill only null or an empty segment |
| `[]` | `[x < 5]` | isolated infix expression or boolean coercion |
| `(?` | `(? condition ... )` | conditional question |
| `()` | `(body)>|` | collection loop |
| `(*` | `(* body)` | repetition loop |
| `?[]` | `?[count < 10]` | loop continuation test |
| `;` | `(seed; body)>1` | once-only loop initialization |
| `&&` | `[a && b]` | logical and |
| `||` | `[a || b]` | logical or |
| `<>` | `a b <>` | inequality |
| `//` | `// note` | line comment |
| `/* */` | `/* note */` | block comment |

## Important distinctions

- `@0` addresses the stack top; `^@0` addresses the first sequence element.
- `|<` packages a segment; `<|` declares collection input.
- `<N` belongs to function/private-input syntax; `<` alone is a comparison.
- `|!` selects caller segments; `!` selects ordinary top inputs.
- `%` at a call site is attached to `!function`; whitespace before `%` changes
  the attachment.
- `::` means lexical root, while `:` means one parent scope.
