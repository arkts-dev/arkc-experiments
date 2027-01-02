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
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "ir/srcDump.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/typeNode.h"
#include "varbinder/variable.h"
#include "parameterExpression.h"

namespace ark::es2panda::ir {

void ParameterExpression::BindDefault(VariableDeclaration *declaration)
{
    ES2PANDA_ASSERT(IsOptional() && Initializer() == nullptr && DefaultDeclaration() == nullptr);
    ES2PANDA_ASSERT(declaration->InitializedParameter() == nullptr && declaration->Declarators().size() == 1);
    EnsureStorage().defaultDeclaration = declaration;
    declaration->initializedParameter_ = this;
}

const Identifier *ParameterExpression::DeclaredIdent() const noexcept
{
    auto *declaration = DefaultDeclaration();
    return declaration == nullptr ? Ident() : declaration->Declarators().front()->Id()->AsIdentifier();
}

varbinder::Scope *DefaultParameterScope(VariableDeclaration const *statement) noexcept
{
    auto *parameter = statement->InitializedParameter();
    return parameter == nullptr || parameter->Variable() == nullptr ? nullptr : parameter->Variable()->GetScope();
}

ParameterExpression::ParameterExpression(Identifier *ident, TypeNode *annotation, Kind kind, ArenaAllocator *allocator,
                                         Expression *initializer)
    : AnnotationAllowed(AstNodeType::PARAMETER_EXPRESSION, allocator), ident_(ident), annotation_(annotation)
{
    KindField::Set(kind, &bitFields_);
    ES2PANDA_ASSERT(ident != nullptr);
    ident->SetParent(this);
    if (annotation != nullptr) {
        annotation->SetParent(this);
    }
    SetInitializer(initializer);
    auto end = annotation != nullptr ? annotation->End() : ident->End();
    SetRange({ident->Start(), initializer != nullptr ? initializer->End() : end});
}

void ParameterExpression::TransformChildren(const NodeTransformer &cb)
{
    SetIdent(cb(ident_)->AsIdentifier());
    if (annotation_ != nullptr) {
        ReplaceChild(annotation_, cb(annotation_)->AsExpression()->AsTypeNode());
    }
    if (auto *initializer = Initializer()) {
        SetInitializer(cb(initializer)->AsExpression());
    }
    TransformAnnotations(cb);
}

void ParameterExpression::Iterate(const NodeTraverser &cb) const
{
    cb(ident_);
    if (annotation_ != nullptr) {
        cb(annotation_);
    }
    if (auto *extra = GetStorage(); extra != nullptr && extra->initializer != nullptr) {
        cb(extra->initializer);
    }
    IterateAnnotations(cb);
}

void ParameterExpression::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ParameterExpression"},
                 {"name", Ident()},
                 {"rest", AstDumper::Optional(IsRestParameter())},
                 {"optional", AstDumper::Optional(IsOptional())},
                 {"typeAnnotation", AstDumper::Optional(TypeAnnotation())},
                 {"initializer", AstDumper::Optional(Initializer())},
                 {"annotations", AstDumper::Optional(Annotations())}});
}

void ParameterExpression::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    if (IsRestParameter()) {
        dumper->Add("...");
    }
    auto const *ident = dumper->IsDeclgen() ? DeclaredIdent() : Ident();
    ES2PANDA_ASSERT(ident != nullptr);
    ident->Dump(dumper);

    // The implementation supplies the default. Callers only need to know that
    // the argument may be omitted, including for named constructors.
    const bool dumpDefault = Initializer() != nullptr && !dumper->IsDeclgen();
    if (auto const *type = TypeAnnotation()) {
        if (IsOptional() && !dumpDefault) {
            dumper->Add("?");
        }
        dumper->Add(": ");
        type->Dump(dumper);
    }
    if (dumpDefault) {
        dumper->Add(" = ");
        Initializer()->Dump(dumper);
    }
}

ParameterExpression *ParameterExpression::Clone(ArenaAllocator *allocator, AstNode *parent)
{
    auto *ident = ident_->Clone(allocator, nullptr);
    ES2PANDA_ASSERT(ident != nullptr);
    auto *annotation = annotation_ != nullptr ? annotation_->Clone(allocator, nullptr) : nullptr;
    auto *initializer = Initializer() != nullptr ? Initializer()->Clone(allocator, nullptr)->AsExpression() : nullptr;
    auto *clone = allocator->New<ParameterExpression>(ident, annotation, KindField::Decode(bitFields_), allocator,
                                                     initializer);
    ES2PANDA_ASSERT(clone != nullptr);
    clone->SetParent(parent);
    clone->SetRange(Range());
    clone->SetAnnotations(Annotations());
    return clone;
}

}  // namespace ark::es2panda::ir
