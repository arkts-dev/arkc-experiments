/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "ast_verifier/helpers.h"
#include "checker/checker.h"
#include "checker/signatureMatch.h"
#include "checker/typeCreation.h"
#include "checker/typePrinter.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/typeRelation.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/memberExpression.h"
#include "test/utils/checker_test.h"

#include <gtest/gtest.h>
#include <type_traits>
#include <vector>

using GlobalObjectTypeTest = test::utils::CheckerTest;

namespace ark::es2panda {

TEST_F(GlobalObjectTypeTest, SourceJudgmentsObeyEquivalenceAndPreorderLaws)
{
    InitializeChecker("source_judgment_laws.ets", R"(
        class Base {}
        class Derived extends Base {}
        class Invariant<T> {}
        class Bounded<T extends Base> {}
        class Scalar<T extends Int> {}
        class Chained<T extends Int, U extends T> {}
        enum NumericEnum { FIRST, SECOND }
        enum StringEnum { FIRST = "first", SECOND = "second" }
        class Producer<out T> {}
        class Consumer<in T> {}
        type BaseAlias = Base;
        type DerivedAlias = Derived;
        type ReadBase = Readonly<Base>;
        type ReadDerived = Readonly<Derived>;
        type MaybeBase = Base | undefined;
        type MaybeDerived = Derived | undefined;
        type Literal = "yes";
        type Literals = "yes" | "no";
        type Text = string;
        type One = [Base];
        type Two = [Base, Base];
        type OneCarrier = Tuple1<Base>;
        type TwoCarrier = Tuple2<Base, Base>;
        type Fixed = FixedArray<Base>;
        type FixedDerived = FixedArray<Derived>;
        type ArrayBase = Array<Base>;
        type ArrayDerived = Array<Derived>;
        type InvariantBase = Invariant<Base>;
        type InvariantDerived = Invariant<Derived>;
        type ProducerBase = Producer<Base>;
        type ProducerDerived = Producer<Derived>;
        type ConsumerBase = Consumer<Base>;
        type ConsumerDerived = Consumer<Derived>;
        type ArrowBase = (value: Base) => Base;
        type ArrowDerived = (value: Base) => Derived;
        type Callback = () => Base;
        type RestCallback = (...values: [Base]) => Base;
        type RestDerived = (...values: [Derived]) => Base;
        type RestPair = (...values: [Base, Base]) => Base;
        type SplitPair = (first: Base, ...values: [Base]) => Base;
        type FixedPair = (first: Base, second: Base) => Base;
        type Optional = (first?: Base) => Base;
        type OptionalEmpty = (first?: Base, ...values: []) => Base;
        type OptionalAny = (first?: Any) => Base;
        type OptionalAnyEmpty = (first?: Any, ...values: []) => Base;
        type ArrayRest = (...values: Base[]) => Base;
        type PrefixRest = (first: Base, ...values: Base[]) => Base;
        type UnionArgument = Invariant<Base | Derived>;
        type OptionalDerived = (value?: Derived) => Base;
        type DerivedRest = (...values: Derived[]) => Base;
        type Recursive = string | Array<Recursive>;
        type RecursiveSame = string | Array<RecursiveSame>;
        type RecursiveOther = Base | Array<RecursiveOther>;
        type FunctionZero = Function0<Base>;
        type FunctionOne = Function1<Base, Base>;
        type FunctionRestZero = FunctionR0<Base, Base>;
        type FunctionRestOne = FunctionR1<Base, Base, Base>;
        type ErasedFunctionOne = Function1<Any, Any>;
        type ErasedFunctionRestOne = FunctionR1<Any, Any, Any>;
        type NumericEnumAlias = NumericEnum;
        type StringEnumAlias = StringEnum;
        type PartialBase = Partial<Base>;
        type RequiredBase = Required<Base>;
        type GenericInvoke = FunctionN<Base>;
        type NumericChoices = Long | Double;
        type ConvertedUnion = Int | Boolean;
        type Many = (p0: Base, p1: Base, p2: Base, p3: Base, p4: Base, p5: Base, p6: Base, p7: Base, p8: Base, p9: Base, p10: Base, p11: Base, p12: Base, p13: Base, p14: Base, p15: Base, p16: Base) => Base;
    )");
    auto *checker = Checker();
    ASSERT_FALSE(checker->IsAnyError());
    std::vector<checker::Type *> types {
        checker->GlobalIntType(),           checker->GlobalLongType(),        checker->GlobalIntBuiltinType(),
        checker->GlobalLongBuiltinType(),   checker->GlobalBooleanType(),     checker->GlobalBooleanBuiltinType(),
        checker->GlobalVoidType(),          checker->GlobalUndefinedType(),   checker->GlobalNullType(),
        checker->GlobalByteType(),          checker->GlobalShortType(),       checker->GlobalCharType(),
        checker->GlobalFloatType(),         checker->GlobalDoubleType(),      checker->GlobalByteBuiltinType(),
        checker->GlobalShortBuiltinType(),  checker->GlobalCharBuiltinType(), checker->GlobalFloatBuiltinType(),
        checker->GlobalDoubleBuiltinType(), checker->GlobalBigIntType(),      checker->GlobalNeverType(),
        checker->GlobalAnyType(),           checker->GlobalObjectType()};
    for (auto name : {"BaseAlias",
                      "DerivedAlias",
                      "ReadBase",
                      "ReadDerived",
                      "MaybeBase",
                      "MaybeDerived",
                      "Literal",
                      "Literals",
                      "Text",
                      "One",
                      "Two",
                      "OneCarrier",
                      "TwoCarrier",
                      "Fixed",
                      "FixedDerived",
                      "ArrayBase",
                      "ArrayDerived",
                      "InvariantBase",
                      "InvariantDerived",
                      "ProducerBase",
                      "ProducerDerived",
                      "ConsumerBase",
                      "ConsumerDerived",
                      "ArrowBase",
                      "ArrowDerived",
                      "Callback",
                      "RestCallback",
                      "RestDerived",
                      "RestPair",
                      "SplitPair",
                      "FixedPair",
                      "Optional",
                      "OptionalEmpty",
                      "OptionalAny",
                      "OptionalAnyEmpty",
                      "ArrayRest",
                      "PrefixRest",
                      "UnionArgument",
                      "OptionalDerived",
                      "DerivedRest",
                      "Recursive",
                      "RecursiveSame",
                      "RecursiveOther",
                      "FunctionZero",
                      "FunctionOne",
                      "FunctionRestZero",
                      "FunctionRestOne",
                      "ErasedFunctionOne",
                      "ErasedFunctionRestOne",
                      "NumericEnumAlias",
                      "StringEnumAlias",
                      "PartialBase",
                      "RequiredBase",
                      "GenericInvoke",
                      "Many",
                      "NumericChoices",
                      "ConvertedUnion"}) {
        auto *type = FindTypeAlias(checker, name);
        ASSERT_NE(type, nullptr) << name;
        types.push_back(type);
    }
    types.push_back(checker->GetReadonlyType(FindTypeAlias(checker, "Fixed")));
    for (auto name : {"Invariant", "Bounded"}) {
        auto *parameter = FindClassType(checker->Binder(), name)->AsObjectType()->TypeArguments().front();
        types.push_back(parameter);
        types.push_back(checker->GetReadonlyType(parameter));
        types.push_back(checker->GetNonNullishType(parameter));
    }
    auto *chained = FindClassType(checker->Binder(), "Chained")->AsObjectType()->TypeArguments().back();
    types.push_back(chained);
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(chained, checker->GlobalLongBuiltinType()));
    auto *scalar = FindClassType(checker->Binder(), "Scalar")->AsObjectType()->TypeArguments().front();
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(scalar, checker->GlobalLongBuiltinType()));
    EXPECT_FALSE(checker->Relation()->IsAssignableTo(checker->GlobalIntBuiltinType(), scalar));
    types.push_back(scalar);
    checker::Type *scalarMembers[] {scalar, checker->GlobalIntBuiltinType()};
    types.push_back(checker::CreateUnionType(checker, Span<checker::Type *const>(scalarMembers)));
    auto *relation = checker->Relation();
    EXPECT_TRUE(
        relation->IsIdenticalTo(FindTypeAlias(checker, "UnionArgument"), FindTypeAlias(checker, "InvariantBase")));
    EXPECT_TRUE(relation->IsSubtypeOf(FindTypeAlias(checker, "RestPair"), FindTypeAlias(checker, "SplitPair")));
    EXPECT_TRUE(relation->IsSubtypeOf(FindTypeAlias(checker, "RestCallback"), FindTypeAlias(checker, "RestDerived")));
    EXPECT_FALSE(relation->IsSubtypeOf(FindTypeAlias(checker, "RestPair"), FindTypeAlias(checker, "FixedPair")));
    EXPECT_FALSE(relation->IsSubtypeOf(FindTypeAlias(checker, "OptionalEmpty"), FindTypeAlias(checker, "Optional")));
    EXPECT_FALSE(
        relation->IsSubtypeOf(FindTypeAlias(checker, "OptionalAnyEmpty"), FindTypeAlias(checker, "OptionalAny")));
    EXPECT_FALSE(relation->IsSubtypeOf(FindTypeAlias(checker, "ArrayRest"), FindTypeAlias(checker, "Callback")));
    EXPECT_FALSE(relation->IsSubtypeOf(FindTypeAlias(checker, "Optional"), FindTypeAlias(checker, "Callback")));
    EXPECT_FALSE(
        relation->IsSubtypeOf(FindTypeAlias(checker, "FunctionRestZero"), FindTypeAlias(checker, "FunctionZero")));
    EXPECT_FALSE(relation->IsSubtypeOf(FindTypeAlias(checker, "FunctionZero"), FindTypeAlias(checker, "Callback")));
    EXPECT_FALSE(relation->IsSubtypeOf(FindTypeAlias(checker, "Callback"), FindTypeAlias(checker, "FunctionZero")));
    EXPECT_FALSE(relation->IsSubtypeOf(checker->GlobalIntBuiltinType(), checker->GlobalLongBuiltinType()));
    EXPECT_TRUE(relation->IsAssignableTo(checker->GlobalIntBuiltinType(), checker->GlobalLongBuiltinType()));
    EXPECT_EQ(relation->GetCastResult(checker->GlobalIntBuiltinType(), checker->GlobalLongBuiltinType()),
              checker::TypeRelation::CastResult::REJECTED);
    EXPECT_EQ(relation->GetAssignmentResult(checker->GlobalIntBuiltinType(), FindTypeAlias(checker, "NumericChoices")),
              checker::AssignmentResult::AMBIGUOUS);
    EXPECT_EQ(relation->GetAssignmentResult(FindTypeAlias(checker, "ConvertedUnion"),
                                            FindTypeAlias(checker, "NumericChoices")),
              checker::AssignmentResult::REJECTED);
    EXPECT_EQ(
        relation->GetCastResult(FindTypeAlias(checker, "ConvertedUnion"), FindTypeAlias(checker, "NumericChoices")),
        checker::TypeRelation::CastResult::ACCEPTED);
    std::vector<std::vector<bool>> identical(types.size(), std::vector<bool>(types.size()));
    auto subtype = identical;
    std::vector<std::vector<checker::AssignmentResult>> assignable(
        types.size(), std::vector<checker::AssignmentResult>(types.size()));
    auto assertion = identical;
    for (size_t a = 0; a < types.size(); ++a) {
        for (size_t b = 0; b < types.size(); ++b) {
            identical[a][b] = relation->IsIdenticalTo(types[a], types[b]);
            subtype[a][b] = relation->IsSubtypeOf(types[a], types[b]);
            assignable[a][b] = relation->GetAssignmentResult(types[a], types[b]);
            assertion[a][b] =
                relation->GetCastResult(types[a], types[b]) == checker::TypeRelation::CastResult::ACCEPTED;
            if (subtype[a][b]) {
                EXPECT_TRUE(relation->IsAssignableTo(types[a], types[b]));
                EXPECT_EQ(relation->GetCastResult(types[a], types[b]), checker::TypeRelation::CastResult::ACCEPTED);
            }
        }
    }
    checker::TypeRelation fresh(checker);
    for (size_t a = types.size(); a-- > 0;) {
        EXPECT_TRUE(identical[a][a]);
        EXPECT_TRUE(subtype[a][a]);
        for (size_t b = types.size(); b-- > 0;) {
            auto pair = checker::TypePrinter::ToString(types[a]) + " -> " + checker::TypePrinter::ToString(types[b]);
            SCOPED_TRACE(pair);
            EXPECT_EQ(identical[a][b], identical[b][a]);
            EXPECT_EQ(fresh.IsIdenticalTo(types[a], types[b]), identical[a][b]);
            EXPECT_EQ(fresh.IsSubtypeOf(types[a], types[b]), subtype[a][b]);
            EXPECT_EQ(fresh.GetAssignmentResult(types[a], types[b]), assignable[a][b]);
            EXPECT_EQ(fresh.GetCastResult(types[a], types[b]) == checker::TypeRelation::CastResult::ACCEPTED,
                      assertion[a][b]);
            if (identical[a][b]) {
                EXPECT_TRUE(subtype[a][b]);
            }
            for (size_t c = 0; c < types.size(); ++c) {
                if (identical[a][b]) {
                    EXPECT_EQ(assignable[a][c], assignable[b][c])
                        << "assignment to " << checker::TypePrinter::ToString(types[c]);
                    EXPECT_EQ(assertion[a][c], assertion[b][c])
                        << "assertion to " << checker::TypePrinter::ToString(types[c]);
                    EXPECT_EQ(assignable[c][a], assignable[c][b])
                        << "assignment from " << checker::TypePrinter::ToString(types[c]);
                    EXPECT_EQ(assertion[c][a], assertion[c][b])
                        << "assertion from " << checker::TypePrinter::ToString(types[c]);
                }
                if (identical[a][b] && identical[b][c]) {
                    EXPECT_TRUE(identical[a][c]) << "identity via " << checker::TypePrinter::ToString(types[b])
                                                 << " to " << checker::TypePrinter::ToString(types[c]);
                }
                if (subtype[a][b] && subtype[b][c]) {
                    EXPECT_TRUE(subtype[a][c]) << "subtype via " << checker::TypePrinter::ToString(types[b]) << " to "
                                               << checker::TypePrinter::ToString(types[c]);
                }
            }
        }
    }
}

