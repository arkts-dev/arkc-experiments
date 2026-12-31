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

#ifndef ES2PANDA_COMPILER_SCOPES_SCOPE_H
#define ES2PANDA_COMPILER_SCOPES_SCOPE_H

#include "es2panda.h"
#include "varbinder/declaration.h"
#include "varbinder/variable.h"

#include <functional>
#include <vector>

namespace ark::es2panda::parser {
class Program;
}  // namespace ark::es2panda::parser

namespace ark::es2panda::public_lib {
struct Context;
}  // namespace ark::es2panda::public_lib

namespace ark::es2panda::compiler {
class IRNode;
}  // namespace ark::es2panda::compiler

namespace ark::es2panda::ir {
class AstNode;
class Expression;
class Identifier;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::varbinder {
// CC-OFFNXT(G.PRE.09) code gen
// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define DECLARE_CLASSES(type, className) class className;  // CC-OFF(G.PRE.02) name part
SCOPE_TYPES(DECLARE_CLASSES)
#undef DECLARE_CLASSES

struct LexicalBinding {
    Variable *variable {};
    uint32_t functionDepth {};
};

class Scope {
public:
    Scope() = delete;
    virtual ~Scope() = default;
    NO_COPY_SEMANTIC(Scope);
    NO_MOVE_SEMANTIC(Scope);

    using VariableMap = ArenaUnorderedMap<util::StringView, Variable *>;
    using InsertResult = std::pair<VariableMap::const_iterator, bool>;

    virtual ScopeType Type() const = 0;

// CC-OFFNXT(G.PRE.06) solid logic
// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define DECLARE_CHECKS_CASTS(scopeType, className)                                           \
    bool Is##className() const                                                               \
    {                                                                                        \
        /* CC-OFFNXT(G.PRE.05) The macro is used to generate a function. Return is needed*/  \
        return Type() == ScopeType::scopeType; /* CC-OFF(G.PRE.02) name part */              \
    }                                                                                        \
    /* CC-OFFNXT(G.PRE.02) name part */                                                      \
    className *As##className()                                                               \
    {                                                                                        \
        ES2PANDA_ASSERT(Is##className());                                                    \
        /* CC-OFFNXT(G.PRE.05) The macro is used to generate a function. Return is needed*/  \
        return reinterpret_cast<className *>(this); /* CC-OFF(G.PRE.02) name part */         \
    }                                                                                        \
    const className *As##className() const                                                   \
    {                                                                                        \
        ES2PANDA_ASSERT(Is##className());                                                    \
        /* CC-OFFNXT(G.PRE.05) The macro is used to generate a function. Return is needed */ \
        return reinterpret_cast<const className *>(this);                                    \
    }
    SCOPE_TYPES(DECLARE_CHECKS_CASTS)
#undef DECLARE_CHECKS_CASTS

    [[nodiscard]] bool IsFunctionVariableScope() const noexcept
    {
        const auto kind = Type();
        return kind == ScopeType::FUNCTION || kind == ScopeType::GLOBAL;
    }

    [[nodiscard]] FunctionScope *AsFunctionVariableScope()
    {
        ES2PANDA_ASSERT(IsFunctionVariableScope());
        return reinterpret_cast<FunctionScope *>(this);
    }

    [[nodiscard]] const FunctionScope *AsFunctionVariableScope() const
    {
        ES2PANDA_ASSERT(IsFunctionVariableScope());
        return reinterpret_cast<const FunctionScope *>(this);
    }

    [[nodiscard]] const FunctionScope *EnclosingVariableScope() const noexcept;

    [[nodiscard]] parser::Program *DeclaringProgram() const noexcept;

    void SetParent(Scope *parent) noexcept
    {
        parent_ = parent;
    }

    [[nodiscard]] Scope *Parent() noexcept
    {
        return parent_;
    }

    [[nodiscard]] const Scope *Parent() const noexcept
    {
        return parent_;
    }

    [[nodiscard]] ir::AstNode *Node() noexcept
    {
        return node_;
    }

    [[nodiscard]] const ir::AstNode *Node() const noexcept
    {
        return node_;
    }

    void BindNode(ir::AstNode *node) noexcept
    {
        node_ = node;
    }

    Variable *AddDecl(ArenaAllocator *allocator, Decl *decl)
    {
        ES2PANDA_ASSERT(decl != nullptr);
        return AddBinding(allocator, FindLocal(decl->Name(), ResolveBindingOptions::BINDINGS), decl);
    }

    InsertResult InsertBinding(const util::StringView &name, Variable *var);
    InsertResult InsertOrAssignBinding(const util::StringView &name, Variable *const var);
    virtual VariableMap::size_type EraseBinding(const util::StringView &name);
    [[nodiscard]] const VariableMap &Bindings() const noexcept
    {
        return bindings_;
    }

    [[nodiscard]] std::vector<std::pair<util::StringView, Variable *>> CodegenOrderedBindings() const;

    virtual Variable *AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl) = 0;

    virtual Variable *FindLocal(const util::StringView &name, ResolveBindingOptions options) const;

    [[nodiscard]] bool IsSuperscopeOf(const varbinder::Scope *subscope) const noexcept;

    [[nodiscard]] Variable *Find(const util::StringView &name,
                                 ResolveBindingOptions options = ResolveBindingOptions::BINDINGS) const;

    [[nodiscard]] LexicalBinding FindLexical(const ir::Identifier *use) const;
    [[nodiscard]] LexicalBinding FindLexical(util::StringView name, const ir::AstNode *site) const;

protected:
    explicit Scope(ArenaAllocator *allocator, Scope *parent)
        : parent_(parent), bindings_(allocator->Adapter())
    {
    }

    /**
     * @return true - if the variable is shadowed
     *         false - otherwise
     */
    using VariableVisitor = std::function<bool(const Variable *)>;

    /**
     * @return true - if the variable is shadowed
     *         false - otherwise
     */
    std::tuple<Scope *, bool> IterateShadowedVariables(const util::StringView &name, const VariableVisitor &visitor);

    Variable *AddLocal(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl);

    Variable *AddLocalVar(ArenaAllocator *allocator, Decl *newDecl);
    Variable *AddLocalInterfaceVariable(ArenaAllocator *allocator, Decl *newDecl);
    Variable *AddLocalTypeAliasVariable(ArenaAllocator *allocator, Decl *newDecl);
    Variable *AddLocalClassVariable(ArenaAllocator *allocator, Decl *newDecl);

private:
    Scope *parent_ {};
    // Moving a block during lowering changes lexical lookup, never the
    // module that declared its symbols. The prelude has no owning module.
    Scope *const root_ {parent_ == nullptr ? this : parent_->root_};
    VariableMap bindings_;
    ir::AstNode *node_ {};
};

class ParamScope : public Scope {
public:
    ScopeType Type() const override
    {
        return ScopeType::PARAM;
    }

