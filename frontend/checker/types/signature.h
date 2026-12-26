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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES_SIGNATURE_H
#define ES2PANDA_COMPILER_CHECKER_TYPES_SIGNATURE_H

#include "type.h"
#include "util/ustring.h"
#include "varbinder/variableFlags.h"

namespace ark::es2panda::varbinder {
class LocalVariable;
class Decl;
}
namespace ark::es2panda::ir {
class AstNode;
class ScriptFunction;
}

namespace ark::es2panda::checker {

// A signature captures parameter types independently of mutable binder variables.
// The binding supplies declaration identity and diagnostic names only.
class SignatureParameter final {
public:
    explicit SignatureParameter(varbinder::LocalVariable *binding);
    SignatureParameter(SignatureParameter const &source, Type *type);

    Type *TsType() const noexcept
    {
        return type_;
    }
    varbinder::Decl *Declaration() const noexcept;
    util::StringView const &Name() const;
    bool HasFlag(varbinder::VariableFlags flag) const noexcept
    {
        return (flags_ & flag) != 0U;
    }
    varbinder::VariableFlags Flags() const noexcept
    {
        return flags_;
    }

private:
    friend varbinder::LocalVariable *GetParameterBinding(SignatureParameter const *parameter);
    varbinder::LocalVariable *const binding_;
    Type *const type_;
    const varbinder::VariableFlags flags_;
};

varbinder::LocalVariable *GetParameterBinding(SignatureParameter const *parameter);

[[nodiscard]] Type *RestParameterContainer(Type *type);

// A plugin owns one descriptor per callable kind for the lifetime of the compilation.
// Source signatures exclude the implicit arguments required by its invocation interface.
struct CallableKind final {
    util::StringView annotation;
    size_t implicitArguments;
    bool (*matches)(ir::AstNode const *);
};

class SignatureInfo final {
public:
    explicit SignatureInfo(const GlobalTypeContext &types);
    explicit SignatureInfo(const SignatureInfo *other);

    const GlobalTypeContext &Domain() const
    {
        return domain_;
    }

    SignatureInfo() = delete;
    ~SignatureInfo() = default;
    NO_COPY_SEMANTIC(SignatureInfo);
    SignatureInfo(SignatureInfo &&) = default;
    SignatureInfo &operator=(SignatureInfo &&) = delete;

    // NOLINTBEGIN(misc-non-private-member-variables-in-classes)
    CallableKind const *kind {};
    ArenaVector<Type *> typeParams;
    uint32_t minArgCount {};
    EPtr<const SignatureParameter> restVar {};
    ArenaVector<const SignatureParameter *> params;
    // NOLINTEND(misc-non-private-member-variables-in-classes)

private:
    friend class Signature;
    // Arguments already applied to a signature whose result is still being inferred.
    using ResultArguments = ArenaVector<std::pair<TypeParameter *, Type *>>;
    ResultArguments const *resultArguments_ {nullptr};
    const GlobalTypeContext &domain_;
};

using ENUMBITOPS_OPERATORS;

enum class SignatureFlags : uint32_t {
    NO_OPTS = 0U,
    ABSTRACT = 1U << 0U,
    PUBLIC = 1U << 3U,
    PROTECTED = 1U << 4U,
    PRIVATE = 1U << 5U,
    STATIC = 1U << 6U,
    FINAL = 1U << 7U,
    CONSTRUCTOR = 1U << 8U,
    PROXY = 1U << 9U,
    NEED_RETURN_TYPE = 1U << 11U,
    INFERRED_RETURN_TYPE = 1U << 12U,
    THIS_RETURN_TYPE = 1U << 13U,
    GETTER = 1U << 14U,
    SETTER = 1U << 15U,
    EXTENSION_FUNCTION = 1U << 18U,
    BRIDGE = 1U << 20U,
    DEFAULT = 1U << 21U,

    GETTER_OR_SETTER = GETTER | SETTER,
};

}  // namespace ark::es2panda::checker

template <>
struct enumbitops::IsAllowedType<ark::es2panda::checker::SignatureFlags> final : std::true_type {};

namespace ark::es2panda::checker {

class Signature final {
public:
    Signature(SignatureInfo *signatureInfo, Type *returnType, ir::ScriptFunction *func = nullptr,
              SignatureFlags flags = SignatureFlags::NO_OPTS, ObjectType *owner = nullptr,
              varbinder::Variable *ownerVar = nullptr, util::StringView internalName = util::StringView {});

    const GlobalTypeContext &Domain() const
    {
        return signatureInfo_->Domain();
    }
    void CheckDomain(const GlobalTypeContext &types) const;

    Signature() = delete;
    ~Signature() = default;
    NO_COPY_SEMANTIC(Signature);
    NO_MOVE_SEMANTIC(Signature);

    [[nodiscard]] const SignatureInfo *GetSignatureInfo() const noexcept
    {
        return signatureInfo_;
    }

    [[nodiscard]] const ArenaVector<Type *> &TypeParams() const noexcept
    {
        return signatureInfo_->typeParams;
    }

