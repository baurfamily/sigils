# Native runes and C-library interop

Status: deferred proposal. This document records possible approaches for
building Sigils runes from native code and C libraries. It is design
discussion, not a current runtime commitment. The authoritative specification
should move to `Spec/TestCases` if and when a concrete form is adopted.

## Motivation

Sigils should eventually be able to expose capabilities that are difficult or
unreasonable to implement in Sigils itself, especially established C
libraries such as SQLite, libpq, MySQL client libraries, compression codecs,
image libraries, and platform APIs.

Native access should retain ordinary rune behavior:

```sigils
&:sqlite

"orders.db" !sqlite:open ->db
db !sqlite:query#(
  sql: "select * from orders"
) ->orders
db !close
```

The import syntax, module paths, function options, callbacks, tasks, and error
recovery should not need a separate native-only spelling. A caller should see
ordinary Sigils modules and values regardless of whether an implementation is
written in Sigils, Swift, C, or another supported language.

## Current runtime seam

Sigils already has part of the required model:

- `ModuleValue` is an opaque export table.
- `FunctionValue` represents both source-defined and native callables.
- system-library resolution already passes through
  `loadSystemLibrary(named:)`;
- native functions can declare inputs, outputs, options, and callbacks;
- some system runes combine native exports with source-defined runes.

Native behavior is not currently extensible. Native functions are identified
by fixed UUIDs derived from a closed `NativeFunction` enum, and invocation
falls through one interpreter switch. Adding SQLite today therefore requires
editing the core runtime's function kinds, module construction, dispatch, and
snapshot behavior.

The existing seam is useful, but it is an implementation mechanism rather than
a plugin interface.

## Scope choices

These are related but increasingly large projects.

### Curated native rune

A curated native rune is linked into Sigils and manually exposes a designed
Sigils API. For example, SQLite might expose `open`, `query`, `execute`,
prepared statements, transactions, and `close`.

This is the narrowest useful project. It would still require work on:

- marshalling Sigils values to native values;
- marshalling results back to Sigils;
- opaque native-handle values;
- cleanup and finalization;
- structured errors;
- option and type contracts;
- blocking versus asynchronous execution;
- snapshot limitations for open native resources;
- tests and documentation.

Rough estimate: **1–3 engineer-weeks for a useful SQLite rune**. A MySQL or
PostgreSQL client is likely **2–4 weeks**, depending on how much of the client
API is exposed and whether asynchronous operation is required.

### Compiled native-module registry

The next step is a general in-process API through which compiled modules can
register exports. Hosts or bundled targets could install modules before
interpreting source:

```swift
NativeRuneRegistry.register(SQLiteRune())
```

This requires replacing the closed native-function enum with a registration
model. A registered function should include:

- a stable module and export name;
- input and output contracts;
- option metadata;
- synchronous or asynchronous execution;
- a closure or callback into the implementation;
- error conversion;
- enough identity/version information to survive copies of a function value.

Rough estimate: **3–5 engineer-weeks** after or alongside one concrete native
rune.

### Dynamically loaded plugin

A dynamically loaded plugin is installed as a `.dylib`, `.so`, or platform
equivalent and discovered at runtime. This builds on the registry but adds:

- a stable C ABI rather than a Swift ABI;
- plugin manifests and entry points;
- module names and export declarations;
- platform and architecture validation;
- library search and dependency loading rules;
- API and ABI version negotiation;
- lifecycle and unload behavior;
- host support in both CLI and Studio;
- code-signing and trust policy;
- diagnostics for missing symbols or incompatible plugins.

The initial model should treat plugins as trusted, in-process code. Native
plugins that run in the same process can crash or corrupt the interpreter; a
safe extension mechanism would require subprocess isolation and a serialization
protocol.

Rough estimate: **6–10 engineer-weeks for an initial trusted plugin system**,
assuming the native registry already exists.

### Generated C bindings

A binding generator could consume C headers and produce a module, but this is
not merely a matter of converting declarations.