TEST_F(GlobalObjectTypeTest, RecursiveAliasIdentityDoesNotUseAnEditableDeclarationAddress)
{
    InitializeChecker("alias_revision_identity.ets", "type Edited = string | Array<Edited>;");
    auto *checker = Checker();
    auto *declaration = Program()->Ast()->FindChild([](ir::AstNode *node) { return node->IsTSTypeAliasDeclaration(); });
    ASSERT_NE(declaration, nullptr);
    auto build = [&](checker::Type *element) {
        // Public edits can reuse this declaration AST while publishing a new
        // immutable alias graph. An old graph must keep its original meaning.
        auto *alias = checker->CreateTypeAliasType("Edited", declaration, true);
        checker::Type *members[] {element, checker->CreateArrayType(alias, false)};
        alias->SetTargetType(checker::CreateUnionType(checker, Span<checker::Type *const>(members)));
        return alias;
    };
    auto *before = build(checker->GlobalIntBuiltinType());
    auto *after = build(checker->GlobalBuiltinStringType());
    auto *equivalent = build(checker->GlobalBuiltinStringType());
    auto *relation = checker->Relation();
    EXPECT_FALSE(relation->IsIdenticalTo(before, after));
    EXPECT_FALSE(relation->IsIdenticalTo(after, before));
    EXPECT_FALSE(relation->IsSubtypeOf(before, after));
    EXPECT_FALSE(relation->IsAssignableTo(before, after));
    EXPECT_TRUE(relation->IsIdenticalTo(after, equivalent));
    EXPECT_FALSE(relation->IsIdenticalTo(before, equivalent));
}

