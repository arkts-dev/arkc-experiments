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

#include "checker/typeErasure.h"
#include "compiler/core/runtimeTypeEncoding.h"
#include "util/es2pandaMacros.h"
namespace ark::es2panda::compiler {

pandasm::Type EncodeRuntimeType(checker::RuntimeType const &type)
{
    ES2PANDA_ASSERT(type.kind != checker::RuntimeType::Kind::INVALID);
    auto const &base = type.kind == checker::RuntimeType::Kind::ARRAY ? *type.members[0] : type;
    return pandasm::Type(base.name.Mutf8(), type.rank);
}

}  // namespace ark::es2panda::compiler
