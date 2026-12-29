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
#include "checker/semanticAnalyzer.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/base/methodDefinition.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "parser/parser.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "test/utils/checker_test.h"
#include "util/diagnostic.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"

#include <gtest/gtest.h>
#include <initializer_list>

using GlobalObjectTypeTest = test::utils::CheckerTest;

namespace ark::es2panda {

TEST_F(GlobalObjectTypeTest, GeneratedInterfaceMethodsUseTheirDeclarationContext)
{
    bool checked = false;
    InitializeChecker(
        "generated_interface_context.ets", R"(
        class Requester {}
        interface GeneratedOwner<T> {
            identity(value: T): T { return value; }
        }
    )",
        [&](public_lib::Context *context) {
            auto *declaration = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
                return node->IsTSInterfaceDeclaration() &&
                       node->AsTSInterfaceDeclaration()->Id()->Name() == "GeneratedOwner";
            });
            ASSERT_NE(declaration, nullptr);
            auto *owner = declaration->AsTSInterfaceDeclaration();
            auto *type = owner->TsType()->AsObjectType();
            auto *checker = context->GetChecker();
            auto *binder = checker->Binder();
            auto *requester = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
                return node->IsClassDefinition() && node->AsClassDefinition()->Ident()->Name() == "Requester";
            });
            ASSERT_NE(requester, nullptr);
            auto *callerScope = requester->AsClassDefinition()->Scope();
            checker::ScopeContext caller(checker, callerScope);
            auto *callerFlow = &checker->Analyzer().State();
            auto scope = varbinder::LexicalScope<varbinder::Scope>::Enter(binder, owner->Scope());
            for (auto const *source : {"generatedDefault(value: T): T { return this.identity(value); }",
                                       "generatedAbstract(value: T): T;"}) {
                SCOPED_TRACE(source);
                auto *method = context->parser->ParseMethodFragment(source);
                ASSERT_NE(method, nullptr);
                method->SetParent(owner->Body());
                owner->Body()->Body().push_back(method);
                compiler::CheckLoweredNode(binder, checker, method);
                ASSERT_FALSE(checker->IsAnyError()) << GetAnyError().Message();
                ASSERT_NE(method->Function()->Signature(), nullptr);
                EXPECT_EQ(method->Function()->Scope()->Name(), owner->InternalName());
                EXPECT_EQ(method->Function()->Scope()->DeclaringProgram(), context->parserProgram);
                auto *signature = method->Function()->Signature();
                EXPECT_EQ(signature->Owner()->GetDeclNode(), owner);
                EXPECT_TRUE(checker->Relation()->IsIdenticalTo(signature->ReturnType(), type->TypeArguments().front()));
                EXPECT_TRUE(checker->Relation()->IsIdenticalTo(signature->Params().front()->TsType(),
                                                               type->TypeArguments().front()));
                EXPECT_EQ(checker->Scope(), callerScope);
                EXPECT_EQ(&checker->Analyzer().State(), callerFlow);
            }
            owner->IterateRecursively([](ir::AstNode *parent) {
                parent->Iterate([parent](ir::AstNode *child) { EXPECT_EQ(child->Parent(), parent); });
            });
            checked = true;
        });
    EXPECT_TRUE(checked);
}
}  // namespace ark::es2panda