TEST_F(GlobalObjectTypeTest, DeclaredBoundReadsDoNotCacheUnfinishedConstruction)
{
    InitializeChecker("bound_publication.ets", "");
    auto *checker = Checker();
    auto create = [&]() { return Allocator()->New<checker::TypeParameter>(checker->Types()); };
    auto *first = create();
    auto *second = create();
    first->SetConstraintType(second);
    auto const *borrowed = first;
    static_assert(std::is_same_v<decltype(checker->Relation()->GetDeclaredBound(borrowed)), checker::Type const *>);
    EXPECT_EQ(checker->Relation()->GetDeclaredBound(borrowed), nullptr);
    // Reference-to-primitive subtyping is already a stable negative result.
    // Assignment must still record its dependency on the unfinished bound.
    EXPECT_EQ(checker->Relation()->GetAssignmentResult(first, checker->GlobalLongType()),
              checker::AssignmentResult::REJECTED);
    second->SetConstraintType(checker->GlobalIntBuiltinType());
    EXPECT_EQ(checker->Relation()->GetDeclaredBound(borrowed), checker->GlobalIntBuiltinType());
    EXPECT_EQ(checker->Relation()->GetAssignmentResult(first, checker->GlobalLongType()),
              checker::AssignmentResult::ACCEPTED);
    auto *cycle = create();
    auto *other = create();
    cycle->SetConstraintType(other);
    other->SetConstraintType(cycle);
    EXPECT_EQ(checker->Relation()->GetDeclaredBound(cycle), nullptr);
}

