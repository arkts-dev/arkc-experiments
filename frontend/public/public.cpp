/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#include "public/public.h"
#include "compiler/lowering/phase.h"

namespace ark::es2panda::public_lib {

checker::GlobalTypeContext &Context::CreateTypeContext()
{
    typeContexts_.push_back(std::make_unique<checker::GlobalTypeContext>(allocator));
    return *typeContexts_.back();
}

checker::Checker *Context::CreateChecker()
{
    ES2PANDA_ASSERT(diagnosticEngine != nullptr);
    ownedCheckers_.push_back(std::make_unique<checker::Checker>(CreateTypeContext(), *diagnosticEngine));
    return ownedCheckers_.back().get();
}

checker::Checker *Context::FindCheckerForTypes(checker::GlobalTypeContext *types) const
{
    for (auto *checker : checkers_) {
        if (&checker->types_ == types) {
            return checker;
        }
    }
    for (auto const &checker : ownedCheckers_) {
        if (&checker->types_ == types) {
            return checker.get();
        }
    }
    return nullptr;
}

void Context::ClearCheckers()
{
    checkers_.clear();
    ownedCheckers_.clear();
    typeContexts_.clear();
}

int32_t Context::CurrentGeneration() const
{
    ES2PANDA_ASSERT(phaseManager != nullptr && phaseManager->IsInitialized());
    return phaseManager->GetCurrentMajor();
}

checker::Checker *Context::GetChecker() const
{
    return checkers_[CurrentGeneration()];
}

checker::SemanticAnalyzer *Context::GetAnalyzer() const
{
    return analyzers_[CurrentGeneration()];
}

}  // namespace ark::es2panda::public_lib
