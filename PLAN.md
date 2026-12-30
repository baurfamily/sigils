# Sigils implementation plan

This document tracks unresolved decisions and future work. It is intentionally
not an implementation changelog.

Confirmed behavior is documented in `README.md`, `Docs/Tutorial`,
`Docs/Reference`, and the executable cases under `Spec/TestCases`. When
implementation and an older planning note disagree, trust reviewed executable
behavior and update this document rather than changing expectations to match a
proposal.

## Working rules

- Discuss language behavior before adding cases.
- Commit reviewed specifications before implementing a new language feature.
- Stop implementation work when existing enforced cases fail.
- Keep low-confidence cases executable but non-blocking; schema errors always
  block.
- Preserve first-error stopping, successful-prefix output/state, failed
  instruction atomicity, and original source locations unless a reviewed
  change explicitly replaces those guarantees.

## Near-term priorities

1. Complete interactive and cross-platform acceptance of the native Studio
   workspace and the terminal REPL.
2. Exercise the current records, structs, file handles, standard streams, and
   interactive-console surfaces through realistic programs before expanding
   their syntax.
3. Design anonymous-record shapes and callable dispatch as separate proposals.
4. Add explicit interpreter frames before substantially deeper recursion or
   interruptible long-running loops.
5. Validate release builds and interactive behavior on macOS, Linux, and
   Windows, then choose a cross-platform CI host.

## REPL and Studio follow-up

### Terminal REPL

- The terminal REPL now includes editing, session history, responsive stack
  display, persistent history, multiline submissions, and restartable named
  or last sessions.
- Evaluate line-editing dependencies per platform rather than assuming a macOS
  library also works on Linux or Windows.
- The bundled `stack` library provides self-hosted active-stack inspection and
  manipulation for the console. Interactive consoles preload it; normal source
  explicitly imports `&:stack`.
- Consider a later multiline editor that can navigate and revise prior
  continuation lines; the current slice edits only the active line.
- Other namespaced console operations require separate discussion rather than
  being added as ad hoc terminal features.

### Native Studio

The active target is a native macOS 14+ SwiftUI workspace using CodeEditorView.
SwiftUI owns application state; CodeEditorView owns text editing, layout, and
selection; Studio owns Sigils language services, project state, execution, and
debugging.

Remaining work and acceptance questions include:

- interactive acceptance of the current project/editor/run/debug workflow;
- a read-only YAML use-case browser with case rediscovery and
  blocking/non-blocking confidence reporting, without automatic spec rewriting;
- function-aware Step Into/Step Out;
- stepping inside a loop and agreement about the execution granularity for
  long-running loop bodies;
- interrupting and cancelling execution at resumable boundaries;
- diagnostics from library import/output and a future warnings channel;
- semantic completion and navigation as the symbol model grows;
- public release signing and notarization;
- Linux and Windows validation for the CLI, plus Windows/macOS/Linux terminal
  cleanup and keyboard differences.

Keep `Apps/SigilsStudio/PROPOSAL.md` and
`Apps/SigilsStudio/EDITOR_INTEGRATION_SPEC.md` as the detailed UI proposal and
acceptance documents.

## Language design

### Numbers

- Decide whether Double-backed arithmetic is sufficient for release or whether
  Sigils needs decimal or arbitrary-precision numbers.
- Define overflow, underflow, formatting, exact-integer limits, signed zero, and
  the point at which numeric operations should return or raise an error.
- Revisit the provisional null policy: division and modulo by zero produce
  null, and null propagates through numeric arithmetic.
- Decide whether absent and invalid numeric values should remain distinct.
- Consider a separate infinity/infinite-count value only alongside a concrete
  language use, such as callable cardinality.

### Strings and symbols

- Add ordinary backslash escapes, raw strings, or alternate delimiters only
  after choosing one coherent literal model.
- Decide whether symbols need a distinct runtime value or whether strings and
  records cover the intended use cases.
- Preserve interpolation, multiline-string indentation, grapheme boundaries,
  comments, and original source locations as the lexical model expands.

### Stack boundaries and collections

- Decide whether structural markers should ever be moved, copied, or replaced
  by indexed syntax. Current markers remain stack-only and cannot be stored as
  values.
- Finalize or remove the low-confidence `->?@index` insertion experiment. Its
  gap indexing, modifier placement, and relationship to replacement remain
  provisional.
