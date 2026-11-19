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

#ifndef ES2PANDA_IR_TS_INTERFACE_DECLARATION_H
#define ES2PANDA_IR_TS_INTERFACE_DECLARATION_H

#include "varbinder/scope.h"
#include "ir/annotationAllowed.h"
#include "ir/statement.h"
#include "ir/statements/annotationUsage.h"

namespace ark::es2panda::varbinder {
class Variable;
}  // namespace ark::es2panda::varbinder

namespace ark::es2panda::ir {
class Identifier;
class TSInterfaceBody;
class TSInterfaceHeritage;
class TSTypeParameterDeclaration;

class TSInterfaceDeclaration final : public AnnotationAllowed<TypedStatement> {
public:
    // NOLINTBEGIN(cppcoreguidelines-pro-type-member-init)
    struct ConstructorData final {
        Identifier *id;
        TSTypeParameterDeclaration *typeParams;
        TSInterfaceBody *body;
        bool isStatic;
        bool isExternal;
    };
    // NOLINTEND(cppcoreguidelines-pro-type-member-init)

    explicit TSInterfaceDeclaration([[maybe_unused]] ArenaAllocator *allocator,
                                    ArenaVector<TSInterfaceHeritage *> &&extends, ConstructorData &&data)
        : AnnotationAllowed<TypedStatement>(AstNodeType::TS_INTERFACE_DECLARATION, allocator),
          id_(data.id),
          typeParams_(data.typeParams),
          body_(data.body),
          extends_(std::move(extends)),
          isStatic_(data.isStatic),
          isExternal_(data.isExternal)
    {
        if (isStatic_) {
            AddModifiers(ir::ModifierFlags::STATIC);
        }
    }

    [[nodiscard]] bool IsScopeBearer() const noexcept override
    {
        return true;
    }

    [[nodiscard]] varbinder::LocalScope *Scope() const noexcept override
    {
        return AsMutable<TSInterfaceDeclaration>()->scope_;
    }

    void SetScope(varbinder::LocalScope *scope)
    {
        ES2PANDA_ASSERT(Scope() == nullptr);
        AsMutable()->AsTSInterfaceDeclaration()->scope_ = scope;
    }

    void ClearScope() noexcept override
    {
        AsMutable()->AsTSInterfaceDeclaration()->scope_ = nullptr;
    }

    TSInterfaceBody *Body()
    {
        return AsMutable<TSInterfaceDeclaration>()->body_;
    }

    const TSInterfaceBody *Body() const
    {
        return AsMutable<TSInterfaceDeclaration>()->body_;
    }

    void SetBody(TSInterfaceBody *body);

    Identifier *Id()
    {
        return AsMutable<TSInterfaceDeclaration>()->id_;
    }

    const Identifier *Id() const
    {
        return AsMutable<TSInterfaceDeclaration>()->id_;
    }

    void SetId(Identifier *id);

    const util::StringView &InternalName() const
    {
        return AsMutable<TSInterfaceDeclaration>()->internalName_;
    }

    void SetInternalName(util::StringView internalName);

    bool IsStatic() const
    {
        return AsMutable<TSInterfaceDeclaration>()->isStatic_;
    }

    bool IsFromExternal() const
    {
        return AsMutable<TSInterfaceDeclaration>()->isExternal_;
    }

    const TSTypeParameterDeclaration *TypeParams() const
    {
        return AsMutable<TSInterfaceDeclaration>()->typeParams_;
    }

    TSTypeParameterDeclaration *TypeParams()
    {
        return AsMutable<TSInterfaceDeclaration>()->typeParams_;
    }

    void SetTypeParams(TSTypeParameterDeclaration *typeParams);

    [[nodiscard]] const ArenaVector<TSInterfaceHeritage *> &Extends();
    [[nodiscard]] ArenaVector<TSInterfaceHeritage *> &ExtendsForUpdate();

    const ArenaVector<TSInterfaceHeritage *> &Extends() const
    {
        return AsMutable<TSInterfaceDeclaration>()->extends_;
    }

    void TransformChildren(const NodeTransformer &cb) override;

    ClassDeclaration *GetAnonClass() noexcept
    {
        return AsMutable<TSInterfaceDeclaration>()->anonClass_;
    }

    ClassDeclaration *GetAnonClass() const noexcept
    {
        return AsMutable<TSInterfaceDeclaration>()->anonClass_;
    }

    void SetAnonClass(ClassDeclaration *anonClass);

    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    void EmplaceExtends(TSInterfaceHeritage *extends);
    void ClearExtends();
    void SetValueExtends(TSInterfaceHeritage *extends, size_t index);
    void SetExtends(ArenaVector<TSInterfaceHeritage *> &&extendsList);

    AstNode *PartialSource() const
    {
        return partialSource_;
    }

    void SetPartialSource(AstNode *source)
    {
        ES2PANDA_ASSERT(partialSource_ == nullptr && source != nullptr);
        partialSource_ = source;
    }

private:
    EPtr<AstNode> partialSource_ {};
    bool RegisterUnexportedForDeclGen(ir::SrcDumper *dumper) const;

    varbinder::LocalScope *scope_ {nullptr};
    Identifier *id_;
    TSTypeParameterDeclaration *typeParams_;
    TSInterfaceBody *body_;
    ArenaVector<TSInterfaceHeritage *> extends_;
    util::StringView internalName_ {};
    bool isStatic_;
    bool isExternal_;
    ClassDeclaration *anonClass_ {nullptr};
};
}  // namespace ark::es2panda::ir

#endif