TEST_F(GlobalObjectTypeTest, UnionNormalizationObservesPublishedBounds)
{
    InitializeChecker("union_bound_publication.ets", "");
    auto *checker = Checker();
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    auto *integer = checker->GlobalIntBuiltinType();
    checker::Type *members[] {parameter, integer};
    auto *before = checker::CreateUnionType(checker, Span<checker::Type *const>(members));
    EXPECT_FALSE(checker->Relation()->IsIdenticalTo(before, integer));
    EXPECT_EQ(checker->Relation()->GetAssignmentResult(before, checker->GlobalLongType()),
              checker::AssignmentResult::REJECTED);
    parameter->SetConstraintType(integer);
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(before, integer));
    auto *after = checker::CreateUnionType(checker, Span<checker::Type *const>(members));
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(after, integer));
    EXPECT_EQ(checker->Relation()->GetAssignmentResult(before, checker->GlobalLongType()),
              checker::AssignmentResult::ACCEPTED);

    auto *alias = checker->CreateTypeAliasType("Pending", nullptr, false);
    checker::Type *aliasMembers[] {alias, integer};
    auto *aliasUnion = checker::CreateUnionType(checker, Span<checker::Type *const>(aliasMembers));
    auto *array = checker->CreateArrayType(aliasUnion, false);
    auto *integerArray = checker->CreateArrayType(integer, false);
    EXPECT_FALSE(checker->Relation()->IsIdenticalTo(array, integerArray));
    alias->SetTargetType(integer);
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(array, integerArray));
    EXPECT_EQ(checker->GetNormalizedType(aliasUnion), integer);

    auto *pending = checker->CreateTypeAliasType("PendingAfterBottom", nullptr, false);
    auto *bottomAlias = checker->CreateTypeAliasType("Bottom", nullptr, false);
    bottomAlias->SetTargetType(checker->GlobalNeverType());
    auto *pendingUnion = checker::CreateUnionType(checker, {pending, bottomAlias})->AsUnionType();
    EXPECT_EQ(checker->Relation()->GetUnionMembers(pendingUnion), (std::vector<checker::Type const *> {pending}));
    pending->SetTargetType(integer);
    EXPECT_EQ(checker->Relation()->GetUnionMembers(pendingUnion), (std::vector<checker::Type const *> {integer}));

    EXPECT_EQ(checker::CreateUnionType(checker, Span<checker::Type *const> {}), checker->GlobalNeverType());
}

