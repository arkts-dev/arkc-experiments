/*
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

#ifndef ES2PANDA_COMPILER_SCOPES_DECLARATION_H
#define ES2PANDA_COMPILER_SCOPES_DECLARATION_H

#include "generated/tokenType.h"
#include "libarkbase/utils/span.h"
#include "util/diagnosticEngine.h"
#include "util/es2pandaMacros.h"
#include "util/ustring.h"
#include "varbinder/variableFlags.h"

namespace ark::es2panda::ir {
class AstNode;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::parser {
class Program;
}  // namespace ark::es2panda::parser

namespace ark::es2panda::varbinder {
class LocalVariable;
class Scope;
class LocalScope;

// CC-OFFNXT(G.PRE.09) code gen
// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define DECLARE_CLASSES(decl_kind, className) class className;  // CC-OFF(G.PRE.02) name part
DECLARATION_KINDS(DECLARE_CLASSES)
#undef DECLARE_CLASSES

class Decl {
public:
    virtual ~Decl() = default;
    NO_COPY_SEMANTIC(Decl);
    NO_MOVE_SEMANTIC(Decl);

    virtual DeclType Type() const = 0;

    const util::StringView &Name() const
    {
        return name_;
    }

    ir::AstNode *Node()
    {
        return node_;
    }

    const ir::AstNode *Node() const
    {
        return node_;
    }

/* CC-OFFNXT(G.PRE.06) solid logic */
// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define DECLARE_CHECKS_CASTS(declKind, className)                                           \
    bool Is##className() const                                                              \
    {                                                                                       \
        /* CC-OFFNXT(G.PRE.05) The macro is used to generate a function. Return is needed*/ \
        return Type() == DeclType::declKind; /* CC-OFF(G.PRE.02) name part */               \
    }                                                                                       \
    /* CC-OFFNXT(G.PRE.02) name part*/                                                      \
    className *As##className()                                                              \
    {                                                                                       \
        ES2PANDA_ASSERT(Is##className());                                                   \
        /* CC-OFFNXT(G.PRE.05) The macro is used to generate a function. Return is needed*/ \
        return reinterpret_cast<className *>(this); /* CC-OFF(G.PRE.02) name part */        \
    }                                                                                       \
    const className *As##className() const                                                  \
    {                                                                                       \
        ES2PANDA_ASSERT(Is##className());                                                   \
        /* CC-OFFNXT(G.PRE.05) The macro is used to generate a function. Return is needed*/ \
        return reinterpret_cast<const className *>(this);                                   \
    }
    DECLARATION_KINDS(DECLARE_CHECKS_CASTS)
#undef DECLARE_CHECKS_CASTS

    void BindNode(ir::AstNode *node)
    {
        ES2PANDA_ASSERT(node_ == nullptr || node_ == node);
        node_ = node;
    }

    bool IsLetOrConstDecl() const
    {
        return IsLetDecl() || IsConstDecl();
    }

    bool IsValueBinding() const
    {
        return IsLetOrConstDecl() || IsReadonlyDecl() || IsVarDecl() || IsParameterDecl();
    }

protected:
    explicit Decl(util::StringView name) : name_(name) {}
    explicit Decl(util::StringView name, ir::AstNode *declNode) : name_(name), node_(declNode) {}

private:
    const util::StringView name_;
    ir::AstNode *node_ {};
};

class EnumLiteralDecl final : public Decl {
public:
    explicit EnumLiteralDecl(util::StringView name, bool isConst) : Decl(name), isConst_(isConst) {}
    explicit EnumLiteralDecl(util::StringView name, ir::AstNode *declNode, bool isConst)
        : Decl(name, declNode), isConst_(isConst)
    {
    }

    DeclType Type() const override
    {
        return DeclType::ENUM_LITERAL;
    }

    bool IsConst() const
    {
        return isConst_;
    }

    void BindScope(LocalScope *scope)
    {
        scope_ = scope;
    }

    LocalScope *Scope()
    {
        return scope_;
    }

private:
    LocalScope *scope_ {};
    bool isConst_ {};
};

class InterfaceDecl final : public Decl {
public:
    explicit InterfaceDecl(util::StringView name, ir::AstNode *node) : Decl(name, node) {}

    DeclType Type() const override
    {
        return DeclType::INTERFACE;
    }
};

class ClassDecl final : public Decl {
public:
    explicit ClassDecl(util::StringView name) : Decl(name) {}
    explicit ClassDecl(util::StringView name, ir::AstNode *node) : Decl(name, node) {}

    DeclType Type() const override
    {
        return DeclType::CLASS;
    }
};

class FunctionDecl final : public Decl {
public:
    explicit FunctionDecl(util::StringView name, ir::AstNode *node) : Decl(name, node) {}

    DeclType Type() const override
    {
        return DeclType::FUNC;
    }
};

class TypeParameterDecl final : public Decl {
public:
    explicit TypeParameterDecl(util::StringView name) : Decl(name) {}

    DeclType Type() const override
    {
        return DeclType::TYPE_PARAMETER;
    }
};

class EnumDecl final : public Decl {
public:
    explicit EnumDecl(util::StringView name) : Decl(name) {}

    DeclType Type() const override
    {
        return DeclType::ENUM;
    }
};

// A type supplied by the compiler has a binding but no source declaration.
class IntrinsicTypeDecl final : public Decl {
public:
    explicit IntrinsicTypeDecl(util::StringView name, lexer::TokenType builtin = lexer::TokenType::LITERAL_IDENT)
        : Decl(name), builtin_(builtin)
    {
    }

    lexer::TokenType Builtin() const noexcept
    {
        return builtin_;
    }

    DeclType Type() const override
    {
        return DeclType::INTRINSIC_TYPE;
    }

private:
    const lexer::TokenType builtin_;
};

class TypeAliasDecl final : public Decl {
public:
    explicit TypeAliasDecl(util::StringView name) : Decl(name) {}
    explicit TypeAliasDecl(util::StringView name, ir::AstNode *node) : Decl(name, node) {}

    DeclType Type() const override
    {
        return DeclType::TYPE_ALIAS;
    }
};

// A qualified binding belongs to the importing scope. Its extra children
// must never become exports of the module or namespace it selects.
class ModuleNamespaceDecl final : public Decl {
public:
    using Children = Span<LocalVariable *const>;

    ModuleNamespaceDecl(util::StringView name, ir::AstNode *origin, util::StringView path, parser::Program *target,
                        Children children = {}, LocalVariable *ns = nullptr)
        : Decl(name, origin), path_(path), target_(target), children_(children), namespace_(ns)
    {
        ES2PANDA_ASSERT(target == nullptr || ns == nullptr);
    }

    DeclType Type() const override
    {
        return DeclType::NAMESPACE;
    }

    util::StringView Path() const
    {
        return path_;
    }

    parser::Program *Target() const
    {
        return target_;
    }

    LocalVariable *Namespace() const
    {
        return namespace_;
    }

    Children ChildBindings() const
    {
        return children_;
    }

private:
    util::StringView path_;
    parser::Program *target_;
    Children children_;
    LocalVariable *namespace_;
};

class VarDecl final : public Decl {
public:
    explicit VarDecl(util::StringView name) : Decl(name) {}

    DeclType Type() const override
    {
        return DeclType::VAR;
    }
};

class LetDecl final : public Decl {
public:
    explicit LetDecl(util::StringView name) : Decl(name) {}
    explicit LetDecl(util::StringView name, ir::AstNode *declNode) : Decl(name, declNode) {}

    DeclType Type() const override
    {
        return DeclType::LET;
    }
};

class ConstDecl final : public Decl {
public:
    explicit ConstDecl(util::StringView name) : Decl(name) {}
    explicit ConstDecl(util::StringView name, ir::AstNode *declNode) : Decl(name, declNode) {}

    DeclType Type() const override
    {
        return DeclType::CONST;
    }
};

class ReadonlyDecl final : public Decl {
public:
    explicit ReadonlyDecl(util::StringView name) : Decl(name) {}
    explicit ReadonlyDecl(util::StringView name, ir::AstNode *declNode) : Decl(name, declNode) {}

    DeclType Type() const override
    {
        return DeclType::READONLY;
    }
};

class ParameterDecl final : public Decl {
public:
    explicit ParameterDecl(util::StringView name) : Decl(name) {}

    DeclType Type() const override
    {
        return DeclType::PARAM;
    }
};

class AnnotationDecl final : public Decl {
public:
    explicit AnnotationDecl(util::StringView name) : Decl(name) {}
    explicit AnnotationDecl(util::StringView name, ir::AstNode *node) : Decl(name, node) {}

    DeclType Type() const override
    {
        return DeclType::ANNOTATIONDECL;
    }
};

class AnnotationUsage final : public Decl {
public:
    explicit AnnotationUsage(util::StringView name) : Decl(name) {}
    explicit AnnotationUsage(util::StringView name, ir::AstNode *node) : Decl(name, node) {}

    DeclType Type() const override
    {
        return DeclType::ANNOTATIONUSAGE;
    }
};

class ImportDecl final : public Decl {
public:
    explicit ImportDecl(util::StringView name, ir::AstNode *node) : Decl(name, node) {}

    DeclType Type() const override
    {
        return DeclType::IMPORT;
    }
};
}  // namespace ark::es2panda::varbinder

#endif
