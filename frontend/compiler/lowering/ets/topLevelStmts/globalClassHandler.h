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

#include "compiler/lowering/ets/topLevelStmts/globalDeclTransformer.h"
#include "ir/astNode.h"
#include "ir/ets/module.h"
#include "ir/ets/reExportDeclaration.h"
#include "parser/program/program.h"
#include "public/public.h"

namespace ark::es2panda::compiler {

inline void EjectNamespacesFromStatementsVector(ArenaVector<ir::Statement *> *stmts, ArenaVector<ir::Module *> *dst)
{
    auto end = std::remove_if(stmts->begin(), stmts->end(), [dst](ir::AstNode *node) {
        if (node->IsModule()) {
            ES2PANDA_ASSERT(node->AsModule()->IsNamespace());
            dst->emplace_back(node->AsModule());
            return true;
        }
        return false;
    });
    stmts->erase(end, stmts->end());
}

class GlobalClassHandler final {
public:
    explicit GlobalClassHandler(public_lib::Context *context)
        : context_(context),
          parser_(context->parser),
          allocator_(context->Allocator()) {}

    static void MergeNamespace(ArenaVector<ir::Module *> &namespaces, public_lib::Context *ctx);

    void SetupGlobalClass(parser::Program *program);

    void SetGlobalProgram(parser::Program *program)
    {
        globalProgram_ = program;
    }

private:
    void AddStaticBlockToClass(ir::ClassDefinition *classDef);
    void SetupClassStaticBlocksInModule(ir::Module *module);
    void CollectProgramGlobalClasses(ArenaVector<ir::Module *> &namespaces);
    ir::ClassDeclaration *TransformNamespace(ir::Module *ns);
    ir::ClassDeclaration *CreateTransformedClass(ir::Module *ns);
    template <class Node>
    void CollectExportedClasses(parser::Program *program, ir::ClassDefinition *classDef,
                                const ArenaVector<Node *> &statements);
    void CollectReExportedClasses(parser::Program *program, ir::ClassDefinition *classDef,
                                  const ir::ReExportDeclaration *reExport);
    void CollectNamespaceExportedClasses(parser::Program *program, ir::ClassDefinition *classDef);
    void SetupInitializerBlock(ArenaVector<ArenaVector<ir::Statement *>> &&initializerBlock,
                               ir::ClassDefinition *globalClass);
    ArenaVector<ir::Statement *> TransformNamespaces(ArenaVector<ir::Module *> &namespaces);

    ir::ClassDeclaration *CreateGlobalClass();
    ir::ClassStaticBlock *CreateStaticBlock(ir::ClassDefinition *classDef);
    void AddInitStatementsToStaticBlock(ir::ClassDefinition *globalClass,
                                        ArenaVector<ir::Statement *> &&initStatements);
    void AddInitializerBlockToStaticBlock(ir::ClassDefinition *globalClass,
                                          ArenaVector<ir::Statement *> &&initializerBlocks);

    void TransformBrokenNamespace(ir::AstNode *node);

    GlobalDeclTransformer::ResultT CollectProgramGlobalStatements(ir::ClassDefinition *classDef,
                                                                  ir::BlockStatement *stmt);

    public_lib::Context *context_;
    parser::Parser *const parser_;
    ArenaAllocator *const allocator_;
    parser::Program *globalProgram_ {nullptr};
};
}  // namespace ark::es2panda::compiler

#endif  // PANDA_GLOBALCLASSHANDLER_H