TEST_F(GlobalObjectTypeTest, ReadonlyUnionNormalFormPreservesAccessView)
{
    InitializeChecker("readonly_union_view.ets", R"(
        type MutableDynamic = Array<Number>;
        type ReadDynamic = readonly Array<Number>;
        type MaybeReadDynamic = ReadDynamic | MutableDynamic;
    )");
    auto *checker = Checker();
    auto *writable = FindTypeAlias(checker, "MutableDynamic");
    auto *readonly = FindTypeAlias(checker, "ReadDynamic");
    auto *either = FindTypeAlias(checker, "MaybeReadDynamic");
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(writable, readonly));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(readonly, writable));
    EXPECT_EQ(checker->GetNormalizedType(either), readonly);
}

TEST_F(GlobalObjectTypeTest, UnionVisibilityVerificationDoesNotRewriteTheReceiver)
{
    InitializeChecker(
        "union_visibility.ets", R"(
        class UnionVisibleFirst {
            exposed: int = 1;
            private hidden: int = 2;
            get readable(): int { return 3; }
            private get unreadable(): int { return 4; }
        }
        class UnionVisibleSecond { exposed: int = 3; get readable(): int { return 5; } }
        type FirstAccess = UnionVisibleFirst;
        function read(value: UnionVisibleFirst | UnionVisibleSecond): int { return value.exposed + value.readable; }
        function readSingle(value: UnionVisibleFirst): int { return value.readable; }
    )",
        [this](auto *) {
            auto *checker = Checker();
            auto *node = Program()->Ast()->FindChild([](ir::AstNode *candidate) {
                return candidate->IsMemberExpression() && candidate->AsMemberExpression()->Property()->IsIdentifier() &&
                       candidate->AsMemberExpression()->Property()->AsIdentifier()->Name().Is("exposed");
            });
            ASSERT_NE(node, nullptr);
            auto *member = node->AsMemberExpression();
            ASSERT_EQ(member->GetComponentTypeMemberAccessors().size(), 2);
            auto *receiverType = member->Object()->TsType();
            auto *boundReceiver = member->ObjType();
            auto *first = FindTypeAlias(checker, "FirstAccess")->AsObjectType();
            auto *visible =
                first->GetProperty(checker, "exposed", checker::PropertySearchFlags::SEARCH_ALL)->AsLocalVariable();
            auto *hidden =
                first->GetProperty(checker, "hidden", checker::PropertySearchFlags::SEARCH_ALL)->AsLocalVariable();
            EXPECT_TRUE(compiler::ast_verifier::ValidateVariableAccess(checker, visible, member));
            EXPECT_FALSE(compiler::ast_verifier::ValidateVariableAccess(checker, hidden, member));
            auto *readable =
                first->GetProperty(checker, "readable", checker::PropertySearchFlags::SEARCH_ALL)->AsLocalVariable();
            auto *unreadable =
                first->GetProperty(checker, "unreadable", checker::PropertySearchFlags::SEARCH_ALL)->AsLocalVariable();
            auto *getterNode = Program()->Ast()->FindChild([](ir::AstNode *candidate) {
                return candidate->IsMemberExpression() && candidate->AsMemberExpression()->Property()->IsIdentifier() &&
                       candidate->AsMemberExpression()->Property()->AsIdentifier()->Name().Is("readable") &&
                       candidate->AsMemberExpression()->Object()->TsType()->IsObjectType();
            });
            ASSERT_NE(getterNode, nullptr);
            auto *getterMember = getterNode->AsMemberExpression();
            EXPECT_TRUE(compiler::ast_verifier::ValidateVariableAccess(checker, readable, getterMember));
            EXPECT_FALSE(compiler::ast_verifier::ValidateVariableAccess(checker, unreadable, getterMember));
            EXPECT_EQ(member->Object()->TsType(), receiverType);
            EXPECT_EQ(member->ObjType(), boundReceiver);
        });
}

