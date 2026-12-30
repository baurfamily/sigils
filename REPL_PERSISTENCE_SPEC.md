# Sigils REPL Persistence Specification

## Purpose

The terminal REPL persists two different kinds of user state:

1. command history;
2. one resumable “last session” plus explicitly named sessions.

Persistent state is local to the user's machine. It is not replayed and therefore
does not repeat source output, file effects, or other side effects.

## History

Completed submissions are appended to one global history file after successful
or failed evaluation. Multiline submissions remain one entry with embedded
newlines.

On startup, persistent history is loaded before navigation. Session-local
history and persistent history use consecutive duplicate suppression across the
boundary. Up and Down navigation expose the combined view without writing
navigation or draft state.

History continues independently of session snapshots. It is never used to
reconstruct interpreter state.

## Session model

### Last session

Exactly one unnamed last-session snapshot is retained:

```text
<state-dir>/sigils/repl/last-session.json
```

It is overwritten by the current REPL after successful snapshot points.
Starting another ordinary REPL does not create additional unnamed sessions.

The snapshot identifies whether its source was:

- an unnamed/default session; or
- a named session.

`sigils repl --resume` restores that exact last session. Resuming the current
last session does not replay commands.

### Named sessions

Named sessions are explicit and durable:

```sigils
sigils repl --session design
sigils session list
sigils session delete design
```

`--session <name>`:

- resumes the named snapshot if it exists;
- otherwise starts an empty REPL associated with that name;
- becomes the last-session source immediately after a successful save.

Inside the REPL, `/save <name>` saves the current state to a named snapshot and
atomically overwrites `last-session.json` with the same snapshot.

Named snapshots are retained until explicitly deleted. There is no retention or
age policy.

`session delete <name>` removes only that named snapshot. If the deleted session
is identified by the last-session metadata, the last-session snapshot is also
removed.

## Saving policy

An unnamed REPL saves the last session:

- after each completed successful submission;
- after a failed submission that leaves REPL state valid;
- on clean exit.

A named REPL saves:

- to its named snapshot and the last-session snapshot after the same save
  points;
- or to neither if the remaining serializable state cannot be encoded safely.

Saving failure is reported explicitly and must not claim that the session was
saved. The REPL remains usable in memory.

## Snapshot contents

A snapshot includes:

- snapshot format version and language compatibility version (`0.3.0`); the
  tooling version is reported separately and does not affect language state;
- working directory and import root;
- current stack, including structural boundaries;
- root bindings and mutable binding state;
- callable and lexical captured values;
- registered error handlers;
- struct/error definitions;
- loaded module identities, export tables, and canonical paths;
- current session name, or unnamed metadata;

The snapshot does not store:

- live input/output handles;
- open file handles;
- task, timer, delay, and other transient event handles;
- output transcripts;
- pending multiline input;
- active call frames or paused execution;
- terminal rendering state.

## Serializable values

Scalars, arrays, tuples, records, regexes, errors, boundaries, functions,
modules, shapes, struct/error definitions, and struct values are eligible for
graph serialization.

Resources, file/stdio handles, tasks, timers, and other transient host handles
are not restorable. They are omitted from the saved snapshot rather than
causing autosave to fail. A composite value, binding, or callable whose captured
graph contains one of those transient values is omitted as a unit. The rest of
the serializable stack and bindings are retained. Resume therefore restores a
stable subset of the prior REPL state; it does not claim that external work or
open handles survived.

Function closures and shared values use reference IDs. The serializer must
preserve:

- repeated references;
- lexical parents;
- module identities;
- immutable struct field state.

An unexpected reference cycle in captured definitions is rejected as an
incompatible snapshot rather than flattened or truncated.

## Compatibility

Snapshots are versioned and encoded as JSON with a stable top-level schema.
Restoration rejects:

- unsupported format or language versions;
- missing referenced values/scopes;
- corrupted opaque module tables.

Rejected snapshots remain on disk and are reported; restoration does not
silently fall back to replay or start an empty session unless the user
explicitly confirms.

## Commands and flags

```text
sigils repl                         start unnamed session
sigils repl --resume                resume the last named/default session
sigils repl --session <name>        open/create a named session
sigils session list                 list named sessions and identify last
sigils session delete <name>        delete a named snapshot
```

The running terminal REPL supports:

```text
/save <name>       save the current state as a named session
/bindings          list current bindings
/tasks             list task and timer handles with current status
/sessions          list named sessions and identify last
/delete <name>     delete one named session
/resume <name>     save the current state, then restore the named session
/help              list REPL meta-commands and persistence behavior
```

Meta-commands are intercepted before Sigils parsing and work only in the
interactive terminal REPL. A leading `/` is reserved for the command parser.

`/resume` first attempts to autosave the current state. If saving fails, the
target is not loaded and the current in-memory state remains active. A
successful `/resume` replaces the entire interpreter state and has no replay or
side effects. It returns to a fresh primary prompt.

## Storage

State-directory selection follows this order:

1. `SIGILS_STATE_DIR`, if set;
2. platform user state directory;
3. fallback project-local `.sigils/` only if no platform directory is available.

Snapshots and history are written atomically. They use restrictive local file
permissions and never contain terminal escape sequences.

## Non-goals

- replaying submissions to restore state;
- restoring live file or standard I/O handles;
- resuming paused debugging;
- cloud synchronization;
- encrypted sessions;
- automatic pruning of named sessions.
