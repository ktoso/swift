// RUN: %empty-directory(%t)
// RUN: split-file %s %t

// A stand-in for the `_SwiftConcurrencyDefaultExecutors` module of the
// toolchain. It's found before the real one, because `-I` paths come before
// the resource directory.
// RUN: %target-swift-frontend -emit-module -module-name _SwiftConcurrencyDefaultExecutors -parse-as-library -disable-availability-checking %t/DefaultExecutors.swift -o %t/_SwiftConcurrencyDefaultExecutors.swiftmodule

// The `swift_createExecutors()` call is only emitted with availability checking
// disabled, because the `CustomGlobalExecutors` feature availability is still
// `FUTURE`.

// The implicit import of `_SwiftConcurrencyDefaultExecutors` installs its factory.
// RUN: %target-swift-emit-silgen -parse-as-library -disable-availability-checking -I %t -enable-implicit-default-executors-module-import %t/main.swift | %FileCheck %s --check-prefix=PLATFORM

// So does an explicit import.
// RUN: %target-swift-emit-silgen -parse-as-library -disable-availability-checking -I %t -D EXPLICIT_IMPORT %t/main.swift | %FileCheck %s --check-prefix=PLATFORM

// Without it, the entry point doesn't use the module's factory.
// RUN: %target-swift-emit-silgen -parse-as-library -disable-availability-checking -I %t %t/main.swift | %FileCheck %s --check-prefix=CONCURRENCY

// The `DefaultExecutorFactory` of the program wins over the module's, both at
// the top level and in the `@main` type.
// RUN: %target-swift-emit-silgen -parse-as-library -disable-availability-checking -I %t -enable-implicit-default-executors-module-import -D TOPLEVEL_FACTORY %t/main.swift | %FileCheck %s --check-prefix=PROGRAM
// RUN: %target-swift-emit-silgen -parse-as-library -disable-availability-checking -I %t -enable-implicit-default-executors-module-import -D MAIN_TYPE_FACTORY %t/main.swift | %FileCheck %s --check-prefix=PROGRAM

// Where the toolchain has no `_SwiftConcurrencyDefaultExecutors`, such as on
// the Apple platforms, the implicit import warns, and the entry point doesn't
// use the module's factory.
// RUN: %if !default_executors %{ %target-swift-emit-silgen -parse-as-library -disable-availability-checking -enable-implicit-default-executors-module-import %t/main.swift 2>%t/missing.txt | %FileCheck %s --check-prefix=CONCURRENCY %}
// RUN: %if !default_executors %{ %FileCheck %s --check-prefix=MISSING < %t/missing.txt %}

// `_SwiftConcurrencyDefaultExecutors` doesn't import itself.
// RUN: %empty-directory(%t/self)
// RUN: %target-swift-frontend -emit-module -module-name _SwiftConcurrencyDefaultExecutors -parse-as-library -disable-availability-checking -enable-implicit-default-executors-module-import %t/DefaultExecutors.swift -o %t/self/_SwiftConcurrencyDefaultExecutors.swiftmodule 2>&1 | %FileCheck %s --check-prefix=SELF --allow-empty

// REQUIRES: concurrency

// PLATFORM-LABEL: sil{{.*}} @main :
// PLATFORM: function_ref @swift_createExecutors
// PLATFORM: metatype $@thick StandInExecutorFactory.Type
// PLATFORM-NOT: PlatformExecutorFactory
// PLATFORM-NOT: ProgramExecutorFactory
// PLATFORM: } // end sil function 'main'

// CONCURRENCY-LABEL: sil{{.*}} @main :
// CONCURRENCY-NOT: StandInExecutorFactory
// CONCURRENCY: } // end sil function 'main'

// PROGRAM-LABEL: sil{{.*}} @main :
// PROGRAM: function_ref @swift_createExecutors
// PROGRAM: metatype $@thick ProgramExecutorFactory.Type
// PROGRAM-NOT: StandInExecutorFactory
// PROGRAM: } // end sil function 'main'

// MISSING: warning: unable to perform implicit import of "_SwiftConcurrencyDefaultExecutors" module: no such module found

// SELF-NOT: _SwiftConcurrencyDefaultExecutors

//--- DefaultExecutors.swift
@_spi(ExperimentalCustomExecutors) import _Concurrency

@_spi(ExperimentalCustomExecutors)
public struct StandInExecutorFactory: ExecutorFactory {
  @_spi(ExperimentalCustomExecutors)
  public static var mainExecutor: any MainExecutor { fatalError() }
  public static var defaultExecutor: any TaskExecutor { fatalError() }
}

@_spi(ExperimentalCustomExecutors)
public typealias DefaultPlatformExecutorsFactory = StandInExecutorFactory

//--- main.swift
#if EXPLICIT_IMPORT
import _SwiftConcurrencyDefaultExecutors
#endif

@_spi(ExperimentalCustomExecutors) import _Concurrency

struct ProgramExecutorFactory: ExecutorFactory {
  static var mainExecutor: any MainExecutor { fatalError() }
  static var defaultExecutor: any TaskExecutor { fatalError() }
}

#if TOPLEVEL_FACTORY
typealias DefaultExecutorFactory = ProgramExecutorFactory
#endif

@main struct Main {
#if MAIN_TYPE_FACTORY
  typealias DefaultExecutorFactory = ProgramExecutorFactory
#endif

  static func main() async {}
}
