cmake_minimum_required(VERSION 3.29)
# TODO before requiring CMake 4.1 or later
# and/or enforcing CMP0195, please check/update
# the implementation  of `emit_swift_interface`
# in `EmitSwiftInterface.cmake`
# to ensure it keeps laying down nested swiftmodule folders

list(APPEND CMAKE_MODULE_PATH
  "${CMAKE_SOURCE_DIR}/../cmake/modules"
  "${CMAKE_SOURCE_DIR}/../../cmake/modules")

include(LanguageVersions)
include(SwiftProjectVersion)
project(SwiftInternalCollections
  LANGUAGES Swift C
  VERSION ${SWIFT_RUNTIME_VERSION})

if(NOT PROJECT_IS_TOP_LEVEL)
  message(SEND_ERROR "Swift InternalCollections must build as a standalone project")
endif()

# Its clients are only for the platforms other than the Apple platforms.
if(APPLE)
  message(FATAL_ERROR "_SwiftInternalCollections is only for the platforms other than the Apple platforms")
endif()

set(CMAKE_POSITION_INDEPENDENT_CODE YES)

set(${PROJECT_NAME}_SWIFTC_SOURCE_DIR
  "${PROJECT_SOURCE_DIR}/../../../"
  CACHE FILEPATH "Path to the root source directory of the Swift compiler")

# What the module contains and which modules may import it.
include(SwiftInternalModules)

# The module is built in place from the swift-collections checkout, like
# swift-foundation builds `_FoundationCollections`.
set(${PROJECT_NAME}_SWIFT_COLLECTIONS_SOURCE_DIR
  "${${PROJECT_NAME}_SWIFTC_SOURCE_DIR}/../swift-collections"
  CACHE PATH "Path to the swift-collections checkout")
swift_internal_modules_check_checkout("${${PROJECT_NAME}_SWIFT_COLLECTIONS_SOURCE_DIR}"
  _swift_collections_problem PATHS ${SwiftInternalCollections_REQUIRED_PATHS})
if(_swift_collections_problem)
  message(FATAL_ERROR "_SwiftInternalCollections needs a swift-collections checkout, but ${_swift_collections_problem}")
endif()

# Hook point for vendor-specific extensions to the build system
# Allowed extension points:
#   - DefaultSettings.cmake
#   - Settings.cmake
set(${PROJECT_NAME}_VENDOR_MODULE_DIR "${CMAKE_SOURCE_DIR}/../cmake/modules/vendor"
  CACHE FILEPATH "Location for private build system extension")

find_package(SwiftCore REQUIRED)
find_package(SwiftOverlay REQUIRED)

include(GNUInstallDirs)

include(AvailabilityMacros)
include(EmitSwiftInterface)
include(InstallSwiftInterface)
include(PlatformInfo)
include(ResourceEmbedding)
include(FramePointers)

option(${PROJECT_NAME}_INSTALL_NESTED_SUBDIR "Install libraries under a platform and architecture subdirectory" ON)
set(${PROJECT_NAME}_INSTALL_LIBDIR "${CMAKE_INSTALL_LIBDIR}/swift$<$<NOT:$<BOOL:${BUILD_SHARED_LIBS}>>:_static>$<$<BOOL:${${PROJECT_NAME}_INSTALL_NESTED_SUBDIR}>:/${${PROJECT_NAME}_PLATFORM_SUBDIR}/${${PROJECT_NAME}_ARCH_SUBDIR}>" CACHE STRING "")
set(${PROJECT_NAME}_INSTALL_SWIFTMODULEDIR "${CMAKE_INSTALL_LIBDIR}/swift$<$<NOT:$<BOOL:${BUILD_SHARED_LIBS}>>:_static>$<$<BOOL:${${PROJECT_NAME}_INSTALL_NESTED_SUBDIR}>:/${${PROJECT_NAME}_PLATFORM_SUBDIR}>" CACHE STRING "")

include("${${PROJECT_NAME}_VENDOR_MODULE_DIR}/Settings.cmake" OPTIONAL)

option(${PROJECT_NAME}_ENABLE_PRESPECIALIZATION "Enable generic metadata prespecialization"
  ${SwiftCore_ENABLE_PRESPECIALIZATION})

# swift-collections isn't built with library evolution, and its sources don't
# support it. The module doesn't need a stable ABI, because only libraries of
# the toolchain import it, with `internal import`, so it's built without
# library evolution, like Foundation builds `_FoundationCollections`.
# `emit_swift_interface` reads this, and emits just the binary module. The
# clients of the builds without library evolution load the module, so it's
# installed like the other modules.
set(${PROJECT_NAME}_ENABLE_LIBRARY_EVOLUTION NO)

add_compile_options(
  $<$<COMPILE_LANGUAGE:Swift>:-explicit-module-build>
  $<$<COMPILE_LANGUAGE:Swift>:-nostdlibimport>
  $<$<COMPILE_LANGUAGE:Swift>:-strict-memory-safety>
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-Xfrontend -enforce-exclusivity=unchecked>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-Xfrontend -target-min-inlining-version -Xfrontend min>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-Xfrontend -disable-implicit-concurrency-module-import>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-Xfrontend -disable-implicit-string-processing-module-import>"
  "$<$<COMPILE_LANGUAGE:Swift>:-warn-implicit-overrides>"
  "$<$<AND:$<BOOL:${${PROJECT_NAME}_ENABLE_PRESPECIALIZATION}>,$<COMPILE_LANGUAGE:Swift>>:SHELL:-Xfrontend -prespecialize-generic-metadata>")

