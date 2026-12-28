#!/usr/bin/env python3
import json
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def send_body(self, status, body, content_type="application/json"):
        encoded = body.encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(encoded)))
        self.end_headers()
        self.wfile.write(encoded)

    def do_GET(self):
        if self.path == "/profile":
            self.send_body(
                200,
                json.dumps({"name": "Ada", "role": "engineer", "active": True}),
            )
        elif self.path == "/slow":
            time.sleep(0.2)
            self.send_body(200, json.dumps({"ready": True}))
        else:
            self.send_body(404, json.dumps({"error": "not found"}))

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length).decode("utf-8")
        if self.path != "/echo":
            self.send_body(404, json.dumps({"error": "not found"}))
            return
        self.send_body(
            201,
            json.dumps(
                {
                    "method": "POST",
                    "body": body,
                    "contentType": self.headers.get("Content-Type", ""),
                    "requestId": self.headers.get("X-Request-ID", ""),
                }
            ),
        )

    def log_message(self, _format, *_args):
        return


ThreadingHTTPServer(("127.0.0.1", 8765), Handler).serve_forever()