- Consider an explicit source-preserving loop form rather than changing the
  consuming ownership of ordinary and marked loops.
- Explore a separate operation for incremental partial consumption of a stack
  segment. Define unread-input ownership, short batches, nested loops, and
  failure behavior.
- Consider an explicit operation that publishes a value from a private function
  or loop to its parent stack, independently of its declared returns. Define
  parent identity, ordering, failure effects, and debugger behavior.
- Revisit array editing, general sorting, reversal, and additional aggregate
  algorithms through library design before adding operator sugar.

### Higher-order functions

- Design multiple required callbacks in declaration order and define call-site
  validation for every clause.
- Decide optional callback syntax, default binding, and the required/optional
  declaration order.
- Explore expression callback sugar only after defining implicit arguments and
  callback signature inference.
- Consider optional callback contracts and predicate/comparator result types.
  Do not hide type failures behind coercion.

### Structured arguments and callable dispatch

- Keep ordinary stack inputs, attached option records, and callbacks as
  distinct channels.
- Explore an invocation seed for functions and methods, analogous to struct
  seeds and loop initializers. A seed could initialize omitted-prefix options
  (currently represented temporarily as null) before the ordinary body runs,
  then require every option to satisfy its declared type.
  - Keep option defaults as per-field initialization; use the seed for
    relationships among multiple options or stateful call preparation.
  - Decide whether the seed receives ordinary inputs or runs before input
    transfer. Preserve the current guarantee that calls are fully configured
    before ordinary private inputs are consumed where possible.
  - Define whether callbacks are validated before or during the seed, and
    whether the seed may access an attached callback.
  - Define failure ownership, output, and side effects when input validation or
    the seed fails.
  - Specify separate behavior for required options, omitted-prefix options,
    defaults, converters, and recovery.
  - Decide whether recursive `!!` calls reuse prepared options without rerunning
    the seed, matching their current prepared-option behavior.
  - Treat syntax as provisional; a top-level `;` between a seed and body is one
    possibility but must be distinguished from nested separators.
- Decide whether named primary inputs need a declaration form separate from
  option records. A possible shape such as `<(value)` remains theoretical.
- Decide whether one binding can retain multiple callable clauses and, if so,
  how clauses are added or imported.
- Define clause selection and precedence across arity, attached options,
  callback contracts, value patterns, runtime types, and receiver methods.
- Define ambiguity, no-match behavior, overload identity, recursion, lexical
  capture, and debugger stepping for multiple clauses.
- Preserve compatibility for current positional library calls if named options
  become the preferred form for secondary arguments.

### Record shapes and named types

- First-class shape literals use `#<(key:type, ~optionalKey:)` as specified in
  `Spec/TestCases/11.08-record-shapes.yml`. Shape values supply function option
  contracts as `#shapeBinding` and struct contracts as `<shapeBinding`;
  existing inline `#(...)` and `<#(...)` declaration forms remain sugar.
- Keep shape constraints separate from declaration defaults and seeds. Defaults
  belong to function option and struct declarations, not pure shape values.
- Explore shape conformance, construction, projection, structural matching, and
  callable dispatch only after the reserved syntax and type-value semantics are
  reviewed.
- Define shape values, field presence, optional fields, nested shapes,
  selection failure, ordering, and subtraction by key.
- Keep shape syntax distinct from record values.
- Design struct factories and static methods before adding general method
  collision or inheritance-like behavior.
- Decide how conversion, structural method dispatch, and explicit construction
  interact.
- A future notation that repurposes `:string` for types would reverse established
  meanings of colon and dot. Treat that as a dedicated pre-1.0 token migration,
  not as part of record-shape work.
- Discuss mutable reference types only after value semantics are stable. Define
  aliasing, mutation, cycles, copy depth, capture behavior, lifetime, and
  concurrency guarantees first.

### Condition and dispatch syntax

- Preserve the symbol-only goal while avoiding ambiguous combinations of `?`,
  `(?`, `#`, `:`, `%`, and parentheses.
- Decide whether malformed instructions in an unselected branch are diagnosed
  during parsing or only if selected.
- Consider a general conditional dispatch form separately from the existing
  first-match conditional. The proposal must define first-match versus all-match,
  predicate ownership, failed predicates, side effects, result merging, and
  output shortfall.
