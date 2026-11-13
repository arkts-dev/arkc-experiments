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
    explicit StringType(ArenaAllocator *allocator, ObjectType *super)
        : ObjectType(allocator, "", compiler::Signatures::BUILTIN_STRING, super->GetDeclNode(),
                     ObjectFlags::CLASS | ObjectFlags::STRING | ObjectFlags::RESOLVED_SUPER)
    {
        SetSuperType(super);
    }

    explicit StringType(ArenaAllocator *allocator, ObjectType *super, GlobalTypeContext *types)
        : ObjectType(allocator, "", compiler::Signatures::BUILTIN_STRING,
                     std::make_tuple(super->GetDeclNode(),
                                     ObjectFlags::CLASS | ObjectFlags::STRING | ObjectFlags::RESOLVED_SUPER, types))
    {
        SetSuperType(super);
    }

    explicit StringType(ArenaAllocator *allocator, ObjectType *super, GlobalTypeContext *types, util::StringView value)
        : ObjectType(allocator, "", compiler::Signatures::BUILTIN_STRING,
                     std::make_tuple(super->GetDeclNode(),
                                     ObjectFlags::CLASS | ObjectFlags::STRING | ObjectFlags::RESOLVED_SUPER, types)),
          value_(value)
    {
        SetSuperType(super);
        AddTypeFlag(TypeFlag::CONSTANT);
        variable_ = super->Variable();
    }

    [[nodiscard]] bool Identical(TypeRelation *relation, Type *other) override;
    bool AssignmentSource(TypeRelation *relation, Type *target) override;
    void AssignmentTarget(TypeRelation *relation, Type *source) override;
    Type *Instantiate(ArenaAllocator *allocator, TypeRelation *relation, GlobalTypesHolder *globalTypes) override;
    void IsSupertypeOf(TypeRelation *relation, Type *source) override;
    void IsSubtypeOf(TypeRelation *relation, Type *source) override;

    void ToString(std::stringstream &ss, [[maybe_unused]] bool precise) const override
    {
        if (IsConstantType() && !value_.Is(ERROR_LITERAL)) {
            ss << "\"" << value_ << "\"";
        } else {
            ss << lexer::TokenToString(lexer::TokenType::KEYW_STRING);
        }
    }

    void ToAssemblerType(std::stringstream &ss) const override
    {
        ss << compiler::Signatures::BUILTIN_STRING;
    }

    util::StringView GetValue() const
    {
        return value_;
    }

private:
    util::StringView value_ {};
};
}  // namespace ark::es2panda::checker

#endif
