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
#include "compiler/core/codeGen.h"
#include "compiler/core/functionCompiler.h"
#include "compiler/core/labelTarget.h"
#include "compiler/tir/value.h"
#include "ir/astNode.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "public/public.h"
#include "util/options.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <optional>
#include <vector>

namespace ark::es2panda::compiler {

static void CompileInstanceFieldInitializers(CodeGen *etsg)
{
    const auto *classDef = etsg->ContainingObjectType()->GetDeclNode()->AsClassDefinition();

    for (const auto *prop : classDef->Body()) {
        if (prop->IsClassProperty() && !prop->HasAnyModifier(ir::ModifierFlags::STATIC)) {
            etsg->Compile(prop->AsClassProperty());
        }
    }
}

static void CompileConstructor(CodeGen *etsg, ir::ScriptFunction const *function, ir::BlockStatement const *body)
{
    auto plan = tir::PlanConstructor(etsg->Checker(), function, body);
    if (auto *base = plan.implicitBase) {
        etsg->EmitCall({{tir::CallSite::Kind::DIRECT, function, base->ReturnType(), base}, {}});
    }
    auto const &statements = body->Statements();
    for (size_t i = 0; i <= statements.size(); ++i) {
        if (plan.fieldIndex == i) {
            CompileInstanceFieldInitializers(etsg);
        }
        if (i < statements.size()) {
            etsg->Compile(statements[i]);
        }
    }
}

void FunctionCompiler::CompileSourceBlock(CodeGen *etsg, const ir::BlockStatement *block)
{
    auto *scriptFunc = etsg->RootNode()->AsScriptFunction();
    const auto &statements = block->Statements();
    etsg->SetFirstStmt(statements.empty() ? static_cast<const ir::Statement *>(block) : statements.front());

    if (scriptFunc->IsStaticBlock()) {
        CompileAsStaticBlock(etsg, block);
    } else if (scriptFunc->IsConstructor()) {
        CompileConstructor(etsg, scriptFunc, block);
    } else {
        etsg->CompileStatements(statements);
    }

    auto const *last = statements.empty() ? static_cast<ir::Statement const *>(block) : statements.back();
    if (!last->IsReturnStatement() || etsg->Context()->deadReturns.count(last) != 0) {
        ExtendWithDefaultReturn(etsg, last, scriptFunc);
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

struct JumpLabels {
    ir::AstNode const *origin;
    LabelTarget labels;
    JumpLabels const *parent;
};

static bool CompileStatements(CodeGen *etsg, ArenaVector<tir::Statement> const &statements, JumpLabels const *targets);

static bool CompileBlock(CodeGen *etsg, tir::Block const &block, JumpLabels const *targets)
{
    LocalRegScope scope(etsg, block.scope);
    return CompileStatements(etsg, block.statements, targets);
}

static void CompileLoop(CodeGen *etsg, tir::Loop const &loop, JumpLabels const *parent)
{
    JumpLabels current {loop.origin, LabelTarget(etsg), parent};
    auto *next = current.labels.ContinueTarget();
    auto *exit = current.labels.BreakTarget();
    bool const postTest = loop.test == tir::Loop::Test::AFTER_BODY;
    auto *start = postTest || loop.update != nullptr ? etsg->AllocLabel() : next;
    etsg->SetLabel(loop.origin, start);
    if (!postTest && loop.condition) {
        etsg->EmitCondition(*loop.condition, exit);
    }
    bool const repeats = CompileBlock(etsg, loop.body, &current);
    if (next != start) {
        etsg->SetLabel(loop.origin, next);
        if (postTest) {
            etsg->EmitCondition(*loop.condition, exit);
        } else {
            RegScope temps(etsg);
            etsg->EmitValue(*loop.update);
        }
    }
    if (next != start || repeats) {
        etsg->Branch(loop.origin, start);
    }
    etsg->SetLabel(loop.origin, exit);
}

static bool CompileSwitch(CodeGen *etsg, tir::Switch const &sw, JumpLabels const *parent)
{
    auto *origin = sw.origin;
    LocalRegScope scope(etsg, sw.scope);
    etsg->EmitEvaluation(sw.discriminant);
    if (etsg->GetAccumulatorType()->IsNeverType()) {
        return false;
    }

    auto *exit = etsg->AllocLabel();
    JumpLabels current {origin, LabelTarget(exit, LabelTarget::BREAK_LABEL), parent};
    std::vector<Label *> caseLabels(sw.cases.size());
    for (auto *&label : caseLabels) {
        label = etsg->AllocLabel();
    }

    std::optional<size_t> defaultIndex;
    bool searchCompletes = true;
    for (size_t i = 0; i < sw.cases.size(); ++i) {
        auto const &clause = sw.cases[i];
        if (!clause.miss) {
            defaultIndex = i;
            continue;
        }
        if (!etsg->EmitCondition(*clause.miss, caseLabels[i])) {
            searchCompletes = false;
            break;
        }
    }
    if (searchCompletes) {
        if (defaultIndex) {
            etsg->Branch(sw.cases[*defaultIndex].origin, caseLabels[*defaultIndex]);
        } else if (sw.exhaustive) {
            etsg->EmitNeverError(origin);
        } else {
            etsg->Branch(origin, exit);
        }
    }

    // Fallthrough follows the source order, including the default body.
    for (size_t i = 0; i < sw.cases.size(); ++i) {
        auto const &clause = sw.cases[i];
        etsg->SetLabel(clause.origin, caseLabels[i]);
        CompileStatements(etsg, clause.body.statements, &current);
    }
    etsg->SetLabel(origin, exit);
    return sw.FallsThrough();
}

static void CompileJump(CodeGen *etsg, tir::Jump const &jump, JumpLabels const *targets)
{
    for (auto *scope = targets; scope != nullptr; scope = scope->parent) {
        if (scope->origin == jump.target) {
            auto *target =
                jump.kind == tir::Jump::Kind::BREAK ? scope->labels.BreakTarget() : scope->labels.ContinueTarget();
            ES2PANDA_ASSERT(target != nullptr);
            etsg->Branch(jump.origin, target);
            return;
        }
    }
    ES2PANDA_UNREACHABLE();
}

static bool CompileBranch(CodeGen *etsg, tir::If const &branch, JumpLabels const *targets)
{
    auto *origin = branch.condition.origin;
    auto *otherwise = etsg->AllocLabel();
    if (!etsg->EmitCondition(branch.condition, otherwise)) {
        return false;
    }
    bool const thenContinues = CompileBlock(etsg, branch.consequent, targets);
    if (branch.alternate.statements.empty()) {
        etsg->SetLabel(origin, otherwise);
        return true;
    }
    auto *join = thenContinues ? etsg->AllocLabel() : nullptr;
    if (join != nullptr) {
        etsg->Branch(origin, join);
    }
    etsg->SetLabel(origin, otherwise);
    bool const elseContinues = CompileBlock(etsg, branch.alternate, targets);
    if (join != nullptr) {
        etsg->SetLabel(origin, join);
    }
    return thenContinues || elseContinues;
}

static bool CompileStatements(CodeGen *etsg, ArenaVector<tir::Statement> const &statements, JumpLabels const *targets)
{
    for (auto const &statement : statements) {
        if (auto *nested = std::get_if<tir::Block *>(&statement)) {
            if (!CompileBlock(etsg, **nested, targets)) {
                return false;
            }
            continue;
        }
        if (auto *loop = std::get_if<tir::Loop *>(&statement)) {
            CompileLoop(etsg, **loop, targets);
            continue;
        }
        if (auto *sw = std::get_if<tir::Switch *>(&statement)) {
            if (!CompileSwitch(etsg, **sw, targets)) {
                return false;
            }
            continue;
        }
        if (auto *jump = std::get_if<tir::Jump>(&statement)) {
            CompileJump(etsg, *jump, targets);
            return false;
        }
        if (auto *branch = std::get_if<tir::If *>(&statement)) {
            if (!CompileBranch(etsg, **branch, targets)) {
                return false;
            }
            continue;
        }
        if (auto *init = std::get_if<tir::InitializeField>(&statement)) {
            RegScope temps(etsg);
            if (init->value == nullptr) {
                etsg->InitializeDefaultField(init->field);
            } else {
                etsg->EmitValue(*init->value);
                if (etsg->GetAccumulatorType()->IsNeverType()) {
                    return false;
                }
                etsg->StoreField(init->field, init->field->Key()->Variable(), etsg->GetThisReg());
            }
            continue;
        }
        if (auto *eval = std::get_if<tir::Evaluate>(&statement)) {
            etsg->EmitEvaluation(*eval);
            if (etsg->GetAccumulatorType()->IsNeverType()) {
                return false;
            }
            continue;
        }
        if (auto *thrown = std::get_if<tir::Throw>(&statement)) {
            RegScope temps(etsg);
            etsg->EmitValue(*thrown->value);
            etsg->ThrowAccumulator(thrown->value->origin);
            return false;
        }
        auto const &ret = std::get<tir::Return>(statement);
        if (ret.value != nullptr) {
            etsg->EmitValue(*ret.value);
            if (etsg->GetAccumulatorType()->IsNeverType()) {
                return false;
            }
        }
        if (etsg->ReturnType()->IsVoidType()) {
            etsg->EmitReturnVoid(ret.origin);
        } else {
            etsg->ReturnAcc(ret.origin);
        }
        return false;
    }
    return true;
}

static void CompileTypedBody(CodeGen *etsg, tir::Body const &body)
{
    auto const &statements = body.source->Statements();
    etsg->SetFirstStmt(statements.empty() ? body.source : statements.front());
    if (CompileBlock(etsg, body.code, nullptr)) {
        ES2PANDA_ASSERT(etsg->ReturnType()->IsVoidType());
        etsg->EmitReturnVoid(statements.empty() ? body.source : statements.back());
    }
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
    auto const &bodies = etsg->Context()->bodies;
    if (auto it = bodies.find(decl); it != bodies.end()) {
        CompileTypedBody(etsg, *it->second);
        return;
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
