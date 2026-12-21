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
#include "checker/typeErasure.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/typeRelation.h"
#include "compiler/base/catchTable.h"
#include "compiler/core/codeGen.h"
#include "compiler/core/controlFlowContext.h"
#include "compiler/core/functionCompiler.h"
#include "compiler/core/labelTarget.h"
#include "compiler/tir/value.h"
#include "ir/astNode.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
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
    if (!last->IsReturnStatement() || etsg->Context()->unreachableStatements.count(last) != 0) {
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
    auto plan = tir::PlanStaticInitializer(etsg->RootNode()->AsScriptFunction());
    for (size_t i = 0; i <= plan.fields.size(); ++i) {
        if (plan.blockIndex == i) {
            etsg->CompileStatements(block->Statements());
        }
        if (i < plan.fields.size()) {
            etsg->Compile(plan.fields[i]);
        }
    }
}

struct PendingExit {
    ir::AstNode const *origin;
    tir::Jump const *jump;
    checker::Type const *result;
    Label *entry;
    bool resultEscapes {true};
};

struct JumpLabels {
    ir::AstNode const *origin;
    LabelTarget labels;
    JumpLabels const *parent;
    std::vector<PendingExit> *pending {};
    Label *nonCompletingFinalizer {};
};

static bool CompileTypedStatements(CodeGen *etsg, ArenaVector<tir::Statement> const &statements,
                                   JumpLabels const *targets);

static bool CompileBlock(CodeGen *etsg, tir::Block const &block, JumpLabels const *targets)
{
    if (block.scope == nullptr) {
        RegScope scope(etsg);
        return CompileTypedStatements(etsg, block.statements, targets);
    }
    LocalRegScope scope(etsg, block.scope);
    return CompileTypedStatements(etsg, block.statements, targets);
}

static bool CompileLoop(CodeGen *etsg, tir::Loop const &loop, JumpLabels const *parent)
{
    JumpLabels current {loop.origin, LabelTarget(etsg), parent};
    auto *next = current.labels.ContinueTarget();
    auto *exit = current.labels.BreakTarget();
    bool const postTest = loop.test == tir::Loop::Test::AFTER_BODY;
    auto *start = postTest || loop.update != nullptr ? etsg->AllocLabel() : next;
    etsg->SetLabel(loop.origin, start);
    if (!postTest && loop.condition && !etsg->EmitCondition(*loop.condition, exit)) {
        return false;
    }
    bool repeats = CompileBlock(etsg, loop.body, &current);
    if (next != start) {
        etsg->SetLabel(loop.origin, next);
        if (postTest) {
            repeats = !loop.condition || etsg->EmitCondition(*loop.condition, exit);
        } else {
            RegScope temps(etsg);
            etsg->EmitValue(*loop.update);
            repeats = !etsg->GetAccumulatorType()->IsNeverType();
        }
    }
    if (repeats) {
        etsg->Branch(loop.origin, start);
    }
    etsg->SetLabel(loop.origin, exit);
    return loop.FallsThrough();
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
        CompileTypedStatements(etsg, clause.body.statements, &current);
    }
    etsg->SetLabel(origin, exit);
    return sw.FallsThrough();
}

static void CompileExit(CodeGen *etsg, PendingExit exit, JumpLabels const *targets)
{
    for (auto *scope = targets; scope != nullptr; scope = scope->parent) {
        if (exit.jump != nullptr && scope->origin == exit.jump->target) {
            auto *target = exit.jump->kind == tir::Jump::Kind::BREAK ? scope->labels.BreakTarget()
                                                                     : scope->labels.ContinueTarget();
            ES2PANDA_ASSERT(target != nullptr);
            etsg->Branch(exit.origin, target);
            return;
        }
        if (scope->nonCompletingFinalizer != nullptr) {
            etsg->Branch(exit.origin, scope->nonCompletingFinalizer);
            return;
        }
        if (scope->pending != nullptr) {
            exit.entry = etsg->AllocLabel();
            scope->pending->push_back(exit);
            etsg->Branch(exit.origin, exit.entry);
            return;
        }
    }
    ES2PANDA_ASSERT(exit.jump == nullptr);
    if (!exit.resultEscapes) {
        etsg->EmitNeverError(exit.origin);
    } else if (etsg->ReturnType()->IsVoidType()) {
        etsg->EmitReturnVoid(exit.origin);
    } else {
        etsg->ReturnAcc(exit.origin);
    }
}

