/*
 * Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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

#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/expression.h"
#include "ir/srcDump.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "checker/verifiedType.h"
#include "functionType.h"

namespace ark::es2panda::ir {
void FunctionType::SetParams(ArenaVector<Expression *> &&paramsList)
{
    auto &params = GetOrCreateHistoryNodeAs<FunctionType>()->signature_.Params();
    params = std::move(paramsList);

    for (auto *param : params) {
        param->SetParent(this);
    }
}

void FunctionType::SetTypeParams(TSTypeParameterDeclaration *typeParams)
{
    auto newNode = GetOrCreateHistoryNodeAs<FunctionType>();
    newNode->signature_.SetTypeParams(typeParams);

    if (typeParams != nullptr) {
        typeParams->SetParent(newNode);
    }
}

void FunctionType::TransformChildren(const NodeTransformer &cb, std::string_view transformationName)
{
    GetHistoryNodeAs<FunctionType>()->signature_.TransformChildren(cb, transformationName);
    TransformAnnotations(cb, transformationName);
}

void FunctionType::Iterate(const NodeTraverser &cb) const
{
    GetHistoryNodeAs<FunctionType>()->signature_.Iterate(cb);
    IterateAnnotations(cb);
}

void FunctionType::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "FunctionType"},
                 {"params", Params()},
                 {"typeParameters", AstDumper::Optional(TypeParams())},
                 {"returnType", ReturnType()},
                 {"annotations", AstDumper::Optional(Annotations())}});
}

void FunctionType::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    dumper->Add("((");
    for (auto *param : Params()) {
        param->Dump(dumper);
        if (param != Params().back()) {
            dumper->Add(", ");
        }
    }
    dumper->Add(")");

    if (TypeParams() != nullptr) {
        TypeParams()->Dump(dumper);
    }

    if (ReturnType() != nullptr) {
        dumper->Add("=> ");
        ReturnType()->Dump(dumper);
    }

    dumper->Add(")");
}

checker::Type *FunctionType::GetType(checker::Checker *checker)
{
    return Check(checker);
}

FunctionType *FunctionType::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    ArenaVector<Expression *> paramsClone(allocator->Adapter());

    for (auto *const param : Params()) {
        paramsClone.emplace_back(param->Clone(allocator, nullptr)->AsExpression());
    }

    auto *const typeParamsClone =
        TypeParams() != nullptr ? TypeParams()->Clone(allocator, nullptr)->AsTSTypeParameterDeclaration() : nullptr;
    auto *const returnTypeClone =
        ReturnType() != nullptr ? ReturnType()->Clone(allocator, nullptr)->AsTypeNode() : nullptr;

    auto *const clone = allocator->New<FunctionType>(
        FunctionSignature(typeParamsClone, std::move(paramsClone), returnTypeClone), Flags(), allocator);

    if (typeParamsClone != nullptr) {
        typeParamsClone->SetParent(clone);
    }

    if (returnTypeClone != nullptr) {
        returnTypeClone->SetParent(clone);
    }

    for (auto *param : clone->Params()) {
        param->SetParent(clone);
    }

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }

    // If the scope is set to empty, it will result in the inability to retrieve the scope after clone,
    // and an error cannot find type will be reported
    clone->SetScope(Scope());

    return clone;
}

}  // namespace ark::es2panda::ir
