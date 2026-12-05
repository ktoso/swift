//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2014 - 2022 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

#include "swift/Demangling/Demangle.h"
#include "swift/Demangling/Demangler.h"
#include "swift/Strings.h"
#include "llvm/ADT/StringRef.h"

#include "gtest/gtest.h"

/// Helper class to conveniently construct demangle tree hierarchies.
class NodeBuilder {
  using NodePointer = swift::Demangle::NodePointer;
  using Kind = swift::Demangle::Node::Kind;
  
  swift::Demangle::Demangler &m_dem;

public:
  NodeBuilder(swift::Demangle::Demangler &dem) : m_dem(dem) {
#ifndef NDEBUG
    m_dem.disableAssertionsForUnitTest = true;
#endif
  }
  NodePointer Node(Kind kind, StringRef text) {
    return m_dem.createNode(kind, text);
  }
  NodePointer NodeWithIndex(Kind kind, swift::Demangle::Node::IndexType index) {
    return m_dem.createNode(kind, index);
  }
  NodePointer Node(Kind kind, NodePointer child0 = nullptr,
                   NodePointer child1 = nullptr,
                   NodePointer child2 = nullptr,
                   NodePointer child3 = nullptr) {
    NodePointer node = m_dem.createNode(kind);

    if (child0)
      node->addChild(child0, m_dem);
    if (child1)
      node->addChild(child1, m_dem);
    if (child2)
      node->addChild(child2, m_dem);
    if (child3)
      node->addChild(child3, m_dem);
    return node;
  }
  NodePointer IntType() {
    return Node(Node::Kind::Type,
                Node(Node::Kind::Structure,
                     Node(Node::Kind::Module, swift::STDLIB_NAME),
                     Node(Node::Kind::Identifier, "Int")));
  }
  NodePointer GlobalTypeMangling(NodePointer type) {
    assert(type && type->getKind() == Node::Kind::Type);
    return Node(Node::Kind::Global, Node(Node::Kind::TypeMangling, type));
  }
  NodePointer GlobalType(NodePointer type) {
    assert(type && type->getKind() != Node::Kind::Type &&
           type->getKind() != Node::Kind::TypeMangling &&
           type->getKind() != Node::Kind::Global);
    return GlobalTypeMangling(Node(Node::Kind::Type, type));
  }

  ManglingErrorOr<StringRef> remangle(NodePointer node) {
    return mangleNode(
        node,
        [](SymbolicReferenceKind, const void *) -> NodePointer {
          return nullptr;
        },
        m_dem);
  }
  std::string remangleResult(NodePointer node) {
    return remangle(node).result().str();
  }
  bool remangleSuccess(NodePointer node) {
    return remangle(node).isSuccess();
  }
};

TEST(TestSwiftRemangler, DependentGenericConformanceRequirement) {
  using namespace swift::Demangle;
  using Kind = swift::Demangle::Node::Kind;
  Demangler dem;
  NodeBuilder b(dem);
  {
    // Well-formed.
    NodePointer n = b.GlobalType(b.Node(
        Kind::DependentGenericType,
        b.Node(Kind::DependentGenericType,
               b.Node(Kind::DependentGenericSignature,
                      b.NodeWithIndex(Kind::DependentGenericParamCount, 1),
                      b.Node(Kind::DependentGenericConformanceRequirement,
                             b.Node(Kind::Type,
                                    b.Node(Kind::DependentGenericParamType,
                                           b.NodeWithIndex(Kind::Index, 0),
                                           b.NodeWithIndex(Kind::Index, 0))),
                             b.Node(Kind::Type,
                                    b.Node(Kind::Protocol,
                                           b.Node(Kind::Module, "M"),
                                           b.Node(Kind::Identifier, "B"))))),
               b.IntType())));
    ASSERT_EQ(b.remangleResult(n), "$sSi1M1BRzluuD");
  }
  {
    // Malformed.
    NodePointer n = b.GlobalType(b.Node(
        Kind::DependentGenericType,
        b.Node(Kind::DependentGenericType,
               b.Node(Kind::DependentGenericSignature,
                      b.NodeWithIndex(Kind::DependentGenericParamCount, 1),
                      b.Node(Kind::DependentGenericConformanceRequirement,
                             b.Node(Kind::Type,
                                    b.Node(Kind::DependentGenericParamType,
                                           b.NodeWithIndex(Kind::Index, 0),
                                           b.NodeWithIndex(Kind::Index, 0))))),
               b.IntType())));
    ASSERT_FALSE(b.remangleSuccess(n));
  }
}

