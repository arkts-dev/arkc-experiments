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

#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/expression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/updateExpression.h"
#include "ir/srcDump.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/typeNode.h"
#include "varbinder/binder.h"

namespace ark::es2panda::ir {

AstNode const *BindingWrite(Identifier const *identifier) noexcept
{
    AstNode const *child = identifier;
    for (auto *parent = child->Parent(); parent != nullptr; child = parent, parent = parent->Parent()) {
        if (parent->IsAssignmentExpression()) {
            return parent->AsAssignmentExpression()->Left() == child ? parent : nullptr;
        }
        if (parent->IsUpdateExpression()) {
            return parent->AsUpdateExpression()->Argument() == child ? parent : nullptr;
        }
        if (parent->IsForOfStatement()) {
            return parent->AsForOfStatement()->Left() == child ? parent : nullptr;
        }
        if (parent->IsAssignmentPattern()) {
            if (parent->AsAssignmentPattern()->Left() != child) {
                return nullptr;
            }
        } else if (parent->IsRestElement()) {
            if (parent->AsRestElement()->Argument() != child) {
                return nullptr;
            }
        } else if (!parent->IsDestructuring() && !parent->IsArrayPattern() && !parent->IsTSNonNullExpression()) {
            return nullptr;
        }
    }
    return nullptr;
}

bool Identifier::IsLabel() const noexcept
{
    auto *parent = Parent();
    return parent != nullptr &&
           (parent->IsLabelledStatement() || parent->IsBreakStatement() || parent->IsContinueStatement());
}

bool Identifier::IsReceiver() const noexcept
{
    return Name() == varbinder::Binder::MANDATORY_PARAM_THIS;
}

Identifier::Identifier([[maybe_unused]] Tag const tag, Identifier const &other, ArenaAllocator *const allocator)
    : AnnotatedExpression(static_cast<AnnotatedExpression const &>(other), allocator)
{
    name_ = other.name_;
    flags_ = other.flags_;
    accessors_ = other.accessors_;
}

Identifier::Identifier(ArenaAllocator *const allocator) : Identifier(ERROR_LITERAL, allocator)
{
    AddIdFlags(IdentifierFlags::ERROR_PLACEHOLDER);
}

Identifier::Identifier(util::StringView const name, [[maybe_unused]] ArenaAllocator *const allocator)
    : AnnotatedExpression(AstNodeType::IDENTIFIER), name_(name)
{
    if (name == ERROR_LITERAL) {
        AddIdFlags(IdentifierFlags::ERROR_PLACEHOLDER);
    }
}

Identifier::Identifier(util::StringView const name, TypeNode *const typeAnnotation,
                       [[maybe_unused]] ArenaAllocator *const allocator)
    : AnnotatedExpression(AstNodeType::IDENTIFIER, typeAnnotation), name_(name)
{
    if (name == ERROR_LITERAL) {
        AddIdFlags(IdentifierFlags::ERROR_PLACEHOLDER);
    }
}

void Identifier::SetName(const util::StringView &newName) noexcept
{
    ES2PANDA_ASSERT(newName != ERROR_LITERAL);
    AsMutable<Identifier>()->name_ = newName;
}

Identifier *Identifier::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const clone = allocator->New<Identifier>(Tag {}, *this, allocator);
    ES2PANDA_ASSERT(clone != nullptr);

    clone->SetTsType(TsType());
    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(Range());
    return clone;
}

Identifier *Identifier::CloneReference(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const clone = Clone(allocator, parent);
    ES2PANDA_ASSERT(clone != nullptr);
    if (clone->IsReference()) {
        clone->SetTsTypeAnnotation(nullptr);
    }
    return clone;
}

void Identifier::TransformChildren(const NodeTransformer &cb)
{
    if (auto *typeAnnotation = TypeAnnotation(); typeAnnotation != nullptr) {
        if (auto *transformedNode = cb(typeAnnotation); typeAnnotation != transformedNode) {
            typeAnnotation->SetTransformedNode(transformedNode);
            SetTsTypeAnnotation(static_cast<TypeNode *>(transformedNode));
        }
    }
}

void Identifier::Iterate(const NodeTraverser &cb) const
{
    if (TypeAnnotation() != nullptr) {
        cb(TypeAnnotation());
    }
}

void Identifier::Dump(ir::AstDumper *dumper) const
{
    if (IsErrorPlaceHolder()) {
        dumper->Add({{"type", "ErrorIdentifier"}, {"typeAnnotation", AstDumper::Optional(TypeAnnotation())}});
        return;
    }
    dumper->Add({{"type", IsPrivateIdent() ? "PrivateIdentifier" : "Identifier"},
                 {"name", Name()},
                 {"typeAnnotation", AstDumper::Optional(TypeAnnotation())},
                 {"optional", AstDumper::Optional(IsOptional())}});
}