find_package(SwiftSwiftDirectRuntime)

# LNK4049: symbol 'symbol' defined in 'filename.obj' is imported
# LNK4286: symbol 'symbol' defined in 'filename_1.obj' is imported by 'filename_2.obj'
# LNK4217: symbol 'symbol' defined in 'filename_1.obj' is imported by 'filename_2.obj' in function 'function'
#
# We cannot selectively filter the linker warnings as we do not use the MSVC
# frontend and `clang-cl` (and `clang`) currently do not support `/WX:nnnn`. As
# a compromise, treat all linker warnings as errors.
add_link_options($<$<PLATFORM_ID:Windows>:LINKER:/WX>)
# Ensure all symbols are fully resolved on Linux
add_link_options($<$<PLATFORM_ID:Android,Linux>:LINKER:-z,defs>)

# The sources are outside of this project, so the paths of their object files
# contain the full paths of the sources (`C_/.../swift-collections/Sources/...`).
# On Windows, CMake only shortens object paths longer than 250 characters, but
# object paths of 248 characters (`MAX_PATH - 12`) already fail to link, so
# shorten all of them below that.
set(CMAKE_OBJECT_PATH_MAX 240)

add_library(swift_SwiftInternalCollections)
set_target_properties(swift_SwiftInternalCollections PROPERTIES
  Swift_MODULE_NAME _SwiftInternalCollections
  Swift_LANGUAGE_VERSION 6)

# When swift-collections is built as a single module, the CMakeLists.txt files
# of its modules only add their sources to the `COLLECTIONS_MODULE_NAME` target,
# so the source lists stay in swift-collections.
set(COLLECTIONS_SINGLE_MODULE YES)
set(COLLECTIONS_MODULE_NAME swift_SwiftInternalCollections)
foreach(module ${SwiftInternalCollections_MODULES})
  add_subdirectory("${${PROJECT_NAME}_SWIFT_COLLECTIONS_SOURCE_DIR}/Sources/${module}" "${module}")
endforeach()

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
# For the clients, which import the module from other projects.
target_include_directories(swift_SwiftInternalCollections INTERFACE
  "$<$<COMPILE_LANGUAGE:Swift>:$<BUILD_INTERFACE:${CMAKE_CURRENT_BINARY_DIR}>$<INSTALL_INTERFACE:$<INSTALL_PREFIX>/${SwiftCore_INSTALL_SWIFTMODULEDIR}>>")
target_link_libraries(swift_SwiftInternalCollections PRIVATE
  swiftCore
  $<$<PLATFORM_ID:Android>:swiftAndroid>
  $<$<PLATFORM_ID:Linux>:swiftGlibc>
  $<$<PLATFORM_ID:Windows>:swiftCRT>
  $<$<BOOL:${SwiftSwiftDirectRuntime_FOUND}>:swiftSwiftDirectRuntime>)

install(TARGETS swift_SwiftInternalCollections
  EXPORT SwiftInternalCollectionsTargets
  COMPONENT ${PROJECT_NAME}_runtime
  ARCHIVE DESTINATION "${${PROJECT_NAME}_INSTALL_LIBDIR}"
  LIBRARY DESTINATION "${${PROJECT_NAME}_INSTALL_LIBDIR}"
  RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")
emit_swift_interface(swift_SwiftInternalCollections)
install_swift_interface(swift_SwiftInternalCollections)

# Inter-project install info, for the clients.
export(EXPORT SwiftInternalCollectionsTargets
  FILE "cmake/SwiftInternalCollections/SwiftInternalCollectionsTargets.cmake")
install(EXPORT SwiftInternalCollectionsTargets
  DESTINATION "${CMAKE_INSTALL_LIBDIR}/cmake/SwiftInternalCollections"
  FILE "SwiftInternalCollectionsTargets.cmake"
  COMPONENT SwiftInternalCollectionsCMake)
include(CMakePackageConfigHelpers)
configure_package_config_file("${PROJECT_SOURCE_DIR}/cmake/interface/SwiftInternalCollectionsConfig.cmake.in"
  "${CMAKE_CURRENT_BINARY_DIR}/cmake/SwiftInternalCollections/SwiftInternalCollectionsConfig.cmake"
  INSTALL_DESTINATION "${CMAKE_INSTALL_LIBDIR}/cmake/SwiftInternalCollections")
write_basic_package_version_file("${CMAKE_CURRENT_BINARY_DIR}/cmake/SwiftInternalCollections/SwiftInternalCollectionsConfigVersion.cmake"
  VERSION "${PROJECT_VERSION}"
  COMPATIBILITY ExactVersion)
install(FILES
  "${CMAKE_CURRENT_BINARY_DIR}/cmake/SwiftInternalCollections/SwiftInternalCollectionsConfig.cmake"
  "${CMAKE_CURRENT_BINARY_DIR}/cmake/SwiftInternalCollections/SwiftInternalCollectionsConfigVersion.cmake"
  DESTINATION "${CMAKE_INSTALL_LIBDIR}/cmake/SwiftInternalCollections")

embed_manifest(swift_SwiftInternalCollections)

include("${${PROJECT_NAME}_VENDOR_MODULE_DIR}/swift_SwiftInternalCollections.cmake" OPTIONAL)
