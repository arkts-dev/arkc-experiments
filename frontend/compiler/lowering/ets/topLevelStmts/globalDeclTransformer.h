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

#ifndef PANDA_GLOBALDECLTRANSFORMER_H
#define PANDA_GLOBALDECLTRANSFORMER_H

#include "compiler/lowering/phase.h"
#include "util/helpers.h"

namespace ark::es2panda::compiler {

class GlobalDeclTransformer final {
public:
    explicit GlobalDeclTransformer(ArenaAllocator *allocator, const ir::ClassDefinition *owner, parser::Parser *parser)
        : allocator_(allocator), owner_(owner), parser_(parser)
    {
    }

    struct Result {
        explicit Result(ArenaAllocator *allocator)
            : members(allocator->Adapter()), initializers(allocator->Adapter()), namespaces(allocator->Adapter())
        {
        }

        ArenaVector<ir::AstNode *> members;
        ArenaVector<ir::Statement *> initializers;
        ArenaVector<ir::Module *> namespaces;
    };

    Result Transform(ir::Module *unit);

private:
    void VisitFunctionDeclaration(ir::FunctionDeclaration *funcDecl);
    void VisitVariableDeclaration(ir::VariableDeclaration *varDecl);
    void VisitClassStaticBlock(ir::ClassStaticBlock *classStaticBlock);

    ir::ExpressionStatement *CreateAssignmentStatement(ir::ClassProperty *classProperty, ir::Expression *initializer);
    ir::ExpressionStatement *InitTopLevelProperty(ir::ClassProperty *classProperty);
    void ProcessDestructuringDeclarator(ir::VariableDeclarator *destructDecl, ir::VariableDeclaration *varDecl);

    ArenaAllocator *const allocator_;
    const ir::ClassDefinition *const owner_;
    parser::Parser *const parser_;
    Result result_ {allocator_};
    ArenaVector<ir::ClassStaticBlock *> blocks_ {allocator_->Adapter()};
};

}  // namespace ark::es2panda::compiler
#endif  // PANDA_GLOBALDECLTRANSFORMER_H
