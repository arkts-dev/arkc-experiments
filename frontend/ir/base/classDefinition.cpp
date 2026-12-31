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
#include "ir/astNodeFlags.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/expression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/srcDump.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"

#include <algorithm>

namespace ark::es2panda::ir {

void ClassDefinition::SetTypeParams(TSTypeParameterDeclaration *typeParams)
{
    ReplaceChild(typeParams_, typeParams);
}

void ClassDefinition::SetOrigEnumDecl(TSEnumDeclaration *origEnumDecl)
{
    this->AsMutable<ClassDefinition>()->origEnumDecl_ = origEnumDecl;
}

void ClassDefinition::SetScope(varbinder::LocalScope *scope)
{
    this->AsMutable<ClassDefinition>()->scope_ = scope;
}

void ClassDefinition::SetModifiers(ClassDefinitionModifiers modifiers)
{
    this->AsMutable<ClassDefinition>()->modifiers_ = modifiers;
}

void ClassDefinition::SetInternalName(util::StringView internalName)
{
    this->AsMutable<ClassDefinition>()->internalName_ = internalName;
}

void ClassDefinition::EmplaceBody(AstNode *body)
{
    body_.push_back(body);
    body->SetParent(this);
}

[[nodiscard]] const ArenaVector<AstNode *> &ClassDefinition::Body()
{
    auto newNode = this->AsMutable<ClassDefinition>();
    return newNode->body_;
}

[[nodiscard]] ArenaVector<AstNode *> &ClassDefinition::BodyForUpdate()
{
    auto newNode = this->AsMutable<ClassDefinition>();
    return newNode->body_;
}

void ClassDefinition::EmplaceImplements(TSClassImplements *implements)
{
    implements_.push_back(implements);
    implements->SetParent(this);
}

[[nodiscard]] const ArenaVector<TSClassImplements *> &ClassDefinition::Implements()
{
    return implements_;
}

const FunctionExpression *ClassDefinition::Ctor() const
{
    auto const newNode = AsMutable()->AsClassDefinition();
    return newNode->ctor_ != nullptr ? newNode->ctor_->Value()->AsFunctionExpression() : nullptr;
}

bool ClassDefinition::HasNativeMethod() const
{
    auto const &body = Body();
    return std::any_of(body.cbegin(), body.cend(), [](auto const *element) {
        return element->IsMethodDefinition() && element->AsMethodDefinition()->HasAnyModifier(ir::ModifierFlags::NATIVE);
    });
}

void ClassDefinition::TransformChildren(const NodeTransformer &cb)
{
    if (ident_ != nullptr) {
        ident_ = cb(ident_)->AsIdentifier();
    }
    if (typeParams_ != nullptr) {
        typeParams_ = cb(typeParams_)->AsTSTypeParameterDeclaration();
    }
    if (superClass_ != nullptr) {
        superClass_ = cb(superClass_)->AsExpression();
    }
    if (superTypeParams_ != nullptr) {
        superTypeParams_ = cb(superTypeParams_)->AsTSTypeParameterInstantiation();
    }
    for (size_t i = 0; i < implements_.size(); ++i) {
        auto *next = cb(implements_[i])->AsTSClassImplements();
        ES2PANDA_ASSERT(implements_.size() > i);
        implements_[i] = next;
    }
    TransformAnnotations(cb);
    if (ctor_ != nullptr) {
        ctor_ = cb(ctor_)->AsMethodDefinition();
    }
    // A callback can append members and reallocate the buffer.
    for (size_t i = 0; i < body_.size(); ++i) {
        auto *next = cb(body_[i]);
        ES2PANDA_ASSERT(body_.size() > i);
        body_[i] = next;
    }
}

void ClassDefinition::Iterate(const NodeTraverser &cb) const
{
    auto const ident = AsMutable<ClassDefinition>()->ident_;
    if (ident != nullptr) {
        cb(ident);
    }

    auto const typeParams = AsMutable<ClassDefinition>()->typeParams_;
    if (typeParams != nullptr) {
        cb(typeParams);
    }

    auto const superClass = AsMutable<ClassDefinition>()->superClass_;
    if (superClass != nullptr) {
        cb(superClass);
    }

    auto const superTypeParams = AsMutable<ClassDefinition>()->superTypeParams_;
    if (superTypeParams != nullptr) {
        cb(superTypeParams);
    }

    // Survives adding new elements to the end
    // NOLINTNEXTLINE(modernize-loop-convert)
    auto const &implements = AsMutable<ClassDefinition>()->implements_;
    for (auto implement : implements) {
        cb(implement);
    }

    IterateAnnotations(cb);

    auto const ctor = AsMutable<ClassDefinition>()->ctor_;
    if (ctor != nullptr) {
        cb(ctor);
    }

    auto const &body = AsMutable<ClassDefinition>()->body_;
    // NOLINTNEXTLINE(modernize-loop-convert)
    for (size_t ix = 0; ix < body.size(); ix++) {
        cb(body[ix]);
    }
}

void ClassDefinition::SetIdent(ir::Identifier *ident) noexcept
{
    ReplaceChild(ident_, ident);
}

void ClassDefinition::Dump(ir::AstDumper *dumper) const
{
    auto propFilter = [](AstNode *prop) -> bool {
        return !prop->IsClassStaticBlock() || !prop->AsClassStaticBlock()->Function()->IsHidden();
    };
    auto ctor = AsMutable<ClassDefinition>()->ctor_;
    dumper->Add({{"id", AstDumper::Nullish(Ident())},
                 {"typeParameters", AstDumper::Optional(TypeParams())},
                 {"superClass", AstDumper::Nullish(Super())},
                 {"superTypeParameters", AstDumper::Optional(SuperTypeParams())},
                 {"literal", AstDumper::Optional(IsLiteralClass())},
                 {"implements", Implements()},
                 {"annotations", AstDumper::Optional(Annotations())},
                 {"constructor", AstDumper::Optional(ctor)},
                 {"body", Body(), propFilter}});
}

void ClassDefinition::DumpGlobalClass(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(IsGlobal());
    ir::ClassStaticBlock *classStaticBlock = nullptr;
    for (auto elem : Body()) {
        if (elem->IsClassProperty()) {
            dumper->DumpDeclaration(elem);
            dumper->Endl();
        }

        if (elem->IsClassStaticBlock()) {
            classStaticBlock = elem->AsClassStaticBlock();
        }
    }
    for (auto elem : Body()) {
        if (elem->IsMethodDefinition()) {
            dumper->DumpDeclaration(elem);
            dumper->Endl();
        }
    }

    if (classStaticBlock == nullptr || dumper->IsDeclgen()) {
        return;
    }

    auto *body = classStaticBlock->Value()->AsFunctionExpression()->Function()->Body();
    if (body == nullptr) {
        // The module initializer can already have a typed body at this phase.
        return;
    }
    auto const &bodyStmts = body->AsBlockStatement()->Statements();
    for (auto *statement : bodyStmts) {
        if (statement->IsExpressionStatement() &&
            statement->AsExpressionStatement()->GetExpression()->IsAssignmentExpression() &&
            statement->AsExpressionStatement()->GetExpression()->AsAssignmentExpression()->IsIgnoreConstAssign()) {
            // skip the dummy assignment expression created for const variable decl in the class static block.
            continue;
        }
        statement->Dump(dumper);
        if (statement != bodyStmts.back()) {
            dumper->Endl();
        }
    }
}

// Binding groups methods by spelling. A new expression can select constructors
// with different names, so declaration output and checking must restore their
// common source order, including interleaved overloads of a single name.
std::vector<MethodDefinition *> ConstructorsInOrder(ClassDefinition const *definition)
{
    std::vector<MethodDefinition *> result;
    definition->Iterate([&](AstNode *node) {
        if (!node->IsMethodDefinition() || !node->AsMethodDefinition()->IsConstructor()) {
            return;
        }
        auto *method = node->AsMethodDefinition();
        if (method->BaseOverloadMethod() != nullptr) {
            return;  // A linked constructor is already included with its group.
        }
        result.push_back(method);
        auto const &overloads = method->Overloads();
        result.insert(result.end(), overloads.begin(), overloads.end());
    });
    if (result.size() > 1) {
        std::stable_sort(result.begin(), result.end(), [](auto *left, auto *right) {
            return left->Start().index < right->Start().index;
        });
    }
    return result;
}

void ClassDefinition::DumpBody(ir::SrcDumper *dumper) const
{
    auto const &body = Body();
    dumper->Add(" {");
    if (!body.empty()) {
        dumper->IncrIndent();
        bool dumpedConstructors = false;
        for (auto *elem : body) {
            bool const constructor = elem->IsMethodDefinition() && elem->AsMethodDefinition()->IsConstructor();
            if (constructor && IsLiteralClass() && elem->AsMethodDefinition()->Function()->IsSynthetic()) {
                continue;
            }
            dumper->Endl();
            if (constructor && dumper->IsDeclgen()) {
                if (!dumpedConstructors) {
                    for (auto *ctor : ConstructorsInOrder(this)) {
                        ctor->Dump(dumper);
                    }
                    dumpedConstructors = true;
                }
            } else if (IsNamespaceTransformed()) {
                dumper->DumpDeclaration(elem);
            } else {
                elem->Dump(dumper);
            }
        }
        dumper->DecrIndent();
        dumper->Endl();
    }
    dumper->Add("}");
}

void ClassDefinition::DumpPrefix(ir::SrcDumper *dumper) const
{
    if (ir::IsExported(this)) {
        dumper->Add("export ");
    } else if (ir::IsDefaultExported(this)) {
        dumper->Add("export default ");
        dumper->SetDefaultExport();
    }

    if (HasAnyModifier(ir::ModifierFlags::FINAL)) {
        dumper->Add("final ");
    }

    if (HasAnyModifier(ir::ModifierFlags::ABSTRACT) && !IsNamespaceTransformed()) {
        dumper->Add("abstract ");
    }

    if (parent_->IsStructDeclaration() || IsFromStruct()) {
        dumper->Add("struct ");
    } else if (IsNamespaceTransformed()) {
        dumper->Add("namespace ");
    } else {
        if (IsLiteralClass()) {
            dumper->Add("literal ");
        }
        dumper->Add("class ");
    }
}

bool ClassDefinition::RegisterUnexportedForDeclGen(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(dumper->IsDeclgen());

    if (dumper->GetDeclgen()->IsPostDumpIndirectDepsPhase()) {
        return false;
    }

    if (ir::IsExported(this) || ir::IsDefaultExported(this)) {
        return false;
    }

    const auto className = ident_->Name().Mutf8();
    dumper->GetDeclgen()->AddNode(className, this);
    return true;
}

void ClassDefinition::Dump(ir::SrcDumper *dumper) const
{
    if (IsGlobal()) {
        DumpGlobalClass(dumper);
        return;
    }

    ES2PANDA_ASSERT(ident_ != nullptr);

    if (dumper->IsDeclgen() && !IsNamespaceTransformed() && RegisterUnexportedForDeclGen(dumper)) {
        return;
    }

    DumpAnnotations(dumper);

    DumpPrefix(dumper);
    ident_->Dump(dumper);

    if (TypeParams() != nullptr) {
        dumper->Add("<");
        TypeParams()->Dump(dumper);
        dumper->Add("> ");
    }

    if (Super() != nullptr) {
        dumper->Add(" extends ");
        Super()->Dump(dumper);
    }

    DumpItems(dumper, " implements ", Implements());

    if (!HasAnyModifier(ir::ModifierFlags::DECLARE) || !Body().empty()) {
        DumpBody(dumper);
    }
    if (IsLocal()) {
        dumper->Add(";");
    }
    dumper->Endl();
}

std::atomic<int> ClassDefinition::classCounter_ = 0;

}  // namespace ark::es2panda::ir
