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

#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "tsEnumMember.h"

#include "ir/astDump.h"
#include "ir/srcDump.h"

namespace ark::es2panda::ir {

void TSEnumMember::SetImplicitValue(NumberLiteral *value)
{
    ES2PANDA_ASSERT(isGenerated_ && init_ == nullptr && value != nullptr);
    init_ = value;
    value->SetParent(this);
    value->SetRange({key_->End(), key_->End()});
}

void TSEnumMember::TransformChildren(const NodeTransformer &cb)
{
    key_ = cb(key_)->AsExpression();
    if (init_ != nullptr) {
        init_ = cb(init_)->AsExpression();
    }
}

void TSEnumMember::Iterate(const NodeTraverser &cb) const
{
    cb(key_);

    if (init_ != nullptr) {
        cb(init_);
    }
}

void TSEnumMember::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "TSEnumMember"}, {"id", key_}, {"initializer", AstDumper::Optional(init_)}});
}

void TSEnumMember::Dump(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(key_ != nullptr);
    key_->Dump(dumper);
    if (init_ != nullptr) {
        dumper->Add(" = ");
        init_->Dump(dumper);
    }
}

util::StringView TSEnumMember::Name() const
{
    ES2PANDA_ASSERT(key_->IsIdentifier());
    return key_->AsIdentifier()->Name();
}

}  // namespace ark::es2panda::ir
