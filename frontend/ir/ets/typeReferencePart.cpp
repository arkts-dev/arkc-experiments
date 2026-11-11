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

#include "checker/checker.h"
#include "checker/ets/typeRelationContext.h"

namespace ark::es2panda::ir {

void TypeReferencePart::SetName(Expression *name)
{
    auto newNode = this->GetOrCreateHistoryNodeAs<TypeReferencePart>();
    newNode->name_ = name;

    if (name != nullptr) {
        name->SetParent(newNode);
    }
}

void TypeReferencePart::SetTypeParams(TSTypeParameterInstantiation *typeParams)
{
    auto newNode = this->GetOrCreateHistoryNodeAs<TypeReferencePart>();
    newNode->typeParams_ = typeParams;

    if (typeParams != nullptr) {
        typeParams->SetParent(newNode);
    }
}

void TypeReferencePart::SetPrevious(TypeReferencePart *prev)
{
    auto newNode = this->GetOrCreateHistoryNodeAs<TypeReferencePart>();
    newNode->prev_ = prev;

    if (prev != nullptr) {
        prev->SetParent(newNode);
    }
}

void TypeReferencePart::TransformChildren(const NodeTransformer &cb, std::string_view const transformationName)
{
    auto const name = Name();
    if (name != nullptr) {
        if (auto *transformedNode = cb(name); name != transformedNode) {
            name->SetTransformedNode(transformationName, transformedNode);
            SetName(transformedNode->AsExpression());
        }
    }

    auto const typeParams = TypeParams();
    if (typeParams != nullptr) {
        if (auto *transformedNode = cb(typeParams); typeParams != transformedNode) {
            typeParams->SetTransformedNode(transformationName, transformedNode);
            SetTypeParams(transformedNode->AsTSTypeParameterInstantiation());
        }
    }

    auto const prev = Previous();
    if (prev != nullptr) {
        if (auto *transformedNode = cb(prev); prev != transformedNode) {
            prev->SetTransformedNode(transformationName, transformedNode);
            SetPrevious(transformedNode->AsTypeReferencePart());
        }
    }
}

void TypeReferencePart::Iterate(const NodeTraverser &cb) const
{
    auto const name = GetHistoryNodeAs<TypeReferencePart>()->name_;
    cb(name);

    auto const typeParams = GetHistoryNodeAs<TypeReferencePart>()->typeParams_;
    if (typeParams != nullptr) {
        cb(typeParams);
    }

    auto const prev = GetHistoryNodeAs<TypeReferencePart>()->prev_;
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

static checker::Type *HandleArrayType(checker::Checker *checker, TypeReferencePart *ref, bool isValueArray)
{
    auto typeParams = ref->TypeParams();
    if (typeParams == nullptr || typeParams->Params().size() != 1) {
        checker->LogError(diagnostic::FIXED_ARRAY_PARAM_ERROR, {}, ref->Start());
        return checker->GlobalTypeError();
    }

    checker::Type *elementType = typeParams->Params()[0]->GetType(checker);
    if (!isValueArray) {
        elementType = checker->MaybeBoxType(elementType);
    }

    if (isValueArray && !checker->MaybeUnboxType(elementType)->IsPrimitiveType()) {
        checker->LogError(diagnostic::VALUE_ARRAY_PRIMITIVE_REQUIRED, {}, ref->Start());
        return checker->GlobalTypeError();
    }

    return checker->CreateArrayType(elementType, isValueArray);
}

static checker::Type *HandlePartialType(checker::Checker *const checker, TypeReferencePart *ref)
{
    auto *baseType = checker->HandleUtilityTypeParameterNode(ref->TypeParams(), ref->GetIdent());
    if (baseType != nullptr && baseType->IsObjectType() && !baseType->AsObjectType()->TypeArguments().empty()) {
        // we treat Partial<A<T,D>> class as a different copy from A<T,D> now,
        // but not a generic type param for Partial<>
        ArenaVector<checker::Type *> typeArgTypes(baseType->AsObjectType()->TypeArguments());
        checker::InstantiationContext ctx(checker, baseType->AsObjectType(), std::move(typeArgTypes), ref->Start());
        baseType = ctx.Result();
    }
    return baseType;
}

static checker::Type *CheckPredefinedBuiltinTypes(checker::Checker *const checker, TypeReferencePart *ref)
{
    auto const ident = ref->GetIdent();
    if (ident->Name() == compiler::Signatures::ANY_TYPE_NAME) {
        return checker->GlobalAnyType();
    }
    if (ident->Name() == compiler::Signatures::ANY) {
        checker->LogError(diagnostic::ANY_TYPE_ANNOTATION_FORBIDDEN, {}, ident->Start());
        return checker->GlobalTypeError();
    }
    if (ident->Name() == compiler::Signatures::UNDEFINED) {
        return checker->GlobalUndefinedType();
    }
    if (ident->Name() == compiler::Signatures::NULL_LITERAL) {
        return checker->GlobalNullType();
    }
    if (ident->Name() == compiler::Signatures::NEVER_TYPE_NAME) {
        return checker->GlobalNeverType();
    }

    if (ident->Name() == compiler::Signatures::READONLY_TYPE_NAME ||
        ident->Name() == compiler::Signatures::REQUIRED_TYPE_NAME ||
        ident->Name() == compiler::Signatures::AWAITED_TYPE_NAME ||
        ident->Name() == compiler::Signatures::RETURN_TYPE_TYPE_NAME) {
        return checker->HandleUtilityTypeParameterNode(ref->TypeParams(), ident);
    }
    if (ident->Name() == compiler::Signatures::PARTIAL_TYPE_NAME) {
        return HandlePartialType(checker, ref);
    }
    if (ident->Name() == compiler::Signatures::FIXED_ARRAY_TYPE_NAME) {
        return HandleArrayType(checker, ref, false);
    }
    if (ident->Name() == compiler::Signatures::VALUE_ARRAY_TYPE_NAME) {
        return HandleArrayType(checker, ref, true);
    }
    return nullptr;
}

[[maybe_unused]] static bool CheckTypeAliaLoop(TypeReferencePart *ref, varbinder::Variable *variable)
{
    auto typeAliasDecl = variable->Declaration()->Node()->AsTSTypeAliasDeclaration();
    auto typeDeclaration = typeAliasDecl->TypeParams();
    if (typeDeclaration == nullptr) {
        return false;
    }

    for (auto *param : typeDeclaration->Params()) {
        auto constraint = param->Constraint();
        if (constraint == nullptr || !constraint->IsTypeReference()) {
            continue;
        }

        auto part = constraint->AsTypeReference()->Part();
        if (part == ref) {
            return true;
        }
    }

    return false;
}

checker::Type *TypeReferencePart::HandleInternalTypes(checker::Checker *const checker)
{
    auto const name = Name();
    ES2PANDA_ASSERT(name->IsIdentifier() || name->IsTSQualifiedName());

    Identifier *const ident = GetIdent();
    varbinder::Variable *variable = nullptr;

    if (name->IsIdentifier()) {
        variable = ident->Variable();
    } else {
        if (name->AsTSQualifiedName()->Left()->Variable() != nullptr &&
            name->AsTSQualifiedName()->Left()->Variable()->TsType() != nullptr &&
            name->AsTSQualifiedName()->Left()->Variable()->TsType()->IsObjectType()) {
            variable = name->AsTSQualifiedName()->Left()->Variable()->TsType()->AsObjectType()->GetProperty(checker,
                ident->Name(), checker::PropertySearchFlags::SEARCH_DECL);
        }
    }

    if (variable != nullptr && variable->Declaration()->IsTypeAliasDecl()) {
        if (CheckTypeAliaLoop(this, variable)) {
            checker->LogError(diagnostic::CYCLIC_ALIAS, {}, Start());
            return checker->GlobalTypeError();
        }
        return checker->HandleTypeAlias(name, TypeParams(),
                                        variable->Declaration()->AsTypeAliasDecl()->Node()->AsTSTypeAliasDeclaration());
    }

    if (auto res = CheckPredefinedBuiltinTypes(checker, this); res != nullptr) {
        return res;
    }

    if (ident->IsErrorPlaceHolder()) {
        return checker->GlobalTypeError();
    }

    return nullptr;
}

checker::Type *TypeReferencePart::GetType(checker::Checker *checker)
{
    if (TypeParams() != nullptr) {
        for (auto *param : TypeParams()->Params()) {
            checker->CheckAnnotations(param);
            if (param->IsTypeReference()) {
                param->Check(checker);
            }
        }
    }

    auto const name = Name();
    if (Previous() != nullptr) {
        checker::Type *baseType = Previous()->GetType(checker);
        return SetTsType(checker->GetReferencedTypeFromBase(baseType, name));
    }

    if (name->IsIdentifier() || name->IsTSQualifiedName()) {
        SetTsType(HandleInternalTypes(checker));
    }

    if (TsType() != nullptr) {
        return TsType();
    }

    checker::Type *baseType = checker->GetReferencedTypeBase(name);
    ES2PANDA_ASSERT(baseType != nullptr);

    if (baseType->IsObjectType()) {
        checker::InstantiationContext ctx(checker, baseType->AsObjectType(), TypeParams(), Start());
        return SetTsType(ctx.Result());
    }

    if (TypeParams() != nullptr) {
        checker->LogError(diagnostic::NOT_GENERIC, {baseType}, Start());
        return SetTsType(checker->GlobalTypeError());
    }

    return SetTsType(baseType);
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