    ArenaVector<LocalVariable *> &Params()
    {
        return params_;
    }

    const ArenaVector<LocalVariable *> &Params() const
    {
        return params_;
    }

    std::tuple<Variable *, ir::Expression *> AddParamDecl(ArenaAllocator *allocator, varbinder::Binder *vb,
                                                          ir::Expression *parameter);

protected:
    explicit ParamScope(ArenaAllocator *allocator, Scope *parent)
        : Scope(allocator, parent), params_(allocator->Adapter())
    {
    }

    Variable *AddParameter(ArenaAllocator *allocator, Decl *newDecl, VariableFlags flags);

    // NOLINTNEXTLINE(misc-non-private-member-variables-in-classes)
    ArenaVector<LocalVariable *> params_;
};

class FunctionScope;

class FunctionParamScope final : public ParamScope {
public:
    explicit FunctionParamScope(ArenaAllocator *allocator, Scope *parent) : ParamScope(allocator, parent) {}

    FunctionScope *GetFunctionScope() const
    {
        return functionScope_;
    }

    void BindFunctionScope(FunctionScope *funcScope)
    {
        functionScope_ = funcScope;
    }

    ScopeType Type() const override
    {
        return ScopeType::FUNCTION_PARAM;
    }

    Variable *AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl) override;

    friend class FunctionScope;
    template <typename E, typename T>
    friend class ScopeWithParamScope;

private:
    FunctionScope *functionScope_ {};
};

template <typename E, typename T>
class ScopeWithParamScope : public E {
public:
    explicit ScopeWithParamScope(ArenaAllocator *allocator, Scope *parent) : E(allocator, parent), paramScope_(nullptr)
    {
    }

    // Parameters participate in body lookup and redeclaration checks, but
    // have their own scope so default arguments cannot see body locals.
    Variable *FindLocal(const util::StringView &name, ResolveBindingOptions options) const override
    {
        auto *local = E::FindLocal(name, options);
        return local != nullptr || paramScope_ == nullptr ? local : paramScope_->FindLocal(name, options);
    }

