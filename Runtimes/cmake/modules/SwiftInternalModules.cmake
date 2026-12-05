#===--- SwiftInternalModules.cmake - Shared internal modules ---------------===#
#
# This source file is part of the Swift.org open source project
#
# Copyright (c) 2026 Apple Inc. and the Swift project authors
# Licensed under Apache License v2.0 with Runtime Library Exception
#
# See https://swift.org/LICENSE.txt for license information
# See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
#
#===------------------------------------------------------------------------===#

# The toolchain builds parts of swift-collections and swift-system as modules
# that only libraries of the toolchain may import:
#
# - `_SwiftInternalCollections`: modules of swift-collections, built as one
#   module (`COLLECTIONS_SINGLE_MODULE`).
# - `_SwiftInternalSystem` and `_SwiftInternalSystemSockets`: the
#   `SystemPackage` and `SystemSockets` targets of swift-system, with its C
#   module `CSystem` as `_SwiftInternalSystemCShims`.
#
# They have their own names, so that they can't clash with a copy of the
# packages in the same program, and they are built without library evolution,
# like Foundation's `_FoundationCollections`. Their clients import them with
# `internal import`, so they don't appear in the interfaces of the clients.
#
# stdlib/public and Runtimes/Supplemental both include this file, so that what
# the modules contain and which modules may import them are defined once.

include_guard(GLOBAL)

# The modules of swift-collections in `_SwiftInternalCollections`, in
# dependency order. Add one when a client needs it.
set(SwiftInternalCollections_MODULES
  InternalCollectionsUtilities
  SpanPreview
  BasicContainers
  DequeModule)

# What a swift-collections checkout needs to have for
# `_SwiftInternalCollections`. `RigidDictionary` and `UniqueDictionary` are
# behind the `UnstableHashedContainers` trait.
set(SwiftInternalCollections_REQUIRED_PATHS
  Sources/InternalCollectionsUtilities
  Sources/SpanPreview
  Sources/BasicContainers/RigidDictionary/RigidDictionary.swift
  Sources/BasicContainers/UniqueDictionary/UniqueDictionary.swift
  Sources/DequeModule/UniqueDeque/UniqueDeque.swift)

# The modules that may import `_SwiftInternalCollections`
# (`-allowable-client`). A library of the toolchain adds its module name here
# to use the module.
set(SwiftInternalCollections_ALLOWABLE_CLIENTS
  PlatformExecutors
  AsyncIO)

# swift_internal_modules_check_checkout(<checkout> <out-var>
#   [PATHS <path>...] [CONTENTS <path> <regex> [<path> <regex>...]])
#
# Sets <out-var> to an empty string when the checkout has every path, and each
# <path> of CONTENTS has a line that matches its <regex>. Otherwise, sets it to
# a message that describes the first thing that is missing.
function(swift_internal_modules_check_checkout checkout out_var)
  cmake_parse_arguments(ARG "" "" "PATHS;CONTENTS" ${ARGN})
  set(problem "")
  if(NOT IS_DIRECTORY "${checkout}")
    set(problem "${checkout} does not exist")
  else()
    foreach(path ${ARG_PATHS})
      if(NOT EXISTS "${checkout}/${path}")
        set(problem "${checkout} has no ${path}")
        break()
      endif()
    endforeach()
    while(NOT problem AND ARG_CONTENTS)
      list(POP_FRONT ARG_CONTENTS path regex)
      set(lines)
      if(EXISTS "${checkout}/${path}")
        file(STRINGS "${checkout}/${path}" lines REGEX "${regex}")
      endif()
      if(NOT lines)
        set(problem "${checkout}/${path} has no `${regex}`")
      endif()
    endwhile()
  endif()
  set(${out_var} "${problem}" PARENT_SCOPE)
endfunction()

# swift_internal_modules_allowable_client_flags(<out-var> LEGACY|RUNTIMES
#   <module>...)
#
# Sets <out-var> to the `-allowable-client` flags for the modules, in the form
# of the SWIFT_COMPILE_FLAGS of add_swift_target_library (LEGACY) or of
# target_compile_options (RUNTIMES).
function(swift_internal_modules_allowable_client_flags out_var style)
  set(flags)
  foreach(module ${ARGN})
    if(style STREQUAL "LEGACY")
      list(APPEND flags -Xfrontend -allowable-client -Xfrontend ${module})
    else()
      list(APPEND flags
        "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-Xfrontend -allowable-client -Xfrontend ${module}>")
    endif()
  endforeach()
  set(${out_var} "${flags}" PARENT_SCOPE)
endfunction()
