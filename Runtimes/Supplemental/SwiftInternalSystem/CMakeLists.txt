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
project(SwiftInternalSystem
  LANGUAGES Swift C
  VERSION ${SWIFT_RUNTIME_VERSION})

if(NOT PROJECT_IS_TOP_LEVEL)
  message(SEND_ERROR "Swift InternalSystem must build as a standalone project")
endif()

# Its clients are only for the platforms other than the Apple platforms.
if(APPLE)
  message(FATAL_ERROR "_SwiftInternalSystem is only for the platforms other than the Apple platforms")
endif()

set(CMAKE_C_VISIBILITY_PRESET "hidden")
set(CMAKE_POSITION_INDEPENDENT_CODE YES)

set(${PROJECT_NAME}_SWIFTC_SOURCE_DIR
  "${PROJECT_SOURCE_DIR}/../../../"
  CACHE FILEPATH "Path to the root source directory of the Swift compiler")

# What the module contains and which modules may import it.
include(SwiftInternalModules)

# The modules are built in place from the swift-system checkout, like
# swift-foundation builds `_FoundationCollections`. `SystemSockets` isn't in a
# swift-system release yet, so its module is only built when the checkout has
# it.
set(${PROJECT_NAME}_SWIFT_SYSTEM_SOURCE_DIR
  "${${PROJECT_NAME}_SWIFTC_SOURCE_DIR}/../swift-system"
  CACHE PATH "Path to the swift-system checkout")
swift_internal_modules_check_checkout("${${PROJECT_NAME}_SWIFT_SYSTEM_SOURCE_DIR}"
  _swift_system_problem PATHS ${SwiftInternalSystem_REQUIRED_PATHS})
if(_swift_system_problem)
  message(FATAL_ERROR "_SwiftInternalSystem needs a swift-system checkout, but ${_swift_system_problem}")
endif()
swift_internal_modules_check_checkout("${${PROJECT_NAME}_SWIFT_SYSTEM_SOURCE_DIR}"
  _sockets_problem
  PATHS ${SwiftInternalSystem_SOCKETS_REQUIRED_PATHS}
  CONTENTS ${SwiftInternalSystem_SOCKETS_REQUIRED_CONTENTS})

# Hook point for vendor-specific extensions to the build system
# Allowed extension points:
#   - DefaultSettings.cmake
#   - Settings.cmake
set(${PROJECT_NAME}_VENDOR_MODULE_DIR "${CMAKE_SOURCE_DIR}/../cmake/modules/vendor"
  CACHE FILEPATH "Location for private build system extension")

find_package(SwiftCore REQUIRED)
find_package(SwiftOverlay REQUIRED)
# `IORing` uses `Synchronization`.
find_package(SwiftSynchronization REQUIRED)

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

# swift-system isn't built with library evolution. The modules don't need a
# stable ABI, because only libraries of the toolchain import them, with
# `internal import`, so they are built without library evolution, like
# Foundation builds `_FoundationCollections`. `emit_swift_interface` reads this,
# and emits just the binary modules. The clients of the builds without library
# evolution load the modules, so they are installed like the other modules.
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

# The C module `CSystem` as `_SwiftInternalSystemCShims`, next to the Swift
# modules in the build tree, so that the clients find it through the include
# directories of the Swift targets, and in the resource directory once
# installed. Its C functions get internal symbol names, see
# swift_internal_system_configure_c_module.
set(_system_source_dir "${${PROJECT_NAME}_SWIFT_SYSTEM_SOURCE_DIR}/Sources")
set(_system_c_module_dir "${CMAKE_CURRENT_BINARY_DIR}/_SwiftInternalSystemCShims")
swift_internal_system_configure_c_module("${${PROJECT_NAME}_SWIFT_SYSTEM_SOURCE_DIR}"
  "${_system_c_module_dir}" FILES _system_c_module_files)

add_library(swift_SwiftInternalSystemCShims OBJECT
  "${_system_source_dir}/CSystem/shims.c")
target_include_directories(swift_SwiftInternalSystemCShims PRIVATE
  "${_system_source_dir}/CSystem/include")
target_compile_options(swift_SwiftInternalSystemCShims PRIVATE
  "SHELL:-include ${_system_c_module_dir}/CSystemShared.h")

# The `System X.Y.Z` availability macros of swift-system. They only matter on
# the Apple platforms, so define each version that the Package.swift of
# swift-system lists with the availability of the sources there.
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
  "${${PROJECT_NAME}_SWIFT_SYSTEM_SOURCE_DIR}/Package.swift")
file(STRINGS "${${PROJECT_NAME}_SWIFT_SYSTEM_SOURCE_DIR}/Package.swift"
  _system_availability REGEX "Available\\(\"[0-9.]+\"")
set(_system_compile_options)
foreach(line ${_system_availability})
  string(REGEX MATCH "Available\\(\"([0-9.]+)\"" _ "${line}")
  list(APPEND _system_compile_options
    "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-Xfrontend -define-availability -Xfrontend \"System ${CMAKE_MATCH_1}:macOS 10.10, iOS 8.0, watchOS 2.0, tvOS 9.0, visionOS 1.0\">")
endforeach()

# The Swift settings of the Package.swift of swift-system.
swift_internal_modules_allowable_client_flags(_system_client_flags
  RUNTIMES ${SwiftInternalSystem_ALLOWABLE_CLIENTS})
list(APPEND _system_compile_options
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-package-name swift-system>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-D SYSTEM_PACKAGE>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-enable-experimental-feature Lifetimes>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-enable-upcoming-feature MemberImportVisibility>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-module-alias CSystem=_SwiftInternalSystemCShims>"
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-Xcc -fmodule-map-file=${_system_c_module_dir}/module.modulemap>"
  ${_system_client_flags})

