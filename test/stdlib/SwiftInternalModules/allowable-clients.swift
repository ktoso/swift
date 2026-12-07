// REQUIRES: swift_internal_collections
// The feature is SDK-agnostic but the module is only built for non-Apple
// SDKs, so without this the test fails on macOS with "no such module".
// REQUIRES: OS=linux-gnu

// A module that the registry doesn't list can't import the module.
// RUN: %target-typecheck-verify-swift -module-name NotAnInternalModulesClient

// A listed client can.
// RUN: %target-swift-frontend -typecheck %s -module-name AsyncIO -D CLIENT

#if CLIENT
internal import _SwiftInternalCollections
func use(_ deque: borrowing UniqueDeque<Int>) {}
#else
internal import _SwiftInternalCollections // expected-error{{module '_SwiftInternalCollections' doesn't allow importation from module 'NotAnInternalModulesClient'}}
#endif
