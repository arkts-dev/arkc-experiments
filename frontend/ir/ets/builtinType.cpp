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

#include "builtinType.h"

#include "ir/astDump.h"
#include "ir/srcDump.h"

namespace ark::es2panda::ir {
void BuiltinType::TransformChildren(const NodeTransformer &cb)
{
    TransformAnnotations(cb);
}

void BuiltinType::Iterate(const NodeTraverser &cb) const
{
    IterateAnnotations(cb);
}

void BuiltinType::Dump(AstDumper *dumper) const
{
    dumper->Add({{"type", "BuiltinType"},
                 {"name", lexer::TokenToString(keyword_)},
                 {"annotations", AstDumper::Optional(Annotations())}});
}

void BuiltinType::Dump(SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    dumper->Add(lexer::TokenToString(keyword_));
}

BuiltinType *BuiltinType::Clone(ArenaAllocator *allocator, AstNode *parent)
{
    auto *clone = allocator->New<BuiltinType>(keyword_, allocator);
    ES2PANDA_ASSERT(clone != nullptr);
    clone->SetParent(parent);
    clone->AddModifiers(Modifiers());
    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }
    clone->SetRange(Range());
    return clone;
}
}  // namespace ark::es2panda::ir
