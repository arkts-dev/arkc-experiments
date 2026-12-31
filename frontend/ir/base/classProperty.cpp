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

#include "checker/types/type.h"
#include "classProperty.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/srcDump.h"
#include "ir/typeNode.h"

namespace ark::es2panda::ir {

bool ClassProperty::IsRequiredLiteralField() const noexcept
{
    return !HasAnyModifier(ModifierFlags::STATIC | ModifierFlags::OPTIONAL) && !HasFieldDefault() &&
           Parent()->IsClassDefinition() && Parent()->AsClassDefinition()->IsLiteralClass();
}

bool ClassProperty::IsLiteralParameter() const noexcept
{
    return !HasAnyModifier(ModifierFlags::STATIC) && !HasFieldDefault() &&
           (!HasAnyModifier(ModifierFlags::OPTIONAL) || HasAnyModifier(ModifierFlags::READONLY)) &&
           Parent()->IsClassDefinition() && Parent()->AsClassDefinition()->IsLiteralClass();
}

const Expression *ClassProperty::EnumInitializer() const
{
    if (OriginEnumMember() == nullptr || Value() == nullptr) {
        return nullptr;
    }
    // The generated constructor takes the ordinal, the written initializer and the name.
    const auto &arguments = Value()->AsNewClassInstanceExpression()->GetArguments();
    ES2PANDA_ASSERT(arguments.size() == 3U);
    return arguments[1];
}

const ClassProperty *ClassProperty::Storage() const
{
    auto *slot = this;
    while (auto *base = slot->BasePropertyVar()) {
        slot = base->Declaration()->Node()->AsClassProperty();
    }
    return slot;
}

void ClassProperty::SetTypeAnnotation(TypeNode *typeAnnotation)
{
    this->AsMutable<ClassProperty>()->typeAnnotation_ = typeAnnotation;
}

void ClassProperty::SetDefaultAccessModifier(bool isDefault)
{
    this->AsMutable<ClassProperty>()->isDefault_ = isDefault;
}

void ClassProperty::TransformChildren(const NodeTransformer &cb)
{
    auto *key = Key();
    if (key != nullptr) {
        if (auto *transformedNode = cb(key); key != transformedNode) {
            key->SetTransformedNode(transformedNode);
            SetKey(transformedNode->AsExpression());
        }
    }

    auto *value = Value();
    if (value != nullptr) {
        if (auto *transformedNode = cb(value); value != transformedNode) {
            value->SetTransformedNode(transformedNode);
            SetValue(transformedNode->AsExpression());
        }
    }

    auto *typeAnnotation = TypeAnnotation();
    if (typeAnnotation != nullptr) {
        if (auto *transformedNode = cb(typeAnnotation); typeAnnotation != transformedNode) {
            typeAnnotation->SetTransformedNode(transformedNode);
            SetTypeAnnotation(static_cast<TypeNode *>(transformedNode));
        }
    }

    TransformAnnotations(cb);
}

void ClassProperty::Iterate(const NodeTraverser &cb) const
{
    auto const key = AsMutable()->AsClassProperty()->key_;
    cb(key);

    auto const value = AsMutable()->AsClassProperty()->value_;
    if (value != nullptr) {
        cb(value);
    }

    if (TypeAnnotation() != nullptr) {
        cb(TypeAnnotation());
    }

    IterateAnnotations(cb);
}

void ClassProperty::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ClassProperty"},
                 {"key", Key()},
                 {"value", AstDumper::Optional(Value())},
                 {"accessibility", AstDumper::Optional(AstDumper::ModifierToString(Modifiers()))},
                 {"static", HasAnyModifier(ir::ModifierFlags::STATIC)},
                 {"readonly", HasAnyModifier(ir::ModifierFlags::READONLY)},
                 {"declare", HasAnyModifier(ir::ModifierFlags::DECLARE)},
                 {"declaredDefault", AstDumper::Optional(HasAnyModifier(ir::ModifierFlags::FIELD_DEFAULT))},
                 {"optional", HasAnyModifier(ir::ModifierFlags::OPTIONAL)},
                 {"computed", IsComputed()},
                 {"typeAnnotation", AstDumper::Optional(TypeAnnotation())},
                 {"definite", HasAnyModifier(ir::ModifierFlags::DEFINITE)},
                 {"annotations", AstDumper::Optional(Annotations())}});
}

void ClassProperty::DumpModifiers(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(key_);
    if (Parent() != nullptr) {
        if (compiler::HasGlobalClassParent(this)) {
            if (ir::IsExported(this)) {
                dumper->Add("export ");
            }
            if (HasAnyModifier(ir::ModifierFlags::CONST)) {
                dumper->Add("const ");
            } else {
                dumper->Add("let ");
            }
            return;
        }

        if (Parent()->IsClassDefinition() && !Parent()->AsClassDefinition()->IsLocal()) {
            if (HasAnyModifier(ir::ModifierFlags::PRIVATE)) {
                dumper->Add("private ");
            } else if (HasAnyModifier(ir::ModifierFlags::PROTECTED)) {
                dumper->Add("protected ");
            } else {
                dumper->Add("public ");
            }
        }
    }

    if (HasAnyModifier(ir::ModifierFlags::STATIC)) {
        dumper->Add("static ");
    }

    if (HasAnyModifier(ir::ModifierFlags::READONLY)) {
        dumper->Add("readonly ");
    }
}

