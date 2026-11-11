/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

#include <gtest/gtest.h>
#include <string>
#include "ir/base/scriptFunction.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "test/utils/ast_verifier_test.h"
#include <vector>
#include "checker/ets/castingContext.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/types/ets/etsArrayType.h"
#include "checker/types/ets/etsResizableArrayType.h"
#include "checker/types/ets/etsTupleType.h"
#include "checker/types/ets/etsTypeAliasType.h"
#include "checker/types/ets/etsTypeParameter.h"
#include "ir/expressions/conditionalExpression.h"
#include "checker/types/ets/intType.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/nullLiteral.h"
#include "test/utils/checker_test.h"

using CheckerTest = test::utils::CheckerTest;

namespace ark::es2panda {

static checker::RelationHolder::RelationKey RelationKey(checker::ETSChecker *checker, checker::Type *source,
                                                        checker::Type *target, checker::TypeRelationFlag flags)
{
    return {checker::RelationHolder::MakeTypePair(source->Id(), target->Id()), flags,
            static_cast<uint32_t>(checker->Context().Status())};
}

TEST_F(CheckerTest, RelationIdentityDoesNotPersistIgnoredTypeArguments)
{
    InitializeChecker("relation_modes.ets", "function main() {}");
    auto *relation = Checker()->Relation();
    auto *ints = Checker()->CreateETSResizableArrayType(Checker()->GlobalIntBuiltinType());
    auto *doubles = Checker()->CreateETSResizableArrayType(Checker()->GlobalDoubleBuiltinType());

    relation->SetFlags(checker::TypeRelationFlag::IGNORE_TYPE_PARAMETERS);
    EXPECT_TRUE(relation->IsIdenticalTo(ints, doubles));
    relation->SetFlags(checker::TypeRelationFlag::NONE);
    EXPECT_FALSE(relation->IsIdenticalTo(ints, doubles));
    EXPECT_FALSE(relation->IsIdenticalTo(doubles, ints));
    relation->SetFlags(checker::TypeRelationFlag::IGNORE_TYPE_PARAMETERS);
    EXPECT_TRUE(relation->IsIdenticalTo(doubles, ints));
    relation->SetFlags(checker::TypeRelationFlag::NONE);
    auto const *ordinary = Checker()->IdenticalResults().Find(
        RelationKey(Checker(), ints, doubles, checker::TypeRelationFlag::NONE));
    auto const *erased = Checker()->IdenticalResults().Find(
        RelationKey(Checker(), ints, doubles, checker::TypeRelationFlag::IGNORE_TYPE_PARAMETERS));
    ASSERT_NE(ordinary, nullptr);
    ASSERT_NE(erased, nullptr);
    EXPECT_EQ(ordinary->result, checker::RelationResult::FALSE);
    EXPECT_EQ(erased->result, checker::RelationResult::TRUE);
}

TEST_F(CheckerTest, RelationCachesRetainPrimitiveWideningFacts)
{
    class ObservedIntType final : public checker::IntType {
    public:
        bool AssignmentSource(checker::TypeRelation *relation, checker::Type *target) override
        {
            ++assignmentCalls;
            return IntType::AssignmentSource(relation, target);
        }

        size_t assignmentCalls {0};
    };
    auto *relation = Checker()->Relation();
    auto *integer = Allocator()->New<ObservedIntType>();
    auto *wide = Checker()->GlobalLongType();
    auto const key = RelationKey(Checker(), integer, wide, checker::TypeRelationFlag::NONE);
    EXPECT_TRUE(relation->IsAssignableTo(integer, wide));
    EXPECT_EQ(integer->assignmentCalls, 1U);
    auto const *entry = Checker()->AssignableResults().Find(key);
    ASSERT_NE(entry, nullptr);
    EXPECT_EQ(entry->result, checker::RelationResult::TRUE);
    relation->Result(false);
    EXPECT_TRUE(relation->IsAssignableTo(integer, wide));
    EXPECT_EQ(integer->assignmentCalls, 1U);
    EXPECT_FALSE(relation->IsAssignableTo(wide, integer));

    relation->SetFlags(checker::TypeRelationFlag::IN_ASSIGNMENT_CONTEXT);
    EXPECT_TRUE(relation->IsAssignableTo(integer, wide));
    EXPECT_EQ(integer->assignmentCalls, 2U);
    EXPECT_EQ(Checker()->AssignableResults().Find(RelationKey(Checker(), integer, wide,
                                                             checker::TypeRelationFlag::IN_ASSIGNMENT_CONTEXT)),
              nullptr);
    relation->SetFlags(checker::TypeRelationFlag::NONE);
}

TEST_F(CheckerTest, RelationCachesPartitionCheckerBridgeStatus)
{
    InitializeChecker("relation_bridge_status.ets", "function main() {}");
    auto *relation = Checker()->Relation();
    auto *objects =
        Checker()->CreateETSTupleType(std::vector<checker::Type *> {Checker()->GlobalETSObjectType()}, false);
    auto *integers =
        Checker()->CreateETSTupleType(std::vector<checker::Type *> {Checker()->GlobalIntBuiltinType()}, false);
    auto const ordinaryKey = RelationKey(Checker(), objects, integers, checker::TypeRelationFlag::NONE);
    EXPECT_FALSE(relation->IsSupertypeOf(objects, integers));
    EXPECT_FALSE(relation->IsAssignableTo(integers, objects));
    {
        checker::SavedCheckerContextStatus const bridge(&Checker()->Context(), checker::CheckerStatus::IN_BRIDGE_TEST);
        EXPECT_TRUE(relation->IsSupertypeOf(objects, integers));
        EXPECT_TRUE(relation->IsAssignableTo(integers, objects));
        auto const *entry = Checker()->SupertypeResults().Find(
            RelationKey(Checker(), objects, integers, checker::TypeRelationFlag::NONE));
        ASSERT_NE(entry, nullptr);
        EXPECT_EQ(entry->result, checker::RelationResult::TRUE);
    }
    EXPECT_FALSE(relation->IsSupertypeOf(objects, integers));
    EXPECT_FALSE(relation->IsAssignableTo(integers, objects));
    auto const *entry = Checker()->SupertypeResults().Find(ordinaryKey);
    ASSERT_NE(entry, nullptr);
    EXPECT_EQ(entry->result, checker::RelationResult::FALSE);
}

TEST_F(CheckerTest, CachedUncheckedCastReplaysItsOutput)
{
    auto *relation = Checker()->Relation();
    auto *source = Allocator()->New<checker::ETSArrayType>(Checker()->GlobalETSNullType());
    auto *target = Allocator()->New<checker::ETSArrayType>(Checker()->GlobalETSUndefinedType());
    auto *firstNode = Allocator()->New<ir::NullLiteral>();
    auto *secondNode = Allocator()->New<ir::NullLiteral>();
    auto const flags = checker::TypeRelationFlag::IN_CASTING_CONTEXT;
    relation->SetNode(firstNode);
    relation->SetFlags(flags);
    EXPECT_TRUE(relation->IsCastableTo(source, target));
    EXPECT_TRUE(relation->UncheckedCast());
    auto const *entry = Checker()->UncheckedCastableResult().Find(RelationKey(Checker(), source, target, flags));
    ASSERT_NE(entry, nullptr);
    EXPECT_EQ(entry->result, checker::RelationResult::TRUE);

    relation->SetNode(secondNode);
    relation->SetFlags(flags);
    relation->Result(false);
    EXPECT_TRUE(relation->IsCastableTo(source, target));
    EXPECT_TRUE(relation->UncheckedCast());
    EXPECT_EQ(relation->GetNode(), secondNode);
    relation->SetNode(nullptr);
    relation->SetFlags(checker::TypeRelationFlag::NONE);
}

TEST_F(CheckerTest, ConversionOutcomesDoNotOverwriteCallerState)
{
    auto *relation = Checker()->Relation();
    auto *outerNode = Allocator()->New<ir::Identifier>(Allocator());
    auto *node = Allocator()->New<ir::NullLiteral>();
    auto *nullType = Checker()->GlobalETSNullType();
    auto *undefinedType = Checker()->GlobalETSUndefinedType();
    auto const outerFlags = checker::TypeRelationFlag::NO_RETURN_TYPE_CHECK;
    relation->SetNode(outerNode);
    relation->SetFlags(outerFlags);
    relation->Result(checker::RelationResult::ERROR);

    checker::AssignmentContext const assignment(relation, node, nullType, nullType, node->Start());
    EXPECT_TRUE(assignment.IsAssignable());
    EXPECT_EQ(relation->GetNode(), outerNode);
    EXPECT_EQ(relation->GetTypeRelationFlags(), outerFlags);
    EXPECT_TRUE(relation->IsError());

    checker::AssignmentContext const rejection(relation, node, nullType, undefinedType, node->Start());
    EXPECT_FALSE(rejection.IsAssignable());
    EXPECT_EQ(relation->GetNode(), outerNode);
    EXPECT_EQ(relation->GetTypeRelationFlags(), outerFlags);
    EXPECT_TRUE(relation->IsError());

    auto *arrayType = Allocator()->New<checker::ETSArrayType>(nullType);
    auto *arrayNode = Allocator()->New<ir::ArrayExpression>(ArenaVector<ir::Expression *>(Allocator()->Adapter()),
                                                          Allocator());
    checker::AssignmentContext const arrayAssignment(relation, arrayNode, arrayType, arrayType, arrayNode->Start());
    EXPECT_TRUE(arrayAssignment.IsAssignable());
    EXPECT_EQ(relation->GetNode(), outerNode);
    EXPECT_EQ(relation->GetTypeRelationFlags(), outerFlags);
    EXPECT_TRUE(relation->IsError());

    checker::InvocationContext const invocation(relation, node, nullType, nullType, node->Start(), std::nullopt);
    EXPECT_TRUE(invocation.IsInvocable());
    EXPECT_FALSE(invocation.HasError());
    EXPECT_EQ(relation->GetNode(), outerNode);
    EXPECT_EQ(relation->GetTypeRelationFlags(), outerFlags);
    EXPECT_TRUE(relation->IsError());

    checker::CastingContext const cast(relation, diagnostic::TRIVIAL_CAST, {},
                                       {node, nullType, nullType, node->Start()});
    EXPECT_TRUE(cast.IsCastable());
    EXPECT_TRUE(cast.TrivialCast());
    EXPECT_EQ(relation->GetNode(), outerNode);
    EXPECT_EQ(relation->GetTypeRelationFlags(), outerFlags);
    EXPECT_TRUE(relation->IsError());

    relation->SetNode(nullptr);
    relation->SetFlags(checker::TypeRelationFlag::NONE);
    relation->Result(false);
    EXPECT_FALSE(relation->InAssignmentContext());
    {
        checker::TypeRelationContext const assignmentMode(relation, node,
                                                          checker::TypeRelationFlag::IN_ASSIGNMENT_CONTEXT);
        EXPECT_TRUE(relation->InAssignmentContext());
        checker::InvocationContext const nested(relation, node, nullType, nullType, node->Start(), std::nullopt);
        EXPECT_TRUE(nested.IsInvocable());
        EXPECT_TRUE(relation->InAssignmentContext());
        EXPECT_EQ(relation->GetNode(), node);
        EXPECT_FALSE(relation->IsTrue());
    }
    EXPECT_EQ(relation->GetNode(), nullptr);
    EXPECT_FALSE(relation->InAssignmentContext());
    EXPECT_FALSE(relation->IsTrue());
}

TEST_F(CheckerTest, RelationRechecksNestedInferenceAndConstraints)
{
    auto *relation = Checker()->Relation();
    auto *nullType = Checker()->GlobalETSNullType();
    auto *undefinedType = Checker()->GlobalETSUndefinedType();
    auto *parameter = Allocator()->New<checker::ETSTypeParameter>(nullptr, nullType);
    auto *provisionalArray = Allocator()->New<checker::ETSArrayType>(parameter);
    auto *undefinedArray = Allocator()->New<checker::ETSArrayType>(undefinedType);

    parameter->SetUnderInference(true);
    EXPECT_TRUE(relation->IsSupertypeOf(undefinedArray, provisionalArray));
    parameter->SetUnderInference(false);
    EXPECT_FALSE(relation->IsSupertypeOf(undefinedArray, provisionalArray));
    parameter->SetConstraintType(undefinedType);
    EXPECT_TRUE(relation->IsSupertypeOf(undefinedArray, provisionalArray));
    parameter->SetConstraintType(nullType);
    EXPECT_FALSE(relation->IsSupertypeOf(undefinedArray, provisionalArray));
}

TEST_F(CheckerTest, RelationRechecksInferenceAfterNegativeResult)
{
    auto *relation = Checker()->Relation();
    auto *parameter = Allocator()->New<checker::ETSTypeParameter>(nullptr, Checker()->GlobalETSNullType());
    auto *dependent = Allocator()->New<checker::ETSArrayType>(parameter);
    auto *undefinedArray = Allocator()->New<checker::ETSArrayType>(Checker()->GlobalETSUndefinedType());
    EXPECT_FALSE(relation->IsSupertypeOf(undefinedArray, dependent));
    parameter->SetUnderInference(true);
    EXPECT_TRUE(relation->IsSupertypeOf(undefinedArray, dependent));
    parameter->SetUnderInference(false);
    EXPECT_FALSE(relation->IsSupertypeOf(undefinedArray, dependent));
}

TEST_F(CheckerTest, RelationDoesNotPublishIncompleteAliasDependencies)
{
    auto *relation = Checker()->Relation();
    auto *alias = Checker()->CreateETSTypeAliasType("Pending", nullptr, true);
    auto *pendingArray = Allocator()->New<checker::ETSArrayType>(alias);
    auto *nullArray = Allocator()->New<checker::ETSArrayType>(Checker()->GlobalETSNullType());
    EXPECT_FALSE(relation->IsIdenticalTo(nullArray, pendingArray));
    EXPECT_FALSE(relation->IsSupertypeOf(nullArray, pendingArray));
    alias->SetTargetType(Checker()->GlobalETSNullType());
    EXPECT_TRUE(relation->IsIdenticalTo(nullArray, pendingArray));
    EXPECT_TRUE(relation->IsSupertypeOf(nullArray, pendingArray));
}

TEST_F(CheckerTest, RelationDoesNotPublishDependentRecursiveProof)
{
    InitializeChecker("relation_recursive_proof.ets", "function main() {}");
    auto makeAlias = [this](util::StringView name) {
        return Checker()->CreateETSTypeAliasType(name, Allocator()->New<ir::Identifier>(Allocator()), true);
    };
    auto *a = makeAlias("A");
    auto *b = makeAlias("B");
    auto *c = makeAlias("C");
    auto *d = makeAlias("D");
    c->SetTargetType(Allocator()->New<checker::ETSArrayType>(a));
    d->SetTargetType(Allocator()->New<checker::ETSArrayType>(b));
    a->SetTargetType(
        Checker()->CreateETSTupleType(std::vector<checker::Type *> {c, Checker()->GlobalETSNullType()}, false));
    b->SetTargetType(
        Checker()->CreateETSTupleType(std::vector<checker::Type *> {d, Checker()->GlobalETSUndefinedType()}, false));

    auto *relation = Checker()->Relation();
    // C/D provisionally close the A/B cycle before the second tuple elements reject A/B.
    EXPECT_FALSE(relation->IsIdenticalTo(a, b));
    EXPECT_FALSE(relation->IsIdenticalTo(c, d));
    EXPECT_FALSE(relation->IsIdenticalTo(d, c));
}

TEST_F(CheckerTest, AliasUnionAssignmentReplaysEnumChildAnnotations)
{
    InitializeChecker("relation_enum_annotations.ets",
                      "enum First { V = 'a' } enum Second { V = 'b' } function main() {}");
    auto *first = FindClassType(Program()->VarBinder()->AsETSBinder(), "First");
    auto *second = FindClassType(Program()->VarBinder()->AsETSBinder(), "Second");
    ASSERT_NE(first, nullptr);
    ASSERT_NE(second, nullptr);
    ASSERT_TRUE(first->IsETSEnumType());
    ASSERT_TRUE(second->IsETSEnumType());
    auto *both = Checker()->CreateETSUnionType(std::vector<checker::Type *> {first, second});
    ASSERT_TRUE(both->IsETSUnionType());
    auto *alias = Checker()->CreateETSTypeAliasType("Both", nullptr, true);
    alias->SetTargetType(both);
    auto *target = Checker()->GlobalBuiltinETSStringType();
    auto *relation = Checker()->Relation();
    relation->SetNode(nullptr);
    relation->SetFlags(checker::TypeRelationFlag::NONE);
    // Even a query without an expression must not publish a fact that skips a later conversion effect.
    EXPECT_TRUE(relation->IsAssignableTo(alias, target));
    for (size_t i = 0; i < 2U; ++i) {
        auto *left = Allocator()->New<ir::Identifier>(Allocator());
        auto *right = Allocator()->New<ir::Identifier>(Allocator());
        left->SetTsType(first);
        right->SetTsType(second);
        auto *conditional = Allocator()->New<ir::ConditionalExpression>(
            Allocator()->New<ir::NullLiteral>(), left, right);
        conditional->SetTsType(both);
        relation->SetNode(conditional);
        EXPECT_TRUE(relation->IsAssignableTo(alias, target));
        EXPECT_TRUE(left->HasAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF));
        EXPECT_TRUE(right->HasAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF));
        EXPECT_FALSE(conditional->HasAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF));
    }
    relation->SetNode(nullptr);
}