    [[nodiscard]] const ArenaVector<const SignatureParameter *> &Params() const noexcept
    {
        return signatureInfo_->params;
    }

    [[nodiscard]] Type *ReturnType() const noexcept
    {
        return returnType_;
    }

    [[nodiscard]] uint32_t MinArgCount() const noexcept
    {
        return signatureInfo_->minArgCount;
    }

    [[nodiscard]] size_t ArgCount() const
    {
        return signatureInfo_->params.size();
    }

    // The rest parameter keeps its declared type. Only argument packing and
    // positional checks use the container guaranteed by its constraint.
    [[nodiscard]] Type *RestContainer() const
    {
        return HasRestParameter() ? RestParameterContainer(RestVar()->TsType()) : nullptr;
    }

    [[nodiscard]] bool HasOpenRest() const;
    [[nodiscard]] bool HasSameParameterShape(Signature const *other) const;
    [[nodiscard]] CallableKind const *Kind() const noexcept
    {
        return signatureInfo_->kind;
    }

    [[nodiscard]] size_t InvocationArity() const;
    [[nodiscard]] size_t RuntimeInvocationArity() const
    {
        return InvocationArity() + (Kind() == nullptr ? 0U : Kind()->implicitArguments);
    }

    // Finite source call positions, including tuple-rest elements. Array rest
    // contributes no finite suffix. ArgCount() remains the declaration prefix.
    [[nodiscard]] size_t FixedParameterCount() const;
    [[nodiscard]] size_t MinimumParameterCount() const;

    [[nodiscard]] Signature const *WithReturnType(Type *type) const;
    [[nodiscard]] Signature const *WithInferredReturnType(TypeRelation *relation, Signature const *definition) const;
    [[nodiscard]] Signature const *WithFlags(SignatureFlags flags) const;
    [[nodiscard]] Signature const *MapTypes(
        const std::function<Type *(Type *, size_t)> &parameters,
        const std::function<Type *(Type *)> &result) const;

    [[nodiscard]] bool HasFunction() const noexcept
    {
        return func_ != nullptr;
    }

    [[nodiscard]] ir::ScriptFunction *Function() const noexcept
    {
        ES2PANDA_ASSERT(HasFunction());
        return func_;
    }

    [[nodiscard]] ObjectType *Owner() const noexcept
    {
        return ownerObj_;
    }

    [[nodiscard]] varbinder::Variable *OwnerVar() const noexcept
    {
        return ownerVar_;
    }

    [[nodiscard]] const SignatureParameter *RestVar() const noexcept
    {
        return signatureInfo_->restVar;
    }

    [[nodiscard]] uint8_t ProtectionFlag() const noexcept
    {
        if ((flags_ & SignatureFlags::PRIVATE) != 0) {
            return 2U;
        }

        if ((flags_ & SignatureFlags::PROTECTED) != 0) {
            return 1U;
        }

        return 0;
    }

    [[nodiscard]] SignatureFlags Flags() const noexcept
    {
        return flags_;
    }

    [[nodiscard]] bool HasSignatureFlag(SignatureFlags const flag) const noexcept
    {
        return (flags_ & flag) != 0U;
    }

    [[nodiscard]] bool HasRestParameter() const noexcept
    {
        return signatureInfo_->restVar != nullptr;
    }

    [[nodiscard]] bool IsFinal() const noexcept
    {
        return HasSignatureFlag(SignatureFlags::FINAL);
    }

    [[nodiscard]] bool IsExtensionFunction() const noexcept
    {
        return HasSignatureFlag(SignatureFlags::EXTENSION_FUNCTION);
    }

    [[nodiscard]] bool IsExtensionAccessor() const noexcept
    {
        return IsExtensionFunction() && HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER);
    }

    [[nodiscard]] util::StringView InternalName() const;

    [[nodiscard]] Signature const *Substitute(TypeRelation *relation, const Substitution *substitution) const;
    [[nodiscard]] Signature const *ApplyTypeArguments(TypeRelation *relation, const Substitution *substitution) const;

    friend class ExtensionFuncHelperType;

private:
    friend class ArrowType;
    friend class ark::es2panda::EAllocator;
    Signature const *Substitute(TypeRelation *relation, const Substitution *substitution, bool apply) const;
    Signature(SignatureInfo const *shape, Type *returnType, ir::ScriptFunction *function, SignatureFlags flags,
              ObjectType *owner, varbinder::Variable *ownerVar, util::StringView internalName);

    EPtr<const checker::SignatureInfo> const signatureInfo_;
    EPtr<Type> const returnType_;
    EPtr<ir::ScriptFunction> const func_ {};
    const SignatureFlags flags_;
    const util::StringView internalName_;
    EPtr<ObjectType> const ownerObj_;
    EPtr<varbinder::Variable> const ownerVar_;
};
}  // namespace ark::es2panda::checker

#endif /* TYPESCRIPT_TYPES_SIGNATURE_H */
