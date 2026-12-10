# Sigils implementation plan

This is a working order of discussion and implementation, editable by the language
designer at any time. Confirmed cases in `Spec/TestCases` take priority. Do not edit
specs without explicit permission, and stop feature work whenever existing cases fail.

## Current foundation

- Swift package with one shared interpreter for REPL, files, STDIN, and YAML cases.
- Numbers, single-line double-quoted literal strings, consuming `!print`,
  postfix stack-only arithmetic (`+`, `-`, `*`, `/`), and postfix string concatenation.
- Binary operators consume the top as the right operand and the next as the left;
  they never read ahead. Infix behavior has been removed with designer approval.
- True `Double` division; division by zero produces a null stack value.
- Attached postfix storage (`->x`), value reads, and rebinding in one interpreter
  namespace. Case-sensitive ASCII names start with a letter/underscore and continue
  with letters, digits, or underscores; REPL bindings persist across submissions.
- Attached peek storage (`?->name`) inspects the top value without consuming or
  duplicating it; the destination receives its current value. Uses the same
  naming and underflow rules as consuming storage.
- Random access moves (`@index`) or copies (`?@index`) an entry to the top. Indexed
  storage replaces destinations (`->@index`, `?->@index`). Experimental consuming
  insertion (`->?@index`) is available for REPL exploration at low confidence.
- First-error stopping with successful prefix state/output retained. Failed
  instructions retain operands; REPL errors are structured stack values, while
  scripts stop with a diagnostic and nonzero exit.
- YAML discovery on every run; isolated cases, output/stack assertions, failure
  diagnostics, and a test-suite entry point for the current cases.
- Collection/repetition loops with private working stacks, carried state,
  once-only collection initialization, boolean guards, and labeled repetition
  restarts. All 69 medium-confidence loop cases pass without expectation changes.
  Collection loops also accept `<N` for batches of up to |N| raw source values;
  negative widths reverse source traversal. These have 30 medium-confidence cases.
  Named widths resolve once per loop entry using ordinary lexical lookup,
  covered by 13 more medium-confidence cases.
  Lazy `~` defaults replace null or fill empty segments using values, bracketed
  expressions, or isolated function calls, covered by 43 medium-confidence cases.
  Recursive invocation uses `!!` for the current function, with `|!!` and `~!!`
  following normal marked-input and fallback rules. Direct/mutual calls preserve
  ordinary lookup and fresh locals, covered by 25 medium-confidence cases.
  Full suite: 457 enforced cases and 11 non-blocking low-confidence cases.
- No broader brainstorming features implemented.

The package, unit tests, current YAML cases, and REPL/file/STDIN modes have been
verified on macOS. Recursive discovery, mismatches, malformed YAML, missing paths,
and failure exit statuses have also been exercised. Linux and Windows validation
remain pending.

## Workspace UX direction and native rewrite

Keep the quick terminal REPL; a richer workspace is an additional interface, not
a replacement. The pre-workspace checkpoint is `5e3cc5c`.

The original `Apps/SigilsStudio` prototype used SwiftCrossUI and an embedded
Neovim viewport. It established Open/Save, Run, the top-first stack viewer,
output/diagnostics, instruction/line stepping, Run to Cursor, and
execution-position semantics.

The approved replacement is a native macOS 14+ SwiftUI application using
CodeEditorView. The active editor supports a project navigator, document tabs,
saving, lexical/semantic highlighting, diagnostics, and completion through a
Studio-owned language service. Run, a debug console sharing the latest run
state, console output, stack, bindings, and definition views, plus resumable
instruction stepping, Step Into, Step Out, Run to Cursor, source-aware call
stacks, imported-file navigation, project indexing, semantic completion,
and definition navigation are available. Interactive acceptance remains
pending. The old parser/grid remains available in StudioCore as a reference
implementation.

The development packaging path creates a normal `.app` bundle, embeds the
Grimoire resources under `Contents/Resources`, installs a Sigils Studio icon,
registers `.sigils` and `.rune` file types, and ad-hoc signs the result. Public
release signing and notarization remain a packaging/release operation rather
than part of normal local iteration.

The native Studio is macOS-only by design; Linux and Windows remain CLI
platforms. CLI dependencies and language semantics remain unchanged. The full
proposal and first-slice acceptance specification live in
`Apps/SigilsStudio/PROPOSAL.md` and
`Apps/SigilsStudio/EDITOR_INTEGRATION_SPEC.md`.

### Quick REPL follow-up

- Add session history with Up/Down, basic cursor movement, and Ctrl-A/Ctrl-E.
  Preserve redirected-input behavior, EOF, Unicode text, and terminal restoration.
  Evaluate line editors for actual platform support; do not assume a macOS library
  also works on Linux or Windows.
- The designer approved `!stack:clear` as a language operation for both scripts and
  the REPL. It is not implemented yet. Clear stack entries, including stored errors,
  without clearing variable bindings or producing output; an empty stack is fine.
  Keep `!print` unchanged. Other namespaced built-ins, including `!console:print`,
  require separate discussion. Do not add or modify YAML cases without permission.

### Native workspace architecture

SwiftUI owns the application shell, while CodeEditorView owns native text
editing, text layout, selection, scrolling, line numbers, minimap, diagnostics,
and completion presentation. Studio owns project/document state, Sigils
highlighting, symbol data, completion candidates, diagnostics, execution state,
and debugger commands.

The original embedded-Neovim option remains useful as an implementation
reference, but it is no longer the target architecture. Standard macOS editing
replaces Neovim modes and configuration. The native Studio is macOS-only.

Keep language semantics and debugging in Swift, and keep the optional GUI in a
separate app package so its platform libraries do not burden CLI or headless
interpreter/spec users.

### Source editor boundary

CodeEditorView owns text input, undo/redo, selection, scrolling, rendering, and
baseline editor behavior. Studio adapts it through:

- a Studio-owned document model;
- a Sigils `LanguageConfiguration`;
- a `SigilsLanguageService` for incremental text changes, semantic tokens,
  diagnostics, completion, and entity information;
- Studio-owned completion and symbol models;
- execution messages for the future debugger.

Keep CodeEditorView-specific types in the UI adapter layer. Validate
CodeEditorView integrations through focused tests because it remains
pre-release. A custom gutter may still be required if future breakpoint
controls cannot be layered onto the dependency, but no gutter customization is
needed for the initial execution-line decoration.

### Execution and debugger boundary

- `ExecutionSession` now pauses the existing parser/executor at real instruction
  boundaries. Ordinary execution and debugging share this path, preserving lazy
  parsing, first-error stopping, successful prefix state/output, and
  failed-instruction atomicity. Sessions expose source spans and next locations.
- A debug run uses an immutable source snapshot and a fresh stack/bindings.
  Track instruction source spans and original line/column locations. Distinguish
  the editor cursor from the execution position.
- Expose state and newly produced output after each step. Show the stack vertically,
  top/index 0 first, with values/types and an empty-stack state. Keep diagnostic
  information visible without confusing errors with strings.
- Full-script debug errors follow script stopping semantics, not REPL error
  insertion. A scratch command console can retain REPL semantics in its own
  persistent session; mutating a paused debug session needs an explicit decision.
- Source edits invalidate the paused run. Clearly mark stale state and require
  restart rather than silently continuing against changed source.
- Implemented commands: Run, Start Debug/Restart, Step Instruction, Step Line,
  Run to Cursor, and Stop. Run to Cursor stops before the first instruction on or
  after the cursor line; it never replays earlier instructions or goes backwards.
  Step Line consumes the remaining instructions on the next executable line.
  Stop rejects pending results rather than interrupting an instruction halfway.
  Defer Step Over/Into/Out until functions exist.
- macOS shortcuts are window-wide: Cmd-R runs, Cmd-D starts/restarts debugging,
  Cmd-J steps an instruction, Cmd-Shift-J steps a line, Cmd-Shift-C runs to the
  cursor line, Cmd-. stops, and Cmd-S saves. Personal Neovim mappings cannot
  intercept these app commands.

### Suggested workspace milestones

1. Initial GUI feasibility slice is implemented on macOS: an editable embedded
   Neovim viewport, stack/output panels, Run, Open/Save, resize, and lifecycle checks.
2. Keep the small REPL improvements independent; do not expand GUI polish first.
3. Resumable execution is implemented and tested without changing YAML expectations:
   uninterrupted/stepped results, errors, output, source locations, and multiple
   instructions on one line retain existing behavior.
4. Basic stepping and execution highlighting are connected. Debugger hotkeys,
   restart, cursor targeting, edit invalidation, and pending-request cancellation
   are tested against real Neovim buffers. Next focus on language/functions design,
   not every debugger command or additional editor polish.