TEST_F(GlobalObjectTypeTest, ClonedUnionBindingsSurviveIndependentCleanup)
{
    InitializeChecker("cloned_union_bindings.ets", R"(
        class CloneFirst { get item(): int { return 1; } }
        class CloneSecond { get item(): int { return 2; } }
        function read(value: CloneFirst | CloneSecond): int { return value.item; }
    )",
                      [this](auto *) {
                          auto *node = Program()->Ast()->FindChild(
                              [](ir::AstNode *candidate) { return candidate->IsMemberExpression(); });
                          ASSERT_NE(node, nullptr);
                          auto *original = node->AsMemberExpression();
                          auto bindings = original->GetComponentTypeMemberAccessors();
                          ASSERT_EQ(bindings.size(), 2);
                          auto first = bindings[0];
                          auto second = bindings[1];
                          auto *copy = original->Clone(Allocator(), nullptr);
                          auto copied = copy->GetComponentTypeMemberAccessors();
                          ASSERT_EQ(copied.size(), 2);
                          EXPECT_EQ(copied[0], first);
                          EXPECT_EQ(copied[1], second);
                          copy->CleanUp();
                          EXPECT_TRUE(copy->GetComponentTypeMemberAccessors().empty());
                          EXPECT_EQ(original->GetComponentTypeMemberAccessors()[0], first);
                          EXPECT_EQ(original->GetComponentTypeMemberAccessors()[1], second);
                          auto *otherCopy = original->Clone(Allocator(), nullptr);
                          otherCopy->CleanUp();
                          EXPECT_TRUE(otherCopy->GetComponentTypeMemberAccessors().empty());
                          EXPECT_EQ(original->GetComponentTypeMemberAccessors().size(), 2);
                      });
}

