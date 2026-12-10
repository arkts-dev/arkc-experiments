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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES_STRING_TYPE_H
#define ES2PANDA_COMPILER_CHECKER_TYPES_STRING_TYPE_H

#include "checker/types/ets/objectType.h"

namespace ark::es2panda::checker {
class StringType final : public ObjectType {
public:
    explicit StringType(const GlobalTypeContext &types, ArenaAllocator *allocator, ObjectType *super,
                        util::StringView value, bool readonly = false)
        : ObjectType(types, allocator, "", super->GetDeclNode()->AsClassDefinition()->InternalName(),
                     super->GetDeclNode(), ObjectFlags::CLASS | ObjectFlags::STRING, nullptr, readonly,
                     TypeFlag::STRING_LITERAL),
          value_(value)
    {
        SetSuperType(super);
        MarkHeaderResolved(ObjectFlags::RESOLVED_HEADER);
        variable_ = super->Variable();
    }


    util::StringView GetValue() const
    {
        return value_;
    }

private:
    util::StringView const value_;
};
}  // namespace ark::es2panda::checker

#endif