5. Add a read-only YAML use-case browser using the existing spec runner. Preserve
   case isolation and blocking/non-blocking confidence reporting; re-discover cases
   so designer edits and new files appear. No automatic spec rewriting.
6. Validate on Linux and Windows as well as macOS. Include terminal/GUI cleanup,
   Unicode, keyboard differences, dependency setup, and packaging in acceptance.

## Basic functions: implemented first pass

- Review cases are in `Spec/TestCases/04.00-functions.yml`, all medium confidence.
  They include nested named definitions, lexical parent/root access, and now
  designer-authorized successful examples of stored/returned anonymous functions.
  These cover copied captures, live retained bindings, independent factory calls,
  callback inputs, and callable aliases. Their medium-confidence rules remain
  open to designer revision. The implemented declaration convention registers
  `{:name ...}` in its current scope, not a parent selected by the colon.
  All 40 function cases pass without changing their expectations. The complete
  suite has 129 enforced passes and 11 non-blocking low-confidence passes.
  Focused runtime tests additionally cover cross-submission closure lifetime,
  interpreter-copy isolation, failure side effects, callable identity, malformed
  definitions, original body locations, and stepped/uninterrupted equivalence.
- Named functions are called with `!name`. The designer corrected the input
  distinction: `{:name<count ...}>count` consumes the caller's top input values
  into a private stack; `{:name?<count ...}>count` copies them without consumption.
  Counts describe input cardinality, not random-access indices. With neither
  annotation, `{:name ...}` shares the caller's stack.
- Both forms initially execute synchronously. Eventually the copied-stack form
  may execute asynchronously, reserving/promising caller-stack result slots based
  on the output declaration; the shared-stack form remains synchronous.
  Scheduling, promise access, result ordering, and asynchronous errors are deferred.
- Shared-stack functions omit `>count`; body mutations are their result.
  On a function failure, stop the script and preserve emitted prefix output.
  Retain shared-stack prefix changes, but discard private copied-stack changes.
  Private-stack return placement: append the top declared count of
  working-stack values in their existing order and discard the remainder.
  Output shortfall fails without appending a partial return.
  Consuming private inputs transfer ownership at call entry and remain consumed
  on a body failure. Insufficient inputs fail before any transfer. Async
  eligibility for the two private input modes remains deferred.
  Copying future mutable values needs a separate shallow/deep-copy decision;
  current language values do not establish object-copy semantics.
- Variable scope is copy-by-default: capture defining-scope values when the
  function is defined, superseding the earlier call-entry snapshot proposal.
  Each call receives fresh local bindings from that capture; ordinary local
  writes do not alter the captured defaults used by later calls.
  Variables obtain defining-scope data; stack inputs obtain calling-scope data.
  Bare-name reads and writes address the local snapshot. `:name` is a scope hint,
  not a separate variable identity, explicitly accessing the parent's binding.
  `:name` addresses the immediate lexical (defining) parent; `::name` addresses
  the lexical root, not a second ancestor. Corresponding outer-write forms are
  `->:name` and `->::name`.
- The designer considers outer `:name` references in the body sufficiently
  explicit to identify closure capture; no separate closure marker or capture
  list is required. Copy values by default, with explicit outer access retaining
  live bindings. Escaping callables retain a value-semantic lexical environment;
  unreachable completed-call environments are collected between REPL submissions.
  Threading and future mutable-object copy semantics remain deferred.
- Stored and returned anonymous function values are now included in the review
  scope; their lifetime behavior is covered by implementation tests, not just
  anonymous naming sugar. The Studio displays callable values with an orange
  function type label. Its debugger steps over each whole function call and
  highlights the original body location on failure; Step Into/Out is still pending.
  Recursion is implemented with `!!` and ordinary named calls; active recursive
  re-entry is bounded as described below. General call depth remains 128.
  Threaded execution and future mutable-object semantics remain separate
  discussions. Add behavior cases only with designer permission.
- Recursive invocation decisions: `!!` calls the innermost active callable by
  identity, including anonymous functions and rebound aliases. `|!!` and `~!!`
  reuse existing call contracts; loops/direct gates do not change the target.
  No implicit self-name or containing-function binding is added. Named mutual
  calls retain ordinary live parent/root lookup.
  Self invocation without an active function is `invalid-context`, a distinct
  category from malformed syntax, missing named bindings, and value type errors.
  Recursive re-entry is rejected before input transfer at 16 or more active
  function frames, including helpers; non-recursive calls retain the 128 ceiling.
  This conservative native-stack limit is checked at the exact boundary for
  self, named direct, mutual, loop-body, and segment calls, including recovery
  after failure. Input selection, call resolution, and value construction use
  separate helpers so their temporaries do not inflate recurring dispatch frames;
  boundary stress tests exposed native stack exhaustion without that separation.
  Existing 32-loop and 16-computed-default guarantees remain covered.
  Tail-call optimization, explicit resumable frames, and deeper recursion are
  deferred rather than relying on native stack growth.

## Suggested next order

### Immediate branch priorities

- This branch now closes the collection/string ergonomics pass: array expansion,
  immutable tuples, tuple selectors, interpolation, multiline strings, and the
  full strings Grimoire are implemented with specs and documentation. Recursion,
  imports, and libraries remain the preceding foundations.
- Prefer library implementations for higher-level behavior where practical.
  The current strings functions are implemented entirely in Sigils over sequence
  access, loops, tuples, and collection helpers.
- Next feature discussion should focus on anonymous records, named arguments,
  field access, and value/reference distinctions rather than adding more ad hoc
  operator sugar.
- Import and library design is now settled in `Spec/imports.md`; see the
  dedicated section below for decisions and follow-ups.

### Performance and execution follow-up

- Keep recursive Fibonacci as a straightforward teaching example, despite its
  exponential repeated work. The existing loop version is the efficient,
  linear-time alternative with constant function-call depth; preserve both.
- Defer further native-frame micro-optimization. Input-selection and dispatch
  temporary lifetimes have already been reduced; profile release builds before
  more tuning. Raising a depth constant alone is not a reliable improvement.
  Recursive re-entry currently has a tested budget of 14 active function frames,
  including helpers. The general 128-frame guard is a ceiling, not a proven-safe
  practical depth for every program or platform.
- When substantially deeper recursion is needed, move execution to explicit,
  heap-backed interpreter frames in a separate PR. This need not wait for the
  entire language to be defined: existing specs should protect scope, stack
  ownership, failure effects, and source-location behavior during the change.
  Revisit this architecture before promising hundreds or thousands of calls.
- Defer tail-call optimization until depth accounting and debugger behavior are
  agreed. It would help suitable tail-recursive algorithms, but not the current
  Fibonacci example, whose recursive results still need to be added.

Finish this branch with the current bounded implementation, then pursue imports
and libraries before expanding collection/string ergonomics.

### Imports and libraries: implemented design

`Spec/imports.md` records the full design discussion; the designer settled
the rules below, and the implementation passes all 22 cases in
`Spec/TestCases/08.00-imports.yml` at medium confidence.

- `&` is the import sigil: `&name` and `&path/to/name` resolve `.rune`
  files relative to the importing file, `&:name` resolves a system library
  from a search path. Libraries use the `.rune` extension and programs keep
  `.sigils`; programs cannot be imported, and running a `.rune` directly is
  allowed but discouraged. `&&` and detached `&` keep their current
  meanings; attachment disambiguates.
- A name may also resolve to a folder, which auto-collects every `.rune`
  child recursively into nested tables (`lib/util/strings.rune` becomes
  `lib:util:strings`); there is no curated index file. `name.rune` wins
  over `name/`, making the folder the file's private implementation area.
  A folder with no `.rune` files anywhere is a lookup error. Children load
  through the normal once-per-path cache in deterministic alphabetical
  order.
- Libraries execute once per canonical resolved path in a fresh root scope
  with an empty stack; leftover stack values are discarded. An import that
  closes a cycle is an `invalid-context` error — exports only exist once a
  library finishes loading.
- Function definitions regain the bare-name form: `{name` (attached) binds a
  local definition, `{:name` marks an export at a library's root scope, and
  `{ name` (spaced) remains an anonymous body. No existing code writes the
  attached bare form. `+` definition prefixes are reserved for static
  functions when structs arrive; bare-is-private likely removes any need for
  a `-:` marker.
- Imports are namespaced by default: each binds one export-table value under
  the library's basename, or under an alias with `&name =>alias` — `=>`
  reads as "as" and avoids `->`, which always consumes the stack top while
  an import pushes nothing. Qualified calls use an infix colon
  (`!string:split`); a colon prefix keeps meaning scope walk. The export
  table is a record-in-waiting: spill-into-scope and selective import are
  deferred until record destructuring exists, so one mechanism serves both.
