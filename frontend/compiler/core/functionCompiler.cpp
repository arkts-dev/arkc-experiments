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

#include "checker/checker.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/typeRelation.h"
#include "compiler/base/catchTable.h"
#include "compiler/base/lreference.h"
#include "compiler/core/codeGen.h"
#include "functionCompiler.h"
#include "ir/astNode.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsEnumMember.h"
#include "public/public.h"
#include "util/helpers.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

namespace ark::es2panda::compiler {

void FunctionCompiler::CompileConstructorWithExplicitSuper(CodeGen *etsg,
                                                           const ArenaVector<ir::Statement *> &statements)
{
    bool fieldsInitialized = false;
    for (const auto *stmt : statements) {
        etsg->Compile(stmt);
        if (!fieldsInitialized && stmt->IsExpressionStatement() &&
            stmt->AsExpressionStatement()->GetExpression()->IsCallExpression() &&
            stmt->AsExpressionStatement()->GetExpression()->AsCallExpression()->Callee()->IsSuperExpression()) {
            CompileInstanceFieldInitializers(etsg);
            fieldsInitialized = true;
        }
    }
    ES2PANDA_ASSERT(fieldsInitialized);
}

void FunctionCompiler::CompileSourceBlock(CodeGen *etsg, const ir::BlockStatement *block)
{
    auto *scriptFunc = etsg->RootNode()->AsScriptFunction();

    if (scriptFunc->IsEnum()) {
        // NOTE: add enum methods
    } else if (scriptFunc->IsConstructor()) {
        CompileAsConstructor(etsg, scriptFunc);
    }

    const auto &statements = block->Statements();
    etsg->SetFirstStmt(statements.empty() ? static_cast<const ir::Statement *>(block) : statements.front());

    if (scriptFunc->IsStaticBlock()) {
        CompileAsStaticBlock(etsg, block);
    } else if (scriptFunc->IsConstructor() && scriptFunc->IsExplicitSuperCall()) {
        CompileConstructorWithExplicitSuper(etsg, statements);
    } else {
        etsg->CompileStatements(statements);
    }

    if (statements.empty() || !statements.back()->IsReturnStatement()) {
        ExtendWithDefaultReturn(etsg, statements.empty() ? static_cast<const ir::AstNode *>(block) : statements.back(),
                                scriptFunc);
    }
}

void FunctionCompiler::ExtendWithDefaultReturn(CodeGen *etsg, const ir::AstNode *node,
                                               const ir::ScriptFunction *scriptFunc)
{
    if (scriptFunc->IsAsyncFunc() && etsg->Context()->config->options->IsStacklessCoros()) {
        etsg->LoadAccumulatorUndefined(node);
        etsg->ReturnAcc(node);
        return;
    }
    if (etsg->ReturnType()->IsVoidType()) {
        etsg->EmitReturnVoid(node);
        return;
    }

    if (etsg->Checker()->Relation()->IsSubtypeOf(etsg->ReturnType(), etsg->Checker()->GlobalNeverType())) {
        etsg->EmitNeverError(node);
        return;
    }

    etsg->LoadDefaultValue(node, scriptFunc->Signature()->ReturnType());
    etsg->ReturnAcc(node);
}

void FunctionCompiler::CompileAsStaticBlock(CodeGen *etsg, const ir::BlockStatement *block)
{
    const auto *classDef = etsg->ContainingObjectType()->GetDeclNode()->AsClassDefinition();

    const bool fieldsInBody = classDef->IsGlobal() && classDef->IsInitInCctor();
    bool compiledBlock = false;
    for (const auto *prop : classDef->Body()) {
        if (!classDef->IsGlobal() && prop->IsClassStaticBlock() &&
            prop->AsClassStaticBlock()->Function()->Body() == block) {
            etsg->CompileStatements(block->Statements());
            compiledBlock = true;
        }
        if (!fieldsInBody && prop->IsClassProperty() && prop->HasAnyModifier(ir::ModifierFlags::STATIC) &&
            prop->AsClassProperty()->Value() != nullptr) {
            etsg->Compile(prop->AsClassProperty());
        }
    }
    if (!compiledBlock) {
        etsg->CompileStatements(block->Statements());
    }
}

void FunctionCompiler::CompileInstanceFieldInitializers(CodeGen *etsg)
{
    if (etsg->RootNode()->AsScriptFunction()->IsExplicitThisCall()) {
        return;
    }

    const auto *classDef = etsg->ContainingObjectType()->GetDeclNode()->AsClassDefinition();

    for (const auto *prop : classDef->Body()) {
        if (prop->IsClassProperty() && !prop->HasAnyModifier(ir::ModifierFlags::STATIC)) {
            etsg->Compile(prop->AsClassProperty());
        }
    }
}

void FunctionCompiler::CompileAsConstructor(CodeGen *etsg, const ir::ScriptFunction *scriptFunc)
{
    ES2PANDA_ASSERT(!scriptFunc->IsImplicitSuperCallNeeded());
    ES2PANDA_ASSERT(!scriptFunc->IsExplicitThisCall() || !scriptFunc->IsExplicitSuperCall());

    if (scriptFunc->IsExplicitSuperCall()) {
        return;
    }

    CompileInstanceFieldInitializers(etsg);
}

void FunctionCompiler::CompileFunction(CodeGen *etsg)
{
    const auto *decl = etsg->RootNode()->AsScriptFunction();
    if (decl->HasAnyModifier(ir::ModifierFlags::DECLARE) || decl->IsExternal()) {
        return;  // such methods should've been filtered in advance
    }
    if (decl->Signature()->Owner()->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        return;  // AST inconsistency!
    }
    for (auto *param : decl->Signature()->Params()) {
        if (etsg->Checker()->Relation()->IsSubtypeOf(param->TsType(), etsg->Checker()->GlobalNeverType())) {
            etsg->EmitNeverError(decl);
            return;
        }
    }
    if (auto *const body = decl->Body(); body != nullptr && body->IsBlockStatement()) {
        if (!decl->IsAsyncFunc() || !etsg->Context()->config->options->IsStacklessCoros()) {
            CompileSourceBlock(etsg, body->AsBlockStatement());
            return;
        }

        // Source handlers have priority over the outer promise rejection handler.
        const auto &labels = etsg->CreateCatchTable()->LabelSet();
        etsg->SetLabel(body, labels.TryBegin());
        etsg->EmitEtsAsyncDispatch(body);
        CompileSourceBlock(etsg, body->AsBlockStatement());
        etsg->SetLabel(body, labels.TryEnd());
        etsg->SetLabel(body, labels.CatchBegin());
        etsg->EmitEtsAsyncReject(body, etsg->StoreError(body));
        etsg->SetLabel(body, labels.CatchEnd());
    }
}

void FunctionCompiler::Compile(CodeGen *etsg)
{
    FunctionRegScope lrs(etsg);
    auto *topScope = etsg->TopScope();

    if (topScope->IsFunctionScope()) {
        CompileFunction(etsg);
    } else {
        ES2PANDA_ASSERT(topScope->IsGlobalScope());
        CompileSourceBlock(etsg, etsg->RootNode()->AsBlockStatement());
    }

    etsg->FinalizeRegAllocation();
    etsg->SortCatchTables();
}

}  // namespace ark::es2panda::compiler