Headers do not reliably describe:

- pointer ownership or borrowing;
- output parameters;
- array lengths;
- nullable values;
- allocation and deallocation pairs;
- callback lifetimes;
- thread affinity;
- `errno` and custom error conventions;
- variadic behavior;
- handle validity;
- macros and conditional compilation;
- platform-specific types.

A mechanical generator may produce a useful low-level bridge, but a polished
Sigils rune still requires ownership annotations and API curation. Safe
generation is therefore a second-order project rather than the first plugin
slice.

Rough estimate: **3–6 engineer-months for a useful generator**, depending on
the supported C subset and whether generated output may be edited or reviewed.

## Proposed first design

The recommended path is to design from one real, stateful library:

1. Introduce a registry-backed representation for native callable behavior.
2. Implement a curated SQLite rune against that registry.
3. Validate handles, errors, marshalling, asynchronous work, and Studio
   snapshots.
4. Use the result to define a stable plugin ABI.
5. Consider header-driven generation only after the runtime boundary is
   settled.

SQLite is a good forcing function because it has:

- mutable opaque handles;
- prepared statements;
- typed rows;
- bind parameters;
- ownership-sensitive APIs;
- synchronous and potentially asynchronous operations;
- transactions and finalization;
- well-understood semantics and a small initial API.

## Native function model

A registry-backed function might be represented conceptually as:

```swift
struct NativeRuneFunction: Sendable {
    let module: String
    let name: String
    let identity: String
    let inputs: NativeInputContract
    let outputs: NativeOutputContract
    let options: [NativeOption]
    let invoke: @Sendable (NativeInvocation) async throws -> [Value]
}
```

The concrete Swift API is intentionally undecided. In particular, native
implementations should not need access to interpreter-private parser state.
They should receive prepared inputs, options, a callback facility where
needed, and an invocation context containing cancellation and host
diagnostics.

Native identities should be stable strings or module/version pairs, rather
than relying on random UUIDs generated by each load. Stable identities make it
possible to recognize persisted source references and diagnose a missing or
incompatible plugin.

## Values and handles

Primitive mappings are mostly direct:

| Sigils value | C/Swift mapping |
| --- | --- |
| number | validated numeric conversion; likely `Double` or `Int64` |
| integer constraint | checked `Int64` conversion |
| string | UTF-8 data plus explicit ownership |
| bytes | copied byte buffer or bounded borrowed slice |
| boolean | platform-normalized boolean |
| null | SQL NULL or optional value as appropriate |
| array | repeated conversion with shape validation |
| record | structured result or named parameter set |

Opaque objects need a separate runtime value category. For example:

```sigils
database  = <sqlite-database>
statement = <sqlite-statement>
```

An opaque handle should carry:

- the owning module and native type;
- a stable runtime identity;
- thread and finalization rules;
- an explicit closed state;
- enough metadata to produce useful errors after close;
- a deterministic cleanup path where possible.

Handles should not be represented as arbitrary integers or pointers visible to
Sigils.

## Errors

Native failures should become structured Sigils errors rather than raw
strings. A conversion might preserve:

- module and operation;
- native error name or number;
- recoverability;
- a user-facing message;
- safe structured context.

For example:

```sigils
db !sqlite:execute#(sql: "invalid sql")
?@sqlite:syntax { ... }
```

The syntax for module-specific recovery remains open. At minimum, native
errors must avoid leaking pointers, private memory, credentials, or
connection strings in messages.

## Blocking and asynchronous calls

Database drivers may block. A native binding must not assume every call can
run on the interpreter thread.

Possible policies:

- clearly synchronous wrappers for small or inherently local operations;
- task-producing calls for network or potentially long operations;
- cancellation forwarding when the C API supports it;
- cancellation as best-effort when it does not;
- callbacks marshalled back onto an interpreter-owned executor.

The existing task model is preferable to inventing a separate native promise
type. A native operation should either produce an ordinary value immediately
or return an ordinary Sigils task.