- Name collisions follow normal rebinding: the latest import wins.
- Executable cases live in `Spec/TestCases/08.00-imports.yml`, including
  fixture-dependent cases using the spec runner's `files:` mapping, which
  materializes `.rune` fixtures into a per-case temporary directory and
  points the interpreter's `importRoot` at it. The CLI sets `importRoot`
  to the executed file's directory; REPL and STDIN resolve against the
  working directory.
- Samples and most spec cases use bare-name definitions — the expected
  day-to-day default — with deliberate `{:name}` coverage retained for the
  export marker itself in `04.00-functions.yml` and `08.00-imports.yml`.
- System libraries resolve from a `SIGILS_GRIMOIRE` environment override,
  then `Grimoire/` beside the importing file. They are
  written in sigils (a collection of runes is a grimoire); `!print` stays
  the only interpreter-defined call. When a library
  function needs a missing capability, discuss a language primitive versus a
  hard-coded fallback case by case.
- Keep `&:name` resolution behind one library-provider seam so system
  libraries can later be backed by C or other languages without changing
  import syntax; nothing in the import contract may assume a function is
  always sigils source.
- Follow-ups for a future non-fatal warnings channel: discarded library
  stack values, shadowed import bindings, and running a `.rune` file
  directly. Import-time library output already diverts to the diagnostics
  channel — `ExecutionResult.diagnostics`, written to stderr by the CLI —
  rather than program output; the spec schema still needs a `diagnostics:`
  expectation so load-once cases can assert on it. The Studio UI should
  eventually provide a bindings inspector (modules render as records) and
  surface `ExecutionSession.diagnostics`.

### Higher-order-function follow-up

The first required callback slice is implemented: declarations use
`%name<inputs>outputs`, call sites attach one callable with `%callback`, and
the runtime validates callable input/output signatures before transferring the
callee's ordinary data inputs. Result types remain runtime checks at use sites;
the current signature language does not encode types.

Keep these higher-order follow-ups together in a later focused branch:

- Add multiple required callbacks in declaration order, then define the exact
  attached call syntax and validate arity for every clause.
- Add optional callbacks, tentatively `%name?` with the declared signature.
  Omission should bind `.null`; a supplied callback must still satisfy its
  signature. Required clauses should precede optional clauses so positional
  resolution remains unambiguous.
- Explore expression callback sugar such as `%[...]`. Keep it low confidence
  until implicit argument spelling and inferred callback signature are settled.
  Detached `%` is now floor modulo; attachment still distinguishes callback
  clauses from arithmetic.
- Consider callback type/value contracts only when the language has enough
  signature or pattern infrastructure to express them. Do not hide filter,
  comparator, or predicate result-type failures behind silent coercion.

The next implementation priority is string processing, not this follow-up.
Design only the smallest general string boundary needed for grapheme
decomposition and reconstruction, then build higher-level string runes in Sigils
and add regex separately once the boundary is proven.

Library-spec discovery is a drive-by prerequisite for that work: allow
`sigils spec` to discover sibling `*.spec.yml` files when given a Grimoire
directory or library path. Keep core language cases in `Spec/TestCases`, retain
the existing YAML document schema, and defer inline rune specs until the file
discovery behavior is stable.

### Structured arguments and callable dispatch follow-up

Keep primary values on the stack while allowing named secondary arguments after
the call:

```text
"hello" "h" !strings:contains
"hello" !strings:contains#(needle: "h")
```

`#(...)` is already the language's record syntax, and struct methods use an
attached record for named options. Extend that same channel to ordinary
functions rather than introducing a second structured-argument syntax.
The call model therefore has three channels: ordinary stack inputs, attached
record options with `#(...)` or `#name`, and callbacks with `%`.
Keep ordinary data selection and structured options distinct; do not silently
interpret an option record as another stack value.
`Spec/TestCases/04.02-function-options.yml` captures the proposed ordinary
function declaration/call order, preparation timing, typed options, bound
records, callbacks, and pre-transfer failures for designer review. Receiver
dispatch precedence and ambiguity remain a separate design slice.

A possible longer-term declaration model would allow one binding to retain
multiple callable clauses, analogous to a lookup table or pattern-matching
dispatch in a language such as Elixir:

```text
!binding selects the callable clause whose accepted inputs and patterns match
```

The match could consider arity, attached option shape, callback contracts, and
eventually value types. A call such as `!foo` could then select an implementation
based on the top stack value's type, and matching clauses could come from
different runes/modules. No clause matching is implemented, and rebinding
currently remains ordinary replacement.

Before designing dispatch, settle:

- whether a binding holds one primary callable plus clauses or an ordered clause
  collection;
- whether clauses are added explicitly, by importing/spilling, or by declaration
  syntax;
- clause precedence and ambiguity behavior;
- failure behavior when no clause matches;
- whether type matching is closed to built-in values or extensible;
- whether patterns can inspect values as well as types;
- how overload identity, lexical capture, recursion, callbacks, and debugger
  stepping interact with multiple callable clauses.

Do not block the first string library on this direction. Its receiver-first
positional contracts are stable enough for current Sigils and provide the exact
compatibility seam to later support named secondary arguments. If the dispatch
model lands, old positional forms can remain explicit clauses or adapters rather
than requiring unrelated library code to be rewritten.

### Broader roadmap

1. Re-read all current cases and this plan; run `swift test` and `swift run sigils spec`.
   Resolve failures before changing language behavior.
2. Review the now-implemented basic variable rules in `Spec/TestCases/02.00-variable-storage.yml`
   as new cases arise. `5 ->x` consumes the top value; bare `x` pushes its current
   value rather than a reference. Undefined reads, bare `->`, and detached `-> x`
   are errors. All variable cases and category assertions now pass.
   Low-confidence cases run and report results without behavioral failures blocking
   the suite; medium/high and unmarked cases remain blocking. Invalid schemas still fail.
   Storage underflow remains medium confidence; keep it under review during loop design.
3. Revisit numeric semantics: binary floating point versus decimal/arbitrary-precision
   numbers, overflow, numeric syntax, and formatting. True division using `Double`
   is currently confirmed, but not exact decimal or large-integer arithmetic.
4. Remaining string lexical work is now narrower: backslash escapes, raw/alternate
   quote pairs, regex, and symbols. `//` and `/* ... */` comments, interpolation,
   and triple-quoted indentation-normalized multiline strings are implemented with
   shared lexical trivia handling and reviewed specs.
5. Discuss random stack access and possible inspection modifiers separately from
   functions. Move/copy and replacement cases in `02.02-stack-reading.yml` and
   `02.03-stack-replacement.yml` now pass. Try the low-confidence insertion syntax
   from `02.04-stack-insertion.yml` in the REPL before finalizing the mnemonic and
   gap indexing. Its cases execute as non-blocking experiments, not skipped tests.
6. Exercise the implemented function rules with larger scripts and add only
   designer-approved cases. Use `<count` for consuming private inputs, `?<count`
   for private copies, and no annotation for a shared caller stack. Discuss
   function-aware Step Into/Out before expanding the debugger.
   `Samples/Fibonacci/fibonacci.sigils` and `Samples/Factorial/factorial.sigils` now exercise returning
   stateful closures with live lexical writes. Their drivers repeat calls explicitly;
   preserve them as closure examples. Separate `Samples/Fibonacci/fibonacci-loop.sigils`
   and `Samples/Factorial/factorial-loop.sigils` demonstrate nonnegative-integer functions
   and guarded repetition for both computation and printing, with no retained
   state between calls.
   Recursive calls now use approved `!!` self invocation or ordinary named calls,
   with fresh locals, unchanged failure ownership, and bounded re-entry.
   `Samples/Fibonacci/fibonacci-recursive.sigils` and `Samples/Factorial/factorial-recursive.sigils`
   provide the third versions without replacing either earlier approach.
   Tail-call optimization and deeper execution remain deferred.
7. Settle the lexical/delimiter decisions introduced in `Spec/collection_ideas.md`
   and `Spec/flow_control.md`: symbol token boundaries, booleans without traditional
   keywords, parentheses, pipes, bracketed expressions, and attached call options.
   Keep these documents as proposals, not executable specifications.
8. The first boolean/expression/conditional pass is implemented: all 64 new cases
   pass without expectation changes. Exercise first-match chains, explicit
   conditional invocation, direct gates, and short-circuit logical operators
   before expanding infix calls. The initial collection/repetition loop pass is
   also implemented against the 69 reviewed cases.
9. Bounded stack segments, array construction, and bounded function inputs are
   implemented against the 44 reviewed cases. Next settle explicit marker movement,
   array operations, tuples, and simple anonymous records. Tuples and tuple-based
   access slices are implemented; anonymous records remain next. Source selection,
   loop carry/return contracts, guards, labeled repetition, and collection
   initialization are implemented. Exercise variable-length algorithms before
   extending these rules; loop-based numeric samples now complement the original
   explicitly repeated closure drivers.
