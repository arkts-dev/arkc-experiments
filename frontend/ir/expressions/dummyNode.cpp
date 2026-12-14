/**
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

#include "dummyNode.h"

#include "ir/astDump.h"
#include "ir/srcDump.h"
#include "ir/typeNode.h"

namespace ark::es2panda::ir {
void DummyNode::TransformChildren([[maybe_unused]] const NodeTransformer &cb)
{
}

void DummyNode::Iterate([[maybe_unused]] const NodeTraverser &cb) const {}

void DummyNode::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "DummyNode"},
                 {"name", name_},
                 {"indexName", indexName_},
                 {"returnType", AstDumper::Optional(GetReturnTypeLiteral())}});
}

void DummyNode::Dump(ir::SrcDumper *dumper) const
{
    if (!IsDeclareIndexer()) {
        dumper->Add(name_.Utf8());
        return;
    }
    dumper->Add('[');
    dumper->Add(indexName_.Utf8());
    dumper->Add(": ");
    indexTypeAnno_->Dump(dumper);
    dumper->Add("]: ");
    returnType_->Dump(dumper);
    dumper->Add(';');
}

}  // namespace ark::es2panda::ir
