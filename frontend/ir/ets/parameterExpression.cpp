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

#include "ir/annotationAllowed.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/spreadElement.h"
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "ir/srcDump.h"
#include "ir/typeNode.h"
#include "varbinder/variable.h"
#include "parameterExpression.h"

namespace ark::es2panda::ir {

ParameterExpression *ParameterForDefaultInitializer(AstNode const *statement) noexcept
{
    if (statement == nullptr || !statement->IsVariableDeclaration()) {
        return nullptr;
    }
    auto *origin = statement->OriginalNode();
    return origin != nullptr && origin->IsParameterExpression() ? origin->AsParameterExpression() : nullptr;
}

varbinder::Scope *DefaultParameterScope(AstNode const *statement) noexcept
{
    auto *parameter = ParameterForDefaultInitializer(statement);
    return parameter == nullptr || parameter->Variable() == nullptr ? nullptr : parameter->Variable()->GetScope();
}

void ParameterExpression::SetSpread(SpreadElement *spread)
{
    spread_ = spread;
    if (spread != nullptr) {
        spread->SetParent(this);
        ident_ = spread->Argument()->AsIdentifier();
    }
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
    return AsMutable<ParameterExpression>()->ident_;
}

Identifier *ParameterExpression::Ident() noexcept
{
    return AsMutable<ParameterExpression>()->ident_;
}

const SpreadElement *ParameterExpression::RestParameter() const noexcept
{
    return AsMutable<ParameterExpression>()->spread_;
}

SpreadElement *ParameterExpression::RestParameter() noexcept
{
    return AsMutable<ParameterExpression>()->spread_;
}

const Expression *ParameterExpression::Initializer() const noexcept
{
    return AsMutable<ParameterExpression>()->initializer_;
}

Expression *ParameterExpression::Initializer() noexcept
{
    return AsMutable<ParameterExpression>()->initializer_;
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

void ParameterExpression::TransformChildren(const NodeTransformer &cb)
{
    if (IsRestParameter()) {
        SetSpread(cb(Spread())->AsRestElement());
    } else {
        SetIdent(cb(Ident())->AsIdentifier());
    }
    if (auto *initializer = Initializer()) {
        SetInitializer(cb(initializer)->AsExpression());
    }
    TransformAnnotations(cb);
}

void ParameterExpression::Iterate(const NodeTraverser &cb) const
{
    if (IsRestParameter()) {
        auto const spread = AsMutable()->AsParameterExpression()->spread_;
        cb(spread);
    } else {
        auto const ident = AsMutable()->AsParameterExpression()->ident_;
        cb(ident);
    }

    auto const initializer = AsMutable()->AsParameterExpression()->initializer_;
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
        auto const *ident = Ident();
        ES2PANDA_ASSERT(ident != nullptr);
        auto const *initializer = Initializer();
        // The implementation supplies the default. Callers only need to know that
        // the argument may be omitted, including for named constructors.
        const bool dumpDefault = initializer != nullptr && !dumper->IsDeclgen();

        auto const *original = ident->OriginalNode();
        if (dumper->IsDeclgen() && original != nullptr && original->IsIdentifier()) {
            ident = original->AsIdentifier();
        }
        ident->Dump(dumper);

        auto *typeAnnotation = TypeAnnotation();
        if (typeAnnotation != nullptr) {
            if (IsOptional() && !dumpDefault) {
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

    clone->SetRange(Range());
    clone->SetAnnotations(Annotations());

    return clone;
}

}  // namespace ark::es2panda::ir
