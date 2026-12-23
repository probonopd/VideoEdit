#!/usr/bin/env python3
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# What videoedit-mcp makes of an answer of VideoEdit, for t_Agent_Controller.

import importlib.machinery
import importlib.util
import json
import os
import sys

sys.dont_write_bytecode = True
path = os.path.join(os.path.dirname(os.path.realpath(__file__)), "../../Agent/videoedit-mcp")
loader = importlib.machinery.SourceFileLoader("videoedit_mcp", path)
bridge = importlib.util.module_from_spec(importlib.util.spec_from_loader("videoedit_mcp", loader))
loader.exec_module(bridge)
print(json.dumps(bridge.Server().tool_result(json.load(sys.stdin))["content"]))