    void BindParamScope(T *paramScope)
    {
        ES2PANDA_ASSERT(this->Parent() == paramScope);
        paramScope_ = paramScope;
    }

    T *ParamScope()
    {
        return paramScope_;
    }

    const T *ParamScope() const
    {
        return paramScope_;
    }

protected:
    // NOLINTNEXTLINE(misc-non-private-member-variables-in-classes)
    T *paramScope_;
};

class LocalScope : public Scope {
public:
    explicit LocalScope(ArenaAllocator *allocator, Scope *parent) : Scope(allocator, parent) {}

    ScopeType Type() const override
    {
        return ScopeType::LOCAL;
    }

    Variable *AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl) override;
};

class FunctionScope : public ScopeWithParamScope<Scope, FunctionParamScope> {
public:
    explicit FunctionScope(ArenaAllocator *allocator, Scope *parent) : ScopeWithParamScope(allocator, parent) {}

    ScopeType Type() const override
    {
        return ScopeType::FUNCTION;
    }

    void BindName(util::StringView name)
    {
        name_ = name;
    }

    void BindInternalName(util::StringView internalName)
    {
        internalName_ = internalName;
    }

    const util::StringView &Name() const
    {
        return name_;
    }

    const util::StringView &InternalName() const
    {
        return internalName_;
    }

    Variable *AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl) override;

protected:
    template <typename T>
    Variable *AddVar(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl);

    template <typename T>
    Variable *AddUnique(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl, VariableFlags flags);

private:
    util::StringView name_ {};
    util::StringView internalName_ {};
};

class ClassScope : public LocalScope {
public:
    explicit ClassScope(ArenaAllocator *allocator, Scope *parent)
        : LocalScope(allocator, parent),
          typeAliasScope_(allocator->New<LocalScope>(allocator, this)),
          staticDeclScope_(allocator->New<LocalScope>(allocator, typeAliasScope_)),
          staticFieldScope_(allocator->New<LocalScope>(allocator, staticDeclScope_)),
          staticMethodScope_(allocator->New<LocalScope>(allocator, staticFieldScope_)),
          instanceDeclScope_(allocator->New<LocalScope>(allocator, staticMethodScope_)),
          instanceFieldScope_(allocator->New<LocalScope>(allocator, instanceDeclScope_)),
          instanceMethodScope_(allocator->New<LocalScope>(allocator, instanceFieldScope_))
    {
    }

    ScopeType Type() const override
    {
        return ScopeType::CLASS;
    }

    LocalScope *TypeAliasScope()
    {
        return typeAliasScope_;
    }

    const LocalScope *TypeAliasScope() const
    {
        return typeAliasScope_;
    }

    LocalScope *StaticDeclScope()
    {
        return staticDeclScope_;
    }

    const LocalScope *StaticDeclScope() const
    {
        return staticDeclScope_;
    }

    LocalScope *StaticFieldScope()
    {
        return staticFieldScope_;
    }

    const LocalScope *StaticFieldScope() const
    {
        return staticFieldScope_;
    }

    LocalScope *StaticMethodScope()
    {
        return staticMethodScope_;
    }

    const LocalScope *StaticMethodScope() const
    {
        return staticMethodScope_;
    }

    LocalScope *InstanceFieldScope()
    {
        return instanceFieldScope_;
    }

    const LocalScope *InstanceFieldScope() const
    {
        return instanceFieldScope_;
    }

    LocalScope *InstanceMethodScope()
    {
        return instanceMethodScope_;
    }

    const LocalScope *InstanceMethodScope() const
    {
        return instanceMethodScope_;
    }

    LocalScope *InstanceDeclScope()
    {
        return instanceDeclScope_;
    }

    const LocalScope *InstanceDeclScope() const
    {
        return instanceDeclScope_;
    }

    uint32_t GetAndIncrementAnonymousClassIdx() const
    {
        return anonymousClassIdx_++;
    }

    Variable *FindLocal(const util::StringView &name, ResolveBindingOptions options) const override;

