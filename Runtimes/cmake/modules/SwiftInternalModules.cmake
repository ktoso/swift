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

# What a swift-system checkout needs to have for `_SwiftInternalSystem`.
set(SwiftInternalSystem_REQUIRED_PATHS
  Sources/System
  Sources/CSystem/shims.c
  Sources/CSystem/include/CSystemShared.h
  Sources/CSystem/include/module.modulemap)

# What a swift-system checkout needs to have for `_SwiftInternalSystemSockets`,
# which isn't in a swift-system release yet: `SystemSockets`
# (https://github.com/apple/swift-system/pull/403), with the `sendMessage` and
# `receiveMessage` requests of a1abc501b that the io_uring backend of `AsyncIO`
# uses.
set(SwiftInternalSystem_SOCKETS_REQUIRED_PATHS
  Sources/SystemSockets/Sockets/IORing+Sockets.swift)
set(SwiftInternalSystem_SOCKETS_REQUIRED_CONTENTS
  Sources/SystemSockets/Sockets/IORing+Sockets.swift "receiveMessage")

# The modules that may import `_SwiftInternalSystem` and
# `_SwiftInternalSystemSockets`.
set(SwiftInternalSystem_ALLOWABLE_CLIENTS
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

# swift_internal_system_configure_c_module(<checkout> <output-dir>
#   FILES <out-var>)
#
# Lays down the C module `CSystem` of the swift-system checkout as
# `_SwiftInternalSystemCShims` in <output-dir>: the headers of
# `Sources/CSystem/include`, and its module map with the module renamed. Sets
# <out-var> to the files to install.
#
# A module name doesn't apply to C symbols, so the C functions of the module
# get internal symbol names too, so that no library or archive of the toolchain
# defines a `csystem_` symbol that clashes with a copy of swift-system in the
# same program: the `CSystemShared.h` in <output-dir> declares each of them with
# the asm label `_swift_internal_system_<name>`. Swift calls the functions by
# their asm labels, and `Sources/CSystem/shims.c` has to be compiled with
# `-include <output-dir>/CSystemShared.h`, so that its definitions get them too.
# Configuring fails when a C source of the module defines a `csystem_` function
# that `CSystemShared.h` doesn't declare with `extern` on one line.
function(swift_internal_system_configure_c_module checkout output_dir)
  cmake_parse_arguments(ARG "" "FILES" "" ${ARGN})
  set(source_dir "${checkout}/Sources/CSystem")
  set(include_dir "${source_dir}/include")
  # The files are first written here, and then copied when they changed, so
  # that the C and Swift sources aren't rebuilt each time CMake runs.
  set(scratch_dir "${CMAKE_CURRENT_BINARY_DIR}/_SwiftInternalSystemCShims.in")

  file(GLOB headers CONFIGURE_DEPENDS "${include_dir}/*.h")
  set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
    "${include_dir}/module.modulemap")
  set(files)
  foreach(header ${headers})
    get_filename_component(name "${header}" NAME)
    if(NOT name STREQUAL "CSystemShared.h")
      configure_file("${header}" "${output_dir}/${name}" COPYONLY)
    endif()
    list(APPEND files "${output_dir}/${name}")
  endforeach()

  file(READ "${include_dir}/CSystemShared.h" shared)
  string(REGEX REPLACE
    "(extern[^;(]*[ \t*](csystem_[A-Za-z0-9_]+)[ \t]*\\([^;]*\\))[ \t]*;"
    "\\1 _SWIFT_INTERNAL_SYSTEM_RENAME(\\2);" shared "${shared}")
  file(WRITE "${scratch_dir}/CSystemShared.h"
    "/* Generated by SwiftInternalModules.cmake from the CSystemShared.h of swift-system. */\n"
    "#define _SWIFT_INTERNAL_SYSTEM_STR2(x) #x\n"
    "#define _SWIFT_INTERNAL_SYSTEM_STR(x) _SWIFT_INTERNAL_SYSTEM_STR2(x)\n"
    "#define _SWIFT_INTERNAL_SYSTEM_RENAME(name) __asm__(_SWIFT_INTERNAL_SYSTEM_STR(__USER_LABEL_PREFIX__) \"_swift_internal_system_\" #name)\n"
    "${shared}")
  configure_file("${scratch_dir}/CSystemShared.h" "${output_dir}/CSystemShared.h" COPYONLY)

  string(REGEX MATCHALL "_SWIFT_INTERNAL_SYSTEM_RENAME\\(csystem_[A-Za-z0-9_]+\\)"
    renamed "${shared}")
  string(REGEX REPLACE "_SWIFT_INTERNAL_SYSTEM_RENAME\\((csystem_[A-Za-z0-9_]+)\\)" "\\1"
    renamed "${renamed}")
  file(GLOB c_sources CONFIGURE_DEPENDS "${source_dir}/*.c")
  foreach(c_source ${c_sources})
    file(READ "${c_source}" contents)
    string(REGEX MATCHALL "[ \t*]csystem_[A-Za-z0-9_]+[ \t]*\\([^;{]*\\)[ \t\r\n]*{"
      definitions "${contents}")
    foreach(definition ${definitions})
      string(REGEX REPLACE "^[ \t*](csystem_[A-Za-z0-9_]+).*" "\\1" name "${definition}")
      if(NOT name IN_LIST renamed)
        message(FATAL_ERROR "${c_source} defines the C function ${name}, which "
          "${include_dir}/CSystemShared.h doesn't declare with `extern` on one "
          "line, so _SwiftInternalSystemCShims can't give it an internal symbol "
          "name. Update swift_internal_system_configure_c_module in "
          "${CMAKE_CURRENT_FUNCTION_LIST_FILE}.")
      endif()
    endforeach()
  endforeach()

  file(READ "${include_dir}/module.modulemap" module_map)
  string(REGEX REPLACE "module[ \t]+CSystem[ \t]*{" "module _SwiftInternalSystemCShims {"
    module_map "${module_map}")
  if(NOT module_map MATCHES "module _SwiftInternalSystemCShims {")
    message(FATAL_ERROR "${include_dir}/module.modulemap doesn't declare the module CSystem")
  endif()
  file(WRITE "${scratch_dir}/module.modulemap" "${module_map}")
  configure_file("${scratch_dir}/module.modulemap" "${output_dir}/module.modulemap" COPYONLY)
  list(APPEND files "${output_dir}/module.modulemap")

  set(${ARG_FILES} "${files}" PARENT_SCOPE)
endfunction()