- Establish a single tokenization policy before adding more multi-character
  sigils or permissive infix forms.

## I/O and interoperability

The current file and standard-stream handles are the foundation for future
interoperability.

- Define networking locations and asynchronous callbacks separately from local
  file behavior.
- Consider line-delimited, buffered, and binary I/O after text handle behavior
  is stable.
- Define reusable textual conversion, escaping, and localization contracts as
  composite and opaque values gain richer displays.
- Decide how permission, not-found, closed-handle, and future network failures
  participate in error recovery.
- Decide whether convenience I/O operations should always open and close a
  temporary handle, while bound handles preserve position and shared lifetime.
- Keep standard-stream behavior separate from general output redirection.
- Revisit rescue/cancellation if asynchronous operations are introduced.
- Revisit file and standard-stream reads after the HTTP milestone and consider
  making their handles use the same task-producing model as network reads.
- Add a structured logging rune with request/error-oriented fields and output
  destinations suitable for application servers.
- Let Studio's debug console follow environment-controlled verbosity rather
  than unconditional diagnostic output.
- Define in-language reflection that exposes useful `/runes`, `/exports`,
  `/bindings`, and task inspection capabilities.
- Support a leading `#!` shebang on file sources and imported rune files while
  preserving source line locations and rejecting shebangs elsewhere.

### Fenced literals and templates

- Add longer closing fences when embedded text may itself contain triple
  backticks.
- Build concrete `json`, `html`, and other fenced constructors as separate
  libraries; choose native parsers only where correctness or performance needs
  them.
- Consider explicit raw/deferred helpers only if shape-attached templates do
  not cover the use case.

## Runtime and tooling

### Execution frames

- Replace native recursive dispatch with explicit heap-backed interpreter frames
  before promising hundreds or thousands of calls.
- Preserve lexical scope, stack ownership, output, failure effects, source
  locations, and debugger state during that migration.
- Use explicit frames to support interruptibility, Stop during loops, and
  future async scheduling.
- Reconsider tail-call optimization only after frame accounting and debugger
  behavior are defined.
- Retain the current conservative recursion guard until release-mode depth is
  proven.

### Parser and diagnostics

- Introduce a shared tokenizer or parsed representation only where it reduces
  ambiguity; do not make whole-program eager parsing change successful-prefix
  behavior.
- Preserve lazy function-body and branch instruction parsing while expanding
  literal syntax.
- Decide source-location assertions and structured error expectations for YAML.
- Add a specification field for library diagnostics if the diagnostics channel
  becomes designer-observable.
- Consider warnings for discarded library stack values, shadowed imports, or
  direct execution of a `.rune`.

### Spec organization

Keep the numeric spec groups aligned with the tutorial chapters. New cases
should be numbered under the chapter where the concept is taught, and
renumbering is appropriate when the learning order changes. `Spec/README.md`
records the complete chapter-to-spec map.

## Error recovery

- Decide which native failures should carry operation-specific context.
- Define an error-cause chain before wrapping one recoverable failure in another.
- Add structural error matching and filtering without introducing a second
  conditional syntax.
- Revisit whether explicit recovery should be accepted on struct and direct
  stack-value calls as consistently as on named function calls.
- Document and validate which runtime-invariant failures are not recoverable.
- Consider imported opt-in registration syntax after lexical handler behavior is
  exercised by realistic multi-rune projects.

## Longer-term ideas

These are discussion prompts, not approved syntax or implementation requests:

- Forward-looking operand sigils and a proposed `x<-` storage direction.
- An exhaustion-based stack-consuming loop with a reviewed termination rule.
- Explicit sentinel values distinct from accidental null.
- General enum/type declarations beyond the current boolean and null literals.
- Optional asynchronous calls, promises, result ordering, and asynchronous
  failure propagation.
- Callable cardinality via a compact result such as
  `(inputCount, outputCount, optionCount, callbackCount)`. Shared and
  collection contracts have no finite count; define `.inf` or another marker
  before considering implementation.
- Deeper reflection only if it does not expose unstable implementation details
  or complicate overload identity.

The original brainstorming notes under `Spec/Brainstorming` remain historical
discussion. Preserve them as context rather than silently rewriting proposals
into approved specifications.
