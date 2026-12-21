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

#include "checker/checker.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
#include "compiler/base/memberAccess.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "varbinder/variable.h"

#include <string>

namespace ark::es2panda::compiler {

checker::Type const *GetMemberReceiverType(ir::MemberExpression const *member)
{
    if (auto *receiver = member->ReceiverType(); receiver != nullptr) {
        return receiver;
    }
    // LEGACY manually bound lowering/plugin nodes can omit this metadata.
    return member->Object()->TsType();
}

varbinder::LocalVariable *GetTupleField(checker::Checker *checker, checker::TupleType const *tuple, size_t index)
{
    ES2PANDA_ASSERT(index < tuple->GetTupleSize());
    auto *field = tuple->GetWrapperType()->GetOwnProperty(checker, checker::PropertyType::INSTANCE_FIELD,
                                                          util::StringView("$" + std::to_string(index)));
    ES2PANDA_ASSERT(field != nullptr);
    return field;
}

varbinder::LocalVariable *GetTupleField(checker::Checker *checker, ir::MemberExpression const *member)
{
    auto *receiver = GetMemberReceiverType(member);
    if (!member->IsComputed() || receiver == nullptr || !receiver->IsTupleType()) {
        return nullptr;
    }
    auto const &index = member->Property()->AsNumberLiteral()->Number();
    ES2PANDA_ASSERT(index.IsInteger() && index.GetLong() >= 0);
    return GetTupleField(checker, receiver->AsTupleType(), static_cast<size_t>(index.GetLong()));
}

}  // namespace ark::es2panda::compiler
