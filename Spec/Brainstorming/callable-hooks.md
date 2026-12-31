# Callable dispatch hooks

Status: deferred proposal. This document records a possible follow-up to gated
callable dispatch. It is design discussion, not current language syntax or a
runtime commitment. The authoritative specification should move to
`Spec/TestCases` if and when the proposal is adopted.

## Motivation

Gated dispatch lets one callable name select among several implementations. A
dispatch set can implement routes or other value-dependent behavior, but some
work is common to every selected implementation:

- logging and tracing;
- authorization and auditing;
- request/response normalization;
- metrics and timing;
- error observation;
- replacing or decorating the complete call.

That common work should not be repeated in every overload. Hooks register one
behavior around a whole dispatch set rather than around one selected overload.
They do not participate in overload selection, and a hook cannot change which
implementation dispatch chooses.

The terminology below is deliberately structural:

- `@<` is the entry-side hook: "at the beginning";
- `@>` is the exit-side hook: "at the end";
- `@<>` is the encompassing hook: "around";
- `@$` is the failure hook: "at failure".

The proposal does not use `before`, `after`, `around`, or `failure` as language
keywords. The earlier `*` idea treated the marker as a glob meaning "match any
dispatch," but `*` already carries multiplication and repetition meanings.
`@` has a useful mnemonic of being "at" a call boundary and introduces a less
crowded visual marker at the start of the declaration.

## Proposed registration forms

Hook declarations use a marker followed by the target callable name:

```sigils
{@<process<1
  ->request
  request !logRequest
}>0

{@>process<1
  ->response
  response !logResponse
}>0

{@<>process<1
  !time:now ->started
  !!
  !time:now ->finished
  started finished !logTiming
}>1

{@$process<1
  ->failure
  failure !logFailure
}>0
```

Attachment and existing callable syntax remain unchanged:

- target name: `process`;
- optional attached option contract: `#(...)` or `#Shape`;
- optional ordinary input signature: `<N`, `?<N`, or `<|`;
- callback/output syntax follows ordinary function rules;
- a hook gate, if present, follows the hook's complete signature.

Examples of entry-side and exit-side hooks for the HTTP routing sample:

```sigils
{@<process<1
  #/ [?@0 ?#http:server:RequestShape] /
  ->request
  request.path !logRequest
}>0

{@>process<1
  #/ [?@0.status >= 200] /
  ->response
  response.status !logResponse
}>0
```

`@<`, `@>`, `@<>`, and `@$` register against the complete named dispatch set.
They do not attach to one gated overload, which would make matching behavior
difficult to trace.

## Relationship to gated dispatch

The normal dispatch phases remain:

1. collect a call's ordinary inputs, options, callback, and receiver;
2. identify compatible callable contracts;
3. evaluate dispatch gates;
4. select one implementation;
5. prepare the selected implementation's options and converters;
6. run matching `@<` hooks;
7. invoke the selected implementation, through any `@<>` hooks;
8. on success, run matching `@>` hooks;
9. return the selected implementation's outputs.

On failure:

1. matching `@$` hooks observe the structured error and call context;
2. the original failure continues to propagate unless ordinary error-recovery
   syntax handles it.

Hooks are observers of dispatch results. They never add candidates, alter
specificity, or rescue a dispatch gate.

## Hook gates

Hooks may use the same `#/ ... /` criterion syntax as callable dispatch:

```sigils
{@<process<1
  #/ ?@0.path:/^\/api\// /
  ->request
  request !logAPIRequest
}>0
```

Hook gates:

- inspect the original call's private-input snapshot with `?@N`;
- inspect prepared options with bare names;
- inspect a struct receiver with `.self`;
- may use shape/type conformance and boolean criteria;
- may bind regex captures local to that hook invocation;
- are observational and cannot consume call inputs;
- do not expose captures from the selected callable's gate.

Unlike callable dispatch gates, matching hooks do not compete with one another.
Every matching `@<`, `@>`, `@<>`, or `@$` registration runs. More-specific
hooks run alongside less-specific hooks; specificity does not choose one
observer.

If a hook itself wants a captured regex value, it declares that capture in its
own gate:

