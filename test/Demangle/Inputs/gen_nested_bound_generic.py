#!/usr/bin/env python3
"""Emit a mangled name whose bound generic nesting is DEPTH levels deep.

`1AV` names a struct `A`, so repeating it builds a chain of structs nested in
one another. `y` opens the generic argument list of the innermost one and each
`_` separator starts the argument list of the next enclosing struct, so `G`
binds DEPTH argument lists at once. Rebuilding that chain recurses once per
level in Demangler::demangleBoundGenericArgs.
"""

import sys

DEPTH = int(sys.argv[1]) if len(sys.argv) > 1 else 1024

print("$s4main" + ("1AV" * DEPTH) + "y" + ("_" * (DEPTH - 1)) + "G")
