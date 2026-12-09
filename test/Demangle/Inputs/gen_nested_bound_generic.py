#!/usr/bin/env python3
"""Emit a mangled name for a generic type nested DEPTH structs deep."""

import sys

DEPTH = int(sys.argv[1]) if len(sys.argv) > 1 else 1024

print("$s4main" + ("1AV" * DEPTH) + "y" + ("_" * (DEPTH - 1)) + "G")
