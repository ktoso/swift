// RUN: %target-swift-frontend -target %target-swift-5.1-abi-triple %import-libdispatch -swift-version 6 %s -emit-sil -o /dev/null -verify
// REQUIRES: concurrency
// REQUIRES: libdispatch

// rdar://194316149
// Closures passed to 'DispatchQueue.sync' / 'asyncAndWait' run on another
// queue, so in Swift 6 mode they must not inherit the caller's actor isolation.

import Dispatch

actor A {
  var count = 0
  func touch() -> Bool { // expected-note 2 {{calls to instance method 'touch()' from outside of its actor context are implicitly asynchronous}}
    count += 1
    return true
  }
}

// This used to compile without any diagnostic and trap at runtime with
// 'Incorrect actor executor assumption'.
func callerDirect(_ a: isolated A, q: DispatchQueue) -> Bool {
  return q.sync { a.touch() }
  // expected-error@-1 {{call to actor-isolated instance method 'touch()' in a synchronous nonisolated context}}
}

func callerAsyncAndWait(_ a: isolated A, q: DispatchQueue) -> Bool {
  return q.asyncAndWait { a.touch() }
  // expected-error@-1 {{call to actor-isolated instance method 'touch()' in a synchronous nonisolated context}}
}

// Closures that don't touch the caller's isolation are fine.
func callerOK(q: DispatchQueue) -> Int {
  return q.sync { 42 }
}

// Explicitly isolated closures keep working for 'DispatchQueue.main'.
@MainActor func onlyOnMainActor() {}
func callerMain() {
  DispatchQueue.main.sync {
    onlyOnMainActor()
  }
}
