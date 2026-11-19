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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES_ENUM_TYPE_H
#define ES2PANDA_COMPILER_CHECKER_TYPES_ENUM_TYPE_H

#include "checker/types/ets/objectType.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "checker/types/typeFlag.h"
#include "ir/base/classProperty.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "util/es2pandaMacros.h"

namespace ark::es2panda::checker {

class EnumType : public ObjectType {
public:
    NO_COPY_SEMANTIC(EnumType);
    NO_MOVE_SEMANTIC(EnumType);

    EnumType() = delete;
    ~EnumType() override = default;

    static constexpr std::string_view TO_STRING_METHOD_NAME {"toString"};
    static constexpr std::string_view VALUE_OF_METHOD_NAME {"valueOf"};
    static constexpr std::string_view GET_NAME_METHOD_NAME {"getName"};
    static constexpr std::string_view GET_VALUE_OF_METHOD_NAME {"getValueOf"};
    static constexpr std::string_view FROM_VALUE_METHOD_NAME {"fromValue"};
    static constexpr std::string_view VALUES_METHOD_NAME {"values"};
    static constexpr std::string_view GET_ORDINAL_METHOD_NAME {"getOrdinal"};
    static constexpr std::string_view DOLLAR_GET_METHOD_NAME {"$_get"};
    static constexpr std::string_view ITEMS_ARRAY_NAME {"#ItemsArray"};

    auto GetOrdinalFromMemberName(std::string_view name) const
    {
        return memberNameToOrdinal_.at(name);
    }

    auto GetValueLiteralFromOrdinal(size_t ord) const
    {
        ES2PANDA_ASSERT(ord < membersValues_.size());
        return membersValues_[ord];
    }

    bool NodeIsEnumLiteral(ir::Expression *node) const
    {
        ES2PANDA_ASSERT(node->TsType() == this);
        if (!node->IsMemberExpression()) {
            return false;
        }

        auto mobj = node->AsMemberExpression()->Object();
        if (mobj->TsType() == this) {
            // No need to search properties since enum-literals are the only enum-type properties
            // NOTE(dkofanov): For some reason, 'enumLowering' changes 'CLASS' to 'ENUM_LITERAL', instead of 'ENUM'.
            ES2PANDA_ASSERT(GetDeclNode()->AsClassDefinition()->IsEnumTransformed());
            return true;
        }
        return false;
    }

    [[nodiscard]] Type *EnumAnnotedType() noexcept
    {
        return enumType_;
    }

    void SetEnumType(ir::TypeNode *typeNode, Checker *checker) noexcept;

    [[nodiscard]] const Type *EnumAnnotedType() const noexcept
    {
        return enumType_;
    }

    virtual bool CheckBuiltInType(const Checker *checker, ObjectFlags flag) const noexcept = 0;

    Type *Underlying() const;


protected:

    // CC-OFFNXT(G.FUN.01-CPP) solid logic
    // NOLINTNEXTLINE(cppcoreguidelines-pro-type-member-init)
    explicit EnumType(const GlobalTypeContext &types, ArenaAllocator *allocator, util::StringView name,
                      util::StringView internalName, ir::AstNode *declNode, ObjectFlags const flag,
                      UtilityProjection const *projection, bool readonly, ObjectType *base)
        : ObjectType(types, allocator, name, internalName, declNode, ObjectFlags::CLASS | flag, projection, readonly,
                     (flag & ObjectFlags::NUMERIC_ENUM_OBJECT) != 0 ? TypeFlag::NUMERIC_ENUM : TypeFlag::STRING_ENUM,
                     base),
          memberNameToOrdinal_(allocator->Adapter())
    {
        InitElementsShortcuts(declNode->AsClassDefinition());
    }

    Type *enumType_ {nullptr};  // NOLINT(misc-non-private-member-variables-in-classes)

private:
    void InitElementsShortcuts(ir::ClassDefinition *declNode);

private:
    ArenaMap<util::StringView, size_t> memberNameToOrdinal_;
    ArenaVector<ir::Expression *> membersValues_;
};

class NumericEnumType final : public EnumType {
public:
    explicit NumericEnumType(const GlobalTypeContext &types, ArenaAllocator *allocator, util::StringView name,
                             util::StringView internalName, ir::AstNode *declNode,
                             UtilityProjection const *projection = nullptr, bool readonly = false,
                             ObjectFlags flags = ObjectFlags::NO_OPTS, ObjectType *base = nullptr)
        : EnumType(types, allocator, name, internalName, declNode,
                   static_cast<ObjectFlags>(flags | ObjectFlags::NUMERIC_ENUM_OBJECT), projection, readonly, base)
    {
    }

    NO_COPY_SEMANTIC(NumericEnumType);
    NO_MOVE_SEMANTIC(NumericEnumType);

    NumericEnumType() = delete;
    ~NumericEnumType() override = default;

    [[nodiscard]] bool CheckBuiltInType(const Checker *checker, ObjectFlags flag) const noexcept override;

    [[nodiscard]] bool NonAnnotedHasDouble(Checker *checker) const;
};

class StringEnumType final : public EnumType {
public:
    explicit StringEnumType(const GlobalTypeContext &types, ArenaAllocator *allocator, util::StringView name,
                            util::StringView internalName, ir::AstNode *declNode,
                            UtilityProjection const *projection = nullptr, bool readonly = false,
                            ObjectFlags flags = ObjectFlags::NO_OPTS, ObjectType *base = nullptr)
        : EnumType(types, allocator, name, internalName, declNode,
                   static_cast<ObjectFlags>(flags | ObjectFlags::STRING_ENUM_OBJECT), projection, readonly, base)
    {
    }

    NO_COPY_SEMANTIC(StringEnumType);
    NO_MOVE_SEMANTIC(StringEnumType);

    StringEnumType() = delete;
    ~StringEnumType() override = default;

    [[nodiscard]] bool CheckBuiltInType(const Checker *checker, ObjectFlags flag) const noexcept override;
};

}  // namespace ark::es2panda::checker

#endif