10. Add optional named call arguments and signature/default binding rules on top of
    records. Design conditional dispatch separately after two-way branching; it
    depends on copied-stack and short-circuit/first-match decisions, not on classes.
11. Revisit named structs, construction, receiver dispatch, and value/reference
    types only after the smaller pieces work. Add cases incrementally with designer
    permission; do not treat illustrative snippets as approved expectations.
12. Verify Linux and Windows builds and interactive behavior, then add continuous
   platform checks once a hosting/CI setup is chosen.

## New design proposals: collections, calls, and flow control

Sources: `Spec/collection_ideas.md` and `Spec/flow_control.md`. Neither document
changes confirmed behavior on its own. Preserve the symbol-only keyword goal;
the stack can remain the default data path without forcing literal fields and
optional configuration through it. The phases below are a suggested order for
discussion and designer-approved cases, not approval of any syntax or semantics.

### Lexical and parser groundwork

- Emerging language principle: parentheses group or control execution without
  introducing a lexical scope; braces define a function/closure with its own
  invocation scope. `{ ... }` captures a callable value without running the body;
  `!{ ... }` invokes it with fresh locals. A direct conditional gate introduces
  neither a scope nor a hidden closure. Stack isolation is a separate ownership
  concern and does not itself require a new variable scope.
  The designer confirmed that loops follow this distinction: no implicit lexical
  scope or special loop bindings. Stack isolation remains separate from scope.
  Loops use private working stacks without introducing lexical scope; their
  retained results feed the next step, as described in the loop-review cases.
- Establish explicit token/context rules for `|` versus `||`, `<`/`>` comparisons
  versus function counts, `#` counting versus records versus attached options,
  `?` inspection versus `(?` control forms, and colon scope hints versus field
  labels and qualified names.
  Prefix lookahead and context are sufficient in principle; the current parser
  dispatches characters directly and has no shared tokenization layer.
- Parentheses are proposed for tuples `(a, b)`, conditionals `(? ...)`, dispatch
  `?(...)`, and historical loops `( ... )`. Choose a distinguishing rule for
  each before implementing any ambiguous bare-parenthesis form. Commas also
  conflict with the older brainstorm's array-construction shorthand.
  The designer wants to explore a shared mental/structural model before assigning
  more delimiters; an attached control sigil may be enough to distinguish forms.
  A possible direction, not a decision, is parentheses for grouped entries with
  a leading sigil choosing evaluation policy. The designer confirmed `(?` as the
  flow-control introducer; the earlier `?(` dispatch sketch should be reconciled
  with that direction, not treated as a second agreed introducer.
  Keep ordinary tuple construction distinct from lazy branch execution. Historical
  bare loops need a distinguishing rule from tuples, not necessarily new delimiters.
- `[]` was historically an empty-array literal, but brackets now delimit infix
  expressions. Decide whether empty brackets remain a collection special case or
  whether pipe arrays supersede that proposal. Pipe collection is implemented;
  empty brackets remain unsupported.
- The designer decided on `.true`/`.false` boolean literals, with no general enum
  machinery in the initial implementation. Unknown dot names have valid literal
  syntax but fail name lookup; the proposed category is `name-lookup-error`,
  distinct from malformed syntax and existing variable/function lookup errors.
  The runtime and spec decoder now support that category.
  Bare `true`/`false` remain ordinary
  identifiers. General enum cases and type inference remain separate future topics.
  The designer also selected `.null` as an explicit literal for the existing null
  value; no new absence type or `.nothing` alias is introduced.
  The current number grammar requires a leading digit, so `0.5` and `.true` can
  coexist without ambiguity; future `.5` numbers or dot member access need rules.
- Single quotes, `#` comments, and detached `-> isTrue` appear in examples but are
  not supported. Detached storage contradicts confirmed attached-destination
  behavior; record these as illustrative inconsistencies, not parser changes.
- Shared delimiter/string/comment preprocessing now removes `//` and balanced
  `/* ... */` comments to spaces while preserving newlines and source locations,
  so text braces in comments never enter the function-body scanner. Continue to
  preserve original locations, lazy branch execution, and successful-prefix errors
  as literal syntax expands.

### Booleans, expressions, and two-way conditionals

- First-pass case-design decisions: conditions require booleans, but single-operand
  `[value]` explicitly coerces to boolean: zero, empty string, and null are false;
  other numbers/nonempty strings are true; booleans are unchanged; functions and
  error values are rejected.
  Else is optional; false with no else does nothing. Bracket operands initially
  allow literals, variable reads, and nested binary expressions, not calls or
  `@` reads. Equality covers numbers, strings, booleans, and null with mismatched
  types reporting an error; ordering is numeric only. The designer selected explicit
  function invocation for conditional branches: `!{ ... }` invokes with fresh locals,
  while `{ ... }` constructs and pushes a closure without running its body. Normal
  function stack/capture rules remain unchanged; `->:x` writes the lexical parent.
  Unbraced single-branch gates execute directly in the surrounding scope.
- `Spec/TestCases/05.00-booleans.yml` and `05.01-flow-control.yml` contain 64
  medium-confidence review cases split by boolean/expression and conditional behavior
  for the first pass. All 64 cases pass with designer-approved expectations;
  the complete suite has 193 enforced passes and 11 low-confidence passes.
  Direct YAML boolean stack assertions are supported, with focused tooling tests.
  Broader syntax validation of malformed skipped conditional bodies remains open.
  Review cases now cover explicit calls, conditional closure construction/storage,
  direct unbraced gates, ordered first-match chains, and invoking a function
  returned by a selected factory. Most invocation examples use outer `!(? ... )`;
  a few retain `(? ... !{ ... })` to demonstrate both equivalent invocation forms.
  The designer selected SQL-style `<>` for inequality to keep `!` exclusively
  for invocation. It shares equality's type rules and supports postfix/bracketed
  use; `!=` is not an alias. Seven focused cases cover scalar results, adjacency,
  underflow, and invalid comparisons.
  Focused runtime tests additionally cover consumed factory inputs, no-match versus
  empty-factory behavior, callable-result provenance, retained closures, error
  coercion, source locations, and stepped/uninterrupted equivalence.
  Studio displays boolean values and steps over complete conditionals; errors
  highlight the original selected-body location.
- Conditional entries now use whitespace, not commas:
  `(? condition !{ then-body } !{ else-body })` invokes functions; substituting
  bare `{ ... }` selects a closure value instead. Conditions are bounded
  expressions/reads/literals; multi-branch entries use explicit body boundaries.
- The current review direction extends `(?` to ordered condition/body pairs with an optional
  final unconditional body: first match wins and later conditions/bodies are
  skipped. An unbraced single-branch gate executes all remaining instructions
  through `)`, so `(? condition !first !second)` runs both calls when true and
  does not mean then/else. No implicit function wrapper or block scope is introduced.
  This may supersede the separate exclusive-dispatch sketch, not all-match dispatch.
- The condition-result case asserts that evaluating a condition consumes its
  boolean for branch selection without leaking it onto the caller stack; it does
  not consume the variable binding. `!missing` in an unselected branch tests
  skipped lookup/execution, not skipped syntax checking: the call has valid syntax.
  Whether malformed skipped code is diagnosed remains a separate open decision.
- The designer supports `!(? ... )`: evaluate the conditional and invoke the
  single callable produced by its selected branch. No matching branch produces
  no stack values, not `.null`, and triggers no invocation. A selected branch
  producing zero/multiple values or a non-callable must not cause an unrelated
  existing stack value to be invoked; exact error behavior needs review cases.
  `!(? condition { body })` can therefore match `(? condition !{ body })`.
  A selected explicit call may be a factory: `!(? condition !{ { body } })`
  invokes the factory first, then the returned closure. The outer `!` is one
  additional invocation, not an override of the branch's own execution policy.
  This is implemented first-pass behavior; parentheses
  introduce no implicit variable scope and closure capture rules still apply.
- Binary expressions use parsed nodes and the shared postfix operation evaluator,
  not raw token reordering or a whole-program eager parse. A shared delimiter
  scanner preserves lazy function-body instruction parsing. Chain condition
  grammar and function-definition boundaries are checked when locating branches;
  body instructions and name lookups execute only when selected/invoked.
  Logical operators use boolean-only operands: postfix combines existing values;
  bracketed `&&`/`||` short-circuit without evaluating or resolving skipped operands.
  Expression syntax is still parsed on both sides. Twelve approved cases cover
  truth tables, nested comparisons, lazy lookup, strict types, underflow, and
  malformed expression syntax. User-defined infix calls remain deferred.
  Expression/direct conditional nesting is capped at 128; calls retain the
  function-call depth guards. No loop, array, or boundary implementation is
  bundled into this pass.