bool ClassProperty::DumpNamespaceForDeclGen(ir::SrcDumper *dumper) const
{
    if (!dumper->IsDeclgen()) {
        return false;
    }

    if (Parent() == nullptr) {
        return false;
    }

    bool isNamespaceTransformed =
        Parent()->IsClassDefinition() && Parent()->AsClassDefinition()->IsNamespaceTransformed();
    if (isNamespaceTransformed) {
        dumper->Add("let ");
        return true;
    }
    return false;
}

void ClassProperty::DumpPrefix(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    if (DumpNamespaceForDeclGen(dumper)) {
        return;
    }
    DumpModifiers(dumper);
}

void ClassProperty::DumpCheckerTypeForDeclGen(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(dumper->IsDeclgen());

    if (TsType() == nullptr) {
        return;
    }

    dumper->Add(": ");

    dumper->GetDeclgen()->Dump(dumper, TsType(), this);
}

bool ClassProperty::RegisterUnexportedForDeclGen(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(key_);
    ES2PANDA_ASSERT(dumper->IsDeclgen());

    auto name = key_->AsIdentifier()->Name().Mutf8();
    if (name.rfind('#', 0) == 0) {
        return true;
    }

    if (HasAnyModifier(ir::ModifierFlags::PRIVATE)) {
        return true;
    }

    if (!compiler::HasGlobalClassParent(this)) {
        return false;
    }

    if (dumper->GetDeclgen()->IsPostDumpIndirectDepsPhase()) {
        return false;
    }

    if (ir::IsExported(key_->Parent()) || ir::IsDefaultExported(key_->Parent())) {
        return false;
    }

    dumper->GetDeclgen()->AddNode(name, this);
    return true;
}

void ClassProperty::Dump(ir::SrcDumper *dumper) const
{
    bool isNamespaceTransformed =
        Parent()->IsClassDefinition() && Parent()->AsClassDefinition()->IsNamespaceTransformed();
    // For declgen dump only if explicitly marked as export or it is public property of class (not namespace or module)
    if (dumper->IsDeclgen() && !(ir::IsExported(this) || ir::IsDefaultExported(this) || (!isNamespaceTransformed && !HasAnyModifier(ir::ModifierFlags::PRIVATE)))) {
        return;
    }
    if (dumper->IsDeclgen() && compiler::HasGlobalClassParent(this) &&
        Id()->Name() == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
        // Publish the type without exposing the initializer or its private dependencies.
        dumper->Add("export default const");
        DumpCheckerTypeForDeclGen(dumper);
        dumper->Add(";");
        dumper->SetDefaultExport();
        return;
    }
    if (dumper->IsDeclgen() && RegisterUnexportedForDeclGen(dumper)) {
        return;
    }
    ForceDump(dumper);
}

// Dump the node without any precondition in declgen
void ClassProperty::ForceDump(ir::SrcDumper *dumper) const
{

    DumpPrefix(dumper);

    if (Key() != nullptr) {
        Key()->Dump(dumper);
    }

    if (HasAnyModifier(ir::ModifierFlags::OPTIONAL)) {
        dumper->Add("?");
    }

    if (HasAnyModifier(ir::ModifierFlags::DEFINITE)) {
        dumper->Add("!");
    }

    if (typeAnnotation_ != nullptr) {
        dumper->Add(": ");
        TypeAnnotation()->Dump(dumper);
    } else if (dumper->IsDeclgen()) {
        DumpCheckerTypeForDeclGen(dumper);
    }

    if (HasAnyModifier(ModifierFlags::FIELD_DEFAULT) ||
        (value_ != nullptr && dumper->IsDeclgen() && !HasAnyModifier(ModifierFlags::STATIC) &&
         Parent()->IsClassDefinition() && Parent()->AsClassDefinition()->IsLiteralClass())) {
        dumper->Add(" = ...");
    } else if (value_ != nullptr && (!dumper->IsDeclgen() || Parent()->IsAnnotationDeclaration())) {
        dumper->Add(" = ");
        Value()->Dump(dumper);
    }

    dumper->Add(";");
}

ClassProperty *ClassProperty::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const key = Key()->Clone(allocator, nullptr)->AsExpression();
    auto *const value = Value() != nullptr ? Value()->Clone(allocator, nullptr)->AsExpression() : nullptr;
    auto *const typeAnnotation = TypeAnnotation() != nullptr ? TypeAnnotation()->Clone(allocator, nullptr) : nullptr;

    auto *const clone = allocator->New<ClassProperty>(key, value, typeAnnotation, Modifiers(), allocator, IsComputed());

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    key->SetParent(clone);
    if (value != nullptr) {
        value->SetParent(clone);
    }
    if (typeAnnotation != nullptr) {
        typeAnnotation->SetParent(clone);
    }

    clone->SetAnnotations(Annotations());

    if (auto *base = BasePropertyVar()) {
        clone->SetBasePropertyVar(base);
    }
    clone->accessors_ = accessors_;
    clone->SetRange(Range());

    return clone;
}

}  // namespace ark::es2panda::ir
