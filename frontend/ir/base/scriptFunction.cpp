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

#include "checker/declarations.h"
#include "ir/annotationAllowed.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "ir/srcDump.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/typeNode.h"
#include "util/helpers.h"

namespace ark::es2panda::ir {

void ScriptFunction::SetBody(AstNode *body)
{
    ReplaceChild(body_, body);
}

checker::Signature const *ScriptFunction::BridgeDeclaration() const noexcept
{
    auto *parent = Parent();
    if (parent != nullptr && parent->IsFunctionExpression()) {
        parent = parent->Parent();
    }
    return parent != nullptr && parent->IsMethodDefinition() ? parent->AsMethodDefinition()->BridgeDeclaration()
                                                            : nullptr;
}

void ScriptFunction::SetSignature(checker::Signature const *signature)
{
    checker::Signature const *previous = signature_;
    signature_ = signature;
    if (WasChecked() && previous != nullptr && signature != nullptr && !IsArrow()) {
        checker::PublishDeclarationSignature(this, previous);
    }
}

void ScriptFunction::SetScope(varbinder::FunctionScope *scope)
{
    this->AsMutable<ScriptFunction>()->scope_ = scope;
}

void ScriptFunction::SetPreferredReturnType(checker::Type *preferredReturnType)
{
    this->AsMutable<ScriptFunction>()->preferredReturnType_ = preferredReturnType;
}

void ScriptFunction::SetTypeParams(TSTypeParameterDeclaration *typeParams)
{
    auto newNode = AsMutable<ScriptFunction>();
    newNode->irSignature_.SetTypeParams(typeParams);

    if (typeParams != nullptr) {
        typeParams->SetParent(newNode);
    }
}

void ScriptFunction::EmplaceParams(Expression *params)
{
    auto newNode = this->AsMutable<ScriptFunction>();
    newNode->irSignature_.Params().emplace_back(params);
}

void ScriptFunction::SetParams(ArenaVector<Expression *> &&paramsList)
{
    ReplaceChildren(irSignature_.Params(), std::move(paramsList));
}

void ScriptFunction::ClearParams()
{
    auto newNode = this->AsMutable<ScriptFunction>();
    newNode->irSignature_.Params().clear();
}

void ScriptFunction::SetValueParams(Expression *params, size_t index)
{
    auto newNode = this->AsMutable<ScriptFunction>();
    auto &arenaVector = newNode->irSignature_.Params();
    ES2PANDA_ASSERT(arenaVector.size() > index);
    arenaVector[index] = params;
}

[[nodiscard]] const ArenaVector<Expression *> &ScriptFunction::Params()
{
    auto newNode = this->AsMutable<ScriptFunction>();
    return newNode->irSignature_.Params();
}

[[nodiscard]] ArenaVector<Expression *> &ScriptFunction::ParamsForUpdate()
{
    auto newNode = this->AsMutable<ScriptFunction>();
    return newNode->irSignature_.Params();
}

ScriptFunction::ScriptFunction(ArenaAllocator *allocator, ScriptFunctionData &&data)
    : AnnotationAllowed<AstNode>(AstNodeType::SCRIPT_FUNCTION, data.flags, allocator),
      irSignature_(std::move(data.signature)),
      body_(data.body),
      funcFlags_(data.funcFlags),
      asyncPairFunction_(nullptr)
{
    for (auto *param : irSignature_.Params()) {
        param->SetParent(this);
    }

    if (auto *returnType = irSignature_.ReturnType(); returnType != nullptr) {
        returnType->SetParent(this);
    }

    if (auto *typeParams = irSignature_.TypeParams(); typeParams != nullptr) {
        typeParams->SetParent(this);
    }

    const auto &params = irSignature_.Params();
    if (!params.empty()) {
        SetRange({params.front()->Start(), body_ != nullptr ? body_->End() : params.back()->End()});
    } else if (body_ != nullptr) {
        SetRange(body_->Range());
    }
}

void ScriptFunction::SetIdent(Identifier *id) noexcept
{
    auto newNode = this->AsMutable<ScriptFunction>();
    newNode->id_ = id;

    if (id != nullptr) {
        id->SetParent(newNode);
    }
}

ScriptFunction *ScriptFunction::Clone(ArenaAllocator *allocator, AstNode *parent)
{
    auto *body = Body() != nullptr ? Body()->Clone(allocator, nullptr) : nullptr;
    ArenaVector<ir::Expression *> params {allocator->Adapter()};
    params.reserve(Params().size());
    size_t defaults = 0;
    for (auto *param : Params()) {
        auto *copy = param->Clone(allocator, nullptr)->AsExpression();
        params.push_back(copy);
        if (param->IsParameterExpression() && param->AsParameterExpression()->DefaultDeclaration() != nullptr) {
            // Both ends of the binding must belong to this copy.
            auto *declaration = body->AsBlockStatement()->Statements().at(defaults++);
            copy->AsParameterExpression()->BindDefault(declaration->AsVariableDeclaration());
        }
    }

    auto *clone = util::NodeAllocator::ForceSetParent<ScriptFunction>(
        allocator, allocator,
        ScriptFunctionData {
            body,
            FunctionSignature {
                TypeParams() != nullptr ? TypeParams()->Clone(allocator, nullptr)->AsTSTypeParameterDeclaration()
                                        : nullptr,
                std::move(params),
                ReturnTypeAnnotation() != nullptr ? ReturnTypeAnnotation()->Clone(allocator, nullptr)->AsTypeNode()
                                                  : nullptr,
                HasReceiver()},
            Flags(), Modifiers()});

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(Range());
    clone->accessorProperty_ = accessorProperty_;
    clone->SetAnnotations(Annotations());

    return clone;
}

void ScriptFunction::TransformChildren(const NodeTransformer &cb)
{
    if (id_ != nullptr) {
        id_ = cb(id_)->AsIdentifier();
    }
    irSignature_.TransformChildren(cb);
    if (body_ != nullptr) {
        body_ = cb(body_);
    }
    TransformAnnotations(cb);
}

void ScriptFunction::Iterate(const NodeTraverser &cb) const
{
    auto id = AsMutable()->AsScriptFunction()->id_;
    if (id != nullptr) {
        cb(id);
    }
    AsMutable()->AsScriptFunction()->irSignature_.Iterate(cb);

    auto body = AsMutable()->AsScriptFunction()->body_;
    if (body != nullptr) {
        cb(body);
    }

    IterateAnnotations(cb);
}

bool ScriptFunction::DiscardsArrowResult() const
{
    // An explicit return in a block body still has to match the return type.
    auto *annotation = ReturnTypeAnnotation();
    return IsArrow() && (Flags() & ScriptFunctionFlags::EXPRESSION) != 0 && annotation != nullptr &&
           annotation->BoundBuiltin() == lexer::TokenType::KEYW_VOID;
}

void ScriptFunction::SetReturnTypeAnnotation(TypeNode *node) noexcept
{
    auto newNode = AsMutable()->AsScriptFunction();
    newNode->irSignature_.SetReturnType(node);
    if (node != nullptr) {
        node->SetParent(this);
    }
}

void ScriptFunction::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ScriptFunction"},
                 {"id", AstDumper::Nullish(Id())},
                 {"generator", false},
                 {"async", IsAsyncFunc()},
                 {"expression", ((Flags() & ir::ScriptFunctionFlags::EXPRESSION) != 0)},
                 {"params", Params()},
                 {"returnType", AstDumper::Optional(ReturnTypeAnnotation())},
                 {"typeParameters", AstDumper::Optional(TypeParams())},
                 {"declare", AstDumper::Optional(HasAnyModifier(ir::ModifierFlags::DECLARE))},
                 {"body", AstDumper::Optional(Body())},
                 {"annotations", AstDumper::Optional(Annotations())}});
}

