#===--- CMakeLists.txt - Default executors of the platform -----------------===#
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

# The thin routing module that picks the default executors of the platform via
# `DefaultPlatformExecutorsFactory`. SILGen installs it at the `async` entry
# point of a program that loads this module, unless the program declares its
# own `DefaultExecutorFactory`. With the experimental frontend flag
# `-enable-implicit-default-executors-module-import`, every source file imports
# this module implicitly.
set(swift_default_executors_compile_flags
  -swift-version 6
  -package-name _SwiftPlatformExecutors
  -enable-upcoming-feature ExistentialAny
  -enable-upcoming-feature MemberImportVisibility
  -enable-upcoming-feature InternalImportsByDefault
  -enable-upcoming-feature NonisolatedNonsendingByDefault
  -strict-memory-safety
  -Xfrontend -import-module -Xfrontend _Concurrency)

add_swift_target_library(swift_SwiftConcurrencyDefaultExecutors ${SWIFT_STDLIB_LIBRARY_BUILD_TYPES} IS_STDLIB
  DefaultExecutors.swift

  SWIFT_MODULE_DEPENDS _SwiftPlatformExecutors _Concurrency

  LINK_LIBRARIES swiftCore swift_SwiftPlatformExecutors

  SWIFT_COMPILE_FLAGS
    ${SWIFT_STANDARD_LIBRARY_SWIFT_FLAGS}
    ${swift_default_executors_compile_flags}
  LINK_FLAGS "${SWIFT_RUNTIME_SWIFT_LINK_FLAGS}"

  TARGET_SDKS ANDROID LINUX LINUX_STATIC FREEBSD WINDOWS
  INSTALL_IN_COMPONENT stdlib
)