TEST_F(GlobalObjectTypeTest, CallClonesRetainCheckedInvocationMetadata)
{
    InitializeChecker("call_clone_metadata.ets", R"(
        function apply(value: (input: string) => string): string { return value("input",); }
    )",
                      [this](auto *) {
                          auto *node = Program()->Ast()->FindChild([](ir::AstNode *candidate) {
                              return candidate->IsCallExpression() &&
                                     candidate->AsCallExpression()->ArrowView() != nullptr;
                          });
                          ASSERT_NE(node, nullptr);
                          auto *original = node->AsCallExpression();
                          auto *first = original->Clone(Allocator(), nullptr);
                          first->SetIsTrailingCall(true);
                          first->SetIsTrailingBlockInNewLine(false);
                          auto *copy = first->Clone(Allocator(), nullptr);
                          EXPECT_EQ(copy->ArrowView(), original->ArrowView());
                          EXPECT_EQ(copy->Signature(), original->Signature());
                          EXPECT_EQ(copy->UncheckedType(), original->UncheckedType());
                          EXPECT_TRUE(copy->IsTrailingCall());
                          EXPECT_FALSE(copy->IsTrailingBlockInNewLine());
                          EXPECT_TRUE(copy->HasTrailingComma());
                          copy->CleanUp();
                          EXPECT_EQ(copy->ArrowView(), nullptr);
                          EXPECT_EQ(copy->Signature(), nullptr);
                          EXPECT_EQ(copy->UncheckedType(), nullptr);
                          EXPECT_NE(original->ArrowView(), nullptr);
                      });
}

TEST_F(GlobalObjectTypeTest, CallMatchRetainsSelectedGenericSource)
{
    InitializeChecker("selected_generic_signature.ets", R"(
        function choose<T>(value: T): T { return value; }
        function use(): string { return choose<string>("input"); }
    )",
                      [this](auto *) {
                          auto *node = Program()->Ast()->FindChild([](ir::AstNode *candidate) {
                              return candidate->IsCallExpression() &&
                                     candidate->AsCallExpression()->TypeParams() != nullptr;
                          });
                          ASSERT_NE(node, nullptr);
                          auto *call = node->AsCallExpression();
                          auto const &signatures = call->Callee()->TsType()->AsMethodType()->CallSignatures();
                          ASSERT_EQ(signatures.size(), 1U);
                          auto *source = signatures.front();
                          auto match = Checker()->FirstMatchSignatures(
                              Span<checker::Signature const *const>(signatures), call->Arguments(), call);
                          ASSERT_TRUE(match.has_value());
                          EXPECT_EQ(match->source, source);
                          EXPECT_EQ(source->TypeParams().size(), 1U);
                          EXPECT_TRUE(match->applied->TypeParams().empty());
                          EXPECT_TRUE(Checker()->Relation()->IsIdenticalTo(match->applied->ReturnType(),
                                                                           Checker()->GlobalBuiltinStringType()));
                      });
}

