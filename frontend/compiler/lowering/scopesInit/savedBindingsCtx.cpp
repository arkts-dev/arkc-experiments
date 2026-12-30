/**
 * Copyright (c) 2021 - 2025 Huawei Device Co., Ltd.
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

#include "ir/astNode.h"
#include "savedBindingsCtx.h"

namespace ark::es2panda::compiler {

void ExportDeclarationContext::BindExportDecl(ir::AstNode *exportDecl)
{
    varbinder::ModuleScope::ExportDeclList declList(binder_->Allocator()->Adapter());

    for (const auto &[name, variable] : binder_->GetScope()->Bindings()) {
        if (savedBindings_.find(name) != savedBindings_.end()) {
            continue;
        }

        util::StringView exportName(name);

        variable->AddFlag(varbinder::VariableFlags::LOCAL_EXPORT);
        auto *decl =
            binder_->AddDecl<varbinder::ExportDecl>(variable->Declaration()->Node()->Start(), exportName, name);
        declList.push_back(decl);
    }

    auto *moduleScope = binder_->GetScope()->AsModuleScope();
    moduleScope->AddExportDecl(exportDecl, std::move(declList));
}

}  // namespace ark::es2panda::compiler