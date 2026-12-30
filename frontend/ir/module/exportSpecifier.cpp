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

#include "ir/astNode.h"
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "ir/astDump.h"
#include "ir/srcDump.h"
#include "exportSpecifier.h"

namespace ark::es2panda::ir {
Expression *ExportSpecifier::BindDefaultValue(Identifier *local)
{
    ES2PANDA_ASSERT(value_ != nullptr && local_ == nullptr && alias_ == nullptr);
    auto *value = value_;
    DetachChild(value);
    value_ = nullptr;
    ReplaceChild(local_, local);
    return value;
}

void ExportSpecifier::TransformChildren(const NodeTransformer &cb)
{
    if (value_ != nullptr) {
        if (auto *replacement = cb(value_); replacement != value_) {
            value_->SetTransformedNode(replacement);
            ReplaceChild(value_, replacement->AsExpression());
        }
        return;
    }
    if (auto *replacement = cb(local_); replacement != local_) {
        local_->SetTransformedNode(replacement);
        ReplaceChild(local_, replacement->AsIdentifier());
    }
    if (alias_ != nullptr) {
        if (auto *replacement = cb(alias_); replacement != alias_) {
            alias_->SetTransformedNode(replacement);
            ReplaceChild(alias_, replacement->AsIdentifier());
        }
    }
}

void ExportSpecifier::Iterate(const NodeTraverser &cb) const
{
    if (value_ != nullptr) {
        cb(value_);
        return;
    }
    cb(local_);
    if (alias_ != nullptr) {
        cb(alias_);
    }
}

void ExportSpecifier::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ExportSpecifier"},
                 {"typeOnly", AstDumper::Optional(HasAnyModifier(ModifierFlags::TYPE_ONLY))},
                 {"local", AstDumper::Optional(local_)},
                 {"exported", AstDumper::Optional(alias_)},
                 {"default", AstDumper::Optional(IsDefaultExport())},
                 {"value", AstDumper::Optional(value_)}});
}

void ExportSpecifier::Dump(ir::SrcDumper *dumper) const
{
    if (HasAnyModifier(ModifierFlags::TYPE_ONLY)) {
        dumper->Add("type ");
    }
    if (value_ != nullptr) {
        dumper->Add("(");
        value_->Dump(dumper);
        dumper->Add(") as default");
        return;
    }
    local_->Dump(dumper);
    if (IsDefaultExport()) {
        dumper->Add(" as default");
    } else if (alias_ != nullptr) {
        dumper->Add(" as ");
        alias_->Dump(dumper);
    }
}

}  // namespace ark::es2panda::ir
