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
#include "checker/typeErasure.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/signature.h"
#include "compiler/lowering/ets/methodBridgesLowering.h"
#include "compiler/tir/build.h"
#include "compiler/tir/value.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "test/utils/checker_test.h"

#include <algorithm>
#include <cstddef>
#include <gtest/gtest.h>
#include <string>
#include <utility>

using MethodBridgeTest = test::utils::CheckerTest;

namespace ark::es2panda {

TEST_F(MethodBridgeTest, RecursiveBoundsBelongToTheBridgeBinderScope)
{
    bool visited = false;
    InitializeChecker("bridge_binders.ets", R"(
        interface Self<T> { compare(value: T): int; }
        interface Entry<T> {
            read<U extends Self<U>, V extends U = U>(value: T, item: V): V;
        }
        class Reader implements Entry<int> {
            read<X extends Self<X>, Y extends X = X>(value: int, item: Y): Y { return item; }
        }
    )",
                      [&](public_lib::Context *context) {
                          auto *checker = context->GetChecker();
                          ASSERT_FALSE(checker->IsAnyError()) << GetAnyError().Message();
                          auto *owner = FindClassType(checker->Binder(), "Reader")->AsObjectType();
                          auto *definition = owner->GetDeclNode()->AsClassDefinition();
                          auto *source = owner->InstanceMethods(checker).at("read")->TsType()->AsMethodType();
                          auto *original = source->CallSignatures().front();
                          ASSERT_EQ(original->TypeParams().size(), 2U);
                          auto *originalFirst = original->TypeParams()[0]->AsTypeParameter();
                          auto *originalSecond = original->TypeParams()[1]->AsTypeParameter();
                          auto *originalBound = originalFirst->GetConstraintType();

                          compiler::MethodBridgesPhase phase;
                          ASSERT_TRUE(phase.Apply(context));
                          ASSERT_FALSE(checker->IsAnyError()) << GetAnyError().Message();
                          EXPECT_EQ(originalFirst->GetConstraintType(), originalBound);
                          ASSERT_TRUE(originalBound->IsObjectType());
                          ASSERT_EQ(originalBound->AsObjectType()->TypeArguments().size(), 1U);
                          EXPECT_EQ(originalBound->AsObjectType()->TypeArguments()[0], originalFirst);
                          EXPECT_EQ(originalSecond->GetConstraintType(), originalFirst);
                          EXPECT_EQ(originalSecond->GetDefaultType(), originalFirst);
                          EXPECT_EQ(owner->InstanceMethods(checker).at("read")->TsType(), source);

                          std::size_t bridges = 0;
                          for (auto *member : definition->Body()) {
                              if (!member->IsMethodDefinition() ||
                                  member->AsMethodDefinition()->BridgeDeclaration() == nullptr) {
                                  continue;
                              }
                              ++bridges;
                              auto *function = member->AsMethodDefinition()->Function();
                              auto const &parameters = function->Signature()->TypeParams();
                              ASSERT_EQ(parameters.size(), 2U);
                              ASSERT_NE(function->TypeParams(), nullptr);
                              auto *first = parameters[0]->AsTypeParameter();
                              auto *second = parameters[1]->AsTypeParameter();
                              EXPECT_EQ(first->GetDeclNode(), function->TypeParams()->Params()[0]);
                              EXPECT_EQ(second->GetDeclNode(), function->TypeParams()->Params()[1]);
                              EXPECT_NE(first->GetDeclNode(), originalFirst->GetDeclNode());
                              ASSERT_TRUE(first->GetConstraintType()->IsObjectType());
                              auto const &arguments = first->GetConstraintType()->AsObjectType()->TypeArguments();
                              ASSERT_EQ(arguments.size(), 1U);
                              ASSERT_TRUE(arguments[0]->IsTypeParameter());
                              EXPECT_EQ(arguments[0]->AsTypeParameter()->GetDeclNode(), first->GetDeclNode());
                              EXPECT_EQ(second->GetConstraintType(), first);
                              EXPECT_EQ(second->GetDefaultType(), first);
                              auto *body = context->bodies.at(function);
                              auto *result = std::get<tir::Return>(body->code.statements.back()).value;
                              auto const &call = result->As<tir::Call>();
                              auto *target = call.site.target;
                              EXPECT_EQ(target->Function(), original->Function());
                              ASSERT_EQ(call.inputs.size(), 3U);
                              auto *argument = call.inputs[2]->As<tir::Cast>().type;
                              EXPECT_EQ(argument, second);
                              EXPECT_EQ(target->Params()[1]->TsType(), second);
                              EXPECT_EQ(target->ReturnType(), second);
                          }
                          EXPECT_EQ(bridges, 1U);
                          definition->IterateRecursively([](ir::AstNode *node) {
                              node->Iterate([&](ir::AstNode *child) { EXPECT_EQ(child->Parent(), node); });
                          });
                          visited = true;
                      });
    EXPECT_TRUE(visited);
}

