/**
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

#include "ir/expressions/callExpression.h"

#include "checker/types/signature.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/scriptFunction.h"
#include "ir/expression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/memberExpression.h"
#include "ir/srcDump.h"
#include "ir/statements/blockStatement.h"
#include "ir/ts/tsTypeParameterInstantiation.h"

namespace ark::es2panda::ir {
Expression const *GetExtensionReceiver(CallExpression const *call)
{
    auto *signature = call->Signature();
    if (signature == nullptr || !signature->IsExtensionFunction() || signature->IsExtensionAccessor() ||
        !signature->HasSignatureFlag(checker::SignatureFlags::STATIC) || !call->Callee()->IsMemberExpression()) {
        return nullptr;
    }
    auto *member = call->Callee()->AsMemberExpression();
    return member->PropVar() == nullptr ? member->Object() : nullptr;
}

Expression *GetExtensionReceiver(CallExpression *call)
{
    return const_cast<Expression *>(GetExtensionReceiver(static_cast<CallExpression const *>(call)));
}

checker::ObjectType *GetFactoryClass(CallExpression const *call)
{
    return call->factoryClass_;
}

void SetFactoryClass(CallExpression *call, checker::ObjectType *type)
{
    call->factoryClass_ = type;
}

void CallExpression::SetArguments(ArenaVector<Expression *> &&argumentsList)
{
    auto &arguments = this->Arguments();
    arguments = std::move(argumentsList);

    for (auto *argument : arguments) {
        argument->SetParent(this);
    }
}

void CallExpression::TransformChildren(const NodeTransformer &cb)
{
    if (auto *transformedNode = cb(callee_); callee_ != transformedNode) {
        callee_->SetTransformedNode(transformedNode);
        callee_ = transformedNode->AsExpression();
    }

    if (typeParams_ != nullptr) {
        if (auto *transformedNode = cb(typeParams_); typeParams_ != transformedNode) {
            typeParams_->SetTransformedNode(transformedNode);
            typeParams_ = transformedNode->AsTSTypeParameterInstantiation();
        }
    }

    for (auto *&it : VectorIterationGuard(arguments_)) {
        if (auto *transformedNode = cb(it); it != transformedNode) {
            it->SetTransformedNode(transformedNode);
            it = transformedNode->AsExpression();
        }
    }

    if (trailingLambda_ != nullptr) {
        if (auto *transformedNode = cb(trailingLambda_); trailingLambda_ != transformedNode) {
            trailingLambda_->SetTransformedNode(transformedNode);
            trailingLambda_ = transformedNode->AsArrowFunctionExpression();
        }
    }
}

void CallExpression::Iterate(const NodeTraverser &cb) const
{
    cb(callee_);

    if (typeParams_ != nullptr) {
        cb(typeParams_);
    }

    for (auto *it : VectorIterationGuard(arguments_)) {
        cb(it);
    }

    if (trailingLambda_ != nullptr) {
        cb(trailingLambda_);
    }
}

void CallExpression::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "CallExpression"},
                 {"callee", callee_},
                 {"arguments", arguments_},
                 {"optional", IsOptional()},
                 {"typeParameters", AstDumper::Optional(typeParams_)},
                 {"trailingLambda", AstDumper::Optional(trailingLambda_)}});
}

void CallExpression::Dump(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(callee_);
    callee_->Dump(dumper);
    if (IsOptional()) {
        dumper->Add("?.");
    }

    if (typeParams_ != nullptr) {
        typeParams_->Dump(dumper);
    }

    dumper->Add("(");
    for (auto arg : arguments_) {
        arg->Dump(dumper);
        if (arg != arguments_.back()) {
            dumper->Add(", ");
        }
    }
    dumper->Add(")");
    if (trailingLambda_ != nullptr) {
        auto *body = trailingLambda_->Function()->Body()->AsBlockStatement();
        dumper->Add(" {");
        if (!body->Statements().empty()) {
            dumper->IncrIndent();
            dumper->Endl();
            body->Dump(dumper);
            dumper->DecrIndent();
            dumper->Endl();
        }
        dumper->Add("}");
    }
}

CallExpression::CallExpression(CallExpression const &other, ArenaAllocator *const allocator)
    : MaybeOptionalExpression(static_cast<MaybeOptionalExpression const &>(other)),
      arguments_(allocator->Adapter()),
      signature_(other.signature_),
      arrowView_(other.arrowView_),
      factoryClass_(other.factoryClass_),
      uncheckedType_(other.uncheckedType_),
      hasTrailingComma_(other.hasTrailingComma_)
{
    callee_ = other.callee_->Clone(allocator, this)->AsExpression();
    typeParams_ = other.typeParams_ != nullptr ? other.typeParams_->Clone(allocator, this) : nullptr;

    for (auto *const argument : other.arguments_) {
        arguments_.emplace_back(argument->Clone(allocator, this)->AsExpression());
    }

    if (other.trailingLambda_ != nullptr) {
        trailingLambda_ = other.trailingLambda_->Clone(allocator, this);
    }
}

CallExpression *CallExpression::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const clone = allocator->New<CallExpression>(*this, allocator);
    ES2PANDA_ASSERT(clone != nullptr);
    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(Range());
    return clone;
}

void CallExpression::SetTypeParams(TSTypeParameterInstantiation *typeParams) noexcept
{
    typeParams_ = typeParams;
    if (typeParams_ != nullptr) {
        typeParams_->SetParent(this);
    }
}

void CallExpression::SetTrailingLambda(ArrowFunctionExpression *lambda) noexcept
{
    trailingLambda_ = lambda;
    if (trailingLambda_ != nullptr) {
        trailingLambda_->SetParent(this);
    }
}

bool CallExpression::IsExtensionAccessorCall()
{
    return (Signature() != nullptr) && (Signature()->Function()->IsExtensionAccessor());
}

}  // namespace ark::es2panda::ir
