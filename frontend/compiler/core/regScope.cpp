/**
 * Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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

#include "compiler/core/codeGen.h"
#include "compiler/core/regScope.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

namespace ark::es2panda::compiler {
// RegScope

RegScope::RegScope(CodeGen *cg) : cg_(cg), regBase_(cg_->usedRegs_) {}

RegScope::~RegScope()
{
    cg_->totalRegs_ = std::min(cg_->totalRegs_, cg_->usedRegs_);
    cg_->usedRegs_ = regBase_;
}

void RegScope::DebuggerCloseScope()
{
    if (!cg_->IsDebug()) {
        return;
    }

    auto &insns = cg_->insns_;
    if (insns.empty()) {
        return;
    }

    auto &range = cg_->ScopeInsnRange(cg_->scope_);
    if (range.first == nullptr && insStartIndex_ < insns.size()) {
        auto it = insns.begin();
        std::advance(it, insStartIndex_);
        range.first = *it;
    }
    range.second = insns.back();
}

// LocalRegScope

LocalRegScope::LocalRegScope(CodeGen *cg, varbinder::Scope *scope) : RegScope(cg)
{
    prevScope_ = cg_->scope_;
    // Structural wrappers can retain the active lexical scope. Entering it
    // again must preserve its local/parameter registers, rather than replace
    // their initialized slots with newly allocated, uninitialized registers.
    if (scope == prevScope_) {
        return;
    }
    cg_->scope_ = scope;

    for (const auto &[_, var] : scope->CodegenOrderedBindings()) {
        (void)_;
        if (!var->LexicalBound() && var->IsLocalVariable()) {
            cg_->localRegs_.insert_or_assign(var->AsLocalVariable(), cg_->AllocReg());
        }
    }

    insStartIndex_ = cg_->Insns().size();

    if (cg_->IsDebug()) {
        auto &scopes = cg_->debugInfo_.VariableDebugInfo();
        if (std::find(scopes.begin(), scopes.end(), scope) == scopes.end()) {
            scopes.push_back(scope);
        }
        cg_->ScopeInsnRange(scope).first = nullptr;
        cg_->ScopeInsnRange(scope).second = nullptr;
    }
}

LocalRegScope::~LocalRegScope()
{
    if (prevScope_ == nullptr || prevScope_ == cg_->scope_) {
        return;
    }

    DebuggerCloseScope();

    cg_->scope_ = prevScope_;
}

// FunctionRegScope

FunctionRegScope::FunctionRegScope(CodeGen *cg) : RegScope(cg)
{
    const auto *funcScope = cg_->Scope()->AsFunctionVariableScope();

    VReg paramReg = VReg(VReg::PARAM_START);
    for (auto *param : funcScope->ParamScope()->Params()) {
        ES2PANDA_ASSERT(!param->LexicalBound());
        cg_->SetVRegType(paramReg, cg_->TypeForVar(param));
        cg_->localRegs_.insert_or_assign(param, paramReg);
        paramReg++;
    }

    for (const auto it : funcScope->CodegenOrderedBindings()) {
        auto *const var = std::get<1>(it);
        if (var->Declaration()->IsParameterDecl() || var->Declaration()->IsTypeAliasDecl()) {
            continue;
        }

        if (!var->LexicalBound() && var->IsLocalVariable()) {
            const auto vreg = cg_->AllocReg();
            cg_->localRegs_.insert_or_assign(var->AsLocalVariable(), vreg);
        }
    }

    if (cg_->IsDebug()) {
        cg_->debugInfo_.VariableDebugInfo().push_back(funcScope);
    }
}

FunctionRegScope::~FunctionRegScope()
{
    if (cg_->IsDebug() && !cg_->insns_.empty()) {
        cg_->ScopeInsnRange(cg_->topScope_).first = cg_->insns_.front();
        DebuggerCloseScope();
    }

}
}  // namespace ark::es2panda::compiler
