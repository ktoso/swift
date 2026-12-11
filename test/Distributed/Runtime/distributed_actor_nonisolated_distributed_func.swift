// RUN: %empty-directory(%t)
// RUN: %target-swift-frontend-emit-module -emit-module-path %t/FakeDistributedActorSystems.swiftmodule -module-name FakeDistributedActorSystems -target %target-swift-5.7-abi-triple %S/../Inputs/FakeDistributedActorSystems.swift
// RUN: %target-build-swift -module-name main -target %target-swift-5.7-abi-triple -enable-experimental-feature NonisolatedDistributedFunctions -j2 -parse-as-library -I %t %s %S/../Inputs/FakeDistributedActorSystems.swift -o %t/a.out
// RUN: %target-codesign %t/a.out
// RUN: %target-run %t/a.out | %FileCheck %s --enable-var-scope
// RUN: %if tsan_runtime %{ %target-build-swift -module-name main -target %target-swift-5.7-abi-triple -enable-experimental-feature NonisolatedDistributedFunctions -j2 -parse-as-library -sanitize=thread -I %t %s %S/../Inputs/FakeDistributedActorSystems.swift -o %t/a.tsan.out %}
// RUN: %if tsan_runtime %{ %target-codesign %t/a.tsan.out %}
// RUN: %if tsan_runtime %{ %target-run %t/a.tsan.out | %FileCheck %s --enable-var-scope %}

// REQUIRES: executable_test
// REQUIRES: concurrency
// REQUIRES: distributed
// REQUIRES: swift_feature_NonisolatedDistributedFunctions

// rdar://76038845
// UNSUPPORTED: use_os_stdlib
// UNSUPPORTED: back_deployment_runtime

// FIXME(distributed): Distributed actors currently have some issues on windows, isRemote always returns false. rdar://82593574
// UNSUPPORTED: OS=windows-msvc

import Distributed
import FakeDistributedActorSystems
import Synchronization

typealias DefaultDistributedActorSystem = FakeRoundtripActorSystem

distributed actor Service {
  nonisolated(nonsending) distributed func echo(name: String) async -> String {
    "Echo: \(name) (impl on: \(self.id))"
  }

  // Must run on the caller's executor, not hop to the actor or the generic executor.
  nonisolated(nonsending) distributed func assertOnMainActor() async {
    MainActor.preconditionIsolated()
  }

  @concurrent distributed func concurrentEcho(name: String) async -> String {
    "Concurrent echo: \(name) (impl on: \(self.id))"
  }
}

// ==== Test -------------------------------------------------------------------

@MainActor
func test() async throws {
  let system = DefaultDistributedActorSystem()

  let local = Service(actorSystem: system)
  let ref = try Service.resolve(id: local.id, using: system)

  // A local call goes through the thunk's local branch, which runs the
  // 'nonisolated(nonsending)' function on the caller's isolation.
  try await local.assertOnMainActor()
  print("local call stayed on the main actor")
  // CHECK: local call stayed on the main actor

  let reply = try await ref.echo(name: "Caplin")
  // CHECK: > encode argument name:name, value: Caplin
  // CHECK: >> remoteCall
  // CHECK: > decode argument: Caplin
  // CHECK: << onReturn: Echo: Caplin (impl on: ActorAddress(address: "<unique-id>"))
  print("got: \(reply)")
  // CHECK: got: Echo: Caplin (impl on: ActorAddress(address: "<unique-id>"))

  let concurrentReply = try await ref.concurrentEcho(name: "Caplin")
  // CHECK: >> remoteCall
  // CHECK: << onReturn: Concurrent echo: Caplin (impl on: ActorAddress(address: "<unique-id>"))
  print("got: \(concurrentReply)")
  // CHECK: got: Concurrent echo: Caplin (impl on: ActorAddress(address: "<unique-id>"))
}

// ==== -----------------------------------------------------------------------
// MARK: Local-only nonisolated state

@available(SwiftStdlib 6.0, *)
distributed actor Counter {
  nonisolated let name: String
  nonisolated let hits = Atomic<Int>(0)
  nonisolated let log = Mutex<[Int]>([])

  init(name: String, actorSystem: ActorSystem) {
    self.name = name
    self.actorSystem = actorSystem
  }

  // Must read the local state on the caller's executor
  nonisolated(nonsending) distributed func greetOnMainActor() async -> String {
    MainActor.preconditionIsolated()
    let hits = hits.add(1, ordering: .relaxed).newValue
    return "hello from \(name), hits: \(hits)"
  }

  nonisolated(nonsending) distributed func recordNonsending(_ value: Int) async {
    hits.add(1, ordering: .relaxed)
    log.withLock { $0.append(value) }
  }

  @concurrent distributed func recordConcurrent(_ value: Int) async {
    hits.add(1, ordering: .relaxed)
    log.withLock { $0.append(value) }
  }

  // Isolation does not protect the nonisolated state, so this takes the lock
  distributed func loggedCount() -> Int {
    log.withLock { $0.count }
  }

  nonisolated(nonsending) distributed func describeState() async -> String {
    let (count, sum) = log.withLock { ($0.count, $0.reduce(0, +)) }
    return "\(name): hits=\(hits.load(ordering: .relaxed)), logged=\(count), sum=\(sum)"
  }
}

@available(SwiftStdlib 6.0, *)
@MainActor
func test_nonsending_reads_local_state_on_main_actor(
    system: DefaultDistributedActorSystem
) async throws {
  let counter = Counter(name: "main", actorSystem: system)
  let greeting = try await counter.greetOnMainActor()
  print("greeting: \(greeting)")
  // CHECK: greeting: hello from main, hits: 1
}

@available(SwiftStdlib 6.0, *)
func test_concurrent_updates(system: DefaultDistributedActorSystem) async throws {
  let counter = Counter(name: "concurrent", actorSystem: system)
  let calls = 1000

  try await withThrowingTaskGroup(of: Void.self) { group in
    for i in 0..<calls {
      group.addTask {
        if i.isMultiple(of: 2) {
          try await counter.recordNonsending(i)
        } else {
          try await counter.recordConcurrent(i)
        }
      }
      // An isolated method reads the state concurrently
      if i.isMultiple(of: 100) {
        group.addTask { _ = try await counter.loggedCount() }
      }
    }
    try await group.waitForAll()
  }

  let state = try await counter.describeState()
  print("concurrent updates: \(state)")
  // CHECK: concurrent updates: concurrent: hits=1000, logged=1000, sum=499500
}

@available(SwiftStdlib 6.0, *)
func test_remote_roundtrip(system: DefaultDistributedActorSystem) async throws {
  let local = Counter(name: "roundtrip", actorSystem: system)
  let ref = try Counter.resolve(id: local.id, using: system)

  // The body runs on the receiving local instance, never on the proxy
  try await ref.recordNonsending(42)
  // CHECK: >> remoteCall
  let state = try await ref.describeState()
  // CHECK: >> remoteCall
  print("roundtrip: \(state)")
  // CHECK: roundtrip: roundtrip: hits=1, logged=1, sum=42
}

@main struct Main {
  static func main() async {
    try! await test()

    if #available(SwiftStdlib 6.0, *) {
      let system = DefaultDistributedActorSystem()
      try! await test_nonsending_reads_local_state_on_main_actor(system: system)
      try! await test_concurrent_updates(system: system)
      try! await test_remote_roundtrip(system: system)
    }
  }
}
