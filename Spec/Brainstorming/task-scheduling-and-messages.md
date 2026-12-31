# Task scheduling, observation, and message channels

Status: deferred proposal. This document records the gap exposed by trying to
run a long-lived server task alongside a client task in one Sigils program.
It is design discussion, not a current runtime commitment.

## Motivation

Detached Sigils work is already written like a normal asynchronous task:

```sigils
!%{ &!routing-server } ->server
!%{ &!client } ->client
```

Users reasonably expect one task to continue progressing while another is
forced or blocked. The current implementation is instead a cooperative,
synchronous scheduler: one detached language task is executed by the parser
that drains pending tasks, and forcing an external or nested task can keep that
parser occupied until the task settles.

This appears with a self-hosted server that waits on its completion:

```sigils
!%{ &!routing-server } ->serverTask
&!client
serverTask !-
```

The listener may already exist, but the server task does not yield while waiting
for `server !completion !`. The same scheduler frame then cannot advance the
client or process other independent language tasks.

## Current requirement

The existing `13.02-parallel-tasks.yml` proposal already states the desired
baseline:

- independent tasks can progress while another task is forced;
- each task has an isolated ordinary stack and task-local bindings;
- captured ordinary values have value semantics;
- opaque handles retain shared identity;
- task callbacks and recovery retain their own isolated frames;
- completion order is not guaranteed by creation order.

Implementing that contract should precede a separate channel design.

## First scheduling direction

The likely bounded implementation is to run independent `TaskValue` language
frames concurrently while retaining synchronous interpretation within one
frame.

That would require:

- a per-task mutable parser/context snapshot rather than sharing one active
  parser transaction;
- safe references to imported module values and opaque handles;
- serialized publication of stack-independent task outcomes;
- atomic output writes;
- cancellation checks while frames wait on external operations;
- a coordinator for listeners, timers, callbacks, and task recovery;
- serialized debugger behavior as already allowed by the parallel-task
  proposal.

This does not necessarily require resumable bytecode or continuation objects.
Each independent task may still execute a complete synchronous parser frame.
The important change is that waiting on external work must not monopolize the
coordinator's ability to execute sibling frames.

Task scope mutation remains task-local. Ordinary arrays, records, structures,
tuples, strings, bytes, symbols, and enum cases retain value semantics.

## Observation during execution

Concurrent work suggests a second need: observing progress before settlement.
Today, a task exposes only lifecycle state and its eventual result. A long-lived
server task may want to publish:

- startup readiness;
- listening address;
- request/response counts;
- log lines;
- warnings;
- a failure precursor;
- a structured status record.

Reading this state must not require forcing the task, because forcing a
long-lived task is intentionally a wait for completion.

There are two distinct observations to separate.

### Standard-output observation

A task could expose a readable stream corresponding to its captured stdout:

```sigils
task !stdout ->log
log !readLine ->line
```

This treats log output as a byte/text stream. It is useful for consoles and
process-like integrations, but it is not a typed protocol.

Open questions:

- Is stdout copied to the parent stream, redirected only to the task handle,
  or optionally tee'd?
- Does each `readLine` alias share a cursor or receive an independent snapshot?
- Is output retained after completion?
- Is storage bounded or backpressured?
- How does binary output differ from UTF-8 text?
- Is `stderr` a separate stream?

### Structured message passing

A task could instead publish ordinary Sigils values through a channel:

```sigils
task !message ->next
```

and a task-local sender could publish a value:

```sigils
#(event: .ready, address: server.local) !message:send
```

This is closer to an internal client/server protocol. It permits readiness,
status, log records, and application messages without parsing stdout text.

Likely properties:

- one producer channel may have zero or more observers;
- reads are task-like and may wait for the next message;
- channels are ordered per sender;
- delivery is at-most-once to a consuming reader;
- values must be serializable or safe to share by value/handle;
- channel closure follows producer completion or cancellation;
- a buffer policy controls producer backpressure.

This should not reuse `.stdout` as an implicit message transport. Text output
and structured communication have different ownership, filtering, and
backpressure rules.

## Readiness handshake

The motivating server/client case can be solved with a minimal structured
channel before a general messaging feature:

```sigils
!%{ &!routing-server } ->serverTask
serverTask !message ->ready
&!client
serverTask !-
```

The server publishes one ordinary record:

```sigils
#(
  event: .ready,
  address: server.local.address,
  port: server.local.port
) !publish
```

Readiness has clearer semantics than delaying for an arbitrary duration and
avoids assuming that the listener is ready after one second.

A small first slice could expose:

- `task !next` for the next structured value;
- one task-local publication operation;
- a bounded/unbounded policy decision;
- close on task completion, failure, or cancellation.

## Avoiding hidden shared state

Messages must not become unrestricted shared mutable state. Ordinary values
should be copied on publication and opaque handles should retain their
explicit shared identity, matching existing task captures. A task must not
gain the ability to mutate a caller's ordinary record through a message.

Potential shared state should therefore be expressed as explicit channels or
handles, not as incidental task-memory access.

## Staged plan

1. Make the `13.02-parallel-tasks.yml` baseline executable and enforce it.
2. Add task progress/observer assertions for a listener waiting on completion
   while another task performs requests.
3. Decide output handling: inherited stdout, redirectable stdout, and stderr.
4. Specify one-way structured events from task to observer.
5. Add cancellation, completion, and failure behavior for pending readers.
6. Decide whether bidirectional request/reply is required or should be built
   from paired channels.
7. Only then consider general actor-like mutable services.

## Open questions

- Does one task run on one coordinator thread, a worker pool, or an async host?
- Which mutable runtime structures must be synchronized before parallel frames
  are safe?
- May a task publish after cancellation is requested?
- Are message queues unbounded, bounded, or selectable per task?
- Does a slow observer block the producer?
- Can multiple readers consume one stream, or do they independently observe all
  messages?
- Is `stdout` itself one channel or a separate stream abstraction?
- Are stdout snapshots incremental or cursor-based?
- Should task completion flush pending output/messages before settling?
- Is structured messaging first-class only on task handles, or also on timers
  and network listeners?
- Can a task expose a readiness value separately from its eventual completion
  result without making every task a stream?
