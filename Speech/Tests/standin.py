#!/usr/bin/env python3
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
"""Plays the server the models come from, on 127.0.0.1 only.

standin.py file log: prints its port, then serves the bytes of the file.
The folder of the address decides how:
  /good/      with ranges
  /whole/     always from the beginning
  /breaks/    ends the connection after 100000 bytes of each answer
  /short/     says that the file ends after 1000 bytes
  /slow/      50000 bytes, then takes its time
  anything else is not found.
Every request is a line in the log: its path and the range it wants."""
import http.server
import re
import sys
import time

DATA = open(sys.argv[1], "rb").read()


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *arguments):
        pass

    def do_GET(self):
        kind = self.path.split("/")[1]
        wanted = self.headers.get("Range", "")
        with open(sys.argv[2], "a") as log:
            log.write(f"{self.path} {wanted}\n")
        if kind not in ("good", "whole", "breaks", "short", "slow"):
            self.send_error(404)
            return
        data = DATA[:1000] if kind == "short" else DATA
        start = 0
        match = re.match(r"bytes=(\d+)-", wanted)
        if match and kind != "whole":
            start = int(match.group(1))
            self.send_response(206)
            self.send_header("Content-Range",
                             f"bytes {start}-{len(data) - 1}/{len(data)}")
        else:
            self.send_response(200)
        self.send_header("Content-Length", str(len(data) - start))
        self.end_headers()
        rest = data[start:]
        if kind == "breaks":
            rest = rest[:100000]
        if kind == "slow":
            self.wfile.write(rest[:50000])
            self.wfile.flush()
            time.sleep(20)
            rest = b""
        self.wfile.write(rest)
        self.close_connection = True


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
server.daemon_threads = True
print(server.server_address[1], flush=True)
server.serve_forever()
