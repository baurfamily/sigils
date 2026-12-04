# Imports and libraries

Status: implemented. The design below is settled and executable; the cases
in `TestCases/08.00-imports.yml` pass at medium confidence, including
fixture-file cases using the spec runner's `files:` mapping. This document
stays in the same spirit as `collection_ideas.md` and `flow_control.md`:
the YAML cases, not this prose, are the specification.

## The sigil

`&` is the import sigil. The bullet (`•`) from early brainstorming was likely
an autocorrect artifact, and `*` collides with multiplication, `(*` loop
openers, and `(*:label` loop labels. `&` collides with nothing: only `&&`
(logical and) exists today, and a lone `&` is already an error.

Attachment disambiguates, as it does everywhere else in the language:

- `&&` stays logical and.
- `&` immediately followed by an identifier, a path, or `:` is an import.
- `&` followed by anything else stays an error.

## Import forms

```sigils
&strings            # ./strings.rune, relative to the importing file
&lib/strings        # ./lib/strings.rune
&:string            # system library, from the library search path
```

- Libraries use the `.rune` extension; the extension is implied and never
  written in an import. Programs keep `.sigils`. The split is deliberate:
  a `.sigils` program cannot be imported, and a `.rune` library is not meant
  to be run directly. Running a `.rune` file directly is still allowed — it
  harmlessly defines bindings — and is a candidate for a non-fatal warning
  once a diagnostics channel exists.
- Relative imports resolve against the directory of the importing file.
  REPL and STDIN programs resolve against the working directory.
- Path segments are identifier characters joined by `/`. Quoted paths for
  other characters are deferred until needed.
- The `:` prefix on system libraries deliberately echoes the scope prefixes
  (`:x` parent, `::x` root): it reaches outside the program entirely.
- System libraries resolve from a search path: a `SIGILS_GRIMOIRE`
  environment override first, then a `Grimoire/` directory beside the
  importing file (or in the working directory for REPL/STDIN programs),
  followed by the Grimoire bundled with the Sigils package.
  A collection of runes is, of course, a
  grimoire; the directory name is deliberate. All system libraries are
  written in sigils; `!print` remains the only interpreter-defined call.
  When a library function cannot be expressed in the language, the designer
  decides between a new language primitive and a hard-coded fallback, case
  by case.

## Rune metadata and discovery

A `.rune` may begin with YAML frontmatter:

```sigils
---
author: Baurfamily
description: Collection statistics
usage:
  - "| 3 6 9 |!stats:mean"
---
```

The opening `---` must be the first line (a UTF-8 BOM may precede it), and
the next `---` closes the header. The accepted fields are `author` and
`description` strings plus `usage`, which may be one string or a list of
strings. Frontmatter is lexical trivia during import execution; malformed
metadata is a syntax error.

`sigils runes [paths ...]` discovers `.rune` files beneath the current
directory and standard-library roots without executing them. It lists each
path and its metadata, or `(no metadata)`. Supplied paths add discovery
roots; the current implementation deduplicates resolved files and orders
them by path.

## Folder imports

A name that does not resolve to a `.rune` file may resolve to a folder:

```sigils
&lib                 # collects lib/*.rune recursively
5 !lib:outer:twice   # child modules nest one colon deeper
```

- A folder import auto-collects every `.rune` child, recursively: the
  folder binds a table whose entries are child module tables, so
  `lib/util/strings.rune` is reached as `lib:util:strings`. There is no
  curated index file; collection is the only model.
- Resolution order: `name.rune` first, then the folder `name/`. When both
  exist the file wins and the folder is its private implementation area —
  the file can import from it relatively, and its contents are not
  auto-collected.
- Only `.rune` files are collected. Anything else in the folder is
  invisible to imports.
- Each child is loaded through the normal once-per-canonical-path cache, so
  folder collection, direct child imports, and relative sibling imports all
  share one loaded copy.
- Children execute in a deterministic order (alphabetical by path), though
  library isolation and diagnostics-bound output make the order
  unobservable from program output.
- A folder containing no `.rune` files anywhere is a `name-lookup-error`,
  the same as a missing library.

## Execution model

- A library file executes once per canonical resolved path, no matter how
  many times or from how many files it is imported (diamond imports load
  once). Later imports reuse the already-loaded export table.
- The library runs in a fresh root scope with an empty stack. It cannot see
  the importer's stack or bindings.
- Values left on the library's stack when it finishes are discarded.
  Follow-up: this deserves a non-fatal warning once a diagnostics channel
  exists.