- Bracket implementation proposal: parse a valid binary expression and lower its
  operands and operation to the same execution primitives as postfix instructions,
  using an isolated evaluation stack. Do not reorder raw text or arbitrarily accept
  `[1 2 3]` as an executable shuffle. Such lowering could eventually support explicit
  user-defined infix calls, but operator naming/overloading, argument/return rules,
  and short-circuit logic require separate agreement. First-pass bracketed-call
  restrictions remain unchanged pending that discussion.
- Add a boolean runtime value, explicit equality/ordering rules, postfix comparisons
  (`>`, `<=`, `==`, and the rest of the agreed set), and logical operators. Decide
  mixed-type comparison, callable equality, null/error handling, and strict booleans
  versus truthiness. Swift's current `Value` equality is not a language-level rule.
- Bracketed expressions evaluate operands without leaking intermediate values onto
  the caller stack. Start with one binary operation per bracket pair and explicit
  nested brackets, as proposed; do not add implicit precedence or reinstate general
  infix arithmetic. Decide whether operands are literals/reads/nested expressions
  only, whether `@index` copies or moves there, and whether calls or side effects
  are allowed. A boundary alone does not determine operand evaluation semantics.
- `&&`/`||` now short-circuit in bracketed expressions, parsing without eagerly
  executing the skipped operand; postfix forms combine already-evaluated booleans.
  `||` must remain distinguishable from an empty pipe array.
- Treat `(? condition then else)` as a lazy control form, not an ordinary
  eagerly evaluated tuple. Unchosen calls/bodies must not run; choose whether the
  selected entry is invoked or returned as a value, optional-else behavior, branch
  stack sharing/outputs, condition consumption, and failure/side-effect rules.
- A pipe-delimited condition that produces one boolean needs a defined extraction
  rule, not accidental array truthiness. Resolve the stray `l[` and the mismatch
  between `response` and `continue` in the illustrative examples before case writing.
  Input/prompt support is a separate feature, not a prerequisite for conditionals.

### Stack boundaries, arrays, tuples, and iteration

- Dual-source input model (implemented against the reviewed revision):
  the call site distinguishes sources. `|!method` selects a stack segment;
  plain `!method` supplies a top value. For a `<|` input declaration, an array
  supplies its elements to the private stack, while any non-array data value
  supplies one element. Unpacking is one level only, preserving nested arrays.
  `03.01-bounded-function-inputs.yml` now uses `|!method` for segment calls.
  `03.02-collection-function-calls.yml` describes the revised model with
  detailed examples, including multi-segment calls.
  `|!` with `<N` packages N segments into N array arguments in original stack
  order. Each marker supplies a segment plus one implicit bottom segment;
  shortfall fails before consuming any source. `<0` selects none, and plain
  `!` with `<N` retains fixed-value input behavior.
  `}>|` returns all remaining private values: plain `!` packages one array,
  while `|!` returns a bounded segment, including a marker for empty results.
  Copied segment calls with `}>|` preserve the source and append results behind
  a separate new boundary; fixed output counts still append directly.
  Plain `<|` calls without a top value fail before entering the body, whereas
  an empty array or an explicitly selected empty segment is valid input.
  Copied inputs preserve the original top value or selected segment.
  Shared-stack `|!` calls and collection returns with unclosed private markers
  remain unsupported and explicitly report `type-error`.
  Existing fixed output counts remain explicit; the example
  `1 !{<| ->x x }>1` would return one scalar 1, not a nested array value.
- `Samples/Math/vector-dot-product.sigils` demonstrates two array arguments versus
  two segment inputs; `Samples/Math/three-reading-statistics.sigils` uses the same
  processing/printing functions with array and segment collection returns.
  `Samples/Math/moving-average.sigils` retains a three-reading array window in a
  stateful closure. These fixed-size examples work without loops; variable-length
  reductions, sorting, reversing, and stream drivers remain next design topics.
- `Samples/Batching/head-and-tail.sigils` and `Samples/Batching/batch-ten.sigils` demonstrate
  splitting a consumed segment into arrays using existing private-function
  inputs and collection returns. Fixed batching needs no array-editing feature;
  runtime-selected sizes and incremental partial consumption still need design.
  Loop `<N` now supports final short batches over a fully selected source.
- `Samples/Batching/split-on-five.sigils` is a runnable loop sample.
  It accumulates an array of groups using existing append-by-unpacking operations,
  preserving consecutive/edge empty groups and producing `[[]]` for empty input.
  Its exact three result arrays are covered by a runtime test. This illustrates
  grouping arrays by a selected value; text splitting is now implemented by
  `!strings:split` and preserves empty fields.
- Ordinary boundary and collection behavior: reads observe null at a boundary
  without removing it or crossing into earlier values, including storage and
  arithmetic. Collection and marked bounded-input calls without a boundary use the
  entire stack instead of reporting a missing-boundary error. Empty stacks are
  valid sources: collection produces an empty array, and bounded calls receive
  an empty private stack (normal body/return underflow rules still apply).
  Marked calls use `<|` to consume
  the nearest segment and marker, and `?<|` to preserve both while copying values;
  existing fixed output counts and append-order rules apply.
  Collection syntax is now decided: `|>name` collects directly into storage,
  analogous to `->name`; `|<` collects into one array left on the stack.
  `| 1 2 3 |>items` and `| 1 2 3 |< ->items` are equivalent.
  Bare `|>` is missing a storage destination, not an array push.
- `Spec/TestCases/03.00-boundaries-and-arrays.yml` and
  `03.01-bounded-function-inputs.yml` contain designer-review cases for these rules.
  Collection runtime and nested-array YAML decoding are implemented.
  Segment-call cases now use the authorized `|!` form and pass with the revised
  runtime. The dual-source file adds scalar/array inputs, input packaging,
  fixed/collection returns, copying, and multi-segment expectations.
  Array values use nested YAML sequences. Focused interpreter tests
  cover cross-submission open boundaries, copied-input state after failure,
  scoped collection storage, and closure retention through nested arrays.
  Array printing/equality/coercion/indexing remain separate; unsupported scalar
  operations on arrays report `type-error`. Loops now consume arrays or segments.
- Implementation-phase decisions: collection destinations accept existing
  lexical parent/root prefixes. Indexed operations touching or crossing markers
  temporarily report `type-error`; fixed-count calls with insufficient values
  above a marker report `stack-underflow` before transfer. Private return counts
  cannot transfer structural markers. Explicit marker movement is deferred,
  not permanently forbidden; markers are not storable language data.
  REPL/Studio displays show markers as `|` and arrays as single readable values.
- The designer's latest preferred form is `|` to start a segment, attached `|>name`
  to collect into storage, and `|<` to collect onto the stack. A distinct `<|` opener is not
  required: lookahead can distinguish a new bare boundary from the compound closer.
  Bare boundaries can still support consumers such as the hypothetical average.
  Reconcile earlier `|...| ->name` and inline bare-pipe examples with this direction;
  they do not establish an additional closing form. Closers consume the nearest
  live boundary and its segment, not a statically paired lexical opener. Nested
  unclosed boundaries are the semantic concern, not a special opening symbol.
- The designer selected closers that collect back to the nearest open boundary,
  and ordinary operations that observe the existing null value at a boundary
  rather than removing it or crossing into earlier values (`| !print` emits nothing).
  Explicit closers and consuming bounded inputs remove their boundary; ordinary
  reads leave it available for later collection.
  Keep the marker distinguishable internally from an actual null array element.
  A retained boundary must not make exhaustion-based loops repeat forever by
  returning null indefinitely; termination needs an explicit boundary-aware rule.
- Boundaries are distinguished from null data and are visible in stack displays.
  Explicit marker movement remains a future syntax discussion; current indexed
  operations cannot move, duplicate, or replace them. Shared functions operate
  on the caller's live stack, while bounded inputs isolate their source segment.
  Consumers, empty segments, nesting, and partial failure follow the reviewed
  cases; extending marker manipulation needs its own approved cases.
  Specify loop termination explicitly rather than swallowing arbitrary body errors.
- Keep arrays as single values when collected; nested arrays are not automatically
  implied by a nested boundary stored in a separate variable. The example using
  `|...| ->@0` contains a designer-confirmed typo, not a proposal to change indexed
  replacement or introduce syntax. Keep `->@0` unchanged; correct the illustration
  only after collection construction is settled and document edits are authorized.
  The designer likes pipes both as one-sided boundaries and paired delimiters,
  but wants to avoid awkward interactions. Explore the preferred `| ... |>` form
  before introducing more compound delimiters. Also settle `||`: logical OR versus
  two adjacent bare boundaries; the older empty-array spelling is not yet agreed.
