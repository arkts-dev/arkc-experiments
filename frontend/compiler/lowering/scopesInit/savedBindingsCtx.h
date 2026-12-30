/**
 * Copyright (c) 2021 - 2023 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_CORE_SAVED_BINDINGS_CTX_H
#define ES2PANDA_COMPILER_CORE_SAVED_BINDINGS_CTX_H

#include "varbinder/binder.h"

namespace ark::es2panda::compiler {
class ExportDeclarationContext final {
public:
    explicit ExportDeclarationContext(varbinder::Binder *binder)
        : binder_(binder), savedBindings_(binder->GetScope()->Bindings())
    {
    }
    NO_COPY_SEMANTIC(ExportDeclarationContext);
    NO_MOVE_SEMANTIC(ExportDeclarationContext);
    ~ExportDeclarationContext() = default;

    void BindExportDecl(ir::AstNode *exportDecl);

private:
    varbinder::Binder *binder_;
    varbinder::Scope::VariableMap savedBindings_;
};
}  // namespace ark::es2panda::compiler

#endif
