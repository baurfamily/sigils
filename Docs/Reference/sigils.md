# Sigil glossary

Compact index for reading and writing Sigils. Attachment matters: many symbols
change meaning when separated or combined.

| Sigil | Example | Meaning / mnemonic |
| --- | --- | --- |
| `!` | `!square`, `callback !` | invoke a named or stack callable |
| `!print` | `"hello" !print` | consume and print one scalar |
| `!%` | `5 !%work`, `!%{<0 42 }>1` | start detached work and return a one-shot task |
| `!` on task | `work !` | force and return one task's eventual value |
| `%` on task | `work %handler` | attach one task completion callback |
| `$` on task | `work $recover` | attach one task failure/cancellation recovery |
| `!next` | `ticks !next` | return a task for the next interval tick |
| `!each%{...}` | `ticks !each%handler` | attach a recurring interval callback |
| `!-` / `?!` | `work !-`, `work ?!` | cancel pending work / inspect its lifecycle state |
| `!!` | `n 1 - !!` | recurse into the currently active callable |
| `!!method` | `!!describe` | call a sibling method on the current struct receiver |
| `->` | `5 ->x` | arrow pushes the top value into a binding |
| `?->` | `5 ?->x` | question asks to inspect/store without consuming |
| `?::` | `?::`, `(?:: body)` | root-execution query or root-only body |
| `@` | `@1` | access “at” a live-stack position from the top |
| `?@` | `?@1` | copy from an “at” position |
| <code>&#124;</code> | <code>99 &#124; 1 2</code> | a wall/boundary on the stack |
| <code>&#124;&lt;</code> | <code>&#124; 1 2 &#124;&lt;</code> | collect/compress values left against the wall |
| <code>&#124;&gt;</code> | <code>&#124; 1 2 &#124;&gt;items</code> | collect directly into storage |
| <code>&#124;!</code> | <code>&#124; 1 2 &#124;!sum</code> | call with a stack segment |
| `^` | `"hello"^` | expose/raise a value into its sequence components |
| `^@` | `"hello"^@1`, `record^@"name"` | select a sequence position or record key |
| `#` | `1 2 3 #`, `#items`, `#"hello"` | count a stack segment, composite value, or string |
| `##` | `99 | 1 2 ##` | count values across the complete stack, excluding boundaries |
| `?|` | `99 | ?|` | ask whether the current top is immediately at a boundary |
| `#()` | `#(name: "Ada")` | construct an anonymous record |
| `#<()` | `#<(name:string)` | construct a reusable record shape |
| `{.` | `{.Method<(.get, .post)}` | define a named enum type |
| `...` in `#` literals | `#(...base, name: "Ada")` | compose record or shape fields left to right |
| `{#` | `{#Pet<#(name:string); }` | define a named struct contract |
| `Type#` | `Pet#(name: "Ada")` | construct a struct from a record |
| `#` on a call | `!passes#(threshold: 75)` | supply a function or method's named options |
| `#/.../` | `{route<1 #/ ?@0.path:"/known" / ...}>1` | gated callable dispatch criteria |
| `{}` | `{ 1 2 + }` | capture executable text as a callable value |
| `{:name` | `{:double<1 2 * }>1` | exported root definition |
| `<N` | `{<2 + }>1` | take N private inputs |
| `?<N` | `{?<2 + }>1` | copy N private inputs |
| <code>&gt;&#124;</code> / `>N` | <code>}&gt;&#124;</code>, `}>1` | collection return / fixed return count |
| <code>&lt;&#124;</code> | <code>{&lt;&#124; ... }&gt;&#124;</code> | private collection input |
| `%` | `17 5 %`, `!map%{...}` | floor modulo when detached; callback when attached |
| `%name<I>O` | `%predicate<1>1` | callback declaration and arity contract |
| `:` | `:x`, `!:f` | one lexical scope outward |
| `::` | `::x` | lexical root |
| `&` | `&:math` | import a rune/module |
| `&!` | `&!setup` | execute a `.sigils` file inline in the current scope and stack |
| `=>` | `&:math =>m` | alias the imported module binding |
| `.` | `.get`, `.true`, `record.name` | symbol or builtin case; strict field access after a value |
| `.(...)` | `.(input)` | construct a symbol from a string expression |
| `.self` | `.self.name` | current receiver in a struct seed or method |
| `.type` | `.type#(name: "Ada")` | declaring struct type in a seed or method |
| `~` | `.null ~5`, `.null ~fallback` | lazy default; invoke one callable result |
| `~!` | `5 ~!prepare` | eagerly invoke and attach the result as a fallback |
| `!$` | `!$lookup-failure#(id: 5)` | raise a declared or standard structured error |
| `$` on a call | `value !parse$0` | lazily recover from an invocation failure |
| `$` on construction | `Order#record$.null` | replace a failed struct construction |
| `$` with callable | `value !lookup$recover` | lazily invoke a recovery callable after failure |
| `$!` | `value !lookup$!prepare` | eagerly invoke and attach its result as recovery |
| `($... )` | `($argument-error%0 work)` | temporary recovery-handler boundary |
| `($*... )` | `($*%recoverAny work)` | temporary catch-all handler boundary |
| `$type%handler` | `$lookup-failure%recover` | register a lexical error handler |
| `$*` on a call | `work$*recoverAny` | attach catch-all recovery to one invocation |
| `[]` | `[x < 5]` | isolated infix expression or boolean coercion |
| `[#]` | `[#]`, `[# < ##]` | use segment and whole-stack counts as expression operands |
| `(?` | `(? condition ... )` | conditional question |
| `()` | <code>(body)&gt;&#124;</code> | collection loop |
| `(*` | `(* body)` | repetition loop |
| `(*|` | `(*| body)` | repetition on the caller's live/shared stack |
| `?[]` | `?[count < 10]` | loop continuation test |
| `;` | `(seed; body)>1`, `{#Pet<#(name:string); ...}` | separate a loop initializer or struct seed from its body |
| `&&` | `[a && b]` | logical and |
| <code>&#124;&#124;</code> | <code>[a &#124;&#124; b]</code> | logical or |
| `<>` | `a b <>` | inequality |
| `//` | `// note` | line comment |
| `/* */` | `/* note */` | block comment |

## Important distinctions

- `@0` addresses the stack top; `^@0` selects the first sequence element or the
  record value at numeric key `0`.
- Missing record keys return null with `^@`, but raise `undefined-field` with dot access.
- `|<` packages a segment; `<|` declares collection input.
- `<N` belongs to function/private-input syntax; `<` alone is a comparison.
- `|!` selects caller segments; `!` selects ordinary top inputs.
- `%` at a call site is attached to `!function`; whitespace before `%` changes
  the attachment.
- Detached `%` is floor modulo; the result has the divisor's sign and zero
  divisor produces null.
- Task aliases share one operation and settlement. A lone `!` can be used more
  than once and observes the same stored value or failure.
- A delay is a one-shot task; an interval is an event source with `!next`,
  `!each`, `!-`, and `!completion`. `?!` returns dot lifecycle values.
- A callable option contract follows its name before the ordinary input
  contract: `{format#(prefix:string)<1 ...}>1`.
- `::` means lexical root, while `:` means one parent scope.