- Tuples `(a, b, ...)` are implemented immutable values, with `()`, `(1)`,
  heterogeneous members, recursive equality, display, sequence access, signed
  slices, and one-level postfix-comma splicing. Vector-style tuple addition and
  multiplication are implemented. The older proposed `!tuple` construction form
  is not needed by the implemented literal/comma model.
- Once segment/collection consumption is clear, revisit the historical stack and
  array loops, accumulator returns, predicates, stop markers, and collection returns.
  Distinguish tuples from loops explicitly. Recursion was a separate decision
  from branching; it is now implemented against `07.00-recursion.yml`.
- Implemented loop specifications (committed as `6974ead`):
  `06.00-collection-loops.yml` covers sources, traversal, scope, private working
  values, and carry/return contracts; `06.01-loop-tests.yml` covers pre-, post-,
  and mid-body tests plus exhaustion and early termination.
  `06.02-loop-labels.yml` records approved labeled jumps as medium-confidence
  examples. `06.03-loop-initial-state.yml` adds once-only initialization with
  `;`, including empty-input defaults and multiple carried values.
  Do not implement further features while enforced loop cases fail.
- Designer loop-order direction: arrays iterate left-to-right, while
  stack segments iterate top-to-bottom. Source selection follows the function
  call distinction: ordinary loops select a value/array, and a pipe-prefixed
  form selects a segment. `(->element ... )` versus `|(->element ... )` is
  implemented syntax. Converting a segment into an array
  preserves its stored order but intentionally changes its default traversal.
  Function input/return ordering remains unchanged.
- Loop binding/scope direction: parentheses execute in the surrounding lexical
  scope, with no implicit per-loop or per-iteration scope. `->element` is ordinary
  storage, not a special loop-variable declaration; rebindings and other writes
  remain visible afterward. An empty loop executes no repeated-body instructions;
  an explicit initializer still runs and can create bindings.
  Braces explicitly create closures, and their
  invocation supplies fresh locals when desired. Existing snapshot capture and
  live lexical parent/root rules apply without loop-specific capture tricks.
  Isolating unread input from results does not introduce a lexical scope.
- Batched collection input is implemented as `(<N ... )` or `|(<N ... )`.
  The attached nonzero count supplies up to |N| raw values per iteration,
  leaving the final short batch unpadded. Positive counts preserve normal source
  traversal; negative counts reverse the whole source before batching: arrays
  become right-to-left and segments bottom-to-top. The sign never reverses
  initialization or carried values. An omitted count means one; both zero and
  negative zero are syntax errors. Initialization and carry
  rules are unchanged and apply per batch. Negative indexing is the canonical
  way to retrieve initial/carried values below batches of varying lengths;
  there are no implicit count bindings, batch arrays, or carry separators.
  `06.04-loop-batches.yml` covers batches, shortfalls, ordering, state, ownership,
  reverse traversal, and invalid counts. `Samples/Batching/batch-five.sigils` collects
  forward/reverse batches using an array accumulator reached with `@-1`.
  Experiment with more algorithms before adding
  further syntax. Function variable-arity inputs are not part of this change;
  existing `<N` stays exact and `<|` remains available for collection inputs.
- Named loop widths use attached identifiers, including normal parent/root
  prefixes. Resolve and validate once per loop entry, before consuming input or
  executing initialization; later binding changes affect only a later entry.
  Values must be nonzero whole numbers exactly representable as integer counts;
  invalid values are `type-error`, absent names are `undefined-variable`, and
  neither runs initialization or transfers the source. Captured snapshots and
  explicit live lookup behave normally. `06.05-loop-named-widths.yml` covers
  the factory, signed values, lookup, timing, validation, and unchanged function
  declarations. `Samples/Batching/batcher-factory.sigils` creates independent batchers
  over one stored array. No header expressions or dynamic function counts are
  introduced. The factory uses `<1` to preserve the array for loop selection,
  `)>1` for the accumulator, and `}>1` to return that array without a wrapper.
- Loop working-stack and return direction: keep unread input separate. Push each
  next element above retained working values, execute the body, then `)>N` retains
  only the top N values and discards the rest. `)>|` retains everything. These are
  carried inputs to the next step, not a separately emitted result history.
  No annotation retains and publishes everything directly; `)>0` retains nothing.
  At completion, fixed counts return
  those values directly; collection returns package an array for ordinary loops
  or a bounded result segment for marked loops, including empty result markers.
  An enclosing closure can select a different final return count.
  Missing fixed carry values are `stack-underflow`, including empty unseeded input.
  The first-element-initialized reduction remains valid; explicit initial state
  has implemented cases using a once-only prefix before `;`.
  Source-preserving loop spelling remains open.
- Loop initial state: a top-level `;` separates once-only initialization
  from the repeated body. Select/consume the source first, then execute the
  initializer on the private working stack before supplying any element.
  Initialization runs even for empty input; the final return contract then
  selects or packages that initial state. Missing ordinary source input prevents
  initialization, and initializer errors preserve earlier effects but return no
  partial working values. Multiple initial values need no tuple wrapper.
  No separator preserves unseeded behavior, including empty fixed-return shortfall.
  Repetition loops use the same once-only prefix. Restarting a repetition loop
  executes the repeated body without rerunning its seed. Multiple separators
  remain unsupported.
- `~` defaulting is implemented for empty current segments and explicit nulls.
  Other values, including zero/false, empty strings/arrays, and stored errors,
  remain present. Boundaries survive, and only the top explicit null is replaced.
  Fallback scalar literals, scoped variable reads, bracketed expressions, and
  named/anonymous function calls are lazy. `value~otherVar` equals `value ~otherVar`; undefined left-hand
  names remain lookup errors and no implicit rebinding is introduced.
  Calls run on isolated empty stacks. Unannotated named/anonymous calls select
  their top ordinary value and discard private leftovers, effectively `<0 ... }>1`.
  Explicit declarations must yield exactly one value; explicit multi-result
  outputs are `type-error` in fallback position. Empty result segments are
  `stack-underflow`, including when the private stack ends at a boundary.
  Failures preserve caller values while prior output and explicit writes survive.
  Existing function annotations remain unchanged: use `~!{<0 7 }>1`, or shared
  `~!{ 7 }` without an output annotation. Stored functions can be chosen as values
  without invocation. `05.02-defaults.yml` and `Samples/FeaturePlaygrounds/defaults.sigils` cover
  these rules. Bracketed fallbacks reuse existing expression grammar, scope lookup,
  and boolean coercion without consuming caller values; malformed expressions
  still fail even when unused. Function calls inside brackets remain unsupported.
  Conditional-call forms, optional variable lookup, and future struct-default
  integration remain separate decisions.
  Computed fallbacks cannot start at 16 or more active function calls; a stress
  test exposed native stack exhaustion before the existing 128-call guard.
  Boundary-depth and recovery tests enforce this safety limit. Reuse existing
  call-depth tracking rather than adding a second execution-context counter.
  Resumable execution frames remain the longer-term route to deeper execution
  and interruptibility. Defaults do not bypass required function inputs or cause
  empty loops to execute; loop initialization still supplies explicit seeds.
  An initializer's bare ~0 is equivalent to 0 because it starts empty; reading a
  nullable binding first, as in seed~0, makes defaulting conditional.
- Implemented loop tests and medium-confidence repetition labels:
  `?[test]:label` jumps to the labeled loop to run again when true; when false,
  it does nothing and execution continues with the next instruction.
  Unlabeled `?[test]` continues execution when true and exits the current loop
  when false. Tests may appear within a body, allowing pre-, post-, or mid-body
  checks. `(*:label ... )` names a repetition loop.
  `(* ... )` repeats with no implicit collection
  source. Tests must yield booleans and leave no condition value on the working
  stack. A false unlabeled test applies the carry contract to the current stopped
  step before returning; it does not roll back prior writes or output.
  Collection input is consumed up front; early termination discards unread
  elements rather than restoring them. Body errors return no partial working values.
  The designer reaffirmed this ownership policy after considering incremental
  segment consumption: short-circuit predicates should not unexpectedly leave
  unread caller input behind. Keep current expectations unchanged.
  A future explicit batch operation could instead take the top N values and
  leave the remainder for later processing, including nested loops. Its syntax,
  order, shortfall behavior, and interaction with isolated loop sources remain
  undecided; it is not an implicit change to ordinary loop ownership.
  Closing `*)` syntax, label lookup/duplicates, collection advancement on labeled
  jumps, and function-crossing targets are outside this first case set.
- Runtime safety and remaining loop limits: unknown/duplicate active labels,
  cross-function targets, marked repetition, repetition initialization, multiple
  initialization separators, and initialization-time transfers report syntax
  errors rather than guessing new semantics. Unclosed private boundaries cannot
  be returned as collection carry. Direct loop nesting is limited to 32 within
  a function; the earlier 128-level control limit overflowed native test-thread
  stacks before reaching its language error. Boundary tests exercise accepted
  depth and overflow rejection. Debugger execution steps over a whole loop;
  mid-loop stepping and interrupting endless repetition remain future work.
