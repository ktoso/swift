# `_SwiftInternalCollections`: the containers of swift-collections that
# libraries of the toolchain use, such as `UniqueDeque` and `RigidDictionary`,
# built as one module. Runtimes/cmake/modules/SwiftInternalModules.cmake lists
# what it contains and which modules may import it.
#
# The module has its own name, so its symbols can't clash with a copy of
# swift-collections in the same process. Its clients import it with
# `internal import`, so it doesn't appear in their interfaces. Foundation does
# the same with `_FoundationCollections`.
#
# The sources are built in place from the swift-collections checkout, with the
# CMakeLists.txt files of its modules. When swift-collections is built as a
# single module, those only add their sources to the `COLLECTIONS_MODULE_NAME`
# target, so the source lists stay in swift-collections.
add_library(swift_SwiftInternalCollections)
set_target_properties(swift_SwiftInternalCollections PROPERTIES
  Swift_MODULE_NAME _SwiftInternalCollections
  Swift_LANGUAGE_VERSION 6)

set(COLLECTIONS_SINGLE_MODULE YES)
set(COLLECTIONS_MODULE_NAME swift_SwiftInternalCollections)
foreach(module ${SwiftInternalCollections_MODULES})
  add_subdirectory("${SwiftPlatformExecutors_SWIFT_COLLECTIONS_SOURCE_DIR}/Sources/${module}" "${module}")
endforeach()

# The sources are outside of this project, so the paths of their object files
# contain the full paths of the sources (`C_/.../swift-collections/Sources/...`).
# On Windows, CMake only shortens object paths longer than 250 characters, but
# object paths of 248 characters (`MAX_PATH - 12`) already fail to link, so
# shorten all of them below that.
set(CMAKE_OBJECT_PATH_MAX 240)

# The Swift settings of the Package.swift of swift-collections, with the
# `UnstableHashedContainers` trait enabled for `RigidDictionary` and
# `UniqueDictionary`.
swift_internal_modules_allowable_client_flags(_swift_internal_collections_client_flags
  RUNTIMES ${SwiftInternalCollections_ALLOWABLE_CLIENTS})
target_compile_options(swift_SwiftInternalCollections PRIVATE
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-package-name swift-collections>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-D COLLECTIONS_SINGLE_MODULE>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-D UnstableHashedContainers>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-enable-upcoming-feature MemberImportVisibility>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-enable-experimental-feature BuiltinModule>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-enable-experimental-feature Lifetimes>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-enable-experimental-feature InoutLifetimeDependence>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-enable-experimental-feature SuppressedAssociatedTypesWithDefaults>"
  ${_swift_internal_collections_client_flags})
# For the libraries that import the module from another project, such as
# `AsyncIO`.
target_include_directories(swift_SwiftInternalCollections INTERFACE
  "$<$<COMPILE_LANGUAGE:Swift>:$<BUILD_INTERFACE:${CMAKE_CURRENT_BINARY_DIR}>$<INSTALL_INTERFACE:$<INSTALL_PREFIX>/${SwiftCore_INSTALL_SWIFTMODULEDIR}>>")
target_link_libraries(swift_SwiftInternalCollections PRIVATE
  swiftCore
  $<$<PLATFORM_ID:Android>:swiftAndroid>
  $<$<PLATFORM_ID:Linux>:swiftGlibc>
  $<$<PLATFORM_ID:Windows>:swiftCRT>
  $<$<BOOL:${SwiftSwiftDirectRuntime_FOUND}>:swiftSwiftDirectRuntime>)

install(TARGETS swift_SwiftInternalCollections
  EXPORT SwiftPlatformExecutorsTargets
  COMPONENT ${PROJECT_NAME}_runtime
  ARCHIVE DESTINATION "${${PROJECT_NAME}_INSTALL_LIBDIR}"
  LIBRARY DESTINATION "${${PROJECT_NAME}_INSTALL_LIBDIR}"
  RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")

# swift-collections isn't built with library evolution, and its sources don't
# support it. The module doesn't need a stable ABI, because only libraries of
# the toolchain import it, with `internal import`, so build it without library
# evolution, like Foundation builds `_FoundationCollections`.
# This only changes the variable in this directory, so that
# `emit_swift_interface` emits just the binary module. The clients of the
# builds without library evolution load the module, so it's installed like the
# other modules.
set(${PROJECT_NAME}_ENABLE_LIBRARY_EVOLUTION NO)
emit_swift_interface(swift_SwiftInternalCollections)
install_swift_interface(swift_SwiftInternalCollections)

embed_manifest(swift_SwiftInternalCollections)
