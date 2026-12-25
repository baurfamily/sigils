# 12. Tasks and timers

## Tasks represent one eventual result

An ordinary Sigils function can start work without declaring an asynchronous
type. `!task` returns a reference-like task handle immediately:

```sigils
5 !task%{<1
  2 *
}>1 ->work
```

Copying or binding the handle does not duplicate the operation:

```sigils
work ->alias
```

`work` and `alias` identify the same task.

Wait when the result is needed:

```sigils
work !await ->result
```

`!await` may suspend the current execution frame, but it does not block the
host event loop. A completed task returns its stored result immediately on later
awaits. Failure and cancellation are preserved in the task, so aliases observe
the same outcome.

A callback is useful for event-style completion:

```sigils
work !then%{<1
  ->result
  "result={{result}}" !print
}>0
```

Task bodies use isolated stacks and immutable captures. They can read outer
bindings, but cannot store through an outer ordinary scope. Pass a value
explicitly or communicate through the eventual task result.

## One-shot delay

The native `time` library creates a task that completes after a duration:

```sigils
&:time

!time:delay#(milliseconds: 250) ->later
"work can continue" !print
later !await
```

`delay` completes with `.null`. It supports task handles, aliases, cancellation,
and callbacks:

```sigils
!time:delay#(milliseconds: 250)%{<1
  "elapsed" !print
}>0 ->later
```

The attached callback is convenience syntax for `later !then%...`.

## Recurring interval

An interval is an event source rather than a task:

```sigils
!time:interval#(milliseconds: 100) ->ticks
```

Request one future tick:

```sigils
ticks !next ->nextTick
nextTick !await ->tick
```

Or attach a handler:

```sigils
ticks !each%{<1
  ->tick
  "tick {{tick}}" !print
}>0
```

The callback can be attached directly to construction as convenience syntax:

```sigils
!time:interval#(milliseconds: 100)%{<1
  ->tick
  "tick {{tick}}" !print
}>0 ->ticks
```

Stop the interval explicitly:

```sigils
ticks !stop
```

`!completion` returns a one-shot task for normal stop or terminal callback
failure:

```sigils
ticks !completion ->finished
ticks !stop
finished !await ->reason
```

Ticks do not overlap. If a callback is still being executed, scheduled ticks
are coalesced rather than accumulating a backlog.

## Inspecting active work

The terminal REPL provides:

```text
/bindings
/tasks
```

`/bindings` lists current root bindings. `/tasks` lists tasks and timers with
their IDs, types, states, and aliases. Studio's Data inspector has a Tasks
section and a Cancel action for pending tasks and running intervals.

Live task, timer, and I/O handles are transient. REPL autosave preserves the
serializable subset of state and omits values whose captured graph depends on
one of those handles.

See the runnable examples in [Samples/Tasks](../../Samples/Tasks/README.md).