```sigils
{@<process<1
  #/ ?@0.path:/^\/users\/(?<id>\d+)$/ /
  ->request
  id !logUserID
}>0
```

## Signature inference

A hook may declare an explicit signature:

```sigils
{@<process<1
  ...
}>0
```

Registration should validate that signature against the target dispatch set.

If a hook omits its signature, the runtime may infer the common observable
signature of the target's compatible callables:

```sigils
{@<process
  ?@0 !logRequest
}
```

Inference is valid only if the dispatch set is unambiguous for the channel the
hook needs. If overloads have incompatible input or output contracts, an
explicit signature is required.

An observer hook must return zero values. A mismatched signature or a nonzero
result is a registration or invocation error, according to whether it can be
determined statically.

## Observer hook inputs

The first slice should use explicit private bindings rather than raw
stack-index access inside the hook body:

```sigils
{@<process<1
  ->request
  request !log
}>0
```

Equivalent runtime context should be available for more advanced use:

```text
context.inputs
context.options
context.receiver
context.result       # @> and successful @<>
context.failure      # @$
context.selected     # metadata about the selected implementation
```

The exact context value is open. It may be a private record injected into each
hook, or a set of reserved bindings. A record is preferred because it avoids
turning dispatch internals into ordinary caller-visible identifiers.

`@<` receives the prepared input/options/receiver context before the selected
implementation runs. `@>` receives the original prepared call context plus the
selected implementation's outputs. `@$` receives the original call context plus
the structured failure.

## `@<` entry observers

`@<` runs after the selected implementation's inputs and options have been
prepared, but before its body:

```sigils
{@<process<1
  ->request
  request !audit
}>0
```

An entry observer:

- receives a snapshot of the call;
- cannot consume the caller's inputs;
- cannot replace an input;
- cannot replace options;
- cannot select a different overload;
- must return zero values.

An entry hook failure fails the surrounding call before the selected
implementation runs.

The distinction from dispatch is important: a hook that normalizes an input
for dispatch should not be implemented as `@<`. Input normalization that
affects overload selection belongs in a separate pre-dispatch concept if one
is introduced later.

## `@>` exit observers

`@>` runs only after successful implementation completion:

```sigils
{@>process<1
  ->response
  response !audit
}>0
```

An exit observer:

- sees successful outputs;
- returns zero values;
- cannot replace or consume the result;
- runs before the caller resumes;
- fails the surrounding call if the hook fails.

Multiple exit hooks see the same selected result. No exit hook sees mutations
from another hook.

## `@$` failure observers

`@$` observes failure, including:

- preparation failure after a callable was selected;
- entry-hook failure;
- implementation failure;
- around-hook failure;
- exit-hook failure.

```sigils
{@$process<1
  ->context
  context.failure !logFailure
}>0
```

A failure observer does not handle or suppress the error. It records or reports
the failure while the original structured error continues to propagate through
ordinary recovery boundaries.

If a `@$` hook itself fails, the most conservative rule is to preserve the
original failure and add the hook failure as diagnostic context. The exact
representation remains open.

## `@<>` around middleware

`@<>` is the powerful, deferred slice. It surrounds the selected
implementation and may transform the call:

```sigils
{@<>process<1
  !time:now ->started

  !!

  !time:now ->finished
  started finished !logTiming
}>1
```

Inside `@<>` only, `!!` means "continue to the next surrounding hook or the
selected implementation." This overloads the existing recursion sigil by
execution context, similar to its existing special meaning inside active
callables. The selected implementation is invoked exactly once.

An around hook:

- receives the call's current input contract;
- may replace inputs before `!!`;
- receives the current outputs after `!!`;
- may replace outputs after `!!`;
- must return exactly the selected call's output contract;
- may recover an error only through ordinary recovery syntax;
- must not invoke `!!` zero times or more than once in a completed path.

Multiple around hooks nest in registration order:

```text
A entry
  B entry
    selected implementation
  B exit
A exit
```

For this proposal, the first-registered outermost rule is preferred because it
matches lexical source order and makes tracing straightforward.

The around-hook continuation needs a dedicated spec before implementation:

