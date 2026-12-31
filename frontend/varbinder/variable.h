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

#ifndef ES2PANDA_COMPILER_SCOPES_VARIABLE_H
#define ES2PANDA_COMPILER_SCOPES_VARIABLE_H

#include "ir/irnode.h"
#include "varbinder/variableFlags.h"

namespace ark::es2panda::checker {
class Type;
enum class PropertyType;
// NOLINTBEGIN(readability-redundant-declaration)
bool IsTypeError(Type const *tp);
bool ContainsTypeError(Type const *type);
// NOLINTEND(readability-redundant-declaration)
}  // namespace ark::es2panda::checker

namespace ark::es2panda::varbinder {
class Decl;
class Scope;
class LocalVariable;

class Variable {
public:
    NO_COPY_SEMANTIC(Variable);
    NO_MOVE_SEMANTIC(Variable);

    [[nodiscard]] bool IsLocalVariable() const noexcept
    {
        return kind_ == Kind::LOCAL;
    }

    [[nodiscard]] bool IsGlobalVariable() const noexcept
    {
        return kind_ == Kind::GLOBAL;
    }

    LocalVariable *AsLocalVariable();
    const LocalVariable *AsLocalVariable() const;

    [[nodiscard]] const Decl *Declaration() const noexcept
    {
        return decl_;
    }

    [[nodiscard]] Decl *Declaration() noexcept
    {
        return decl_;
    }

    [[nodiscard]] VariableFlags Flags() const noexcept
    {
        return flags_;
    }

    [[nodiscard]] checker::Type *TsType() const
    {
        return tsType_;
    }

    [[nodiscard]] Scope *GetScope() const noexcept
    {
        return scope_;
    }

    checker::Type *SetTsType(checker::Type *tsType) noexcept
    {
        return (tsType_ = tsType);
    }

    void SetScope(varbinder::Scope *scope) noexcept
    {
        scope_ = scope;
    }

    void AddFlag(VariableFlags flag) noexcept
    {
        flags_ |= flag;
    }

    [[nodiscard]] bool HasFlag(VariableFlags flag) const noexcept
    {
        return (flags_ & flag) != 0;
    }

    [[nodiscard]] bool IsTypeDeclaration() const noexcept
    {
        return HasFlag(VariableFlags::CLASS_OR_INTERFACE_OR_ENUM | VariableFlags::TYPE_ALIAS);
    }

    void RemoveFlag(VariableFlags flag) noexcept
    {
        flags_ &= ~flag;
    }

    [[nodiscard]] const util::StringView &Name() const;

protected:
    enum class Kind : uint8_t { LOCAL, GLOBAL };
    Variable(Kind kind, Decl *decl, VariableFlags flags) : decl_(decl), flags_(flags), kind_(kind) {}
    ~Variable() = default;

private:
    const EPtr<Decl> decl_;
    VariableFlags flags_;
    const Kind kind_;
    EPtr<checker::Type> tsType_ {};
    EPtr<Scope> scope_ {};
};

class LocalVariable final : public Variable {
public:
    explicit LocalVariable(Decl *decl, VariableFlags flags);
    explicit LocalVariable(const VariableFlags flags);

    // An applied member has its own type, but resolves in the original declaration's scope.
    explicit LocalVariable(LocalVariable *member);

    LocalVariable *Original() const
    {
        return original_;
    }

private:
    const EPtr<LocalVariable> original_ {this};
};

class GlobalVariable final : public Variable {
public:
    GlobalVariable(Decl *decl, VariableFlags flags) : Variable(Kind::GLOBAL, decl, flags) {}
};

inline LocalVariable *Variable::AsLocalVariable()
{
    ES2PANDA_ASSERT(IsLocalVariable());
    return static_cast<LocalVariable *>(this);
}

inline const LocalVariable *Variable::AsLocalVariable() const
{
    ES2PANDA_ASSERT(IsLocalVariable());
    return static_cast<const LocalVariable *>(this);
}
}  // namespace ark::es2panda::varbinder
#endif