TEST_F(CheckerTest, AliasCastDoesNotCacheAwayEnumDiagnostics)
{
    InitializeChecker("relation_enum_diagnostics.ets", "enum Value { V = 'a' } function main() {}");
    auto *value = FindClassType(Program()->VarBinder()->AsETSBinder(), "Value");
    ASSERT_NE(value, nullptr);
    ASSERT_TRUE(value->IsETSEnumType());
    auto *alias = Checker()->CreateETSTypeAliasType("Alias", nullptr, true);
    alias->SetTargetType(value);
    auto *relation = Checker()->Relation();
    auto &diagnostics = Checker()->DiagnosticEngine();
    auto const before = diagnostics.Save()[util::DiagnosticType::SEMANTIC];
    for (size_t i = 0; i < 2U; ++i) {
        auto *node = Allocator()->New<ir::Identifier>(Allocator());
        node->SetTsType(value);
        node->SetStart(lexer::SourcePosition {Program()});
        relation->SetNode(node);
        relation->SetFlags(checker::TypeRelationFlag::IN_CASTING_CONTEXT);
        EXPECT_TRUE(relation->IsCastableTo(alias, Checker()->GlobalBuiltinETSStringType()));
        EXPECT_EQ(diagnostics.Save()[util::DiagnosticType::SEMANTIC], before + i + 1U);
    }
    relation->SetNode(nullptr);
    relation->SetFlags(checker::TypeRelationFlag::NONE);
}