TEST_F(GlobalObjectTypeTest, ReadonlyProjectionUsesCurrentBoundsAndPreservesAccess)
{
    InitializeChecker("readonly_bound_projection.ets", R"(class ProjectionBase { value: string = "value"; })");
    auto *checker = Checker();
    auto *base = FindClassType(checker->Binder(), "ProjectionBase");
    auto *readonlyBase = checker->GetReadonlyType(base);
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    auto *readonlyParameter = checker->GetReadonlyType(parameter);
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(readonlyParameter, readonlyBase));
    parameter->SetConstraintType(base);
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(readonlyParameter, readonlyBase));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(readonlyParameter, base));
    auto *nullable = Allocator()->New<checker::TypeParameter>(checker->Types());
    nullable->SetConstraintType(checker::CreateUnionType(checker, {base, checker->GlobalUndefinedType()}));
    auto *readonlyNullable = checker->GetReadonlyType(nullable);
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(
        readonlyNullable, checker::CreateUnionType(checker, {readonlyBase, checker->GlobalUndefinedType()})));
}

TEST_F(GlobalObjectTypeTest, UnionCallsRetainEachCheckedGenericApplication)
{
    InitializeChecker(
        "union_generic_applications.ets", R"(
        class Generic<T> { choose<U>(value: T, witness: U): T { return value; } }
        class Concrete { choose<V>(value: Int, witness: V): Int { return value; } }
        function read(value: Generic<Int> | Concrete): Int { return value.choose(1, "tag"); }
    )",
        [this](auto *) {
            auto *node = Program()->Ast()->FindChild([](ir::AstNode *candidate) {
                return candidate->IsCallExpression() && candidate->AsCallExpression()->Callee()->IsMemberExpression();
            });
            ASSERT_NE(node, nullptr);
            auto *call = node->AsCallExpression();
            auto *member = call->Callee()->AsMemberExpression();
            auto bindings = member->GetComponentTypeMemberAccessors();
            ASSERT_EQ(bindings.size(), 2);
            for (auto const &[receiver, operation] : bindings) {
                ASSERT_NE(receiver, nullptr);
                auto *match = std::get<checker::SignatureMatch const *>(operation);
                ASSERT_NE(match, nullptr);
                ASSERT_EQ(match->source->TypeParams().size(), 1);
                ASSERT_EQ(match->typeArguments.Size(), 1);
                EXPECT_TRUE(match->applied->TypeParams().empty());
                EXPECT_TRUE(Checker()->Relation()->IsIdenticalTo(match->typeArguments[0],
                                                                 match->applied->Params()[1]->TsType()));
                EXPECT_TRUE(Checker()->Relation()->IsIdenticalTo(call->TsType(), match->applied->ReturnType()));
            }
            auto *copy = member->Clone(Allocator(), nullptr);
            auto copied = copy->GetComponentTypeMemberAccessors();
            EXPECT_EQ(copied[0], bindings[0]);
            EXPECT_EQ(copied[1], bindings[1]);
            copy->CleanUp();
            EXPECT_EQ(member->GetComponentTypeMemberAccessors().size(), 2);
        });
}

TEST_F(GlobalObjectTypeTest, NullishExclusionDoesNotGrantObjectMembership)
{
    InitializeChecker("nullish_exclusion_membership.ets", "");
    auto *checker = Checker();
    auto *nonNullAny = checker->GetNonNullishType(checker->GlobalAnyType());
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    parameter->SetConstraintType(checker->GlobalAnyType());
    auto *nonNullParameter = checker->GetNonNullishType(parameter);
    for (auto *type : {nonNullAny, nonNullParameter}) {
        EXPECT_TRUE(checker->Relation()->IsSubtypeOf(type, checker->GlobalAnyType()));
        EXPECT_FALSE(checker->Relation()->IsSubtypeOf(type, checker->GlobalObjectType()));
        EXPECT_FALSE(checker->Relation()->IsIdenticalTo(type, checker->GlobalObjectType()));
        EXPECT_FALSE(checker->Relation()->IsAssignableTo(type, checker->GlobalObjectType()));
        EXPECT_FALSE(checker->GetApparentType(type)->IsObjectType());
    }
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(nonNullParameter, parameter));
}

}  // namespace ark::es2panda