TEST_F(MethodBridgeTest, InterfaceBridgesKeepSourceGroupsAndInheritedBodies)
{
    bool visited = false;
    InitializeChecker(
        "interface_binders.ets", R"(
        interface Self<T> { compare(value: T): int; }
        interface Input<T> {
            read<U extends Self<U>, V extends U = U>(value: T, item: V): V;
        }
        interface Specialized extends Input<int> {
            read<X extends Self<X>, Y extends X = X>(value: int, item: Y): Y { return item; }
        }
        class Reader implements Specialized {
            read<A extends Self<A>, B extends A = A>(value: int, item: B): B { return item; }
        }
        class Child extends Reader {
            read<P extends Self<P>, Q extends P = P>(value: int, item: Q): Q { return item; }
        }
    )",
        [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            ASSERT_FALSE(checker->IsAnyError()) << GetAnyError().Message();
            auto const &interfaces = context->parserProgram->Records().InterfaceDeclarations();
            auto found = std::find_if(interfaces.begin(), interfaces.end(),
                                      [](auto *declaration) { return declaration->Id()->Name() == "Specialized"; });
            ASSERT_NE(found, interfaces.end());
            auto *definition = *found;
            ASSERT_NE(definition->TsType(), nullptr);
            auto *owner = definition->TsType()->AsObjectType();
            auto *source = owner->InstanceMethods(checker).at("read")->TsType()->AsMethodType();
            ASSERT_EQ(source->CallSignatures().size(), 1U);
            auto *original = source->CallSignatures().front();
            compiler::MethodBridgesPhase phase;
            ASSERT_TRUE(phase.Apply(context));
            ASSERT_FALSE(checker->IsAnyError()) << GetAnyError().Message();
            EXPECT_EQ(owner->InstanceMethods(checker).at("read")->TsType(), source);
            EXPECT_EQ(source->CallSignatures().front(), original);
            ir::MethodDefinition *adapter = nullptr;
            for (auto *member : definition->Body()->Body()) {
                if (!member->IsMethodDefinition() || member->AsMethodDefinition()->Bridge() == nullptr) {
                    continue;
                }
                auto *method = member->AsMethodDefinition();
                EXPECT_EQ(method->Function()->Signature()->Owner()->GetDeclNode(), definition);
                EXPECT_EQ(method->Id()->Name(), "read");
                ASSERT_EQ(adapter, nullptr);
                adapter = method;
            }
            ASSERT_NE(adapter, nullptr);
            EXPECT_EQ(adapter->Bridge()->implementation, original);
            auto *body = context->bodies.at(adapter->Function());
            auto *result = std::get<tir::Return>(body->code.statements.back()).value;
            auto const &call = result->As<tir::Call>();
            EXPECT_EQ(call.site.kind, tir::CallSite::Kind::VIRTUAL);
            EXPECT_EQ(call.site.target->Function(), original->Function());
            for (auto name : {"Reader", "Child"}) {
                auto *type = FindClassType(checker->Binder(), name)->AsObjectType();
                EXPECT_EQ(type->InstanceMethods(checker).at("read")->TsType()->AsMethodType()->CallSignatures().size(),
                          1U);
                std::size_t generated = 0;
                for (auto *member : type->GetDeclNode()->AsClassDefinition()->Body()) {
                    if (member->IsMethodDefinition() && member->AsMethodDefinition()->Bridge() != nullptr) {
                        ++generated;
                    }
                }
                EXPECT_EQ(generated, 0U) << name;
            }
            definition->IterateRecursively([](ir::AstNode *node) {
                node->Iterate([&](ir::AstNode *child) { EXPECT_EQ(child->Parent(), node); });
            });
            visited = true;
        });
    EXPECT_TRUE(visited);
}

