/**
 * Copyright (c) 2021-2024 Huawei Device Co., Ltd.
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

#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/expressions/identifier.h"
#include "importSpecifier.h"

#include "ir/astDump.h"
#include "ir/srcDump.h"

namespace ark::es2panda::ir {
void ImportSpecifier::TransformChildren(const NodeTransformer &cb)
{
    if (auto *replacement = cb(imported_); replacement != imported_) {
        imported_->SetTransformedNode(replacement);
        ReplaceChild(imported_, replacement->AsIdentifier());
    }
    if (alias_ != nullptr) {
        if (auto *replacement = cb(alias_); replacement != alias_) {
            alias_->SetTransformedNode(replacement);
            ReplaceChild(alias_, replacement->AsIdentifier());
        }
    }
}

void ImportSpecifier::Iterate(const NodeTraverser &cb) const
{
    cb(imported_);
    if (alias_ != nullptr) {
        cb(alias_);
    }
}

void ImportSpecifier::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ImportSpecifier"},
                 {"typeOnly", AstDumper::Optional(HasAnyModifier(ModifierFlags::TYPE_ONLY))},
                 {"local", Local()},
                 {"imported", imported_}});
}

void ImportSpecifier::Dump(ir::SrcDumper *dumper) const
{
    if (HasAnyModifier(ModifierFlags::TYPE_ONLY)) {
        dumper->Add("type ");
    }
    if (imported_->Name() == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
        dumper->Add("default");
    } else {
        imported_->Dump(dumper);
    }
    if (alias_ != nullptr) {
        dumper->Add(" as ");
        alias_->Dump(dumper);
    }
}

}  // namespace ark::es2panda::ir
