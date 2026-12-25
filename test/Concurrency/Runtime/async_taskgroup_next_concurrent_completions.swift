// RUN: %target-run-simple-swift( -Xfrontend -disable-availability-checking -parse-as-library) | %FileCheck %s --dump-input=always
// REQUIRES: concurrency
// REQUIRES: executable_test
// REQUIRES: concurrency_runtime
// REQUIRES: synchronization
// UNSUPPORTED: back_deployment_runtime
// UNSUPPORTED: freestanding

// Many child tasks of an accumulating task group completing concurrently,
// while the owning task consumes their results: every result must be
// returned by next() exactly once, and no result may be leaked.

import Synchronization

let liveResults = Atomic<Int>(0)

final class ChildResult: Sendable {
  let id: Int
  init(_ id: Int) {
    self.id = id
    liveResults.add(1, ordering: .relaxed)
  }
  deinit {
    liveResults.subtract(1, ordering: .relaxed)
  }
}

struct ChildError: Error {
  let id: Int
}

// Child tasks release their results as they are destroyed, which may happen
// slightly after the group has handed out their results, so give them some
// time to do so
func checkNoLiveResults(_ test: String) async {
  let clock = ContinuousClock()
  let deadline = clock.now + .seconds(30)
  while liveResults.load(ordering: .relaxed) != 0 {
    if clock.now > deadline {
      fatalError("\(test): \(liveResults.load(ordering: .relaxed)) results were leaked")
    }
    await Task.yield()
  }
}

func checkAllSeen(_ seen: [Bool], _ test: String) {
  for (id, wasSeen) in seen.enumerated() {
    precondition(wasSeen, "\(test): result of child \(id) was never returned")
  }
}

let childCount = 2_000
let iterations = 50

@main struct Main {
  static func main() async {
    // All children complete immediately, mostly before the owning task gets
    // to consume them
    for _ in 0..<iterations {
      await withTaskGroup(of: ChildResult.self) { group in
        for i in 0..<childCount {
          group.addTask { ChildResult(i) }
        }
        var seen = [Bool](repeating: false, count: childCount)
        for await result in group {
          precondition(!seen[result.id], "result of child \(result.id) returned twice")
          seen[result.id] = true
        }
        checkAllSeen(seen, "complete immediately")
      }
      await checkNoLiveResults("complete immediately")
    }
    print("complete immediately") // CHECK: complete immediately

    // Children complete while the owning task keeps going back and forth
    // between consuming results and waiting for more
    for _ in 0..<iterations {
      await withTaskGroup(of: ChildResult.self) { group in
        for i in 0..<childCount {
          group.addTask {
            if i % 3 == 0 {
              await Task.yield()
            }
            return ChildResult(i)
          }
        }
        var seen = [Bool](repeating: false, count: childCount)
        var consumed = 0
        while let result = await group.next() {
          precondition(!seen[result.id], "result of child \(result.id) returned twice")
          seen[result.id] = true
          consumed += 1
          if consumed % 64 == 0 {
            await Task.yield()
          }
        }
        precondition(group.isEmpty)
        checkAllSeen(seen, "consume while completing")
      }
      await checkNoLiveResults("consume while completing")
    }
    print("consume while completing") // CHECK: consume while completing

    // Children are added while others complete and are consumed
    for _ in 0..<iterations {
      await withTaskGroup(of: ChildResult.self) { group in
        var seen = [Bool](repeating: false, count: childCount)
        var added = 0
        while added < childCount {
          for _ in 0..<min(100, childCount - added) {
            let id = added
            group.addTask { ChildResult(id) }
            added += 1
          }
          // Consume some, but not all, of the results so far
          for _ in 0..<50 {
            guard let result = await group.next() else {
              fatalError("group must not be empty yet")
            }
            precondition(!seen[result.id], "result of child \(result.id) returned twice")
            seen[result.id] = true
          }
        }
        while let result = await group.next() {
          precondition(!seen[result.id], "result of child \(result.id) returned twice")
          seen[result.id] = true
        }
        checkAllSeen(seen, "add while consuming")
      }
      await checkNoLiveResults("add while consuming")
    }
    print("add while consuming") // CHECK: add while consuming

    // Half of the children fail, all errors and results are returned
    for _ in 0..<iterations {
      await withThrowingTaskGroup(of: ChildResult.self) { group in
        for i in 0..<childCount {
          group.addTask {
            if i % 2 == 0 {
              throw ChildError(id: i)
            }
            return ChildResult(i)
          }
        }
        var seen = [Bool](repeating: false, count: childCount)
        while !group.isEmpty {
          do {
            guard let result = try await group.next() else {
              fatalError("group must not be empty yet")
            }
            precondition(result.id % 2 == 1)
            precondition(!seen[result.id], "result of child \(result.id) returned twice")
            seen[result.id] = true
          } catch let error as ChildError {
            precondition(error.id % 2 == 0)
            precondition(!seen[error.id], "error of child \(error.id) returned twice")
            seen[error.id] = true
          } catch {
            fatalError("unexpected error: \(error)")
          }
        }
        checkAllSeen(seen, "errors and results")
      }
      await checkNoLiveResults("errors and results")
    }
    print("errors and results") // CHECK: errors and results

    // The group is left with results nobody consumed, which the implicit
    // waitForAll at the end of the group's body must still consume
    for _ in 0..<iterations {
      await withTaskGroup(of: ChildResult.self) { group in
        for i in 0..<childCount {
          group.addTask { ChildResult(i) }
        }
        _ = await group.next()
      }
      await checkNoLiveResults("unconsumed results")
    }
    print("unconsumed results") // CHECK: unconsumed results
  }
}
