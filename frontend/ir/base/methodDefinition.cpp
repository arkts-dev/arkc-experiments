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

#include "checker/types/signature.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/functionExpression.h"
#include "ir/srcDump.h"
#include "ir/ts/tsInterfaceBody.h"

namespace ark::es2panda::ir {

checker::Signature const *MethodDefinition::BridgeDeclaration() const noexcept
{
    return bridge_ != nullptr ? bridge_->requirement->Function()->Signature() : nullptr;
}

void MethodDefinition::SetDefaultAccessModifier(bool isDefault)
{
    this->AsMutable<MethodDefinition>()->isDefault_ = isDefault;
}

void MethodDefinition::SetBaseOverloadMethod(MethodDefinition *const baseOverloadMethod)
{
    this->AsMutable<MethodDefinition>()->baseOverloadMethod_ = baseOverloadMethod;
}

void MethodDefinition::SetAsyncPairMethod(MethodDefinition *const asyncPairMethod)
{
    this->AsMutable<MethodDefinition>()->asyncPairMethod_ = asyncPairMethod;
}

ScriptFunction *MethodDefinition::Function()
{
    auto const value = Value();
    return value->IsFunctionExpression() ? value->AsFunctionExpression()->Function() : nullptr;
}

const ScriptFunction *MethodDefinition::Function() const
{
    auto const value = Value();
    return value->IsFunctionExpression() ? value->AsFunctionExpression()->Function() : nullptr;
}

PrivateFieldKind MethodDefinition::ToPrivateFieldKind(bool const isStatic) const
{
    switch (Kind()) {
        case MethodDefinitionKind::METHOD: {
            return isStatic ? PrivateFieldKind::STATIC_METHOD : PrivateFieldKind::METHOD;
        }
        case MethodDefinitionKind::GET: {
            return isStatic ? PrivateFieldKind::STATIC_GET : PrivateFieldKind::GET;
        }
        case MethodDefinitionKind::SET: {
            return isStatic ? PrivateFieldKind::STATIC_SET : PrivateFieldKind::SET;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

void MethodDefinition::ResolveReferences(const NodeTraverser &cb) const
{
    auto key = AsMutable()->AsMethodDefinition()->key_;
    auto value = AsMutable()->AsMethodDefinition()->value_;
    cb(key);
    cb(value);

    for (auto *it : VectorIterationGuard(Overloads())) {
        cb(it);
    }
}

void MethodDefinition::Iterate(const NodeTraverser &cb) const
{
    auto key = AsMutable()->AsMethodDefinition()->key_;
    auto value = AsMutable()->AsMethodDefinition()->value_;
    cb(key);
    cb(value);

    for (auto *it : Overloads()) {
        if (it->Parent() == this) {
            cb(it);
        }
    }
}

void MethodDefinition::TransformChildren(const NodeTransformer &cb)
{
    auto *key = Key();
    if (auto *transformedNode = cb(key); key != transformedNode) {
        key->SetTransformedNode(transformedNode);
        SetKey(transformedNode->AsExpression());
    }

    auto *value = Value();
    if (auto *transformedNode = cb(value); value != transformedNode) {
        value->SetTransformedNode(transformedNode);
        SetValue(transformedNode->AsExpression());
    }

    auto const &overloads = Overloads();
    for (size_t ix = 0; ix < overloads.size(); ix++) {
        if (auto *transformedNode = cb(overloads[ix]); overloads[ix] != transformedNode) {
            overloads[ix]->SetTransformedNode(transformedNode);
            SetValueOverloads(transformedNode->AsMethodDefinition(), ix);
        }
    }
}

void MethodDefinition::Dump(ir::AstDumper *dumper) const
{
    const char *kind = nullptr;

    switch (Kind()) {
        case MethodDefinitionKind::CONSTRUCTOR: {
            kind = "constructor";
            break;
        }
        case MethodDefinitionKind::METHOD: {
            kind = "method";
            break;
        }
        case MethodDefinitionKind::EXTENSION_METHOD: {
            kind = "extensionmethod";
            break;
        }
        case MethodDefinitionKind::GET: {
            kind = "get";
            break;
        }
        case MethodDefinitionKind::SET: {
            kind = "set";
            break;
        }
        case MethodDefinitionKind::EXTENSION_GET: {
            kind = "extensionget";
            break;
        }
        case MethodDefinitionKind::EXTENSION_SET: {
            kind = "extensionset";
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }

    dumper->Add({{"type", "MethodDefinition"},
                 {"key", Key()},
                 {"kind", kind},
                 {"accessibility", AstDumper::Optional(AstDumper::ModifierToString(Modifiers()))},
                 {"static", HasAnyModifier(ir::ModifierFlags::STATIC)},
                 {"optional", HasAnyModifier(ir::ModifierFlags::OPTIONAL)},
                 {"computed", IsComputed()},
                 {"value", Value()},
                 {"overloads", Overloads()}});
}

static void DumpModifierPrefix(const ir::MethodDefinition *m, ir::SrcDumper *dumper)
{
    ES2PANDA_ASSERT(!compiler::HasGlobalClassParent(m));
    if (m->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        dumper->Add("static ");
    }

    if (m->HasAnyModifier(ir::ModifierFlags::ABSTRACT) &&
        !(m->Parent()->IsTSInterfaceBody() ||
          (m->BaseOverloadMethod() != nullptr && m->BaseOverloadMethod()->Parent()->IsTSInterfaceBody()))) {
        dumper->Add("abstract ");
    }
    if (m->HasAnyModifier(ir::ModifierFlags::FINAL)) {
        dumper->Add("final ");
    }
    if (m->HasAnyModifier(ir::ModifierFlags::NATIVE)) {
        dumper->Add("native ");
    }
    if (m->HasAnyModifier(ir::ModifierFlags::ASYNC) && !dumper->IsDeclgen()) {
        dumper->Add("async ");
    }
    if (m->HasAnyModifier(ir::ModifierFlags::OVERRIDE)) {
        dumper->Add("override ");
    }

    if (m->IsGetter()) {
        dumper->Add("get ");
    } else if (m->IsSetter()) {
        dumper->Add("set ");
    }
}

static bool IsNamespaceTransformed(const MethodDefinition *method)
{
    auto *parent = method->Parent();
    if (parent->IsMethodDefinition()) {
        // handle overloads
        parent = parent->Parent();
    }
    return parent->IsClassDefinition() && parent->AsClassDefinition()->IsNamespaceTransformed();
}

static void DumpAccessorPrefix(const ir::MethodDefinition *m, ir::SrcDumper *dumper)
{
    //  special processing for overloads
    auto const *parent = m->Parent();
    if (parent != nullptr && parent->IsMethodDefinition()) {
        parent = parent->Parent();
    }

    if (parent == nullptr) {
        return;
    }

    if (parent->IsClassDefinition() && !parent->AsClassDefinition()->IsLocal()) {
        if (m->HasAnyModifier(ir::ModifierFlags::PRIVATE)) {
            dumper->Add("private ");
        } else if (m->HasAnyModifier(ir::ModifierFlags::PROTECTED)) {
            dumper->Add("protected ");
        } else if (!dumper->IsDeclgen()) {
            dumper->Add("public ");
        }
        return;
    }

    if (dumper->IsDeclgen() && parent->IsTSInterfaceBody()) {
        if (m->Value() != nullptr && m->Value()->IsFunctionExpression() &&
            m->Value()->AsFunctionExpression()->Function() != nullptr &&
            m->Value()->AsFunctionExpression()->Function()->HasBody() && !m->IsGetter() && !m->IsSetter()) {
            // Setter and Getter don't have 'default' modifier according to the language spec.
            dumper->Add("default ");
        }
    }
}

static void DumpPrefix(const ir::MethodDefinition *m, ir::SrcDumper *dumper)
{
    bool global = compiler::HasGlobalClassParent(m);
    if (global || IsNamespaceTransformed(m)) {
        if (ir::IsExported(m)) {
            dumper->Add("export ");
        }
        if (ir::IsDefaultExported(m)) {
            dumper->Add("export default ");
            dumper->SetDefaultExport();
        }
        if (dumper->IsDeclgen() || m->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
            auto g = dumper->BuildAmbientContextGuard();
            dumper->TryDeclareAmbientContext();
        }
        if (m->IsGetter()) {
            dumper->Add("get ");
        } else if (m->IsSetter()) {
            dumper->Add("set ");
        } else {
            dumper->Add("function ");
        }
        return;
    }

    DumpAccessorPrefix(m, dumper);
    DumpModifierPrefix(m, dumper);
}

bool MethodDefinition::FilterForDeclGen() const
{
    if (key_ == nullptr) {
        return false;
    }

    if (Function()->IsSynthetic()) {
        return true;
    }

    if (compiler::HasGlobalClassParent(this) && !ir::IsExported(key_->Parent()) && !ir::IsDefaultExported(key_->Parent())) {
        return true;
    }

    ES2PANDA_ASSERT(Id() != nullptr);
    auto const name = Id()->Name().Utf8();
    if (name.find("%%async") != std::string_view::npos || name == compiler::Signatures::INITIALIZER_BLOCK_INIT ||
        name == compiler::Signatures::INIT_METHOD || name == compiler::Signatures::CCTOR) {
        return true;
    }

    if (name.rfind('#', 0U) == 0U) {
        return true;
    }

    return false;
}

static void DumpSingleOverload(const ir::MethodDefinition *m, ir::SrcDumper *dumper)
{
    if (compiler::HasGlobalClassParent(m) && m->Id() != nullptr &&
        m->Id()->Name().Is(compiler::Signatures::INIT_METHOD)) {
        m->Function()->Body()->Dump(dumper);
        return;
    }

    auto value = m->Value();
    if (value->AsFunctionExpression()->Function()->HasAnnotations()) {
        for (auto *anno : value->AsFunctionExpression()->Function()->Annotations()) {
            // NOTE(zhelyapov): workaround, see #26031
            if (anno->GetBaseName()->Name() != compiler::Signatures::DEFAULT_ANNO_FOR_FUNC) {
                anno->Dump(dumper);
                dumper->Endl();
            }
        }
    }

    DumpPrefix(m, dumper);

    if (m->IsConstructor() &&
        !(m->Key()->IsIdentifier() && m->Key()->AsIdentifier()->Name().Is(compiler::Signatures::CONSTRUCTOR_NAME))) {
        dumper->Add(std::string(compiler::Signatures::CONSTRUCTOR_NAME) + " ");
    }

    auto key = m->Key();
    if (key != nullptr) {
        key->Dump(dumper);
    }

    if (value != nullptr) {
        value->Dump(dumper);
    }
}

void MethodDefinition::Dump(ir::SrcDumper *dumper) const
{
    if (dumper->IsDeclgen()) {
        if (FilterForDeclGen()) {
            return;
        }
        if (Parent() != nullptr && (IsGetter() || IsSetter()) && HasAnyModifier(ir::ModifierFlags::OPTIONAL) &&
            Parent()->IsTSInterfaceBody() && OriginalNode() != nullptr && OriginalNode()->IsClassProperty()) {
            OriginalNode()->AsClassProperty()->ForceDump(dumper);
            dumper->Endl();
            return;
        }
    }

    if (!dumper->IsDeclgen() || !HasAnyModifier(ir::ModifierFlags::PRIVATE)) {
        DumpSingleOverload(this, dumper);
    }

    for (auto method : Overloads()) {
        method->Dump(dumper);
    }
}

MethodDefinition *MethodDefinition::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const key = Key()->Clone(allocator, nullptr)->AsExpression();
    auto *const value = Value()->Clone(allocator, nullptr)->AsExpression();
    auto *const clone = allocator->New<MethodDefinition>(Kind(), key, value, Modifiers(), allocator, IsComputed());

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    key->SetParent(clone);
    value->SetParent(clone);

    clone->SetBaseOverloadMethod(BaseOverloadMethod());
    if (Bridge() != nullptr) {
        clone->SetBridge(Bridge());
    }

    for (auto *const overloads : Overloads()) {
        clone->AddOverload(overloads->Clone(allocator, clone));
    }

    return clone;
}

void MethodDefinition::ResetOverloads()
{
    auto baseOverloadMethod = BaseOverloadMethod();
    SetBaseOverloadMethod(nullptr);
    for (auto *overload : Overloads()) {
        overload->CleanUp();
    }
    ClearOverloads();

    if ((Function() == nullptr) || !Function()->IsOverload()) {
        return;
    }

    Function()->ClearFlag(ir::ScriptFunctionFlags::OVERLOAD);
    /*
     * if this method and it's baseOverloadMethod are in two different files,
     * no need to move it to the body of baseOverloadMethod's contianing class in cleanup.
     */
    if (ir::TopStatement(this) != ir::TopStatement(baseOverloadMethod)) {
        return;
    }

    auto parent = baseOverloadMethod->Parent();
    ES2PANDA_ASSERT(parent->IsClassDefinition() || parent->IsTSInterfaceBody());
    auto &body =
        parent->IsClassDefinition() ? parent->AsClassDefinition()->Body() : parent->AsTSInterfaceBody()->Body();

    for (auto *elem : body) {
        if (elem == this) {
            return;
        }
    }

    parent->IsClassDefinition() ? parent->AsClassDefinition()->EmplaceBody(this)
                                : parent->AsTSInterfaceBody()->Body().push_back(this);
}

void MethodDefinition::CleanUp()
{
    AstNode::CleanUp();
    ResetOverloads();
}

void MethodDefinition::EmplaceOverloads(MethodDefinition *overloads)
{
    auto newNode = this->AsMutable<MethodDefinition>();
    newNode->overloads_.emplace_back(overloads);
}

void MethodDefinition::ClearOverloads()
{
    auto newNode = this->AsMutable<MethodDefinition>();
    newNode->overloads_.clear();
}

void MethodDefinition::SetValueOverloads(MethodDefinition *overloads, size_t index)
{
    auto newNode = this->AsMutable<MethodDefinition>();
    auto &arenaVector = newNode->overloads_;
    ES2PANDA_ASSERT(arenaVector.size() > index);
    arenaVector[index] = overloads;
}

[[nodiscard]] ArenaVector<MethodDefinition *> &MethodDefinition::OverloadsForUpdate()
{
    auto newNode = this->AsMutable<MethodDefinition>();
    return newNode->overloads_;
}

}  // namespace ark::es2panda::ir
