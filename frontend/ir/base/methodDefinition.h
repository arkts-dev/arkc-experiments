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

#ifndef ES2PANDA_PARSER_INCLUDE_AST_METHOD_DEFINITION_H
#define ES2PANDA_PARSER_INCLUDE_AST_METHOD_DEFINITION_H

#include "ir/base/classElement.h"
#include "ir/base/scriptFunction.h"

namespace ark::es2panda::checker {
class NodeChecker;
}  // namespace ark::es2panda::checker

namespace ark::es2panda::ir {

class Expression;
class ScriptFunction;

// Source contracts selected before constructing and checking an adapter AST.
// Keep these identities separate from its normally checked, then lowered header.
struct MethodBridge final {
    checker::Signature const *const requirement;
    checker::Signature const *const implementation;
};

enum class MethodDefinitionKind : uint8_t {
    NONE,
    CONSTRUCTOR,
    METHOD,
    EXTENSION_METHOD,
    GET,
    SET,
    EXTENSION_GET,
    EXTENSION_SET,
};

class MethodDefinition final : public ClassElement {
public:
    MethodDefinition() = delete;
    ~MethodDefinition() override = default;

    NO_COPY_SEMANTIC(MethodDefinition);
    NO_MOVE_SEMANTIC(MethodDefinition);

    using OverloadsT = ArenaVector<MethodDefinition *>;
    // CC-OFFNXT(G.FUN.01-CPP) solid logic
    explicit MethodDefinition(MethodDefinitionKind const kind, Expression *const key, Expression *const value,
                              ModifierFlags const modifiers, [[maybe_unused]] ArenaAllocator *const allocator,
                              bool const isComputed)
        : ClassElement(AstNodeType::METHOD_DEFINITION, key, value, modifiers, allocator, isComputed),
          overloads_(allocator->Adapter()),
          baseOverloadMethod_(nullptr),
          asyncPairMethod_(nullptr),
          kind_(kind)
    {
    }

    // NOTE (csabahurton): these friend relationships can be removed once there are getters for private fields
    friend class checker::NodeChecker;

    MethodDefinitionKind Kind() const
    {
        return AsMutable<MethodDefinition>()->kind_;
    }

    [[nodiscard]] bool IsConstructor() const noexcept
    {
        return Kind() == MethodDefinitionKind::CONSTRUCTOR;
    }

    [[nodiscard]] bool IsMethod() const noexcept
    {
        return Kind() == MethodDefinitionKind::METHOD;
    }

    [[nodiscard]] bool IsExtensionMethod() const noexcept
    {
        auto const kind = Kind();
        return (kind == MethodDefinitionKind::EXTENSION_METHOD) || (kind == MethodDefinitionKind::EXTENSION_GET) ||
               (kind == MethodDefinitionKind::EXTENSION_SET);
    }

    [[nodiscard]] bool IsGetter() const noexcept
    {
        return Kind() == MethodDefinitionKind::GET;
    }

    [[nodiscard]] bool IsSetter() const noexcept
    {
        return Kind() == MethodDefinitionKind::SET;
    }

    [[nodiscard]] bool IsDefaultAccessModifier() const noexcept
    {
        return AsMutable<MethodDefinition>()->isDefault_;
    }

    void SetDefaultAccessModifier(bool isDefault);

    // A generated adapter implements this declaration's calling convention.
    // Its own signature and body are still produced by ordinary method checking.
    [[nodiscard]] checker::Signature const *BridgeDeclaration() const noexcept;

    [[nodiscard]] MethodBridge const *Bridge() const noexcept
    {
        return bridge_;
    }

    void SetBridge(MethodBridge const *bridge) noexcept
    {
        ES2PANDA_ASSERT(bridge_ == nullptr && bridge != nullptr);
        bridge_ = bridge;
    }

    [[nodiscard]] const OverloadsT &Overloads() const noexcept
    {
        return AsMutable<MethodDefinition>()->overloads_;
    }

    [[nodiscard]] const MethodDefinition *BaseOverloadMethod() const noexcept
    {
        return AsMutable<MethodDefinition>()->baseOverloadMethod_;
    }

    [[nodiscard]] MethodDefinition *BaseOverloadMethod() noexcept
    {
        return AsMutable<MethodDefinition>()->baseOverloadMethod_;
    }

    [[nodiscard]] const MethodDefinition *AsyncPairMethod() const noexcept
    {
        return AsMutable<MethodDefinition>()->asyncPairMethod_;
    }

    [[nodiscard]] MethodDefinition *AsyncPairMethod() noexcept
    {
        return AsMutable<MethodDefinition>()->asyncPairMethod_;
    }

    void SetOverloads(OverloadsT &&overloadsList)
    {
        auto newNode = this->AsMutable()->AsMethodDefinition();
        auto &overloads = newNode->overloads_;
        overloads = std::move(overloadsList);

        for (auto *overload : overloads) {
            overload->SetParent(newNode);
        }
    }

    void AddOverload(MethodDefinition *const overload)
    {
        ES2PANDA_ASSERT(overload != nullptr);
        auto newNode = this->AsMutable()->AsMethodDefinition();
        newNode->overloads_.emplace_back(overload);
        ES2PANDA_ASSERT(overload->Function() != nullptr);
        overload->Function()->AddFlag((ir::ScriptFunctionFlags::OVERLOAD));
        overload->SetBaseOverloadMethod(this);
    }

    void SetBaseOverloadMethod(MethodDefinition *const baseOverloadMethod);

    void SetAsyncPairMethod(MethodDefinition *const asyncPairMethod);

    [[nodiscard]] bool HasOverload(MethodDefinition *overload) noexcept
    {
        auto const overloads = Overloads();
        return std::find(overloads.begin(), overloads.end(), overload) != overloads.end();
    }

    ScriptFunction *Function();
    const ScriptFunction *Function() const;
    PrivateFieldKind ToPrivateFieldKind(bool isStatic) const override;

    [[nodiscard]] MethodDefinition *Clone(ArenaAllocator *allocator, AstNode *parent) override;

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;

    void ResolveReferences(const NodeTraverser &cb) const;

    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    void CleanUp() override;

    void EmplaceOverloads(MethodDefinition *overloads);
    void ClearOverloads();
    void SetValueOverloads(MethodDefinition *overloads, size_t index);
    [[nodiscard]] ArenaVector<MethodDefinition *> &OverloadsForUpdate();

private:
    void ResetOverloads();
    bool DumpNamespaceForDeclGen(ir::SrcDumper *dumper) const;
    void DumpPrefixForDeclGen(ir::SrcDumper *dumper) const;
    bool FilterForDeclGen() const;

    // Overloads are stored like in an 1:N fashion.
    // The very firstly processed method becomes the base(1) and the others tied into it as overloads(N).
    OverloadsT overloads_;
    // Base overload method points at the first overload of the overloads.
    EPtr<MethodDefinition> baseOverloadMethod_;
    // Pair method points at the original async method in case of an implement method and vice versa an implement
    // method's point at the async method
    EPtr<MethodDefinition> asyncPairMethod_;
    EPtr<MethodBridge const> bridge_ {};
    MethodDefinitionKind kind_;
    bool isDefault_ = false;
};
}  // namespace ark::es2panda::ir

#endif
