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

#include "assembler/assembly-program.h"  // IWYU pragma: keep (Context destroys owned Program objects.)
#include "checker/checker.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "compiler/tir/transform.h"  // IWYU pragma: keep (Context owns closure plans.)
#include "ir/base/scriptFunction.h"
#include "parser/program/ImportCache.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "varbinder/scope.h"

namespace ark::es2panda::public_lib {

Context::Context() : importCaches(std::make_shared<parser::ImportCaches>()) {}

Context::~Context() = default;

// An incremental compilation checks every input but emits each module separately.
bool Context::IsCompilationInput(const parser::Program *program) const
{
    const auto *root = program->ModuleRoot();
    return root == parserProgram || root->IsBuiltSimultaneously() || options->IsGenStdlib();
}

bool Context::ShouldEmit(const ir::ScriptFunction *function) const
{
    if (function->IsExternal()) {
        return false;
    }
    const auto *owner = function->Signature()->Owner()->GetDeclNode();
    return !owner->HasAnyModifier(ir::ModifierFlags::DECLARE) &&
           IsCompilationInput(function->Scope()->DeclaringProgram());
}

checker::Checker *Context::CreateChecker()
{
    ES2PANDA_ASSERT(diagnosticEngine != nullptr);
    ES2PANDA_ASSERT(ownedChecker_ == nullptr);
    types_ = std::make_unique<checker::GlobalTypeContext>(allocator);
    ownedChecker_ = std::make_unique<checker::Checker>(*types_, *diagnosticEngine);
    return ownedChecker_.get();
}

void Context::ClearChecker()
{
    checker_ = nullptr;
    ownedChecker_.reset();
    types_.reset();
}

checker::Checker *Context::GetChecker() const
{
    ES2PANDA_ASSERT(checker_ != nullptr);
    return checker_;
}


}  // namespace ark::es2panda::public_lib
