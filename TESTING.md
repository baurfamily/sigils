# Testing Sigils

Run the package tests and executable language cases before submitting changes:

```sh
swift test
bin/sigils spec
swift test --package-path Apps/SigilsStudio --build-system native
```

The core package tests the interpreter and tooling. `bin/sigils spec` runs the
authoritative YAML behavior cases under `Spec/TestCases` and the library-local
`*.spec.yml` files. Studio has its own Swift package and test suite.

## Running focused specs

```sh
bin/sigils spec Spec/TestCases/01.00-scalars-on-the-stack.yml
bin/sigils spec path/to/cases another/case.yaml
bin/sigils spec Sources/Sigils/Resources/Grimoire/strings.rune
bin/sigils spec Sources/Sigils/Resources/Grimoire
```

Directories are searched recursively for `.yml` and `.yaml` files. An explicit
`.rune` path resolves to its sibling `name.spec.yml` file.

See [Spec/README.md](Spec/README.md) for the chapter-aligned spec groups.

## YAML case format

Each nonempty YAML document is an independent case with an empty stack and
bindings:

```yaml
---
name: addition and output
code: |
  1 4 + !print
output: "5"
stack: []
```

Successful cases require `name`, `code`, `output`, and `stack`. `commentary` is
optional documentation. `confidence` may be `low`, `medium`, or `high`.

Low-confidence cases are executed and asserted, but behavioral failures are
non-blocking and reported separately. Medium/high and unmarked cases are
enforced. Unknown or duplicate fields and malformed YAML fail even in a
low-confidence case.

`output` and `stack` values have the following rules:

- null `output` means no output;
- null `stack` means an empty stack;
- a stack is written bottom-to-top;
- a null inside a stack sequence represents one null value: `[null]`;
- booleans use YAML `true`/`false`, not the Sigils `.true`/`.false` spellings;
- quote numeric-looking output and string expectations;
- tuples use `tuple`, for example
  `{tuple: [1, "two", {tuple: [3]}]}`;
- records use `record`, for example `{record: {name: "Ada"}}`;
- structs use a struct-name key, for example
  `{"struct:Mammal": {sound: "Bark"}}`;
- untyped dot values use `symbol`, for example `{symbol: "get"}`;
- enums use an enum-name key and case string, for example
  `{"enum:RequestMethod": "get"}`.

Record and struct field order is ignored. Tuple and record values may be used
as YAML explicit keys.

For ordinary scalar output, comparison ignores at most one final newline on
each side. YAML block scalars compare exactly after YAML folding and chomping.

## Error cases

An `error` field asserts the category of the first failure:

```yaml
name: detached destination
code: |
  8 ->x
  5 -> x
error: missing-attached-destination
stack: [5]
```

To assert structured details, use a mapping while retaining the same category:

```yaml
error:
  type: argument-error
  message: count must be nonnegative
  context:
    count: -1
```

`message` and `context` are optional independent assertions. Context uses the
same YAML value representation as expected records.

For error cases, `output` and `stack` are optional. When present, they assert the
state at failure before a REPL-only structured error value would be appended.
An absent, unexpected, or different error fails the case.

Current categories include:

- `undefined-variable`
- `undefined-field`
- `missing-attached-destination`
- `invalid-destination`
- `stack-underflow`
- `invalid-stack-index`
- `stack-index-out-of-bounds`
- `type-error`
- `argument-error`
- `initialization-error`
- `syntax-error`
- `numeric-overflow`
- `unknown-function`
- `name-lookup-error`
- `invalid-context`

Declared custom error identities are also valid error assertions. They use the
same kebab-case identity as the declaration, for example
`order-lookup-failure`; a custom identity must be raised by executed code rather
than merely appear in the YAML.

Source locations are verified in Swift tests. Expected structured stack-error
values and YAML location assertions are not currently part of the case schema.

## Discovery and failure rules

The runner discovers cases recursively on every invocation and deduplicates
paths. It reports the source file, YAML document, case name, and every mismatch.
Empty documents from trailing `---` are ignored.

The command exits unsuccessfully for:

- enforced behavioral failures;
- malformed YAML or case schemas;
- unreadable paths or no discovered cases;
- duplicate or unknown fields;
- unsupported expected values.

`swift test` also discovers current repository cases without hardcoding their
filenames or counts.

## Development conventions

- Run existing behavior cases before changing language behavior.
- Do not change a case merely to make an implementation pass.
- Discuss and approve spec changes before editing them.
- Keep `Spec/TestCases` chapter groups aligned with the tutorial.
- Preserve first-error behavior, successful-prefix output, source locations,
  and value ownership unless an approved change replaces those guarantees.
- Consult [PLAN.md](PLAN.md) for unresolved language and tooling decisions.

The interpreter uses Swift and cross-platform Foundation. YAML tooling uses
[Yams](https://github.com/jpsim/Yams). CLI and test behavior have been validated
on macOS; Linux and Windows validation remains a platform task.
