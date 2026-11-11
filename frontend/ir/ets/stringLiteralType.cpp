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

#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/srcDump.h"
#include "stringLiteralType.h"

#include "checker/checker.h"

namespace ark::es2panda::ir {
void StringLiteralType::TransformChildren([[maybe_unused]] const NodeTransformer &cb,
                                          [[maybe_unused]] std::string_view const transformationName)
{
    TransformAnnotations(cb, transformationName);
}

void StringLiteralType::Iterate(const NodeTraverser &cb) const
{
    IterateAnnotations(cb);
}

void StringLiteralType::Dump(ir::AstDumper *dumper) const
{
    dumper->Add(
        {{"type", "StringLiteralType"}, {"value", value_}, {"annotations", AstDumper::Optional(Annotations())}});
}

void StringLiteralType::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    dumper->Add("\"" + value_.Mutf8() + "\"");
}

checker::Type *StringLiteralType::GetType([[maybe_unused]] checker::Checker *checker)
{
    SetTsType(checker->CreateStringLiteralType(value_));
    return TsType();
}

StringLiteralType *StringLiteralType::Clone(ArenaAllocator *allocator, AstNode *parent)
{
    auto *const clone = allocator->New<ir::StringLiteralType>(value_, allocator);

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }

    clone->SetRange(Range());
    return clone;
}
}  // namespace ark::es2panda::ir
