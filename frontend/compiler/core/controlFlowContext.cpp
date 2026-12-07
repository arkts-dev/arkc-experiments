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

#include "checker/typeErasure.h"
#include "checker/types/type.h"
#include "compiler/base/catchTable.h"
#include "compiler/core/codeGen.h"
#include "compiler/core/controlFlowContext.h"
#include "ir/base/catchClause.h"
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/breakStatement.h"
#include "ir/statements/continueStatement.h"
#include "ir/statements/labelledStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/tryStatement.h"
#include "public/public.h"

#include <utility>

namespace ark::es2panda::compiler {
ControlFlowContext::ControlFlowContext(CodeGen *cg, LabelTarget target)
    : cg_(cg), target_(target), prev_(Cg()->controlFlowContext_)
{
    Cg()->controlFlowContext_ = this;
}

ControlFlowContext::~ControlFlowContext()
{
    Cg()->controlFlowContext_ = prev_;
}

LabelContext::LabelContext(CodeGen *cg, const ir::LabelledStatement *labelledStmt)
    : ControlFlowContext(cg, LabelTarget(labelledStmt->Ident()->Name())), labelledStmt_(labelledStmt)
{
    if (!labelledStmt->Body()->IsBlockStatement()) {
        return;
    }

    label_ = cg->AllocLabel();
    Target().SetBreakTarget(label_);
}

LabelContext::~LabelContext()
{
    if (label_ == nullptr) {
        return;
    }

    Cg()->SetLabel(labelledStmt_, label_);
}

CatchTable *CatchContext::AddNewCathTable(const util::StringView assemblerType)
{
    auto *cg = Cg();

    CatchTable *catchTable = cg->CreateCatchTable(assemblerType);
    catchTables_.push_back(catchTable);

    return catchTable;
}

CatchTable *CatchContext::AddNewCathTable(const util::StringView assemblerType, const LabelPair tryLabelPair)
{
    auto *cg = Cg();

    CatchTable *catchTable = cg->CreateCatchTable(tryLabelPair, assemblerType);
    catchTables_.push_back(catchTable);

    return catchTable;
}

TryContext::TryContext(CodeGen *cg, SArenaAllocator *allocator, ir::TryStatement const *statement)
    : CatchContext(cg, allocator), tryStmt_(statement)
{
    [[maybe_unused]] bool const inserted = cg->activeTryContexts_.emplace(statement, this).second;
    ES2PANDA_ASSERT(inserted);
}

TryContext::~TryContext()
{
    [[maybe_unused]] auto const erased = Cg()->activeTryContexts_.erase(tryStmt_);
    ES2PANDA_ASSERT(erased == 1);
}

static void CompileFinalizerBody(CodeGen *cg, ir::TryStatement const *statement)
{
    cg->Compile(statement->FinallyBlock());
    if (cg->Context()->unreachableExits.count(statement->FinallyBlock()) != 0) {
        // The source graph proves this continuation empty. A bytecode verifier
        // need not prove constant conditions, so terminate the physical edge as
        // well instead of letting it resume a replaced return/break/continue.
        cg->EmitNeverError(statement->FinallyBlock());
    }
}

void TryContext::EmitFinalizer(LabelPair trycatchLabelPair)
{
    ES2PANDA_ASSERT(tryStmt_);

    if (tryStmt_->FinallyBlock() == nullptr) {
        return;
    }
    auto *etsg = static_cast<CodeGen *>(Cg());

    CatchTable *finalizerTable = AddNewCathTable("", trycatchLabelPair);
    ES2PANDA_ASSERT(finalizerTable != nullptr);

    // Emit the normal-entry copy of the finalizer.
    CompileFinalizerBody(etsg, tryStmt_);

    ES2PANDA_ASSERT(finalizerTable != nullptr);
    etsg->Branch(tryStmt_, finalizerTable->LabelSet().CatchEnd());

    for (std::pair<compiler::LabelPair, const ir::Statement *> insertion : finalizerInsertions_) {
        EmitFinalizerInsertion(etsg, insertion.first, insertion.second);
    }

    etsg->SetLabel(tryStmt_, finalizerTable->LabelSet().CatchBegin());

    compiler::VReg error = etsg->StoreError(tryStmt_);
    // Emit the exceptional-entry copy of the finalizer.
    CompileFinalizerBody(etsg, tryStmt_);

    etsg->LoadAccumulator(tryStmt_, error);
    etsg->EmitThrow(tryStmt_, error);

    etsg->SetLabel(tryStmt_, finalizerTable->LabelSet().CatchEnd());
}

void TryContext::EmitFinalizerInsertion(CodeGen *etsg, compiler::LabelPair labelPair, const ir::Statement *statement)
{
    etsg->SetLabel(tryStmt_, labelPair.Begin());

    ES2PANDA_ASSERT(statement != nullptr);
    compiler::RegScope rs(etsg);
    if (etsg->Context()->unreachableExits.count(tryStmt_->FinallyBlock()) != 0) {
        CompileFinalizerBody(etsg, tryStmt_);
        return;
    }
    bool const isReturn = statement->IsReturnStatement();
    if (isReturn && labelPair.End() == nullptr && etsg->Context()->unreachableExits.count(statement) != 0) {
        CompileFinalizerBody(etsg, tryStmt_);
        // Every source path has replaced this return. The verifier still
        // needs a terminal instruction where the last finalizer would resume it.
        etsg->EmitNeverError(statement);
        return;
    }
    auto *returnStmt = isReturn ? statement->AsReturnStatement() : nullptr;
    auto *returnType = etsg->ReturnType();
    bool const isReturnVoid =
        isReturn &&
        (returnType->IsVoidType() ||
         checker::RuntimeTypeQuery(returnType->Domain()).Get(returnType, checker::RuntimeTypeUse::RETURN).kind ==
             checker::RuntimeType::Kind::NON_RETURNING);
    compiler::VReg res = etsg->AllocReg();
    if (isReturn && !isReturnVoid) {
        // The accumulator arrives from this return's checked conversion, not
        // from the function's other escaping returns. Preserve that actual
        // slot across the finalizer; StoreAccumulator records its register type.
        auto *pendingType = returnStmt->ReturnType();
        ES2PANDA_ASSERT(pendingType != nullptr);
        if (returnStmt->Argument() == nullptr || returnStmt->Argument()->TsType()->IsVoidType()) {
            // A void operand has already run for its effects but supplies no
            // accumulator value. Materialize undefined for a value result slot.
            etsg->LoadDefaultValue(tryStmt_, pendingType);
        } else {
            etsg->SetAccumulatorType(pendingType);
        }
        etsg->StoreAccumulator(tryStmt_, res);
    }

    // Emit the pending-completion copy of the finalizer.
    CompileFinalizerBody(etsg, tryStmt_);

    if (isReturn && !isReturnVoid) {
        etsg->LoadAccumulator(tryStmt_, res);
    }

    if (labelPair.End() != nullptr) {
        etsg->Branch(tryStmt_, labelPair.End());
    } else if (isReturn && isReturnVoid) {
        if (!returnType->IsVoidType()) {
            etsg->EmitNeverError(tryStmt_);
        } else if (etsg->IsAsync()) {
            etsg->LoadAccumulatorUndefined(tryStmt_);
            etsg->ReturnAcc(tryStmt_);
        } else {
            etsg->EmitReturnVoid(tryStmt_);
        }
    } else if (isReturn) {
        if (etsg->CheckControlFlowChange()) {
            etsg->StoreAccumulator(tryStmt_, res);
            etsg->ControlFlowChangeBreak();
            etsg->LoadAccumulator(tryStmt_, res);
        }
        etsg->ReturnAcc(tryStmt_);
    } else if (statement->IsBreakStatement()) {
        compiler::Label *target = etsg->ControlFlowChangeBreak(statement->AsBreakStatement()->Ident());
        etsg->Branch(tryStmt_, target);
    } else if (statement->IsContinueStatement()) {
        compiler::Label *target = etsg->ControlFlowChangeContinue(statement->AsContinueStatement()->Ident());
        etsg->Branch(tryStmt_, target);
    } else {
        ES2PANDA_UNREACHABLE();
    }
}

}  // namespace ark::es2panda::compiler