void ScriptFunction::DumpCheckerTypeForDeclGen(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(dumper->IsDeclgen());

    if (IsConstructor()) {
        return;
    }

    if (IsSetter()) {
        return;
    }

    if (Signature() == nullptr) {
        return;
    }

    if (Signature()->ReturnType() == nullptr) {
        return;
    }

    dumper->Add(": ");
    dumper->GetDeclgen()->Dump(dumper, Signature()->ReturnType(), this);
}

void ScriptFunction::Dump(ir::SrcDumper *dumper) const
{
    if (TypeParams() != nullptr) {
        dumper->Add("<");
        TypeParams()->Dump(dumper);
        dumper->Add(">");
    }
    dumper->Add("(");
    for (auto param : Params()) {
        param->Dump(dumper);
        if (param != Params().back()) {
            dumper->Add(", ");
        }
    }
    dumper->Add(")");
    if (ReturnTypeAnnotation() != nullptr) {
        dumper->Add(": ");
        ReturnTypeAnnotation()->Dump(dumper);
    } else if (dumper->IsDeclgen()) {
        DumpCheckerTypeForDeclGen(dumper);
    }
    if (dumper->IsDeclgen()) {
        dumper->Add(";");
        dumper->Endl();
        return;
    }
    DumpBody(dumper);
}

void ScriptFunction::DumpBody(ir::SrcDumper *dumper) const
{
    if (!HasBody()) {
        dumper->Endl();
        return;
    }

    if (IsArrow() && !IsMethod()) {
        dumper->Add(" =>");
    }

    if (body_->IsBlockStatement()) {
        dumper->Add(" {");
        const auto &statements = body_->AsBlockStatement()->Statements();
        if (!statements.empty()) {
            dumper->IncrIndent();
            dumper->Endl();
            body_->Dump(dumper);
            dumper->DecrIndent();
            dumper->Endl();
        }
        dumper->Add("}");
    } else if (body_->IsObjectExpression()) {
        dumper->Add(" (");
        body_->Dump(dumper);
        dumper->Add(")");
    } else {
        dumper->Add(" ");
        body_->Dump(dumper);
    }

    if (!IsArrow()) {
        dumper->Endl();
    }
}

}  // namespace ark::es2panda::ir