TEST_F(CheckerTest, RelationRechecksConstraintReadByVoidBoundary)
{
    auto *relation = Checker()->Relation();
    auto *parameter = Allocator()->New<checker::ETSTypeParameter>(nullptr, Checker()->GlobalETSNullType());
    auto *dependent = Allocator()->New<checker::ETSArrayType>(parameter);
    auto *voidArray = Allocator()->New<checker::ETSArrayType>(Checker()->GlobalVoidType());
    EXPECT_FALSE(relation->IsSupertypeOf(voidArray, dependent));
    parameter->SetConstraintType(Checker()->GlobalETSUndefinedType());
    EXPECT_TRUE(relation->IsSupertypeOf(voidArray, dependent));
    parameter->SetConstraintType(Checker()->GlobalETSNullType());
    EXPECT_FALSE(relation->IsSupertypeOf(voidArray, dependent));
}

TEST_F(CheckerTest, RelationStillReusesIndependentCompositeProofs)
{
    class ObservedArrayType final : public checker::ETSArrayType {
    public:
        explicit ObservedArrayType(checker::Type *element) : ETSArrayType(element) {}
        void Identical(checker::TypeRelation *relation, checker::Type *other) override
        {
            ++identityCalls;
            ETSArrayType::Identical(relation, other);
        }
        size_t identityCalls {0};
    };
    auto *left = Allocator()->New<checker::ETSArrayType>(Checker()->GlobalETSNullType());
    auto *right = Allocator()->New<ObservedArrayType>(Checker()->GlobalETSNullType());
    EXPECT_TRUE(Checker()->Relation()->IsIdenticalTo(left, right));
    EXPECT_EQ(right->identityCalls, 1U);
    EXPECT_TRUE(Checker()->Relation()->IsIdenticalTo(left, right));
    EXPECT_EQ(right->identityCalls, 1U);
}

}  // namespace ark::es2panda