# For the clients, which import the modules from other projects.
set(_system_interface_include_directories
  "$<$<COMPILE_LANGUAGE:Swift>:$<BUILD_INTERFACE:${CMAKE_CURRENT_BINARY_DIR}>$<INSTALL_INTERFACE:$<INSTALL_PREFIX>/${SwiftCore_INSTALL_SWIFTMODULEDIR}>>")

file(GLOB_RECURSE _system_sources CONFIGURE_DEPENDS
  "${_system_source_dir}/System/*.swift")
add_library(swift_SwiftInternalSystem ${_system_sources})
set_target_properties(swift_SwiftInternalSystem PROPERTIES
  Swift_MODULE_NAME _SwiftInternalSystem
  Swift_LANGUAGE_VERSION 6)
target_sources(swift_SwiftInternalSystem PRIVATE
  $<TARGET_OBJECTS:swift_SwiftInternalSystemCShims>)
target_compile_options(swift_SwiftInternalSystem PRIVATE
  ${_system_compile_options}
  "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-Xfrontend -allowable-client -Xfrontend _SwiftInternalSystemSockets>")
target_include_directories(swift_SwiftInternalSystem INTERFACE
  ${_system_interface_include_directories})
target_link_libraries(swift_SwiftInternalSystem PRIVATE
  swiftSynchronization
  swiftCore
  swiftGlibc
  $<$<BOOL:${SwiftSwiftDirectRuntime_FOUND}>:swiftSwiftDirectRuntime>)
set(_system_targets swift_SwiftInternalSystem)

# `SystemSockets` isn't in a swift-system release yet.
if(NOT _sockets_problem)
  file(GLOB_RECURSE _system_sockets_sources CONFIGURE_DEPENDS
    "${_system_source_dir}/SystemSockets/*.swift")
  add_library(swift_SwiftInternalSystemSockets ${_system_sockets_sources})
  set_target_properties(swift_SwiftInternalSystemSockets PROPERTIES
    Swift_MODULE_NAME _SwiftInternalSystemSockets
    Swift_LANGUAGE_VERSION 6)
  target_compile_options(swift_SwiftInternalSystemSockets PRIVATE
    ${_system_compile_options}
    "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-module-alias SystemPackage=_SwiftInternalSystem>")
  target_include_directories(swift_SwiftInternalSystemSockets INTERFACE
    ${_system_interface_include_directories})
  target_link_libraries(swift_SwiftInternalSystemSockets PRIVATE
    swift_SwiftInternalSystem
    swiftCore
    swiftGlibc
    $<$<BOOL:${SwiftSwiftDirectRuntime_FOUND}>:swiftSwiftDirectRuntime>)
  list(APPEND _system_targets swift_SwiftInternalSystemSockets)
endif()

install(TARGETS ${_system_targets}
  EXPORT SwiftInternalSystemTargets
  COMPONENT ${PROJECT_NAME}_runtime
  ARCHIVE DESTINATION "${${PROJECT_NAME}_INSTALL_LIBDIR}"
  LIBRARY DESTINATION "${${PROJECT_NAME}_INSTALL_LIBDIR}"
  RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")

if(BUILD_SHARED_LIBS)
  set(_system_c_install_dir "${CMAKE_INSTALL_LIBDIR}/swift/_SwiftInternalSystemCShims")
else()
  set(_system_c_install_dir "${CMAKE_INSTALL_LIBDIR}/swift_static/_SwiftInternalSystemCShims")
endif()
install(FILES ${_system_c_module_files}
  DESTINATION "${_system_c_install_dir}"
  COMPONENT ${PROJECT_NAME}_development)

foreach(target ${_system_targets})
  emit_swift_interface(${target})
  install_swift_interface(${target})
endforeach()

# Inter-project install info, for the clients.
export(EXPORT SwiftInternalSystemTargets
  FILE "cmake/SwiftInternalSystem/SwiftInternalSystemTargets.cmake")
install(EXPORT SwiftInternalSystemTargets
  DESTINATION "${CMAKE_INSTALL_LIBDIR}/cmake/SwiftInternalSystem"
  FILE "SwiftInternalSystemTargets.cmake"
  COMPONENT SwiftInternalSystemCMake)
include(CMakePackageConfigHelpers)
configure_package_config_file("${PROJECT_SOURCE_DIR}/cmake/interface/SwiftInternalSystemConfig.cmake.in"
  "${CMAKE_CURRENT_BINARY_DIR}/cmake/SwiftInternalSystem/SwiftInternalSystemConfig.cmake"
  INSTALL_DESTINATION "${CMAKE_INSTALL_LIBDIR}/cmake/SwiftInternalSystem")
write_basic_package_version_file("${CMAKE_CURRENT_BINARY_DIR}/cmake/SwiftInternalSystem/SwiftInternalSystemConfigVersion.cmake"
  VERSION "${PROJECT_VERSION}"
  COMPATIBILITY ExactVersion)
install(FILES
  "${CMAKE_CURRENT_BINARY_DIR}/cmake/SwiftInternalSystem/SwiftInternalSystemConfig.cmake"
  "${CMAKE_CURRENT_BINARY_DIR}/cmake/SwiftInternalSystem/SwiftInternalSystemConfigVersion.cmake"
  DESTINATION "${CMAKE_INSTALL_LIBDIR}/cmake/SwiftInternalSystem")

foreach(target ${_system_targets})
  embed_manifest(${target})
endforeach()

include("${${PROJECT_NAME}_VENDOR_MODULE_DIR}/swift_SwiftInternalSystem.cmake" OPTIONAL)
