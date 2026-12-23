#!/usr/bin/env python3
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Checks what videoedit-mcp answers against the official schema of the Model
# Context Protocol (schema/2026-07-28/schema.json in its repository). Not part
# of run-all.sh: it needs that file and the Python module jsonschema.
#
#   mcp-schema.py schema.json videoedit-mcp
#
# VideoEdit should run with a film open, or only refusals are checked.

import json
import subprocess
import sys

import jsonschema

VERSION = "2026-07-28"
META = {"io.modelcontextprotocol/protocolVersion": VERSION,
        "io.modelcontextprotocol/clientCapabilities": {},
        "io.modelcontextprotocol/clientInfo": {"name": "schema", "version": "1"}}

with open(sys.argv[1], encoding="utf-8") as f:
    SCHEMA = json.load(f)


def problem(name, value):
    validator = jsonschema.Draft202012Validator({"$ref": "#/$defs/" + name, "$defs": SCHEMA["$defs"]})
    error = jsonschema.exceptions.best_match(validator.iter_errors(value))
    return None if error is None else "%s at %s" % (error.message[:200], list(error.absolute_path))


def request(number, method, meta=META, **params):
    if meta is not None:
        params["_meta"] = meta
    return {"jsonrpc": "2.0", "id": number, "method": method, "params": params}


CASES = [
    (request(1, "server/discover"), "DiscoverResultResponse", None),
    (request("two", "tools/list"), "ListToolsResultResponse", None),
    (request(3, "tools/call", name="describe_film", arguments={}), "CallToolResultResponse", None),
    (request(4, "tools/call", name="describe_film", arguments={"x": 1}), "CallToolResultResponse", None),
    (request(5, "tools/call", name="nonsense"), "JSONRPCErrorResponse", -32602),
    (request(6, "tools/list", meta=dict(META, **{"io.modelcontextprotocol/protocolVersion": "1900-01-01"})),
     "UnsupportedProtocolVersionError", -32022),
    (request(7, "nonsense/list"), "JSONRPCErrorResponse", -32601),
    (request(8, "server/discover", meta=None), "JSONRPCErrorResponse", -32602),
    ("no json", "JSONRPCErrorResponse", -32700),
    ({"jsonrpc": "2.0", "id": None, "method": "tools/list"}, "JSONRPCErrorResponse", -32600),
]


def main():
    lines = "".join((case[0] if isinstance(case[0], str) else json.dumps(case[0])) + "\n" for case in CASES)
    output = subprocess.run(sys.argv[2:], input=lines.encode("utf-8"), stdout=subprocess.PIPE, timeout=60).stdout
    answers = [json.loads(line) for line in output.decode("utf-8").splitlines()]
    failed = len(answers) != len(CASES)
    for (sent, name, code), answer in zip(CASES, answers):
        wrong = problem(name, answer) or problem("JSONRPCMessage", answer)
        if wrong is None and code is not None and answer["error"]["code"] != code:
            wrong = "code %s" % answer["error"]["code"]
        if wrong is None and isinstance(sent, dict) and sent["id"] is not None and answer.get("id") != sent["id"]:
            wrong = "id %s" % answer.get("id")
        for tool in answer.get("result", {}).get("tools", []):
            try:
                jsonschema.Draft202012Validator.check_schema(tool["inputSchema"])
            except jsonschema.SchemaError as e:
                wrong = "%s: %s" % (tool["name"], e.message)
        failed = failed or wrong is not None
        print("%s %s %s" % ("FAIL" if wrong else "ok  ", name, wrong or ""))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
