#===--- CMakeLists.txt - Internal swift-system libraries -------------------===#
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

# The modules of swift-system that libraries of the toolchain use, built from
# the swift-system checkout like `_SwiftInternalCollections`:
#
# - `_SwiftInternalSystem`, from the `SystemPackage` target.
# - `_SwiftInternalSystemSockets`, from the `SystemSockets` target, when the
#   checkout has it.
# - `_SwiftInternalSystemCShims`, the C module `CSystem`.
#
# Runtimes/cmake/modules/SwiftInternalModules.cmake lists which modules may
# import them. The sources keep importing `SystemPackage` and `CSystem`, and
# are compiled with `-module-alias` to the internal names, so that the
# toolchain doesn't ship modules that clash with the swift-system package; the
# clients do the same. The C functions of `CSystem` get internal symbol names
# too, see swift_internal_system_configure_c_module. swift-system isn't built
# with library evolution, so the modules are built without it (`IS_FRAGILE`).
set(_system_source_dir "${SWIFT_PATH_TO_SWIFT_SYSTEM_SOURCE}/Sources")
message(STATUS "Using swift-system for _SwiftInternalSystem (${SWIFT_PATH_TO_SWIFT_SYSTEM_SOURCE}).")

# The C module, in `lib/swift/_SwiftInternalSystemCShims` of the build
# directory and of the installation, like `_PlatformExecutorsCShims`. Clients
# of the builds without library evolution load it, and the compiler finds C
# modules in its resource directory.
set(_system_c_module_dir "${SWIFTLIB_DIR}/_SwiftInternalSystemCShims")
swift_internal_system_configure_c_module("${SWIFT_PATH_TO_SWIFT_SYSTEM_SOURCE}"
  "${_system_c_module_dir}" FILES _system_c_module_files)
swift_install_in_component(
  FILES ${_system_c_module_files}
  DESTINATION "lib/swift/_SwiftInternalSystemCShims"
  COMPONENT stdlib)
if(SWIFT_BUILD_STATIC_STDLIB)
  swift_internal_system_configure_c_module("${SWIFT_PATH_TO_SWIFT_SYSTEM_SOURCE}"
    "${SWIFTSTATICLIB_DIR}/_SwiftInternalSystemCShims" FILES _system_c_static_module_files)
  swift_install_in_component(
    FILES ${_system_c_static_module_files}
    DESTINATION "lib/swift_static/_SwiftInternalSystemCShims"
    COMPONENT stdlib)
endif()

# The `System X.Y.Z` availability macros of swift-system. They only matter on
# the Apple platforms, so define each version that the Package.swift of
# swift-system lists with the availability of the sources there. They are added
# to the availability definitions of this directory, so add_swift_target_library
# passes them like the `SwiftStdlib` macros.
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
  "${SWIFT_PATH_TO_SWIFT_SYSTEM_SOURCE}/Package.swift")
file(STRINGS "${SWIFT_PATH_TO_SWIFT_SYSTEM_SOURCE}/Package.swift"
  _system_availability REGEX "Available\\(\"[0-9.]+\"")
foreach(line ${_system_availability})
  string(REGEX MATCH "Available\\(\"([0-9.]+)\"" _ "${line}")
  list(APPEND SWIFT_STDLIB_AVAILABILITY_DEFINITIONS
    "System ${CMAKE_MATCH_1}:macOS 10.10, iOS 8.0, watchOS 2.0, tvOS 9.0, visionOS 1.0")
endforeach()

# The Swift settings of the Package.swift of swift-system.
swift_internal_modules_allowable_client_flags(_system_client_flags
  LEGACY ${SwiftInternalSystem_ALLOWABLE_CLIENTS})
set(_system_compile_flags
  -swift-version 6
  -package-name swift-system
  -D SYSTEM_PACKAGE
  -enable-experimental-feature Lifetimes
  -enable-upcoming-feature MemberImportVisibility
  -module-alias CSystem=_SwiftInternalSystemCShims
  -Xcc -fmodule-map-file=${_system_c_module_dir}/module.modulemap
  ${_system_client_flags})

file(GLOB_RECURSE _system_sources CONFIGURE_DEPENDS
  "${_system_source_dir}/System/*.swift")
add_swift_target_library(swift_SwiftInternalSystem ${SWIFT_STDLIB_LIBRARY_BUILD_TYPES} IS_STDLIB IS_FRAGILE
  ${_system_sources}
  "${_system_source_dir}/CSystem/shims.c"

  # `IORing` uses `Synchronization`.
  SWIFT_MODULE_DEPENDS Synchronization
  SWIFT_MODULE_DEPENDS_LINUX Glibc

  LINK_LIBRARIES swiftCore

  C_COMPILE_FLAGS
    -include "${_system_c_module_dir}/CSystemShared.h"
    -I${_system_source_dir}/CSystem/include
  SWIFT_COMPILE_FLAGS
    ${SWIFT_STANDARD_LIBRARY_SWIFT_FLAGS}
    ${_system_compile_flags}
    -Xfrontend -allowable-client -Xfrontend _SwiftInternalSystemSockets
  LINK_FLAGS "${SWIFT_RUNTIME_SWIFT_LINK_FLAGS}"

  TARGET_SDKS ${SWIFT_INTERNAL_SYSTEM_SDKS}
  INSTALL_IN_COMPONENT stdlib
)

# `SystemSockets` isn't in a swift-system release yet.
if(NOT SWIFT_INTERNAL_SYSTEM_SOCKETS_SOURCE_PROBLEM)
  file(GLOB_RECURSE _system_sockets_sources CONFIGURE_DEPENDS
    "${_system_source_dir}/SystemSockets/*.swift")
  add_swift_target_library(swift_SwiftInternalSystemSockets ${SWIFT_STDLIB_LIBRARY_BUILD_TYPES} IS_STDLIB IS_FRAGILE
    ${_system_sockets_sources}

    SWIFT_MODULE_DEPENDS _SwiftInternalSystem
    SWIFT_MODULE_DEPENDS_LINUX Glibc

    LINK_LIBRARIES swiftCore

    SWIFT_COMPILE_FLAGS
      ${SWIFT_STANDARD_LIBRARY_SWIFT_FLAGS}
      ${_system_compile_flags}
      -module-alias SystemPackage=_SwiftInternalSystem
    LINK_FLAGS "${SWIFT_RUNTIME_SWIFT_LINK_FLAGS}"

    TARGET_SDKS ${SWIFT_INTERNAL_SYSTEM_SDKS}
    INSTALL_IN_COMPONENT stdlib
  )
endif()
