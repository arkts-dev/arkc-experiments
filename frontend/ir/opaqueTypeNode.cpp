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

#include "checker/types/type.h"
#include "checker/typePrinter.h"
#include "checker/types/ets/wildcardType.h"
#include "checker/types/ets/typeParameter.h"
#include "ir/astNode.h"
#include "ir/typeNode.h"
#include "opaqueTypeNode.h"
#include "ir/astDump.h"
#include "ir/srcDump.h"

namespace ark::es2panda::ir {

OpaqueTypeNode::OpaqueTypeNode(checker::Type *const type, ArenaAllocator *const allocator)
    : TypeNode(AstNodeType::OPAQUE_TYPE_NODE, allocator)
{
    ES2PANDA_ASSERT(type != nullptr);
    SetTsType(!type->IsWildcardType() ? type : type->AsWildcardType()->GetUnderlying()->GetConstraintType());
}

void OpaqueTypeNode::TransformChildren([[maybe_unused]] const NodeTransformer &cb)
{
    TransformAnnotations(cb);
}

void OpaqueTypeNode::Iterate([[maybe_unused]] const NodeTraverser &cb) const
{
    IterateAnnotations(cb);
}

void OpaqueTypeNode::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "OpaqueType"}, {"annotations", AstDumper::Optional(Annotations())}});
}

void OpaqueTypeNode::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    dumper->Add(checker::TypePrinter::ToString((TsType() != nullptr ? TsType() : InputType())));
}

void OpaqueTypeNode::CleanCheckInformation() {}

void OpaqueTypeNode::CleanUp()
{
    if (TsType() != nullptr) {
        inputType_ = TsType();
    }
    AstNode::CleanUp();
}

}  // namespace ark::es2panda::ir
