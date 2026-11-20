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

#include "checker/checker.h"
#include "checker/typeCreation.h"
#include "checker/typePrinter.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/typeRelation.h"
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
    types.push_back(checker::CreateUnionType(checker, Span<checker::Type *const>(scalarMembers), false));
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
        alias->SetTargetType(checker::CreateUnionType(checker, Span<checker::Type *const>(members), false));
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
    static_assert(std::is_same_v<decltype(checker::GetTypeParameterBound(borrowed)), checker::Type const *>);
    EXPECT_EQ(checker::GetTypeParameterBound(borrowed), nullptr);
    // Reference-to-primitive subtyping is already a stable negative result.
    // Assignment must still record its dependency on the unfinished bound.
    EXPECT_EQ(checker->Relation()->GetAssignmentResult(first, checker->GlobalLongType()),
              checker::AssignmentResult::REJECTED);
    second->SetConstraintType(checker->GlobalIntBuiltinType());
    EXPECT_EQ(checker::GetTypeParameterBound(borrowed), checker->GlobalIntBuiltinType());
    EXPECT_EQ(checker->Relation()->GetAssignmentResult(first, checker->GlobalLongType()),
              checker::AssignmentResult::ACCEPTED);
    auto *cycle = create();
    auto *other = create();
    cycle->SetConstraintType(other);
    other->SetConstraintType(cycle);
    EXPECT_EQ(checker::GetTypeParameterBound(cycle), nullptr);
}

}  // namespace ark::es2panda