TEST_F(MethodBridgeTest, VerifyAdapterOperandsBeforeEmission)
{
    bool visited = false;
    InitializeChecker("bridge_operands.ets", R"(
        interface Source { read(): Object; }
        class Reader implements Source { read(): string { return "ok"; } }
    )", [&](public_lib::Context *context) {
        auto *checker = context->GetChecker();
        ASSERT_FALSE(checker->IsAnyError()) << GetAnyError().Message();
        compiler::MethodBridgesPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ASSERT_EQ(context->bodies.size(), 1U);
        auto const &[function, body] = *context->bodies.begin();
        auto *relation = checker->Relation();
        ASSERT_TRUE(tir::VerifyBody(relation, function, *body));
        auto *result = std::get<tir::Return>(body->code.statements.back()).value;
        auto const &call = result->As<tir::Call>();
        EXPECT_FALSE(tir::VerifyBody(relation, call.site.target->Function(), *body));
        ArenaVector<tir::Value const *> empty(context->Allocator()->Adapter());
        auto *missingReceiver = tir::ValueBuilder(context, function).CreateCall(call.site, std::move(empty));
        auto invalid = body->code;
        std::get<tir::Return>(invalid.statements.back()).value = missingReceiver;
        EXPECT_FALSE(tir::VerifyBody(relation, function, invalid));
        visited = true;
    });
    EXPECT_TRUE(visited);
}

TEST_F(MethodBridgeTest, RuntimeDescriptorComparesEmittedSlots)
{
    using RuntimeType = checker::RuntimeType;
    RuntimeType source {RuntimeType::Kind::ARRAY};
    source.name = util::StringView("{Uapi/A,api/B}[]");
    auto imported = source;
    imported.name = util::StringView("{Uapi.A,api.B}[]");
    EXPECT_TRUE(source.SameDescriptor(imported));
    imported.name = util::StringView("{Uapi.A,api.C}[]");
    EXPECT_FALSE(source.SameDescriptor(imported));
    imported.name = util::StringView("{Uapi.A,api.B}[][]");
    EXPECT_FALSE(source.SameDescriptor(imported));
}

TEST_F(MethodBridgeTest, ExistingClassEntriesDoNotNeedInterfaceHelpers)
{
    bool visited = false;
    InitializeChecker("covered_bridge.ets", R"(
        class A {}
        class B extends A {}
        interface Input<T extends A> { read(value: T): int; }
        interface Specialized extends Input<B> { read(value: B): int { return 1; } }
        class Reader implements Specialized { read(value: B): int { return 2; } }
    )",
                      [&](public_lib::Context *context) {
                          auto *checker = context->GetChecker();
                          ASSERT_FALSE(checker->IsAnyError()) << GetAnyError().Message();
                          auto *type = FindClassType(checker->Binder(), "Reader")->AsObjectType();
                          auto *group = type->InstanceMethods(checker).at("read")->TsType();
                          compiler::MethodBridgesPhase phase;
                          ASSERT_TRUE(phase.Apply(context));
                          ASSERT_FALSE(checker->IsAnyError()) << GetAnyError().Message();
                          EXPECT_EQ(type->InstanceMethods(checker).at("read")->TsType(), group);
                          for (auto *member : type->GetDeclNode()->AsClassDefinition()->Body()) {
                              if (member->IsMethodDefinition()) {
                                  EXPECT_EQ(member->AsMethodDefinition()->Bridge(), nullptr);
                              }
                          }
                          visited = true;
                      });
    EXPECT_TRUE(visited);
}

}  // namespace ark::es2panda
