/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

#include "ir/ets/typeReference.h"
#include "ir/ts/tsQualifiedName.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "ir/srcDump.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "typeReferencePart.h"

namespace ark::es2panda::ir {

void TypeReferencePart::SetName(Expression *name)
{
    auto newNode = this->AsMutable<TypeReferencePart>();
    newNode->name_ = name;

    if (name != nullptr) {
        name->SetParent(newNode);
    }
}

void TypeReferencePart::SetTypeParams(TSTypeParameterInstantiation *typeParams)
{
    auto newNode = this->AsMutable<TypeReferencePart>();
    newNode->typeParams_ = typeParams;

    if (typeParams != nullptr) {
        typeParams->SetParent(newNode);
    }
}

void TypeReferencePart::SetPrevious(TypeReferencePart *prev)
{
    auto newNode = this->AsMutable<TypeReferencePart>();
    newNode->prev_ = prev;

    if (prev != nullptr) {
        prev->SetParent(newNode);
    }
}

void TypeReferencePart::TransformChildren(const NodeTransformer &cb)
{
    auto const name = Name();
    if (name != nullptr) {
        if (auto *transformedNode = cb(name); name != transformedNode) {
            name->SetTransformedNode(transformedNode);
            SetName(transformedNode->AsExpression());
        }
    }

    auto const typeParams = TypeParams();
    if (typeParams != nullptr) {
        if (auto *transformedNode = cb(typeParams); typeParams != transformedNode) {
            typeParams->SetTransformedNode(transformedNode);
            SetTypeParams(transformedNode->AsTSTypeParameterInstantiation());
        }
    }

    auto const prev = Previous();
    if (prev != nullptr) {
        if (auto *transformedNode = cb(prev); prev != transformedNode) {
            prev->SetTransformedNode(transformedNode);
            SetPrevious(transformedNode->AsTypeReferencePart());
        }
    }
}

void TypeReferencePart::Iterate(const NodeTraverser &cb) const
{
    auto const name = AsMutable<TypeReferencePart>()->name_;
    cb(name);

    auto const typeParams = AsMutable<TypeReferencePart>()->typeParams_;
    if (typeParams != nullptr) {
        cb(typeParams);
    }

    auto const prev = AsMutable<TypeReferencePart>()->prev_;
    if (prev != nullptr) {
        cb(prev);
    }
}

void TypeReferencePart::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "TypeReferencePart"},
                 {"name", Name()},
                 {"typeParams", AstDumper::Optional(TypeParams())},
                 {"previous", AstDumper::Optional(Previous())}});
}

void TypeReferencePart::Dump(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(Name() != nullptr);
    Name()->Dump(dumper);
    if (TypeParams() != nullptr) {
        TypeParams()->Dump(dumper);
    }
}

TypeReferencePart *TypeReferencePart::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const nameClone = Name() != nullptr ? Name()->Clone(allocator, nullptr)->AsExpression() : nullptr;
    auto *const typeParamsClone =
        TypeParams() != nullptr ? TypeParams()->Clone(allocator, nullptr)->AsTSTypeParameterInstantiation() : nullptr;
    auto *const prevClone =
        Previous() != nullptr ? Previous()->Clone(allocator, nullptr)->AsTypeReferencePart() : nullptr;
    auto *const clone = allocator->New<TypeReferencePart>(nameClone, typeParamsClone, prevClone, allocator);

    clone->SetRange(Range());

    if (nameClone != nullptr) {
        nameClone->SetParent(clone);
    }

    if (typeParamsClone != nullptr) {
        typeParamsClone->SetParent(clone);
    }

    if (prevClone != nullptr) {
        prevClone->SetParent(clone);
    }

    ES2PANDA_ASSERT(clone);
    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    return clone;
}

ir::Identifier *TypeReferencePart::GetIdent()
{
    auto const name = Name();
    if (name->IsTSQualifiedName()) {
        auto ident = name->AsTSQualifiedName()->Right();
        ES2PANDA_ASSERT(ident->IsIdentifier());
        return ident->AsIdentifier();
    }
    return name->AsIdentifier();
}

}  // namespace ark::es2panda::ir
