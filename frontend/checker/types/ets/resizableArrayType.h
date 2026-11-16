/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES_RESIZABLE_ARRAY_TYPE_H
#define ES2PANDA_COMPILER_CHECKER_TYPES_RESIZABLE_ARRAY_TYPE_H

#include "checker/types/ets/objectType.h"
#include "checker/types/ets/objectTypeConstants.h"

namespace ark::es2panda::checker {

class ResizableArrayType final : public ObjectType {
public:
    explicit ResizableArrayType(const GlobalTypeContext &types, ArenaAllocator *allocator, ObjectType *super)
        : ObjectType(types, allocator, "", compiler::Signatures::BUILTIN_ARRAY, nullptr,
                     ObjectFlags::CLASS | ObjectFlags::BUILTIN_ARRAY | ObjectFlags::RESOLVED_SUPER)
    {
        SetSuperType(super);
        if (HasObjectFlag(ObjectFlags::BUILTIN_READONLY_ARRAY)) {
            AddTypeFlag(TypeFlag::READONLY);
        }
    }

    explicit ResizableArrayType(const GlobalTypeContext &types, ArenaAllocator *allocator, util::StringView name,
                                ir::AstNode *declNode, ObjectFlags flags)
        : ObjectType(types, allocator, name, compiler::Signatures::BUILTIN_ARRAY, declNode, flags)
    {
        if (HasObjectFlag(ObjectFlags::BUILTIN_READONLY_ARRAY)) {
            AddTypeFlag(TypeFlag::READONLY);
        }
    }

    NO_COPY_SEMANTIC(ResizableArrayType);
    NO_MOVE_SEMANTIC(ResizableArrayType);

    ResizableArrayType() = delete;
    ~ResizableArrayType() override = default;

    Type *ElementType()
    {
        ES2PANDA_ASSERT(TypeArguments().size() == 1U);
        return TypeArguments().front();
    }

    const Type *ElementType() const
    {
        ES2PANDA_ASSERT(TypeArguments().size() == 1U);
        return TypeArguments().front();
    }

    void Iterate(const TypeTraverser &func) const override;
    void ToString(std::stringstream &ss, [[maybe_unused]] bool precise) const override;
};

}  // namespace ark::es2panda::checker

#endif
