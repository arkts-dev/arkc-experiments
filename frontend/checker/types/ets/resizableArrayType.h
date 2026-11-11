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
    explicit ResizableArrayType(ArenaAllocator *allocator, ObjectType *super)
        : ObjectType(allocator, "", compiler::Signatures::BUILTIN_ARRAY, nullptr,
                     ObjectFlags::CLASS | ObjectFlags::BUILTIN_ARRAY | ObjectFlags::RESOLVED_SUPER),
          element_(nullptr)
    {
        SetSuperType(super);
        if (HasObjectFlag(ObjectFlags::BUILTIN_READONLY_ARRAY)) {
            AddTypeFlag(TypeFlag::READONLY);
        }
    }

    explicit ResizableArrayType(ArenaAllocator *allocator, util::StringView name,
                                std::tuple<ir::AstNode *, ObjectFlags, TypeRelation *> info)
        : ObjectType(allocator, name, compiler::Signatures::BUILTIN_ARRAY, info), element_(nullptr)
    {
        if (HasObjectFlag(ObjectFlags::BUILTIN_READONLY_ARRAY)) {
            AddTypeFlag(TypeFlag::READONLY);
        }
    }

    explicit ResizableArrayType(ArenaAllocator *allocator, ObjectType *super, TypeRelation *relation, Type *element)
        : ObjectType(allocator, "", compiler::Signatures::BUILTIN_ARRAY,
                     std::make_tuple(nullptr,
                                     ObjectFlags::CLASS | ObjectFlags::BUILTIN_ARRAY | ObjectFlags::RESOLVED_SUPER,
                                     relation)),
          element_(element)
    {
        SetSuperType(super);
        variable_ = super->Variable();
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
        if (element_ == nullptr) {
            element_ = TypeArguments()[0];
        }
        return element_;
    }

    const Type *ElementType() const
    {
        return TypeArguments()[0];
    }

    void SetElementType(Type *element)
    {
        element_ = element;
    }

    ResizableArrayType *Substitute(TypeRelation *relation, const Substitution *substitution) override;

    void Iterate(const TypeTraverser &func) const override;
    void ToString(std::stringstream &ss, [[maybe_unused]] bool precise) const override;

private:
    Type *element_;
};

}  // namespace ark::es2panda::checker

#endif
