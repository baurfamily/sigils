# HTTP client

This sample uses a deterministic local server so it never depends on an
external website.

Start the fixture:

```sh
python3 Samples/HTTP/server.py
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
  body: {"name": "Ada", "role": "engineer", "active": true}
  finalURL: http://127.0.0.1:8765/profile
)
#(
  status: 201
  headers: #(...)
  body: {"method": "POST", "body": "Hello from Sigils", "contentType": "text/plain", "requestId": "sigils-demo"}
  finalURL: http://127.0.0.1:8765/echo
)
Second send status=201
Cancelled slow request
HTTP sample complete
```

The JSON key order emitted by Python is stable for this fixture.
