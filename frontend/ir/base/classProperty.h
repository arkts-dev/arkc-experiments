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

#ifndef ES2PANDA_PARSER_INCLUDE_AST_CLASS_PROPERTY_H
#define ES2PANDA_PARSER_INCLUDE_AST_CLASS_PROPERTY_H

#include "ir/base/classElement.h"
#include "ir/statements/annotationUsage.h"
#include "ir/annotationAllowed.h"

namespace ark::es2panda::ir {
enum class InitMode : uint8_t {
    NONE = 0U,
    IMMEDIATE_INIT = 1U << 0U,
    NEED_INIT_IN_STATIC_BLOCK = 1U << 1U,
    TOP_LEVEL_LEXICAL_DECL = 1U << 2U
};
}  // namespace ark::es2panda::ir

namespace enumbitops {
template <>
struct IsAllowedType<ark::es2panda::ir::InitMode> final : std::true_type {};
}  // namespace enumbitops

namespace ark::es2panda::ir {
class Expression;
class TypeNode;

// An interface requirement can be satisfied by storage written as an
// ordinary field. These roles are inferred, independent of source modifiers.
struct FieldAccessors final {
    bool getter {};
    bool setter {};
};

class ClassProperty final : public AnnotationAllowed<ClassElement> {
public:
    ClassProperty() = delete;
    ~ClassProperty() override = default;

    NO_COPY_SEMANTIC(ClassProperty);
    NO_MOVE_SEMANTIC(ClassProperty);
    // CC-OFFNXT(G.FUN.01-CPP) solid logic
    explicit ClassProperty(Expression *const key, Expression *const value, TypeNode *const typeAnnotation,
                           ModifierFlags const modifiers, ArenaAllocator *const allocator, bool const isComputed)
        : AnnotationAllowed<ClassElement>(AstNodeType::CLASS_PROPERTY, key, value, modifiers, allocator, isComputed),
          typeAnnotation_(typeAnnotation),
          basePropertyVar_(nullptr)
    {
    }

    [[nodiscard]] bool HasFieldDefault() const noexcept
    {
        return Value() != nullptr || HasAnyModifier(ModifierFlags::FIELD_DEFAULT);
    }

    [[nodiscard]] bool IsRequiredLiteralField() const noexcept;
    [[nodiscard]] bool IsLiteralParameter() const noexcept;

    [[nodiscard]] bool IsDefaultAccessModifier() const noexcept
    {
        return AsMutable<ClassProperty>()->isDefault_;
    }

    void SetDefaultAccessModifier(bool isDefault);

    [[nodiscard]] TypeNode *TypeAnnotation() const noexcept
    {
        return typeAnnotation_;
    }

    void SetTypeAnnotation(TypeNode *typeAnnotation);

    [[nodiscard]] varbinder::Variable *BasePropertyVar() const noexcept
    {
        return basePropertyVar_;
    }

    void SetBasePropertyVar(varbinder::Variable *baseProperty)
    {
        ES2PANDA_ASSERT(baseProperty != nullptr && (basePropertyVar_ == nullptr || basePropertyVar_ == baseProperty));
        basePropertyVar_ = baseProperty;
    }

    FieldAccessors &InterfaceAccessors() noexcept
    {
        return accessors_;
    }

    bool ImplementsProperty() const noexcept
    {
        return accessors_.getter || accessors_.setter || HasAnyModifier(ModifierFlags::GETTER_SETTER);
    }

    const ClassProperty *Storage() const;
    [[nodiscard]] const Expression *EnumInitializer() const;

    [[nodiscard]] ClassProperty *Clone(ArenaAllocator *allocator, AstNode *parent) override;

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;

    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;
    void ForceDump(ir::SrcDumper *dumper) const;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    [[nodiscard]] bool NeedInitInStaticBlock() const
    {
        return (initMode_ & InitMode::NEED_INIT_IN_STATIC_BLOCK) != 0;
    }

    void SetNeedInitInStaticBlock()
    {
        initMode_ |= InitMode::NEED_INIT_IN_STATIC_BLOCK;
    }

    [[nodiscard]] bool IsImmediateInit() const
    {
        return (initMode_ & InitMode::IMMEDIATE_INIT) != 0;
    }

    void SetIsImmediateInit()
    {
        initMode_ |= InitMode::IMMEDIATE_INIT;
    }

    [[nodiscard]] bool IsTopLevelLexicalDecl() const
    {
        return (initMode_ & InitMode::TOP_LEVEL_LEXICAL_DECL) != 0;
    }

    void SetIsTopLevelLexicalDecl()
    {
        initMode_ |= InitMode::TOP_LEVEL_LEXICAL_DECL;
    }

    void SetDestructuringBinding(Identifier *binding) noexcept
    {
        ES2PANDA_ASSERT(IsTopLevelLexicalDecl() && binding != nullptr && destructuringBinding_ == nullptr);
        destructuringBinding_ = binding;
    }

    [[nodiscard]] const Identifier *DestructuringBinding() const noexcept
    {
        return destructuringBinding_;
    }

private:
    void DumpModifiers(ir::SrcDumper *dumper) const;
    void DumpCheckerTypeForDeclGen(ir::SrcDumper *dumper) const;

    EPtr<TypeNode> typeAnnotation_;
    EPtr<varbinder::Variable> basePropertyVar_;
    EPtr<Identifier> destructuringBinding_ {};
    FieldAccessors accessors_ {};
    bool isDefault_ = false;
    InitMode initMode_ = InitMode::NONE;
};
}  // namespace ark::es2panda::ir

#endif