- what `!!` stack state exists before and after the continuation;
- what happens if `!!` is skipped on one branch;
- how multiple-output and collection-output calls propagate;
- how attached callbacks and recovery boundaries cross the continuation;
- whether an around hook can call `!!` with a replacement input segment;
- how failure is represented if code after `!!` never runs.

## Multiple registrations and ordering

Hooks run in declaration order within each phase:

```text
@< A
@< B
implementation
@> A
@> B
```

Around hooks are the only phase with nesting:

```text
@<> A entry
  @<> B entry
    implementation
  @<> B exit
@<> A exit
```

Registration is lexical and scoped like ordinary definitions:

- a struct's hooks attach to that struct's method dispatch set;
- a rune-root hook attaches to a same-scope named callable;
- imported hooks are not globally installed unless their module exports an
  explicit registration operation or a caller rebinds the hook;
- duplicate identical hooks are allowed because they are registrations, not
  definitions, although a later warning could identify accidental duplicates.

Whether a hook can target a qualified imported callable remains open. The safer
first version likely limits registration to a callable visible in the current
lexical scope.

## Gates and target signatures

A hook gate is independent of the target's dispatch gates. It observes the
call before deciding whether the hook itself runs.

Signature compatibility should be validated separately from gate matching:

- explicit hook signature: validate against compatible target overloads;
- inferred signature: require one unambiguous common signature;
- hook gate false: skip without invocation or conversion;
- hook gate true but hook signature invalid: registration/call error;
- hook criteria errors propagate like gated-call criteria errors.

A hook can therefore be narrow:

```sigils
{@<process<1
  #/ ?@0.method:"POST" /
  ->request
  request !auditMutation
}>0
```

or broad:

```sigils
{@>process<1
  ->response
  response.status !recordMetric
}>0
```

## Side effects and failure policy

Observer hooks are intentionally side-effecting. They may print, log, send
metrics, or otherwise observe the call.

Default failure behavior:

- `@<` failure aborts before the selected implementation;
- selected implementation failure skips `@>`;
- `@>` failure fails an otherwise successful call;
- `@$` observes failures but does not suppress the original error;
- `@<>` follows ordinary invocation/recovery rules around its continuation.

Hook ordering and side effects are not rolled back. External side effects that
completed before a later failure remain visible, matching the rest of Sigils.

## First implementation slice

The recommended first slice is observer-only:

1. `@<`
2. `@>`
3. hook gates
4. explicit signatures
5. signature inference when unambiguous
6. immutable call-context access
7. hook failure propagation

`@$` could be added in the same milestone if failure context serialization is
straightforward. `@<>` should be deferred until continuation semantics are
specified independently.

Suggested initial tests:

- one `@<` hook observes every overload in a dispatch set;
- two matching hooks retain declaration order;
- a false hook gate runs nothing;
- an entry-hook failure prevents the implementation;
- an exit hook receives successful outputs;
- an exit hook does not run after implementation failure;
- a hook failure propagates through ordinary recovery;
- incompatible explicit hook signatures fail;
- an unambiguous omitted signature is inferred;
- ambiguous omitted signatures require an explicit contract;
- hook regex captures are local to the hook;
- selected dispatch captures are not implicitly copied into hooks;
- receiver state is visible to struct-method hooks.

## Open questions

- Is `@<process` the final registration spelling, or should the target be
  delimited more explicitly as `@<:process`?
- Can hooks target imported or module-qualified callables, or only lexical
  dispatch sets in the declaring scope?
- Is call context available as a binding, a special dot value, or only through
  explicitly declared hook inputs?
- Should `@>` observe outputs as ordinary private inputs, or through a
  `context.result` record?
- How should `@$` behave if it fails while the original call is already
  failing?
- Should hook registration itself be exportable?
- Should around middleware be represented as a separate declaration type in
  snapshots and introspection?
- Should hooks run for recursive `!!` dispatch and sibling `!!method` calls?
- Can one invocation register or remove hooks dynamically, or are all
  registrations declaration-time only?
- Is "more-specific hook runs alongside less-specific hook" desirable, or
  should hook gates select a single most-specific set as dispatch gates do?

The no-keyword constraint is settled for this proposal. Any eventual
implementation should retain the sigil markers `@<`, `@>`, `@<>`, and `@$` or
replace them with other symbols—not introduce English phase names as syntax.