TEST(TestSwiftRemangler, IdentifierExpansionLimit) {
  using namespace swift::Demangle;

  // Word substitution lets each one-letter reference re-append a whole
  // previously-seen word. 2048 references to a 2048-character word is exactly
  // the identifier length limit.
  std::string Word(2048, 'x');
  std::string Mangled =
      "$s0" + std::to_string(Word.size()) + Word + std::string(2048, 'a') +
      "03fooV";

  Demangler Dem;
  ASSERT_EQ(Dem.demangleSymbol(Mangled), nullptr);
  ASSERT_FALSE(Dem.isTooComplex());

  // One reference fewer stays under the limit and demangles.
  std::string Under =
      "$s0" + std::to_string(Word.size()) + Word + std::string(2047, 'a') +
      "03fooV";

  Demangler UnderDem;
  ASSERT_NE(UnderDem.demangleSymbol(Under), nullptr);
}

TEST(TestSwiftRemangler, AllocateWithMisalignedSlabEnd) {
  using namespace swift::Demangle;

  // A char allocation big enough to force a new slab leaves the slab's end
  // misaligned relative to Node. Allocating a Node afterwards must not read
  // or write past the end of that slab.
  NodeFactory Factory;
  size_t Size = 100 * sizeof(Node) * 2 + 1;
  char *Chars = Factory.Allocate<char>(Size);
  memset(Chars, 'x', Size);

  NodePointer N = Factory.createNode(Node::Kind::Identifier, "a");
  ASSERT_EQ(N->getText(), "a");
}

TEST(TestSwiftRemangler, TooComplexIsReportedNotFatal) {
  using namespace swift::Demangle;

  // A factory that has hit a size limit reports failure from both the
  // demangler and the remangler rather than raising a fatal error.
  Demangler Dem;
  NodeBuilder b(Dem);
  NodePointer n = b.GlobalTypeMangling(b.IntType());
  ASSERT_TRUE(b.remangleSuccess(n));

  Dem.setTooComplex();
  ASSERT_TRUE(Dem.isTooComplex());
  ASSERT_FALSE(b.remangleSuccess(n));

  // clear() resets the failure so the factory can be reused.
  Dem.clear();
  ASSERT_FALSE(Dem.isTooComplex());
}

TEST(TestSwiftRemangler, InvalidUTF8Identifier) {
  using namespace swift::Demangle;
  using Kind = swift::Demangle::Node::Kind;
  Demangler dem;
  NodeBuilder b(dem);

  auto identifier = [&](const char *text) {
    return b.GlobalType(b.Node(Kind::Structure, b.Node(Kind::Module, "M"),
                               b.Node(Kind::Identifier, text)));
  };
  auto infixOperator = [&](const char *text) {
    NodePointer voidType = b.Node(Kind::Type, b.Node(Kind::Tuple));
    NodePointer fnType = b.Node(
        Kind::Type,
        b.Node(Kind::FunctionType, b.Node(Kind::ArgumentTuple, voidType),
               b.Node(Kind::ReturnType, voidType)));
    return b.Node(Kind::Global,
                  b.Node(Kind::Function, b.Node(Kind::Module, "M"),
                         b.Node(Kind::InfixOperator, text), fnType));
  };

  ASSERT_TRUE(b.remangleSuccess(identifier("\xc3\xa9")));
  ASSERT_TRUE(b.remangleSuccess(infixOperator("+\xc3\xa9")));

  const char *invalid[] = {
      "\xb0",         "\xc0",         "\xe0",         "\xf0",
      "\xf8",         "\xff",         "\xc0\xff",     "\xe0\x80\xff",
      "\xf0\x80\xff", "\xf0\x80\x80\xff", "\xed\xa2\x80", "a\xff",
  };
  for (const char *text : invalid) {
    SCOPED_TRACE(text);
    ASSERT_FALSE(b.remangleSuccess(identifier(text)));
    ASSERT_FALSE(b.remangleSuccess(infixOperator(text)));
  }
}

/// A mangled name for a struct `A` nested \p Depth levels inside itself, with
/// every level's generic argument list bound at once. Demangling it rebuilds the
/// context chain with one recursive call per nesting level.
static std::string nestedBoundGeneric(unsigned Depth) {
  std::string Mangled = "$s4main";
  for (unsigned I = 0; I < Depth; ++I)
    Mangled += "1AV";
  Mangled += "y";
  Mangled += std::string(Depth - 1, '_');
  Mangled += "G";
  return Mangled;
}

TEST(TestSwiftRemangler, NestingDepthLimit) {
  using namespace swift::Demangle;

  // Nesting past the demangler's limit fails instead of recursing until the
  // stack is exhausted.
  Demangler Dem;
  ASSERT_EQ(Dem.demangleSymbol(nestedBoundGeneric(100000)), nullptr);
  ASSERT_FALSE(Dem.isTooComplex());

  // Nesting the demangler does handle still demangles.
  Demangler UnderDem;
  ASSERT_NE(UnderDem.demangleSymbol(nestedBoundGeneric(100)), nullptr);
}

