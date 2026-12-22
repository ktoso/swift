// The `swift_createExecutors()` call that installs the executor factory is only
// emitted with availability checking disabled, because the
// `CustomGlobalExecutors` feature availability is still `FUTURE`.
// RUN: %target-run-simple-swift(-parse-as-library -Xfrontend -disable-availability-checking -Xfrontend -enable-implicit-default-executors-module-import) | %FileCheck %s --check-prefix=PLATFORM
// RUN: %target-run-simple-swift(-parse-as-library -Xfrontend -disable-availability-checking) | %FileCheck %s --check-prefix=CONCURRENCY

// REQUIRES: executable_test
// REQUIRES: concurrency
// REQUIRES: concurrency_runtime
// REQUIRES: default_executors
// REQUIRES: OS=linux-gnu

// UNSUPPORTED: back_deployment_runtime
// UNSUPPORTED: freestanding

// The program doesn't declare a `DefaultExecutorFactory`. With the implicit
// import of `_SwiftConcurrencyDefaultExecutors`, the `async` entry point
// installs the `pthread` executors of `_SwiftPlatformExecutors`. Without it,
// it uses the Dispatch executors of `_Concurrency`.

@_spi(ExperimentalCustomExecutors) import _Concurrency

actor Counter {
  var value = 0
  func increment() -> Int {
    value += 1
    return value
  }
}

@main struct Main {
  static func main() async {
    // PLATFORM: main executor: _SwiftPlatformExecutors.PThreadMainExecutor
    // `_Concurrency` uses the ABI module name `Swift`.
    // CONCURRENCY: main executor: Swift.DispatchMainExecutor
    print("main executor: \(String(reflecting: type(of: MainActor.executor)))")

    // PLATFORM: default executor: _SwiftPlatformExecutors.PThreadTaskExecutor
    // CONCURRENCY: default executor: Swift.DispatchGlobalTaskExecutor
    print("default executor: \(String(reflecting: type(of: Task.defaultExecutor)))")

    // Run some tasks on the default executor and hop back to the main actor.
    let counter = Counter()
    let total = await withTaskGroup(of: Int.self) { group in
      for _ in 0..<100 {
        group.addTask { await counter.increment() }
      }
      return await group.reduce(0) { max($0, $1) }
    }
    await MainActor.run {
      // PLATFORM: total: 100
      // CONCURRENCY: total: 100
      print("total: \(total)")
    }
  }
}