- The designer wants bounded consumers such as `| 10 20 30 !average` to consume
  their boundary, while ordinary operations may observe null without removing it.
  An earlier proposal explored an explicit loop input declaration `(<| ... )`, analogous to function
  input annotations, rather than deriving termination from a body's failed read.
  The review cases instead use explicit `|(` source selection, following `|!`
  calls. Parentheses with `*` select condition-driven repetition.
- The designer corrected the squaring example: `| 1 2 3` should produce `9 4 1`,
  consuming inputs top-first in ordinary stack order. The earlier `1 4 9` was a
  typo, not a request for bottom-to-top traversal.
  Separate unread input from iteration outputs so a produced square cannot become
  the next iteration's source input. Retained results are intentionally fed back
  as working values, distinct from unread source elements. The review cases
  specify empty sources, whole-stack segment fallback, and consumed failure state.
  Examples with `-> x` remain illustrative; confirmed storage is attached `->x`.
  An eventual array `!reverse` operation is a future idea, not approved behavior.
- A possible shared model, not an implementation decision, is to let boundary
  segments and array values supply the same iteration interface with source-specific
  traversal order. The
  consumer explicitly owns/removes a segment boundary; ordinary scalar operations
  do not. This permits convenience without requiring arrays and live stack
  segments to have identical representation, aliasing, or mutation semantics.
- The initial loop input proposal used consuming `<|` versus preserving `?<|`.
  Source selection has since moved to `|(` versus ordinary `(`, following
  marked/value function calls. Source-preserving loop spelling needs a separate
  decision; it is not implicitly established by the old annotation proposal.
- Distinguish the invocation's private input stack from each iteration's working
  stack and accumulated outputs. Copying an entire segment once does not itself
  prevent the loop from reading its own results if the body pushes onto that copy.
  Each iteration receives its current element above the retained values from the
  preceding step. Carry counts prune working state; collection carry can retain
  mapped results. Multi-item iteration now uses `<N`; explicit initial state
  is described by the `;` review cases.
- Variable-length input does not imply variable-length output: existing `}>1`
  can still return one computed result from a bounded-input function. Returning
  the entire remaining private stack as separate caller entries versus packaging
  it as one array now uses function `}>|` with call-site-selected packaging.
  Loop `)>|` follows source-selected final packaging, while also retaining the
  entire working stack between iterations. Fixed `)>N` prunes each step's state.
  Consuming loop ownership preserves the earlier destructive squaring example
  and boundary-consuming intent. For source-preserving iteration, still decide
  result placement relative to the retained boundary.
- An earlier proposal used equivalent iteration for `myArray (->element ... )`,
  `| 10 20 30 (<| ->element ... )`, and
  `| 10 20 30 |> (->element ... )`, with identical element order and body behavior.
  The latest direction supersedes identical ordering: arrays run left-to-right,
  segments top-to-bottom; the same body can still process either source.
  Current source distinction: ordinary `(->element ... )` consumes the array
  value on top (or a scalar singleton); explicit `|( ... )` consumes the segment
  to a boundary. No
  automatic scalar-to-boundary fallback is needed. Reading `myArray` first pushes
  a value, so consuming it does not erase the variable's stored array.
- Loop return discussion settled on carried state, rather than per-iteration
  emissions: `)>N` retains the top N values for the next step and `)>|` retains
  everything. Final packaging depends on fixed versus collection return and the
  loop source form; an enclosing function controls its own separate return contract.
  The designer selected no returned values by default; loop results require an
  explicit return annotation. Earlier unannotated squaring examples therefore
  need an annotation when converted to approved cases. Draft cases now cover
  square mapping, a first-element reduction, empty collection returns, and fixed
  return shortfalls. Once-only initial state is covered separately in 10.03;
  preserving sources remains deferred.
- Consider a future explicit operation that pushes to the parent stack from
  inside a private loop or function, independently of declared returns. The
  designer raised this for later discussion, not as a decision or implementation
  request. Syntax, parent identity, result ordering, and failure effects are deferred.

### Anonymous records and optional named arguments

- `#(name: value, ...)` is the implemented record syntax, including shorthand
  `#(font, size, style)` for matching bindings. Records already define duplicate
  and unknown-key behavior at their use sites, equality, ordering caveats,
  nesting, literal field values, and binding reads.
- Struct methods establish attached call-option syntax as `!method#(...)` or
  `!method#saved`; declarations use the same record contract immediately after
  the name: `{:method#(...)<1 ...}>count`. Generalize this to ordinary
  functions with the same defaults, required options, type preparation, unknown
  key errors, and no-body-on-invalid-options guarantees.
- Parse attached records as part of the call before transferring ordinary
  inputs. A record on the stack remains an ordinary data input; only an attached
  `#(...)` or `#name` is configuration.
- Separate named options from named primary inputs. A future primary-input
  signature such as `<(str)` still needs its own declaration grammar and
  binding/evaluation rules.
- A possible future `#(key:type, optionalKey:)` construct is a record shape
  rather than a record value. Untyped entries express key presence without a
  value or type constraint. Shapes could select/project fields more clearly
  than parallel string arrays, for example `record^@#(bar:, baz:)`, and could
  also describe structural matching, dispatch clauses, and subtraction by key.
  Define first-class shape values, access failure, ordering, nesting, optional
  fields, and whether a shape can also be used to construct from matching
  bindings before implementing any of these operations.
- The related notation `:string` for "this is a type named string" is not
  authorized. It would require reversing the current meanings of colon and
  dot: parent/root binding reads (`:x`, `::x`) would become dot paths (`.x`,
  `..x`), while literals such as `.true` would become `:true`. This has a Unix
  path mnemonic but is a broad breaking migration across literals, scope
  lookup, qualified module calls, field labels, field access, editor
  highlighting, documentation, and all examples. Consider it only in a dedicated
  pre-1.0 token migration discussion, not as part of record-shape design.
- Font/style printing is a syntax illustration, not approval for rich-text
  console output or a change to the portable plain-text `!print` built-in.

### File and I/O handles

- The first I/O slice should cover local files and standard streams before
  networking, asynchronous callbacks, or rescue syntax. URI construction,
  handle opening, whole UTF-8 read/write/append, close, relative resolution,
  and operation failures are independent of classes.
- Resource locations and open handles are distinct values. Re-evaluating
  `file://...` creates a new location; convenience operations may open and
  close it, while a bound handle preserves position and shared closed state.
- File and network handles are runtime-managed receiver types, so I/O methods
  use receiver-first calls:

  ```text
  "hello" output !write
  input !read ->text
  input !close
  ```

  A marked batch call keeps the handle as receiver above the segment:
  `| 1 2 3 4 output |!writeLines`. Higher-level operations unrelated to the
  handle's method set may still accept a handle in an option record, such as
  `input !parser:parse` or an attached parser configuration. The generic
  `!io:...#(handle: ...)` form is a wrapper alternative, not the fundamental
  handle API.
- Initial standard streams use `stdio://in`, `stdio://out`, and `stdio://err`.
  Keep `!print` unchanged; it may delegate to the output stream internally
  once the native I/O provider exists. `!write` writes exact text without a
  newline, while `!print` remains the line-oriented operation.
- `Spec/TestCases/10.01-standard-streams.yml` proposes persistent, unclosable
  standard handles; receiver methods share file-handle semantics; global and
  stdout `!print` agree on scalar display plus LF; and qualified
  `!console:print` bypasses receiver selection. The spec runner gains `stdin`
  and `stderr` channels plus an opaque `stdio-handle` expected value.
- Qualification selects the callable only; it does not skip the selected
  receiver or inspect a deeper value. Thus `"hello" stdio://err !console:print`
  prints the handle representation and leaves `"hello"` beneath it.
- A reusable textual-conversion protocol remains separate from print. A future
  universal `value !toString`/qualified conversion operation could use receiver
  dispatch, with built-in fallback representations and overridable struct
  methods. Do not add per-type print variants before deciding conversion
  contracts, escaping, localization, and failure behavior.
- Specify URI lexical recognition, `file://` relative versus absolute spelling,
  interpolation, UTF-8 failures, permission/not-found/closed-handle/mode
  failures, handle aliasing, and best-effort interpreter-teardown cleanup before
  implementing. Handle cleanup semantics must not rely on garbage collection.
  `Spec/TestCases/10.00-file-handles.yml` is the first review packet for URI
  parsing, receiver methods, aliases, exact/line writes, append, and provisional
  failure categories.

### Conditional dispatch and named types

