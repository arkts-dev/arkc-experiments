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
#include "checker/types/ets/objectType.h"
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

void TryContext::EmitFinalizer(LabelPair trycatchLabelPair)
{
    ES2PANDA_ASSERT(tryStmt_);

    if (tryStmt_->FinallyBlock() == nullptr) {
        return;
    }
    auto *etsg = static_cast<CodeGen *>(Cg());

    CatchTable *finalizerTable = AddNewCathTable("", trycatchLabelPair);
    ES2PANDA_ASSERT(finalizerTable != nullptr);

    // First compile of the finaly clause, executed if the statement executed normally
    etsg->Compile(tryStmt_->FinallyBlock());

    ES2PANDA_ASSERT(finalizerTable != nullptr);
    etsg->Branch(tryStmt_, finalizerTable->LabelSet().CatchEnd());

    for (std::pair<compiler::LabelPair, const ir::Statement *> insertion : finalizerInsertions_) {
        EmitFinalizerInsertion(etsg, insertion.first, insertion.second);
    }

    etsg->SetLabel(tryStmt_, finalizerTable->LabelSet().CatchBegin());

    compiler::VReg error = etsg->StoreError(tryStmt_);
    // Third compile of the finaly clause, executed if the statement executed abruptly
    etsg->Compile(tryStmt_->FinallyBlock());

    etsg->LoadAccumulator(tryStmt_, error);
    etsg->EmitThrow(tryStmt_, error);

    etsg->SetLabel(tryStmt_, finalizerTable->LabelSet().CatchEnd());
}

struct FinalizerReturnState final {
    bool isReturn;
    const ir::ReturnStatement *returnStmt;
    const checker::Type *returnType;
    bool isReturnVoid;
};

static auto GetFinalizerReturnState(CodeGen *etsg, const ir::Statement *statement) -> FinalizerReturnState
{
    FinalizerReturnState state {false, nullptr, etsg->ReturnType(), false};
    state.isReturn = statement->IsReturnStatement();
    if (!state.isReturn) {
        return state;
    }

    state.returnStmt = statement->AsReturnStatement();
    state.isReturnVoid =
        state.returnType->IsVoidType() || checker::RuntimeTypeQuery(state.returnType->Domain())
                                                  .Get(state.returnType, checker::RuntimeTypeUse::RETURN)
                                                  .kind == checker::RuntimeType::Kind::NON_RETURNING;

    return state;
}

void TryContext::EmitFinalizerInsertion(CodeGen *etsg, compiler::LabelPair labelPair, const ir::Statement *statement)
{
    etsg->SetLabel(tryStmt_, labelPair.Begin());

    ES2PANDA_ASSERT(statement != nullptr);
    const auto [isReturn, returnStmt, returnType, isReturnVoid] = GetFinalizerReturnState(etsg, statement);

    compiler::RegScope rs(etsg);
    compiler::VReg res = etsg->AllocReg();
    if (isReturn && !isReturnVoid) {
        if (returnStmt->Argument() == nullptr || returnStmt->Argument()->TsType()->IsVoidType()) {
            // A void operand has already run for its effects but supplies no
            // accumulator value. Materialize undefined for a value result slot.
            etsg->LoadDefaultValue(tryStmt_, returnType);
        } else {
            etsg->SetAccumulatorType(returnType);
        }
        etsg->StoreAccumulator(tryStmt_, res);
        etsg->SetVRegType(res, returnType);
    }

    // Second compile of the finaly clause, executed if the statement executed normally, but abrupted by
    // return, break, or continue statements.
    etsg->Compile(tryStmt_->FinallyBlock());

    if (isReturn && !isReturnVoid) {
        etsg->SetAccumulatorType(returnType);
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
