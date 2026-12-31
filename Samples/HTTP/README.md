# HTTP client

This sample uses a deterministic Sigils local server so it never depends on an
external website or another runtime.

Start the fixture:

```sh
bin/sigils Samples/HTTP/server.sigils
```

Then run the client in another terminal:

```sh
bin/sigils Samples/HTTP/client.sigils
```

The program demonstrates:

- resource-scheme inference with `http://... !get`;
- transparent task resolution through response fields;
- reusable immutable request objects;
- POST headers and a text body;
- `!send` producing a fresh response task on every send;
- completion callbacks with `%`;
- cancellation with `!-` and ordinary `$` recovery;
- repeated response-field access without manually materializing the task.

Expected output resembles:

```text
#(
  status: 200
  headers: #(...)
  body: {"active":true,"name":"Ada","role":"engineer"}
  finalURL: http://127.0.0.1:8765/profile
)
#(
  status: 201
  headers: #(...)
  body: {"body":"Hello from Sigils","contentType":"text\/plain","method":"POST","requestId":"sigils-demo"}
  finalURL: http://127.0.0.1:8765/echo
)
Second send status=201
Cancelled slow request
HTTP sample complete
```

The JSON keys are emitted deterministically by `json:stringify`.

## Request reflector server

Run the self-hosted Sigils server:

```sh
bin/sigils Samples/HTTP/reflector.sigils
```

Then make requests from another terminal:

```sh
curl 'http://127.0.0.1:8080/search?q=sigils'

curl -X POST \
  -H 'Content-Type: text/plain' \
  -H 'X-Example: reflected' \
  --data 'hello from the client' \
  'http://127.0.0.1:8080/echo'

curl -H 'Accept: text/html' \
  'http://127.0.0.1:8080/'
```

By default the response is JSON. An `Accept` header containing `text/html`
selects an HTML page containing the same reflected JSON inside a `<pre>`.
The response reports the method, raw target, path, query, HTTP version, remote
endpoint, headers, displayed body bytes, and decoded text. Invalid UTF-8 body
data remains visible through the byte display while the `text` field is `null`.

This sample uses the manually handled `http:server:listen` layer directly. It
does not add routing or a framework.

## Gated request router

Run the overloaded struct-method routing example:

```sh
bin/sigils Samples/HTTP/routing-server.sigils
```

Then try:

```sh
curl http://127.0.0.1:8765/profile
curl http://127.0.0.1:8765/name/Ada
curl http://127.0.0.1:8765/missing
```

The sample demonstrates `#/ ... /` dispatch gates on request fields, boolean
shape conformance, regex named captures, receiver-private helper overloads,
and an ungated 404 fallback.
