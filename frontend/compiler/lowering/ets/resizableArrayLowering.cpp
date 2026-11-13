/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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
#include "ir/srcDump.h"
#include "ir/astNodeFlags.h"
#include "ir/ts/tsArrayType.h"
#include "ir/typeNode.h"
#include "resizableArrayLowering.h"
#include "compiler/lowering/util.h"

namespace ark::es2panda::compiler {

using AstNodePtr = ir::AstNode *;

static ir::AstNode *ConvertToResizableArrayType(ir::TSArrayType *node, public_lib::Context *ctx, bool insideAnnotdecl)
{
    std::stringstream typeAnnotationSrc;
    typeAnnotationSrc << (insideAnnotdecl ? "FixedArray" : (node->HasAnyModifier(ir::ModifierFlags::READONLY_PARAMETER) ? "ReadonlyArray" : "Array")) << "<"
                      << ir::SrcDumper::DumpEtsSrc(node->ElementType()) << ">";

    auto *parser = ctx->parser;
    ir::TypeNode *typeAnnotation = parser->CreateFormattedTypeAnnotation(typeAnnotationSrc.str());
    ES2PANDA_ASSERT(typeAnnotation != nullptr);
    if (node->HasAnnotations()) {
        typeAnnotation->SetAnnotations(node->Annotations());
    }
    typeAnnotation->SetParent(node->Parent());
    typeAnnotation->SetRange(node->Range());
    RefineSourceRanges(node);
    auto modifier = node->Modifiers();
    if (node->HasAnyModifier(ir::ModifierFlags::READONLY_PARAMETER)) {
        modifier &= ~ir::ModifierFlags::READONLY_PARAMETER;
    }
    typeAnnotation->AddModifiers(modifier);
    return typeAnnotation;
}

bool ResizableArrayConvert::PerformForProgram(parser::Program *program)
{
    bool insideAnnotdecl = false;
    program->Ast()->PreTransformChildrenRecursively(
        [&insideAnnotdecl, ctx = Context()](ir::AstNode *node) -> AstNodePtr {
            if (node->IsAnnotationDeclaration()) {
                ES2PANDA_ASSERT(!insideAnnotdecl);
                insideAnnotdecl = true;
            }
            if (node->IsTSArrayType()) {
                return ConvertToResizableArrayType(node->AsTSArrayType(), ctx, insideAnnotdecl);
            }
            return node;
        },
        [&insideAnnotdecl](ir::AstNode *node) {
            if (node->IsAnnotationDeclaration()) {
                ES2PANDA_ASSERT(insideAnnotdecl);
                insideAnnotdecl = false;
            }
        });

    return true;
}
}  // namespace ark::es2panda::compiler