TEST(TestSwiftRemangler, LoweredNestingDepthLimit) {
  using namespace swift::Demangle;

  // Callers parsing untrusted names, such as the distributed runtime demangling
  // a target identifier, can tighten the limit below the default.
  Demangler Dem;
  Dem.setDepthLimit(64);
  ASSERT_EQ(Dem.demangleSymbol(nestedBoundGeneric(100)), nullptr);

  Demangler DefaultDem;
  ASSERT_NE(DefaultDem.demangleSymbol(nestedBoundGeneric(100)), nullptr);
}

/// A substitution reference to the \p Index'th substitution.
static std::string substitutionRef(unsigned Index) {
  if (Index < 26)
    return std::string("A") + char('A' + Index);
  if (Index == 26)
    return "A_";
  return "A" + std::to_string(Index - 27) + "_";
}

/// A mangled name for a function taking a `T(Depth)`, where `T(0)` is `Int` and
/// `T(k)` is `Pair<T(k-1), T(k-1)>`. Each level refers back to the one inside
/// it with a substitution, so the name grows linearly with \p Depth while the
/// demangled tree, a DAG, has 2^Depth paths to its leaves. \p Signature names
/// the function and its result: `1fyy` returns `()`, `1gyQr` returns `some P`.
static std::string sharedPairArgument(const char *Signature, unsigned Depth) {
  std::string Mangled = std::string("$s4main") + Signature + "AA4PairV";
  for (unsigned I = 1; I < Depth; ++I)
    Mangled += "yAD";
  Mangled += "yS2iG";
  for (unsigned I = 0; I + 1 < Depth; ++I)
    Mangled += substitutionRef(4 + I) + "G";
  Mangled += "F";
  return Mangled;
}

TEST(TestSwiftRemangler, SharedSubtreesWalkedOnce) {
  using namespace swift::Demangle;
  using Kind = swift::Demangle::Node::Kind;

  // Looking for opaque return types to parent walks the function's type. That
  // walk must not expand a subtree once per path to it, or this short name
  // takes 2^64 steps to demangle.
  Demangler Dem;
  ASSERT_NE(Dem.demangleSymbol(sharedPairArgument("1fyy", 64)), nullptr);

  // The opaque return type of a function with such a parameter still gets its
  // parent.
  Demangler OpaqueDem;
  NodePointer Opaque = OpaqueDem.demangleSymbol(sharedPairArgument("1gyQr", 64));
  ASSERT_NE(Opaque, nullptr);
  // Global > Function > Type > FunctionType > ReturnType > Type >
  // OpaqueReturnType. Bound the search: an unbounded one walks every path.
  NodePointer Result = Opaque->findByKind(Kind::OpaqueReturnType, 6);
  ASSERT_NE(Result, nullptr);
  ASSERT_TRUE(Result->hasChildren());
  ASSERT_EQ(Result->getLastChild()->getKind(), Kind::OpaqueReturnTypeParent);
}

TEST(TestSwiftRemangler, DeepTypeTreeWalk) {
  using namespace swift::Demangle;

  // Every `Sg` wraps the parameter type in another Optional, a few tree levels
  // deeper each time. Walking the function's type for opaque return types must
  // not recurse once per level.
  std::string Deep = "$s4main1fyySi";
  for (unsigned I = 0; I < 100000; ++I)
    Deep += "Sg";
  Deep += "F";
  Demangler Dem;
  ASSERT_NE(Dem.demangleSymbol(Deep), nullptr);

  // An opaque return type's parent is the remangled function, and a function
  // nested too deeply to remangle has none. The demangling fails rather than
  // leaving the opaque return type without a parent.
  std::string DeepOpaque = "$s4main1fyQrSi";
  for (unsigned I = 0; I < 1000; ++I)
    DeepOpaque += "Sg";
  DeepOpaque += "F";
  Demangler OpaqueDem;
  ASSERT_EQ(OpaqueDem.demangleSymbol(DeepOpaque), nullptr);
}

TEST(TestSwiftRemangler, RemangleSharedSubtrees) {
  using namespace swift::Demangle;

  // Remangling hashes each shared subtree once and doesn't compare a subtree
  // with itself node by node, even when the subtrees outnumber the slots of
  // the remangler's hash table. Demangling this name remangles the function
  // to parent its opaque return type, and remangling it again round-trips.
  std::string Mangled = sharedPairArgument("1gyQr", 250);
  Demangler Dem;
  NodePointer Node = Dem.demangleSymbol(Mangled);
  ASSERT_NE(Node, nullptr);
  auto Remangled = mangleNode(Node);
  ASSERT_TRUE(Remangled.isSuccess());
  ASSERT_EQ(Remangled.result(), Mangled);
}