static bool CompileTry(CodeGen *etsg, tir::Try const &region, JumpLabels const *parent)
{
    auto *origin = region.origin;
    auto *normal = etsg->AllocLabel();
    std::vector<PendingExit> pending;
    bool const resumes = region.finalizer && region.finalizer->FallsThrough();
    auto *replacement = region.finalizer && !resumes ? normal : nullptr;
    JumpLabels inside {origin, LabelTarget {}, parent, resumes ? &pending : nullptr, replacement};
    CatchTable *cleanup = nullptr;
    bool fallsThrough;
    {
        CatchContext scope(etsg, etsg->Allocator());
        LabelPair range(etsg->AllocLabel(), etsg->AllocLabel());
        std::vector<CatchTable *> handlers;
        handlers.reserve(region.handlers.size());
        for (auto const &handler : region.handlers) {
            auto const &type = checker::RuntimeTypeQuery(handler.type->Domain()).Get(handler.type);
            handlers.push_back(scope.AddNewCathTable(type.name, range));
        }
        if (region.finalizer) {
            cleanup = scope.AddNewCathTable("", LabelPair(range.Begin(), normal));
        }
        etsg->SetLabel(origin, range.Begin());
        fallsThrough = CompileBlock(etsg, region.body, &inside);
        if (fallsThrough) {
            etsg->Branch(origin, normal);
        }
        etsg->SetLabel(origin, range.End());
        for (size_t i = 0; i < handlers.size(); ++i) {
            auto const &handler = region.handlers[i];
            etsg->SetLabel(handler.origin, handlers[i]->LabelSet().CatchBegin());
            LocalRegScope params(etsg, handler.binding->GetScope());
            etsg->SetAccumulatorType(handler.type);
            etsg->StoreAccumulator(handler.origin, etsg->RegisterFor(handler.binding));
            if (CompileBlock(etsg, handler.body, &inside)) {
                fallsThrough = true;
                etsg->Branch(origin, normal);
            }
            etsg->SetLabel(handler.origin, handlers[i]->LabelSet().CatchEnd());
        }
    }
    etsg->SetLabel(origin, normal);
    if (cleanup == nullptr) {
        return fallsThrough;
    }

    auto const &finalizer = *region.finalizer;
    auto *end = cleanup->LabelSet().CatchEnd();
    // Finalizers run outside their own exception range. Each entry holds
    // either a pending return value, a jump target, or the thrown exception.
    if (fallsThrough || replacement != nullptr) {
        bool const completed = CompileBlock(etsg, finalizer, parent);
        fallsThrough = fallsThrough && completed;
        if (completed) {
            ES2PANDA_ASSERT(resumes);
            etsg->Branch(origin, end);
        }
    }
    for (auto const &exit : pending) {
        RegScope temps(etsg);
        etsg->SetLabel(exit.origin, exit.entry);
        VReg result;
        if (exit.result != nullptr) {
            etsg->SetAccumulatorType(exit.result);
            result = etsg->MoveAccToReg(exit.origin);
        }
        if (!CompileBlock(etsg, finalizer, parent)) {
            continue;
        }
        if (exit.result != nullptr) {
            etsg->LoadAccumulator(exit.origin, result);
        }
        CompileExit(etsg, exit, parent);
    }
    {
        RegScope temps(etsg);
        etsg->SetLabel(origin, cleanup->LabelSet().CatchBegin());
        VReg exception;
        if (resumes) {
            exception = etsg->StoreError(origin);
        }
        if (CompileBlock(etsg, finalizer, parent)) {
            ES2PANDA_ASSERT(resumes);
            etsg->EmitThrow(origin, exception);
        }
    }
    etsg->SetLabel(origin, end);
    return fallsThrough;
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

static bool CompileTypedStatements(CodeGen *etsg, ArenaVector<tir::Statement> const &statements,
                                   JumpLabels const *targets)
{
    for (auto const &statement : statements) {
        if (auto *nested = std::get_if<tir::Block *>(&statement)) {
            if (!CompileBlock(etsg, **nested, targets)) {
                return false;
            }
            continue;
        }
        if (auto *label = std::get_if<tir::Labelled *>(&statement)) {
            auto const &region = **label;
            auto *exit = etsg->AllocLabel();
            JumpLabels current {region.origin, LabelTarget(exit, LabelTarget::BREAK_LABEL), targets};
            bool const fallsThrough = CompileBlock(etsg, region.body, &current);
            etsg->SetLabel(region.origin, exit);
            if (!fallsThrough && !region.hasBreak) {
                return false;
            }
            continue;
        }
        if (auto *loop = std::get_if<tir::Loop *>(&statement)) {
            if (!CompileLoop(etsg, **loop, targets)) {
                return false;
            }
            continue;
        }
        if (auto *sw = std::get_if<tir::Switch *>(&statement)) {
            if (!CompileSwitch(etsg, **sw, targets)) {
                return false;
            }
            continue;
        }
        if (auto *jump = std::get_if<tir::Jump>(&statement)) {
            CompileExit(etsg, {jump->origin, jump, nullptr, nullptr}, targets);
            return false;
        }
        if (auto *region = std::get_if<tir::Try *>(&statement)) {
            if (!CompileTry(etsg, **region, targets)) {
                return false;
            }
            continue;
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
                auto receiver =
                    init->field->HasAnyModifier(ir::ModifierFlags::STATIC) ? VReg::Invalid() : etsg->GetThisReg();
                etsg->StoreField(init->field, init->field->Key()->Variable(), receiver);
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
            if (!etsg->GetAccumulatorType()->IsNeverType()) {
                etsg->ThrowAccumulator(thrown->value->origin);
            }
            return false;
        }
        auto const &ret = std::get<tir::Return>(statement);
        if (ret.value != nullptr) {
            etsg->EmitValue(*ret.value);
            if (etsg->GetAccumulatorType()->IsNeverType()) {
                return false;
            }
        }
        if (ret.resultEscapes && ret.value == nullptr && etsg->IsAsync()) {
            etsg->LoadAccumulatorUndefined(ret.origin);
        }
        auto *result = !ret.resultEscapes || etsg->ReturnType()->IsVoidType() ? nullptr : etsg->GetAccumulatorType();
        CompileExit(etsg, {ret.origin, nullptr, result, nullptr, ret.resultEscapes}, targets);
        return false;
    }
    return true;
}

void CodeGen::EmitSequence(tir::Sequence const &sequence)
{
    LocalRegScope scope(this, sequence.code.scope != nullptr ? sequence.code.scope : scope_);
    if (!CompileTypedStatements(this, sequence.code.statements, nullptr)) {
        SetAccumulatorType(Checker()->GlobalNeverType());
        return;
    }
    EmitValue(*sequence.result);
}

static void CompileTypedBody(CodeGen *etsg, tir::Body const &body)
{
    auto const &statements = body.source->Statements();
    etsg->SetFirstStmt(statements.empty() ? body.source : statements.front());
    if (CompileBlock(etsg, body.code, nullptr)) {
        auto *origin = statements.empty() ? body.source : statements.back();
        if (etsg->IsAsync()) {
            etsg->LoadAccumulatorUndefined(origin);
            etsg->ReturnAcc(origin);
        } else {
            ES2PANDA_ASSERT(etsg->ReturnType()->IsVoidType());
            etsg->EmitReturnVoid(origin);
        }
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
    auto it = bodies.find(decl);
    auto *source = decl->Body();
    auto const *body = it != bodies.end()
                           ? it->second->source
                           : (source != nullptr && source->IsBlockStatement() ? source->AsBlockStatement() : nullptr);
    if (body == nullptr) {
        return;
    }
    auto emit = [&] {
        if (it != bodies.end()) {
            CompileTypedBody(etsg, *it->second);
        } else {
            CompileSourceBlock(etsg, body);
        }
    };
    if (!decl->IsAsyncFunc() || !etsg->Context()->config->options->IsStacklessCoros()) {
        emit();
        return;
    }

    // Source handlers have priority over the outer promise rejection handler.
    auto const &labels = etsg->CreateCatchTable()->LabelSet();
    etsg->SetLabel(body, labels.TryBegin());
    etsg->EmitEtsAsyncDispatch(body);
    emit();
    etsg->SetLabel(body, labels.TryEnd());
    etsg->SetLabel(body, labels.CatchBegin());
    etsg->EmitEtsAsyncReject(body, etsg->StoreError(body));
    etsg->SetLabel(body, labels.CatchEnd());
}

void FunctionCompiler::Compile(CodeGen *etsg)
{
    FunctionRegScope lrs(etsg);
    ES2PANDA_ASSERT(etsg->TopScope()->IsFunctionScope());
    CompileFunction(etsg);

    etsg->FinalizeRegAllocation();
    etsg->SortCatchTables();
}

}  // namespace ark::es2panda::compiler
