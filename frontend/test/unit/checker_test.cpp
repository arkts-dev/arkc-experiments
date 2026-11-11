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