void Identifier::Dump(ir::SrcDumper *dumper) const
{
    if (IsErrorPlaceHolder()) {
        dumper->Add("/* missing identifier */");
        return;
    }
    if (IsReceiver()) {
        dumper->Add("this");
        return;
    }

    if (IsPrivateIdent()) {
        dumper->Add("private ");
    }

    auto name = std::string(Name());
    dumper->Add(name);
    if (IsOptional()) {
        dumper->Add("?");
    }

    if (dumper->IsDeclgen()) {
        dumper->GetDeclgen()->PushTask(
            [dumper, name = std::string(name_)] { dumper->GetDeclgen()->DumpNode(dumper, name); });
    }
}

bool Identifier::IsDeclaration() const
{
    // We can determine reference status from parent node
    if (Parent() == nullptr) {
        return false;
    }

    auto const *const parent = Parent();

    // We need two Parts because check is too long to fit in one function
    if (CheckDeclarationsPart1(parent) || CheckDeclarationsPart2(parent)) {
        return true;
    }

    // This will check other cases that are not related to declarations
    return CheckNotDeclarations(parent);
}

bool Identifier::CheckNotDeclarations(const ir::AstNode *parent) const
{
    // Parameters in methods are not references
    // Example:
    // function foo(a: int)
    if (parent->IsParameterExpression()) {
        return true;
    }

    if (parent->IsClassProperty()) {
        // RHS is a reference
        // Example: const foo1: (self: Object, x: int) => int = foo;
        // foo here is a reference
        auto *prop = parent->AsClassProperty();
        return !(prop->Value() == this);
    }

    // Identifier in catch is not a reference
    // Example:
    //
    // _try_{
    //   _throw_new_Exception();}_catch_(e)_{}
    if (parent->IsCatchClause()) {
        return true;
    }

    // Type Parameter is not a reference
    // Example:
    // interface X <K> {}
    if (parent->IsTSTypeParameter()) {
        return true;
    }

    // Rest Parameter is not a reference
    // Example:
    // class A {
    //    constructor(... items :Object[]){}
    // }
    if (parent->IsRestElement()) {
        return true;
    }

    // Script function identifiers are not references
    // Example:
    // public static foo()
    if (parent->IsScriptFunction()) {
        return true;
    }

    // Helper function to reduce function size
    return CheckDefinitions(parent);
}

bool Identifier::CheckDefinitions(const ir::AstNode *parent) const
{
    // New methods are not references
    if (parent->IsMethodDefinition()) {
        return true;
    }

    // New classes are not references
    if (parent->IsClassDefinition()) {
        return true;
    }

    return false;
}

bool Identifier::CheckDeclarationsPart1(const ir::AstNode *parent) const
{
    // All declarations are not references
    if (parent->IsVariableDeclarator()) {
        auto *decl = parent->AsVariableDeclarator();

        // Example: let goo = foo;
        // RHS is a reference
        return !(decl->Init() == this);
    }

    // All declarations are not references
    if (parent->IsVariableDeclaration()) {
        return true;
    }

    if (parent->IsClassDeclaration()) {
        return true;
    }

    if (parent->IsFunctionDeclaration()) {
        return true;
    }

    if (parent->IsImportDeclaration()) {
        return true;
    }

    if (parent->IsResolvedImportDeclaration()) {
        return true;
    }

    if (parent->IsStructDeclaration()) {
        return true;
    }

    if (Parent()->IsClassDefinition()) {
        return Parent()->AsClassDefinition()->IsGlobal();
    }

    return false;
}

bool Identifier::CheckDeclarationsPart2(const ir::AstNode *parent) const
{
    // All declarations are not references
    if (parent->IsExportNamedDeclaration()) {
        return true;
    }

    if (parent->IsTSEnumDeclaration()) {
        // NOTE(kkonkuznetsov): fix in TS
        // Should not be a reference
        // However currently some TS tests depend on declaration ident being a reference
        return !(false);
    }

    if (parent->IsTSInterfaceDeclaration()) {
        // NOTE(kkonkuznetsov): This should not be a reference
        // Example:
        //
        // interface foo {
        //     a: number,
        // }
        //
        // However currently some TS tests depend on interface ident being a reference
        return !(false);
    }

    if (parent->IsTSModuleDeclaration()) {
        return true;
    }

    if (parent->IsTSTypeAliasDeclaration()) {
        return true;
    }

    if (parent->IsTSTypeParameterDeclaration()) {
        return true;
    }

    if (parent->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        return true;
    }

    if (parent->Parent() != nullptr) {
        if (parent->Parent()->IsTSEnumDeclaration() &&
            !(parent->IsTSEnumMember() && parent->AsTSEnumMember()->Init() == this)) {
            return true;
        }
    }

    return false;
}

std::string Identifier::ToString() const
{
    if (!Name().Empty() && !Name().Is(ERROR_LITERAL)) {
        return std::string {Name().Utf8()};
    }

    return AnnotatedExpression::ToString();
}
}  // namespace ark::es2panda::ir
