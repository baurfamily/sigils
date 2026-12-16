# Error Handling

A room-reservation sample focused on structured failure recovery:

- declared custom errors carry typed context;
- a helper function unwinds while errors bubble through `schedule`;
- exact lexical handlers convert failures into ordinary reservation records;
- an attached handler overrides the registered handler for one call;
- a native parse failure uses a literal recovery.

Run it from the repository root:

```sh
bin/sigils Samples/ErrorHandling/invoke.sigils
```

Expected output:

```text
#(room: "Oak", requested: 3, status: "confirmed")
Unknown room: Pine
#(room: "Pine", requested: 0, status: "rejected")
Capacity exceeded for Oak: requested 10, available 8
#(room: "Oak", requested: 10, status: "waitlisted")
#(room: "Oak", requested: 12, status: "manual-review")
Recovered request count: 0
```

Run its integration spec with:

```sh
bin/sigils spec Samples/ErrorHandling
```
