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

#include "ir/astNodeHelpers.h"
#include "ir/ets/typeReference.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "annotationDeclaration.h"
#include "ir/astDump.h"
#include "ir/srcDump.h"

namespace ark::es2panda::ir {

void AnnotationDeclaration::SetInternalName(util::StringView internalName)
{
    this->AsMutable<AnnotationDeclaration>()->internalName_ = internalName;
}

[[nodiscard]] const ArenaVector<AstNode *> &AnnotationDeclaration::Properties()
{
    auto newNode = this->AsMutable<AnnotationDeclaration>();
    return newNode->properties_;
}

void AnnotationDeclaration::TransformChildren(const NodeTransformer &cb)
{
    for (auto *&property : VectorIterationGuard(properties_)) {
        property = cb(property);
    }
    if (expr_ != nullptr) {
        expr_ = cb(expr_)->AsExpression();
    }
    TransformAnnotations(cb);
}
void AnnotationDeclaration::Iterate(const NodeTraverser &cb) const
{
    auto const expr = AsMutable<AnnotationDeclaration>()->expr_;
    if (expr != nullptr) {
        cb(expr);
    }

    for (auto *it : VectorIterationGuard(Properties())) {
        cb(it);
    }

    IterateAnnotations(cb);
}

void AnnotationDeclaration::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"Expr", Expr()}, {"properties", Properties()}, {"annotations", AstDumper::Optional(Annotations())}});
}

void AnnotationDeclaration::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    ES2PANDA_ASSERT(Expr() != nullptr);
    if (ir::IsExported(this)) {
        dumper->Add("export ");
    }
    dumper->Add("@interface ");
    Expr()->Dump(dumper);
    dumper->Add(" {");

    auto const properties = Properties();
    if (!properties.empty()) {
        dumper->IncrIndent();
        dumper->Endl();
        for (auto elem : properties) {
            elem->Dump(dumper);
            if (elem != properties.back()) {
                dumper->Endl();
            }
        }
        dumper->DecrIndent();
        dumper->Endl();
    }
    dumper->Add("}");
}
Identifier *AnnotationDeclaration::GetBaseName() const
{
    if (Expr()->IsIdentifier()) {
        return AsMutable<AnnotationDeclaration>()->expr_->AsIdentifier();
    }
    return expr_->AsTypeReference()->TargetName();
}
}  // namespace ark::es2panda::ir
