; This is not really a Swift source file: -*- Text -*-

; Ensure that a mangled name nested deeper than the demangler's depth limit is
; rejected gracefully: the name is passed through unchanged, with no crash,
; hang, or fatal error. Rebuilding a bound generic type's context chain recurses
; once per nesting level, so an unbounded chain would exhaust the stack.

; We need python to build the input.
UNSUPPORTED: OS=windows-msvc

RUN: %empty-directory(%t)

; Nesting 2048 levels deep is past the demangler's 1024 level limit.
RUN: %{python} %S/Inputs/gen_nested_bound_generic.py 2048 > %t/over.txt
RUN: swift-demangle < %t/over.txt 2>&1 | %FileCheck %s --check-prefix=OVER
OVER: $s4main1AV1AV
OVER-SAME: G

; Nesting the demangler does handle still demangles.
RUN: %{python} %S/Inputs/gen_nested_bound_generic.py 100 > %t/under.txt
RUN: swift-demangle < %t/under.txt 2>&1 | %FileCheck %s --check-prefix=UNDER
UNDER: main.A.A
