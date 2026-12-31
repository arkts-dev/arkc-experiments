/**
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

#include "variable.h"

#include "varbinder/declaration.h"

namespace ark::es2panda::varbinder {

LocalVariable::LocalVariable(Decl *decl, VariableFlags flags) : Variable(Kind::LOCAL, decl, flags)
{
    if (decl->IsConstDecl() || decl->IsReadonlyDecl()) {
        AddFlag(VariableFlags::READONLY);
    }
}

LocalVariable::LocalVariable(VariableFlags flags) : Variable(Kind::LOCAL, nullptr, flags) {}

const util::StringView &Variable::Name() const
{
    // Synthetic var has no decl_
    ES2PANDA_ASSERT(decl_ != nullptr);
    return decl_->Name();
}

LocalVariable::LocalVariable(LocalVariable *member)
    : Variable(Kind::LOCAL, member->Declaration(), member->Flags()), original_(member->Original())
{
    SetScope(original_->GetScope());
}

}  // namespace ark::es2panda::varbinder
