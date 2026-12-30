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
#include "ir/expressions/identifier.h"
#include "importNamespaceSpecifier.h"

#include "ir/astDump.h"
#include "ir/srcDump.h"

namespace ark::es2panda::ir {
void ImportNamespaceSpecifier::TransformChildren(const NodeTransformer &cb)
{
    if (local_ == nullptr) {
        return;
    }
    if (auto *transformedNode = cb(local_); local_ != transformedNode) {
        local_->SetTransformedNode(transformedNode);
        local_ = transformedNode->AsIdentifier();
        local_->SetParent(this);
    }
}

void ImportNamespaceSpecifier::Iterate(const NodeTraverser &cb) const
{
    if (local_ != nullptr) {
        cb(local_);
    }
}

void ImportNamespaceSpecifier::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ImportNamespaceSpecifier"}, {"local", AstDumper::Optional(local_)}});
}

void ImportNamespaceSpecifier::Dump(ir::SrcDumper *dumper) const
{
    dumper->Add("*");
    if (local_ != nullptr) {
        dumper->Add(" as ");
        local_->Dump(dumper);
    }
}

}  // namespace ark::es2panda::ir
