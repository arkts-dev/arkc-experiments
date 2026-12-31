/**
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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

#ifndef PANDA_GLOBALCLASSHANDLER_H
#define PANDA_GLOBALCLASSHANDLER_H

#include "ir/ets/module.h"
#include "parser/program/program.h"
#include "public/public.h"

namespace ark::es2panda::compiler {

class GlobalClassHandler final {
public:
    GlobalClassHandler(public_lib::Context *context, parser::Program *program)
        : context_(context), allocator_(context->Allocator()), program_(program)
    {
    }

    void SetupGlobalClass();
    ir::ClassDefinition *LowerDeclarationUnit(ir::Module *unit, ir::ClassDefinition *owner);

private:
    void LowerMembers(ir::Module *module, ir::ClassDeclaration *decl);
    ir::ClassDeclaration *TransformNamespace(ir::Module *ns);
    ir::ClassDeclaration *CreateGlobalClass();
    ir::ClassStaticBlock *AddStaticBlock(ir::ClassDefinition *classDef);
    void TransformBrokenNamespace(ir::AstNode *node);

    public_lib::Context *const context_;
    ArenaAllocator *const allocator_;
    parser::Program *const program_;
};

}  // namespace ark::es2panda::compiler

#endif  // PANDA_GLOBALCLASSHANDLER_H
