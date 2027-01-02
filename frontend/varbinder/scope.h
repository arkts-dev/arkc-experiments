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
#include <utility>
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
        static const VariableMap empty;
        return bindings_ == nullptr ? empty : *bindings_;
    }

    [[nodiscard]] std::vector<std::pair<util::StringView, Variable *>> CodegenOrderedBindings() const;

    virtual Variable *AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl) = 0;

    virtual Variable *FindLocal(const util::StringView &name, ResolveBindingOptions options) const;

    [[nodiscard]] bool IsSuperscopeOf(const varbinder::Scope *subscope) const noexcept;

    [[nodiscard]] LexicalBinding FindLexical(const ir::Identifier *use) const;
    [[nodiscard]] LexicalBinding FindLexical(util::StringView name, const ir::AstNode *site) const;

protected:
    explicit Scope(ArenaAllocator *, Scope *parent) : parent_(parent) {}

    Variable *AddLocal(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl);

    Variable *AddLocalInterfaceVariable(ArenaAllocator *allocator, Decl *newDecl);
    Variable *AddLocalTypeAliasVariable(ArenaAllocator *allocator, Decl *newDecl);
    Variable *AddLocalClassVariable(ArenaAllocator *allocator, Decl *newDecl);

private:
    VariableMap &WritableBindings();

    EPtr<Scope> parent_ {};
    // Moving a block during lowering changes lexical lookup, never the
    // module that declared its symbols. The prelude has no owning module.
    const EPtr<Scope> root_ {parent_ == nullptr ? EPtr<Scope>(this) : parent_->root_};
    EPtr<VariableMap> bindings_ {};
    EPtr<ir::AstNode> node_ {};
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

    std::pair<Variable *, bool> TryAddParameter(Binder *binder, ir::Expression *parameter);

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

    [[nodiscard]] bool HasReceiver() const;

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
    Variable *AddUnique(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl, VariableFlags flags);

private:
    util::StringView name_ {};
    util::StringView internalName_ {};
};

class ClassScope : public LocalScope {
public:
    enum class Members { EAGER, DEFERRED };

    explicit ClassScope(ArenaAllocator *allocator, Scope *parent, Members members = Members::EAGER)
        : LocalScope(allocator, parent)
    {
        if (members == Members::EAGER) {
            InitMemberScopes(allocator);
        }
    }

    bool HasMemberScopes() const
    {
        return members_ != nullptr;
    }

    void InitMemberScopes(ArenaAllocator *allocator);

    ScopeType Type() const override
    {
        return ScopeType::CLASS;
    }

    LocalScope *TypeAliasScope()
    {
        return &members_->aliases;
    }

    const LocalScope *TypeAliasScope() const
    {
        return &members_->aliases;
    }

    LocalScope *StaticDeclScope()
    {
        return &members_->staticDecls;
    }

    const LocalScope *StaticDeclScope() const
    {
        return &members_->staticDecls;
    }

    LocalScope *StaticFieldScope()
    {
        return &members_->staticFields;
    }

    const LocalScope *StaticFieldScope() const
    {
        return &members_->staticFields;
    }

    LocalScope *StaticMethodScope()
    {
        return &members_->staticMethods;
    }

    const LocalScope *StaticMethodScope() const
    {
        return &members_->staticMethods;
    }

    LocalScope *InstanceFieldScope()
    {
        return &members_->instanceFields;
    }

    const LocalScope *InstanceFieldScope() const
    {
        return &members_->instanceFields;
    }

    LocalScope *InstanceMethodScope()
    {
        return &members_->instanceMethods;
    }

    const LocalScope *InstanceMethodScope() const
    {
        return &members_->instanceMethods;
    }

    LocalScope *InstanceDeclScope()
    {
        return &members_->instanceDecls;
    }

    const LocalScope *InstanceDeclScope() const
    {
        return &members_->instanceDecls;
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
    // Keep the lexical parent chain in a single allocation. A type header
    // can resolve bases and type parameters without allocating this chain.
    struct MemberScopes {
        MemberScopes(ArenaAllocator *arena, ClassScope *owner)
            : aliases(arena, owner),
              staticDecls(arena, &aliases),
              staticFields(arena, &staticDecls),
              staticMethods(arena, &staticFields),
              instanceDecls(arena, &staticMethods),
              instanceFields(arena, &instanceDecls),
              instanceMethods(arena, &instanceFields)
        {
        }
        LocalScope aliases;
        LocalScope staticDecls;
        LocalScope staticFields;
        LocalScope staticMethods;
        LocalScope instanceDecls;
        LocalScope instanceFields;
        LocalScope instanceMethods;
    };
    MemberScopes *members_ {};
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
        : FunctionScope(allocator, nullptr), foreignBindings_(allocator->Adapter()), providers_(allocator->Adapter())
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
    void DeferImport(util::StringView name, ir::AstNode *specifier);
    [[nodiscard]] Variable *FindExplicit(util::StringView name, ResolveBindingOptions options) const;

    // Implicit imports participate in lookup but are not module declarations or exports.
    Variable *FindLocal(const util::StringView &name, ResolveBindingOptions options) const override;

    void SetPrelude(const GlobalScope *prelude)
    {
        prelude_ = prelude;
    }

    void AddPreludeName(util::StringView name, parser::Program *provider)
    {
        providers_.try_emplace(name, provider);
    }

    const GlobalScope *Prelude() const
    {
        return prelude_;
    }

private:
    const GlobalScope *prelude_ {};
    // A non-null specifier reserves the spelling until the first lexical use.
    mutable ArenaUnorderedMap<util::StringView, ir::AstNode *> foreignBindings_;
    ArenaUnorderedMap<util::StringView, parser::Program *> providers_;
};

Scope const *EnclosingCaptureScope(Scope const *scope);
ArenaSet<Variable *> FindCaptured(ArenaAllocator *allocator, ir::AstNode const *root,
                                 const std::function<bool(const ir::Identifier *)> &include = {}) noexcept;

}  // namespace ark::es2panda::varbinder

#endif
