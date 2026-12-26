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

#include "resizableArrayLowering.h"

#include "generated/signatures.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/annotationUsage.h"
#include "ir/ts/tsArrayType.h"
#include "ir/ts/tsTypeParameterInstantiation.h"

namespace ark::es2panda::compiler {

static ir::TypeReference *ConvertToResizableArrayType(ir::TSArrayType *node, public_lib::Context *ctx)
{
    auto *allocator = ctx->Allocator();
    auto *elementType = node->ElementType();
    auto range = node->Range();
    if (elementType->Start().index < range.start.index) {
        range.start = elementType->Start();
    }

    // LEGACY: Array and ReadonlyArray here use lexical type lookup. A same-named
    // type in a namespace can capture bracket syntax as well as a written reference.
    const bool readonly = node->HasAnyModifier(ir::ModifierFlags::READONLY_PARAMETER);
    auto *name = ctx->AllocNode<ir::Identifier>(readonly ? "ReadonlyArray" : Signatures::ARRAY, allocator);
    name->SetRange(node->Range());

    ArenaVector<ir::TypeNode *> arguments {allocator->Adapter()};
    arguments.push_back(elementType);
    auto *params = ctx->AllocNode<ir::TSTypeParameterInstantiation>(std::move(arguments));
    params->SetRange(range);
    auto *part = ctx->AllocNode<ir::TypeReferencePart>(name, params, nullptr, allocator);
    part->SetRange(range);
    auto *typeAnnotation = ctx->AllocNode<ir::TypeReference>(part, allocator);
    typeAnnotation->SetParent(node->Parent());
    if (node->HasAnnotations()) {
        const auto &annotationStart = node->Annotations().front()->Start();
        if (annotationStart.index < range.start.index) {
            range.start = annotationStart;
        }
        typeAnnotation->SetAnnotations(std::move(node->AnnotationsForUpdate()));
    }
    typeAnnotation->SetRange(range);
    auto modifiers = node->Modifiers();
    modifiers &= ~ir::ModifierFlags::READONLY_PARAMETER;
    typeAnnotation->AddModifiers(modifiers);
    return typeAnnotation;
}

bool ResizableArrayConvert::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively([ctx = Context()](ir::AstNode *node) -> ir::AstNode * {
        if (node->IsTSArrayType() && !node->AsTSArrayType()->IsAnnotationField()) {
            return ConvertToResizableArrayType(node->AsTSArrayType(), ctx);
        }
        return node;
    });
    return true;
}
}  // namespace ark::es2panda::compiler