- Output printed while a library loads never reaches the program's output:
  a library shouting on import is rude. It diverts to the diagnostics
  channel instead — the CLI writes it to stderr via the
  `ExecutionResult.diagnostics` field. The spec schema still needs a
  `diagnostics:` expectation so load-once behavior becomes fully testable.
  Running a `.rune` directly still prints normally; that is the
  troubleshooting path.
- Errors raised while executing a library propagate to the importer.
- Import cycles are an error at the instruction that closes the cycle: a
  library's exports only exist once it finishes loading, so a mid-load
  import back into it (directly or through any chain, including a library
  importing itself) cannot be satisfied. There is little excuse for a
  circular import; failing loudly beats partial export tables.

## Exports: bare names are local, `:name` is exported

Function definitions regain the bare-name form from early brainstorming:

```sigils
{helper<1 1 + }>1      # local: invisible to importers
{:double<1 2 * }>1     # exported: part of the library's interface
```

- `{name` (attached) is a named definition; `{ name` (spaced) remains an
  anonymous function whose body starts by pushing `name`. No existing code
  writes the attached form, so nothing breaks.
- The colon already means "one scope outward" in reads (`:x` parent, `::x`
  root), so `{:name}` reading as "visible one scope out — to the importer"
  is the same sigil doing the same job at definition time.
- Both forms bind in the current scope exactly as today. The export marker
  has extra meaning only at the root scope of an imported file; elsewhere it
  is inert.
- Functions resolve names lexically in their defining scope, so an exported
  function may freely call local helpers that the importer never sees.
- Open question (low confidence): exporting plain values. `->:name` at a
  library's root scope is currently an error (the root has no parent), so
  the syntax is available to mean "export this value". Decide when a system
  library first wants a constant.
- Reserved, not designed: `+` as a definition prefix for static/type-level
  functions when structs arrive (for example `{+:make ...}`). With bare
  names already private, a `-:` private marker is likely unnecessary.

## Module bindings and qualified calls

An import binds one name — the export table — rather than spilling names:

```sigils
&:string               # binds string
"a,b" !string:split    # qualified call: infix colon is a module path

&:string =>str         # alias clause: binds only str, not string
"a,b" !str:split
```

- The default binding name is the last path segment (`&lib/strings` binds
  `strings`); a system import binds its library name.
- The alias clause `=>name` directly after the import term is part of the
  import syntax and reads as "as": import string *as* str. It is not `->`
  because the store arrow always consumes the top of the stack, and an
  import pushes nothing — reusing it would invite exactly that misreading.
  `=>` is free today (it fails as a malformed operator) and stays visually
  apart from the consuming `->x` / `?->x` / `->@i` family.
- In calls, a colon *prefix* keeps meaning scope walk (`!:f` parent scope);
  a colon *infix* after an identifier is a module path. Nested paths
  (`!a:b:c`) arise naturally from folder imports and nested tables.
- The export table is a record-in-waiting. Today it can be an opaque module
  value; when anonymous records land it simply becomes a record of
  functions. Selective import and spill-into-scope are *deferred* until
  record destructuring exists, because both are destructuring. Until then,
  qualified calls are the only access path.
- The Studio UI should eventually offer a bindings inspector; rendering a
  module is then just rendering a record.

## Collisions

Rebinding a name is normal language behavior, so the latest import wins:

```sigils
&alpha =>m
&beta =>m      # m is now beta's export table
```

Collisions only arise after explicitly reusing a name, since imports are
namespaced by default. Follow-up: shadowing deserves a non-fatal warning
once a diagnostics channel exists, alongside the discarded-stack case.

## Placement

Imports are ordinary instructions evaluated in sequence. The draft allows
them anywhere; drafted cases only exercise the top level. Whether an import
inside a function body should bind in that function's scope is open.

## Error codes

- Unresolvable library (relative or system): `name-lookup-error` for now; a
  dedicated import error code can be introduced during implementation if the
  messages feel strained.
- Qualified call through an unbound module name, or naming an export the
  module does not have: `unknown-function`.
- An import that closes a cycle: `invalid-context` — the library exists but
  cannot legally be imported from where it is mid-load.

## Interop headroom (not now)

Resolution of `&:name` goes through one seam (a library provider). Later, a
system library may be backed by C or another language without changing
import syntax; `FunctionValue` would grow a native-body variant. The only
rule for now: nothing in the import contract may assume a function is
always sigils source.

## Spec runner fixtures

The spec runner supports a `files:` mapping on a case (relative path to
source text). Fixtures are materialized into a fresh temporary directory
for the case, and the interpreter's `importRoot` points there, so the
case's code resolves relative and system imports against the fixtures.
Paths must be relative, without `.` or `..` segments.