    Variable *AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl) override;

    class BindingProps final {
    public:
        BindingProps() = default;

        void SetFlagsType(VariableFlags flagsType)
        {
            flags_ |= flagsType;
        }
        void SetBindingProps(VariableFlags flags, ir::Identifier *ident, LocalScope *targetScope)
        {
            flags_ |= flags;
            ident_ = ident;
            targetScope_ = targetScope;
        }
        VariableFlags GetFlags() const
        {
            return flags_;
        }
        ir::Identifier *GetIdent()
        {
            return ident_;
        }
        LocalScope *GetTargetScope()
        {
            return targetScope_;
        }

    private:
        VariableFlags flags_ = VariableFlags::NONE;
        ir::Identifier *ident_ {};
        LocalScope *targetScope_ {};
    };

    void SetBindingProps(Decl *newDecl, BindingProps *props, bool isStatic);

private:
    LocalScope *typeAliasScope_;
    LocalScope *staticDeclScope_;
    LocalScope *staticFieldScope_;
    LocalScope *staticMethodScope_;
    LocalScope *instanceDeclScope_;
    LocalScope *instanceFieldScope_;
    LocalScope *instanceMethodScope_;
    mutable uint32_t anonymousClassIdx_ {1};
};

class AnnotationScope final : public ClassScope {
public:
    explicit AnnotationScope(ArenaAllocator *allocator, Scope *parent) : ClassScope(allocator, parent) {}

    ScopeType Type() const override
    {
        return ScopeType::ANNOTATION;
    }
};

class AnnotationParamScope final : public ParamScope {
public:
    explicit AnnotationParamScope(ArenaAllocator *allocator, Scope *parent) : ParamScope(allocator, parent) {}

    ScopeType Type() const override
    {
        return ScopeType::ANNOTATIONPARAMSCOPE;
    }

    Variable *AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl) override;
};

class CatchParamScope final : public ParamScope {
public:
    explicit CatchParamScope(ArenaAllocator *allocator, Scope *parent) : ParamScope(allocator, parent) {}

    ScopeType Type() const override
    {
        return ScopeType::CATCH_PARAM;
    }

    Variable *AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl) override;

    friend class CatchScope;
};

class CatchScope final : public ScopeWithParamScope<LocalScope, CatchParamScope> {
public:
    explicit CatchScope(ArenaAllocator *allocator, Scope *parent) : ScopeWithParamScope(allocator, parent) {}

    ScopeType Type() const override
    {
        return ScopeType::CATCH;
    }

    Variable *AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl) override;
};

class LoopDeclarationScope final : public LocalScope {
public:
    using LocalScope::LocalScope;

    ScopeType Type() const override
    {
        return ScopeType::LOOP_DECL;
    }
};

class LoopScope final : public LocalScope {
public:
    using LocalScope::LocalScope;

    LoopDeclarationScope *DeclScope() const
    {
        return declScope_;
    }

    void BindDecls(LoopDeclarationScope *declScope)
    {
        declScope_ = declScope;
    }

    ScopeType Type() const override
    {
        return ScopeType::LOOP;
    }

private:
    LoopDeclarationScope *declScope_ {};
};

class GlobalScope final : public FunctionScope {
public:
    explicit GlobalScope(ArenaAllocator *allocator)
        : FunctionScope(allocator, nullptr), foreignBindings_(allocator->Adapter())
    {
        auto *paramScope = allocator->New<FunctionParamScope>(allocator, this);
        paramScope_ = paramScope;
        ES2PANDA_ASSERT(paramScope_ != nullptr);
        paramScope_->BindFunctionScope(this);
    }

    ScopeType Type() const override
    {
        return ScopeType::GLOBAL;
    }

    Variable *AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl) override;

    VariableMap::size_type EraseBinding(const util::StringView &name) override;

    InsertResult InsertForeignBinding(const util::StringView &name, Variable *var);
    InsertResult InsertOrAssignForeignBinding(const util::StringView &name, Variable *var);
    [[nodiscard]] bool IsForeignBinding(const util::StringView &name) const;

    // Implicit imports participate in lookup but are not module declarations or exports.
    Variable *FindLocal(const util::StringView &name, ResolveBindingOptions options) const override;

    void SetPrelude(const GlobalScope *prelude)
    {
        prelude_ = prelude;
    }

    const GlobalScope *Prelude() const
    {
        return prelude_;
    }

private:
    const GlobalScope *prelude_ {};
    ArenaUnorderedSet<util::StringView> foreignBindings_;
};

Scope const *EnclosingCaptureScope(Scope const *scope);
ArenaSet<Variable *> FindCaptured(ArenaAllocator *allocator, ir::AstNode const *root,
                                 const std::function<bool(const ir::Identifier *)> &include = {}) noexcept;

}  // namespace ark::es2panda::varbinder

#endif
