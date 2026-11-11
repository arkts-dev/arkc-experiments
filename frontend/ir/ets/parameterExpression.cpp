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

#include "checker/types/type.h"
#include "ir/base/methodDefinition.h"
#include "ir/annotationAllowed.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/base/spreadElement.h"
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "ir/srcDump.h"
#include "ir/typeNode.h"
#include "parameterExpression.h"

namespace ark::es2panda::ir {

void ParameterExpression::SetRequiredParams(size_t extraValue)
{
    this->GetOrCreateHistoryNodeAs<ParameterExpression>()->extraValue_ = extraValue;
}

void ParameterExpression::SetLexerSaved(util::StringView savedLexer)
{
    this->GetOrCreateHistoryNodeAs<ParameterExpression>()->savedLexer_ = savedLexer;
}

void ParameterExpression::SetSpread(SpreadElement *spread)
{
    this->GetOrCreateHistoryNodeAs<ParameterExpression>()->spread_ = spread;
}

ParameterExpression::ParameterExpression(AnnotatedExpression *const identOrSpread, bool isOptional,
                                         ArenaAllocator *const allocator)
    : AnnotationAllowed<Expression>(AstNodeType::PARAMETER_EXPRESSION, allocator)
{
    SetOptional(isOptional);

    if (identOrSpread == nullptr) {
        return;
    }
    identOrSpread->SetParent(this);
    SetRange(identOrSpread->Range());
    if (identOrSpread->IsIdentifier()) {
        ident_ = identOrSpread->AsIdentifier();
    } else if (identOrSpread->IsRestElement()) {
        spread_ = identOrSpread->AsRestElement();
        ES2PANDA_ASSERT(spread_->Argument()->IsIdentifier());
        ident_ = spread_->Argument()->AsIdentifier();
        ident_->SetParent(spread_);
    } else {
        ES2PANDA_UNREACHABLE();
    }
}

ParameterExpression::ParameterExpression(AnnotatedExpression *const identOrSpread, ir::Expression *initializer,
                                         ArenaAllocator *const allocator)
    : ParameterExpression(identOrSpread, true, allocator)
{
    SetInitializer(initializer);
}

const util::StringView &ParameterExpression::Name() const noexcept
{
    return Ident()->Name();
}

const Identifier *ParameterExpression::Ident() const noexcept
{
    return GetHistoryNodeAs<ParameterExpression>()->ident_;
}

Identifier *ParameterExpression::Ident() noexcept
{
    return GetHistoryNodeAs<ParameterExpression>()->ident_;
}

const SpreadElement *ParameterExpression::RestParameter() const noexcept
{
    return GetHistoryNodeAs<ParameterExpression>()->spread_;
}

SpreadElement *ParameterExpression::RestParameter() noexcept
{
    return GetHistoryNodeAs<ParameterExpression>()->spread_;
}

const Expression *ParameterExpression::Initializer() const noexcept
{
    return GetHistoryNodeAs<ParameterExpression>()->initializer_;
}

Expression *ParameterExpression::Initializer() noexcept
{
    return GetHistoryNodeAs<ParameterExpression>()->initializer_;
}

varbinder::Variable *ParameterExpression::Variable() const noexcept
{
    return Ident()->Variable();
}

TypeNode const *ParameterExpression::TypeAnnotation() const noexcept
{
    return !IsRestParameter() ? Ident()->TypeAnnotation() : Spread()->TypeAnnotation();
}

TypeNode *ParameterExpression::TypeAnnotation() noexcept
{
    return !IsRestParameter() ? Ident()->TypeAnnotation() : Spread()->TypeAnnotation();
}

void ParameterExpression::SetTypeAnnotation(TypeNode *typeNode) noexcept
{
    !IsRestParameter() ? Ident()->SetTsTypeAnnotation(typeNode) : Spread()->SetTsTypeAnnotation(typeNode);
}

void ParameterExpression::SetVariable(varbinder::Variable *const variable) noexcept
{
    Ident()->SetVariable(variable);
}

util::StringView ParameterExpression::LexerSaved() const noexcept
{
    return GetHistoryNodeAs<ParameterExpression>()->savedLexer_;
}

void ParameterExpression::TransformChildren(const NodeTransformer &cb, std::string_view const transformationName)
{
    auto const spread = Spread();
    auto const ident = Ident();
    auto newNode = GetOrCreateHistoryNodeAs<ParameterExpression>();
    if (IsRestParameter()) {
        if (auto *transformedNode = cb(spread); spread != transformedNode) {
            spread->SetTransformedNode(transformationName, transformedNode);
            SetSpread(transformedNode->AsRestElement());
        }
        newNode->ident_ = Spread()->Argument()->AsIdentifier();
    } else {
        if (auto *transformedNode = cb(ident); ident != transformedNode) {
            ident->SetTransformedNode(transformationName, transformedNode);
            SetIdent(transformedNode->AsIdentifier());
        }
    }

    auto const initializer = Initializer();
    if (initializer != nullptr) {
        if (auto *transformedNode = cb(initializer); initializer != transformedNode) {
            initializer->SetTransformedNode(transformationName, transformedNode);
            SetInitializer(transformedNode->AsExpression());
        }
    }

    TransformAnnotations(cb, transformationName);
}

void ParameterExpression::Iterate(const NodeTraverser &cb) const
{
    if (IsRestParameter()) {
        auto const spread = GetHistoryNode()->AsParameterExpression()->spread_;
        cb(spread);
    } else {
        auto const ident = GetHistoryNode()->AsParameterExpression()->ident_;
        cb(ident);
    }

    auto const initializer = GetHistoryNode()->AsParameterExpression()->initializer_;
    if (initializer != nullptr) {
        cb(initializer);
    }

    IterateAnnotations(cb);
}

void ParameterExpression::Dump(ir::AstDumper *const dumper) const
{
    if (!IsRestParameter()) {
        dumper->Add({{"type", "ParameterExpression"},
                     {"name", Ident()},
                     {"initializer", AstDumper::Optional(Initializer())},
                     {"annotations", AstDumper::Optional(Annotations())}});
    } else {
        dumper->Add({{"type", "ParameterExpression"},
                     {"rest parameter", Spread()},
                     {"annotations", AstDumper::Optional(Annotations())}});
    }
}

void ParameterExpression::Dump(ir::SrcDumper *const dumper) const
{
    DumpAnnotations(dumper);

    if (IsRestParameter()) {
        Spread()->Dump(dumper);
    } else {
        ParameterExpression const *node = this;
        //  NOTE (DZ): temporary solution until node history starts working properly
        if (dumper->IsDeclgen() && OriginalNode() != nullptr) {
            node = OriginalNode()->AsParameterExpression();
        }

        auto const ident = node->Ident();
        ES2PANDA_ASSERT(ident != nullptr);

        auto const initializer = node->Initializer();
        bool dumpDefault = initializer != nullptr;
        //  Note (DZ, #30515): temporary solution until we fix the default parameter processing in constructors properly
        //  For parameters of primitive type in constructors we leave default value in declaration instead of `?: type`.
        if (dumpDefault) {
            auto const *const method = Parent()->Parent()->Parent();
            if (dumper->IsDeclgen() &&
                (method == nullptr || !method->IsMethodDefinition() || !method->AsMethodDefinition()->IsConstructor() ||
                 (ident->TsType() != nullptr && !ident->TsType()->IsUnboxableObject()))) {
                dumpDefault = false;
            }
        }

        ident->Dump(dumper);

        auto typeAnnotation = ident->AsAnnotatedExpression()->TypeAnnotation();
        if (typeAnnotation != nullptr) {
            if (node->IsOptional() && !dumpDefault) {
                dumper->Add("?");
            }

            if (dumper->IsDeclgen() && typeAnnotation->OriginalNode() != nullptr) {
                typeAnnotation = typeAnnotation->OriginalNode()->AsExpression()->AsTypeNode();
            }
            dumper->Add(": ");
            typeAnnotation->Dump(dumper);
        }

        if (dumpDefault) {
            dumper->Add(" = ");
            initializer->Dump(dumper);
        }
    }
}

ParameterExpression *ParameterExpression::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    AnnotatedExpression *identOrSpread = nullptr;
    if (Spread() != nullptr) {
        auto spreadClone = Spread()->Clone(allocator, nullptr);
        ES2PANDA_ASSERT(spreadClone != nullptr);
        identOrSpread = spreadClone->AsAnnotatedExpression();
    } else {
        auto identClone = Ident()->Clone(allocator, nullptr);
        ES2PANDA_ASSERT(identClone != nullptr);
        identOrSpread = identClone->AsAnnotatedExpression();
    }
    auto *const initializer =
        Initializer() != nullptr ? Initializer()->Clone(allocator, nullptr)->AsExpression() : nullptr;

    auto *const clone = Initializer() != nullptr
                            ? allocator->New<ParameterExpression>(identOrSpread, initializer, allocator)
                            : allocator->New<ParameterExpression>(identOrSpread, IsOptional(), allocator);
    ES2PANDA_ASSERT(identOrSpread != nullptr);
    // NOLINTNEXTLINE(clang-analyzer-core.CallAndMessage)
    identOrSpread->SetParent(clone);

    if (initializer != nullptr) {
        initializer->SetParent(clone);
    }

    ES2PANDA_ASSERT(clone != nullptr);
    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRequiredParams(GetRequiredParams());

    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }

    return clone;
}

}  // namespace ark::es2panda::ir