using LambdaReturnCollectionTest = test::utils::AstVerifierTest;

TEST_F(LambdaReturnCollectionTest, LambdaReturnCollectionDoesNotGrowWithRejectedOverloads)
{
    for (size_t rejected : {0U, 1U, 8U, 32U}) {
        std::string source;
        for (size_t i = 0; i < rejected; ++i) {
            auto tag = "Tag" + std::to_string(i);
            source += "class " + tag + " {}\n";
            source += "function choose(cb: (x: int) => int, tag: " + tag +
                      "): int { return cb(1); }\n";
        }
        source += R"(
function choose(cb: (x: int) => int, tag: string): int { return cb(2); }
function main(): void { choose((x: int) => { return x + 1; }, "ok"); }
)";
        CONTEXT(ES2PANDA_STATE_CHECKED, source.c_str())
        {
            size_t lambdas = 0;
            GetAst()->IterateRecursively([&lambdas](ir_alias::AstNode *node) {
                if (node->IsArrowFunctionExpression()) {
                    ++lambdas;
                    EXPECT_EQ(node->AsArrowFunctionExpression()->Function()->ReturnStatements().size(), 1U);
                }
            });
            EXPECT_EQ(lambdas, 1U) << "rejected candidates: " << rejected;
        }
    }
}
