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
#include "nullishTypes.h"

#include "checker/checker.h"

namespace ark::es2panda::ir {
void UndefinedType::TransformChildren([[maybe_unused]] const NodeTransformer &cb,
                                      [[maybe_unused]] std::string_view const transformationName)
{
    TransformAnnotations(cb, transformationName);
}

void UndefinedType::Iterate(const NodeTraverser &cb) const
{
    IterateAnnotations(cb);
}

void UndefinedType::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "UndefinedType"}, {"annotations", AstDumper::Optional(Annotations())}});
}

void UndefinedType::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    dumper->Add("undefined");
}

checker::Type *UndefinedType::GetType([[maybe_unused]] checker::Checker *checker)
{
    SetTsType(checker->GlobalUndefinedType());
    return TsType();
}

UndefinedType *UndefinedType::Clone(ArenaAllocator *allocator, AstNode *parent)
{
    auto *const clone = allocator->New<ir::UndefinedType>(allocator);
    ES2PANDA_ASSERT(clone);

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }

    return clone;
}

void NullType::TransformChildren([[maybe_unused]] const NodeTransformer &cb,
                                 [[maybe_unused]] std::string_view const transformationName)
{
    TransformAnnotations(cb, transformationName);
}

void NullType::Iterate(const NodeTraverser &cb) const
{
    IterateAnnotations(cb);
}

void NullType::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "NullType"}, {"annotations", AstDumper::Optional(Annotations())}});
}

void NullType::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    dumper->Add("null");
}

checker::Type *NullType::GetType([[maybe_unused]] checker::Checker *checker)
{
    SetTsType(checker->GlobalNullType());
    return TsType();
}

NullType *NullType::Clone(ArenaAllocator *allocator, AstNode *parent)
{
    auto *const clone = allocator->New<ir::NullType>(allocator);
    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }

    return clone;
}
}  // namespace ark::es2panda::ir
