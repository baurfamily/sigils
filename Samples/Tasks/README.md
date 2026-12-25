# Task handles

These samples exercise task handles without requiring networking:

```sh
bin/sigils Samples/Tasks/deferred-file-report.sigils
bin/sigils Samples/Tasks/callbacks-and-cancellation.sigils
bin/sigils Samples/Tasks/isolated-failures.sigils
bin/sigils Samples/Tasks/timed-heartbeat.sigils
```

Tasks are currently scheduled when awaited or when execution reaches its end.
The examples therefore demonstrate deferred execution and isolated task state,
not parallel speedup. Native networking and other asynchronous I/O can later
complete pending task handles through the same language-level model.

- `deferred-file-report.sigils` starts independent file-processing tasks and
  awaits each result when the report needs it.
- `callbacks-and-cancellation.sigils` attaches multiple callbacks to a shared
  task and demonstrates idempotent cleanup.
- `isolated-failures.sigils` combines task-local failures with ordinary Sigils
  recovery and verifies that repeated awaits observe the same preserved error.
- `timed-heartbeat.sigils` combines a recurring interval callback with a
  one-shot delay and orderly completion.