## Session snapshots

Existing snapshots intentionally reject live I/O handles and task resources.
Native handles create the same problem:

- a database connection cannot usually be serialized;
- a prepared statement depends on its connection;
- a result cursor may depend on ongoing driver state;
- reopening a connection safely is not always possible.

The first proposal is to reject snapshots containing native live resources with
a precise diagnostic. Later, a plugin may provide optional durable
reconstruction metadata, but the runtime must never silently invent a
replacement connection or handle.

Native modules and function references may still be serialized symbolically
if their module/version identity is stable and available when restoring.

## Discovery and trust

Possible plugin roots include:

- plugins linked into the Sigils package;
- a project-local directory;
- a user plugin directory;
- a host-provided registry supplied to the embedded interpreter.

Project-local native loading is convenient but security-sensitive. The design
should include:

- explicit host configuration;
- no implicit executable loading from an untrusted working directory;
- version and architecture checks before activation;
- readable load diagnostics;
- an allow-list or trust policy;
- no automatic network installation.

Source runes must also remain capable of wrapping native modules, so authors
can provide a stable and idiomatic Sigils surface without changing the linked
library.

## Generation boundary

If generation is added later, a useful split is:

1. A generator emits low-level wrappers and a binding description.
2. A human- or configuration-authored manifest defines the public Sigils API.
3. Optional annotations define ownership, lengths, error handling, and
   asynchronous execution.
4. A source `.rune` adapts the low-level API into idiomatic modules, shapes,
   methods, and tasks.

This avoids presenting the raw C ABI as the public language API. It also keeps
library evolution separate from the user-facing Sigils contract.

A future generator could derive bindings from a description such as:

```yaml
module: sqlite
library: sqlite3
functions:
  - c: sqlite3_open_v2
    sigils: open
    ownership:
      output: transferred
```

The exact manifest format is open. It should include the information that C
headers omit rather than attempting to infer all semantics.

## Incremental delivery

| Slice | Outcome | Rough effort |
| --- | --- | --- |
| Registry refactor | Existing hard-coded native modules use a generalized registry | 1–2 weeks |
| Curated SQLite core | Open, close, execute, query, bind values, rows, errors | 2–3 weeks |
| Statements and transactions | Prepared statements, reusable handles, transaction helpers | 1–2 weeks |
| Public compiled-module API | Hosts can install trusted native modules | 1–2 weeks |
| Dynamic plugin ABI | Runtime-discovered native libraries and manifests | 3–6 additional weeks |
| Header-assisted generator | Generated low-level bridges with ownership annotations | Several months |

These estimates exclude support work for every individual wrapped library.
Each library still needs API design, lifecycle testing, platform packaging,
and license review.

## Open questions

- Are native runes initially trusted code only, or is subprocess isolation a
  requirement?
- Should the stable plugin ABI target C or a language-neutral serialized
  message protocol?
- Which native resources are allowed to be used by callbacks or copied as
  values?
- Should `close` be explicit, finalizer-backed, or both?
- How should native functions participate in overload dispatch?
- Can a native module export shapes, methods, and errors at registration time?
- How are native types exposed without making handles part of ordinary Sigils
  records?
- Which operations must be asynchronous by default?
- How should Studio present a plugin that is absent, incompatible, or denied by
  policy?
- Should project-local plugins be disabled by default?
- How much version compatibility is promised across interpreter releases?
- Is ABI loading a product requirement, or is a generated/static Swift package
  sufficient?
- What ownership annotations are required before a generated bridge is
  considered safe enough to ship?

## Non-goals for the first slice

- arbitrary untrusted dynamic C loading;
- exposing raw C pointers as Sigils values;
- automatic installation from a remote registry;
- transparent process migration of live connections;
- sandboxing native code;
- complete automatic translation of arbitrary C headers;
- preserving live native state in session snapshots;
- a guarantee that every C API can be represented idiomatically.