- Proposed `?(<2 ...)>1` consumes inputs and gives each condition a copy. Define
  whether clauses are first-match or all-match: "each matching tuple" suggests the
  latter, but the example expects only `greater` despite an unconditional default.
  Decide default placement/eligibility, per-clause false paths, condition-result
  cardinality, selected body ownership, result merging, and output shortfall.
  Copied stacks do not isolate explicit outer writes, printed output, or future
  reference objects; define which effects survive unsuccessful predicates.
- Named struct contracts such as `{#StyledString<#(...) ... }` define required
  fields, defaults, methods, quick construction, and coercion. Resolve general
  structural dispatch and conversion priority before extending this model to
  classes.
- `!StyledString:print` requires qualified-name parsing; `StyledString:"World"`
  requires constructor/conversion rules. Neither follows from current `:name`
  lexical-parent access. Built-in `!print` currently wins over a local callable,
  so receiver-based dispatch requires an explicit lookup/precedence policy.
- Do not reuse `{:name}` versus `{name}` for visibility without revisiting current
  behavior: the first binds a local callable and the second is an anonymous function
  whose body starts by reading `name`. Colon is not currently an export marker.
- Swift value structs/arrays are a natural basis for copied records and arrays;
  copy-on-write can avoid eager copying. Reference classes are a larger semantic
  addition: decide aliasing, mutation, capture copy depth, cycles/lifetime, and
  threading/Sendable guarantees before promising reference behavior.
  The designer explicitly prefers named structs first and deferring reference
  classes, while retaining classes as a longer-term design topic.

### Runtime and tooling considerations across phases

- Small comparison/value additions can extend the current interpreter. Compound
  expressions, lazy branches, records, and eventual loops justify a shared tokenizer
  and parsed block/expression representation rather than more ad hoc scanners.
  Avoid forcing a whole-program eager parse that changes successful-prefix behavior;
  decide separately when malformed skipped bodies should be diagnosed.
- Calls currently run synchronously inside one debugger instruction. Loops and
  dispatch should have resumable execution frames and agreed stepping granularity
  before becoming long-running instructions; otherwise Stop cannot interrupt them.
- Extend YAML expected values, REPL formatting, and Studio value/type displays when
  new value types arrive. The current spec decoder and Studio display distinguish
  numbers, strings, booleans, null, arrays, and tuples. Records remain unimplemented.
- Retained closure environments currently discover callable references only through
  stack/binding values and callable captures. Collections/records containing closures
  must participate in that traversal or their live defining scopes could be lost
  between submissions. Reference objects would additionally require cycle handling.

## Design notes to revisit

- Random-access cases propose `@index` as move-to-top and `?@index` as copy-to-top,
  not swapping and not a special storage selector. Indices refer to the current
  stack: zero counts from the top, negative one from the bottom; index variables
  are read without changing their bindings. Other entries retain relative order.
- Replacement cases propose `->@index` consuming the top source and replacing the
  selected entry, with the destination resolved before consumption. Self-replacement
  is a no-op; `?->@index` preserves the source while replacing the destination.
  These rules are medium confidence and implemented.
- Low-confidence insertion syntax `->?@index` could preserve the destination entry
  rather than replace it, while still consuming the source. This is a plausible
  meaning of "do not consume" applied to the destination, not a settled modifier rule.
  The insertion implementation uses the file's sketched gap indices: zero above top, positive
  indices counting downward, negative one below bottom. Resolve against the original
  stack and adjust for source removal. Gap indexing and modifier placement remain
  provisional. Combined source-preserving insertion `?->?@index` is rejected until
  its semantics are discussed.
- `invalid-stack-index` and `stack-index-out-of-bounds` are implemented. Indexed writes
  without a source expect `stack-underflow`. Out-of-bounds/invalid-index failures
  should leave the source and other entries unchanged.
- `?` generally signals inspection without consumption and is a modifier, not a
  standalone duplicate operator. Storage and copy-to-top are supported; arithmetic,
  printing, and comparison modifiers require separate decisions about which operands
  are preserved and what results are produced.
- Conditionals remain separate design discussion: inspecting a value to decide a
  branch is a motivation for `?`, but this does not establish branch syntax, comparison
  semantics, truth values, or whether the inspected value remains for the chosen body.
  Random access may inform these decisions; do not bundle functions into that discussion.
- `_` remains an ordinary variable, not a special stack destination. The speculative
  duplication case was removed in favor of `?@0`; keep indexed copying rather than
  introducing a special variable.
- Interim error policy implemented: errors become structured stack
  values in the REPL; scripts stop on an error until try/rescue semantics exist.
  Preserve the current arithmetic/null policy rather than introducing new arithmetic
  error values in this step. This does not decide how every arithmetic failure behaves.
  Distinguish parser failures (where the next instruction may be unclear) from
  operation failures (such as future file/network reads) that callers could recover.
  A future rescue operator may inspect an error on the stack; its syntax, whether it
  checks only the top or deeper entries, and continuation boundaries are deferred,
  potentially until functions/methods exist.
- Errors currently have category, line, column, and message fields. Each submission
  stops at its first error, preserving successful prefix state/output and leaving
  failed-instruction operands/bindings unchanged. REPL submissions append the error
  and return to the prompt. YAML `error` asserts its category; optional output/stack
  assert the prefix state without a REPL error entry. YAML source-location assertions,
  general struct access, and later propagation/rescue of stored errors remain deferred.
- Stack-consuming loops are deferred. Candidate forms `(->x x !print)` and
  `(!print)` mean "continue until it can't"; no syntax or stopping rule is final.
  Revisit whether loops preflight their required values or recognize underflow as
  normal termination, without prematurely deciding whether empty `->x` is an error.
  Array-consuming loops should be considered alongside stack-consuming loops.
- Null can deliberately delimit stack data, like a C-string terminator; this is a
  legitimate use, not necessarily a bug. Alternatives include exhaustion-based loops
  that consume null as data plus a distinct explicit stop marker. Decide whether a
  sentinel is consumed or retained, how it differs from accidental null, and how
  nested loops or partial iterations behave before choosing either model.
  Conditional loops could later skip null, stop on arbitrary values, or use a
  predicate such as the tentative `(?< 100 ->x x !print)` form. Predicate syntax,
  peeking/consumption, and termination remain design discussion, not confirmed cases.
- Forward-looking operand sigils and `x<-` storage are deferred, not implemented.
  Decide later whether "next produced value" means an individual push or the result
  of a bounded computation, and how that boundary and zero/multiple results work.
  Bare arithmetic operators will not infer a forward-reading mode from stack depth.
- Postfix arithmetic supersedes the prefix/hybrid examples in the brainstorming
  document; preserve that document as historical discussion rather than rewriting it.
- Null coercion is provisional: zero division produces null, numeric arithmetic
  propagates it, string concatenation treats it as empty text, and `!print` consumes
  it without emitting bytes. This can hide the original invalid calculation or
  silently remove text. Revisit propagation, observability, and whether absent and
  invalid values should be distinguishable before building control flow.
- A minus immediately followed by a digit remains a signed number literal; standalone
  minus is subtraction. Resolve adjacency deliberately if tokenization changes.
- Spreading signatures between the opening definition and trailing return annotation
  may make tooling and error messages harder. Consider alternatives in discussion,
  without changing the proposed syntax prematurely.
- **Low-confidence future idea — callable cardinality:** counting a callable with
  `#function` could return a four-tuple `(inputCount, outputCount, optionCount,
  callbackCount)` rather than exposing a full reflective signature. Fixed
  contracts contribute integers; zero means none. A shared or bounded contract
  has no finite cardinality, with `.inf` currently preferred conceptually to
  `.null` for that position. This would keep the operation in the `#` counting
  family without promising reflection over types, names, defaults, or callback
  signatures. The idea intentionally treats shared `{...}` stacks and `<|`/`>|`
  collections alike for count purposes even though their ownership semantics
  differ. Before implementation, settle how `.inf` exists as a language value
  (or choose a dedicated cardinality marker), its arithmetic/equality/printing
  behavior, whether method options are counted by declaration fields, and whether
  callback count means declarations or some future optional/overload expansion.
  Examples to revisit: `#test` as `(1, 2, 0, 0)`, `#process` as
  `(.inf, .inf, 0, 0)`, and a one-input/zero-output callable with one option and
  one callback as `(1, 0, 1, 1)`. No executable spec or runtime behavior is
  approved yet.
- Adjacent symbol operators can become ambiguous as more double-character forms are
  added. Establish a tokenization policy using approved examples.
- Multiline REPL input will become necessary for functions/loops. The current REPL
  intentionally evaluates one complete line at a time.
- Revisit instruction-level state/output effects when rescue exists. Current failures
  retain successful prefix instructions and output, not partial failed instructions.
- Extend the implemented YAML error-category assertions with designer-approved
  source locations or structured stack-error assertions when needed.
