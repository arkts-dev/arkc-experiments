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

#include "generated/signatures.h"
#include "ir/annotationAllowed.h"
#include "ir/expressions/identifier.h"
#include "ir/typeNode.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/srcDump.h"
#include "ir/statement.h"
#include "ir/statements/variableDeclarator.h"
#include "variableDeclaration.h"

namespace ark::es2panda::ir {

void VariableDeclaration::EmplaceDeclarators(VariableDeclarator *source)
{
    auto newNode = this->AsMutable<VariableDeclaration>();
    newNode->declarators_.emplace_back(source);
}

void VariableDeclaration::ClearDeclarators()
{
    auto newNode = this->AsMutable<VariableDeclaration>();
    newNode->declarators_.clear();
}

void VariableDeclaration::SetValueDeclarators(VariableDeclarator *source, size_t index)
{
    auto newNode = this->AsMutable<VariableDeclaration>();
    auto &arenaVector = newNode->declarators_;
    ES2PANDA_ASSERT(arenaVector.size() > index);
    arenaVector[index] = source;
}

[[nodiscard]] const ArenaVector<VariableDeclarator *> &VariableDeclaration::Declarators()
{
    auto newNode = this->AsMutable<VariableDeclaration>();
    return newNode->declarators_;
}

[[nodiscard]] ArenaVector<VariableDeclarator *> &VariableDeclaration::DeclaratorsForUpdate()
{
    auto newNode = this->AsMutable<VariableDeclaration>();
    return newNode->declarators_;
}

void VariableDeclaration::TransformChildren(const NodeTransformer &cb)
{
    TransformAnnotations(cb);

    auto const &declarators = Declarators();
    for (size_t index = 0; index < declarators.size(); ++index) {
        if (auto *transformedNode = cb(declarators[index]); declarators[index] != transformedNode) {
            declarators[index]->SetTransformedNode(transformedNode);
            SetValueDeclarators(transformedNode->AsVariableDeclarator(), index);
        }
    }
}

void VariableDeclaration::Iterate(const NodeTraverser &cb) const
{
    IterateAnnotations(cb);

    for (auto *it : VectorIterationGuard(Declarators())) {
        cb(it);
    }
}

void VariableDeclaration::Dump(ir::AstDumper *dumper) const
{
    const char *kind = nullptr;

    switch (Kind()) {
        case VariableDeclarationKind::CONST: {
            kind = "const";
            break;
        }
        case VariableDeclarationKind::LET: {
            kind = "let";
            break;
        }
        case VariableDeclarationKind::VAR: {
            kind = "var";
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }

    dumper->Add({{"type", "VariableDeclaration"},
                 {"declarations", Declarators()},
                 {"kind", kind},
                 {"annotations", AstDumper::Optional(Annotations())},
                 {"declare", AstDumper::Optional(HasAnyModifier(ir::ModifierFlags::DECLARE))}});
}

void VariableDeclaration::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    if (Declarators().size() == 1 && Declarators().front()->Id()->IsIdentifier()) {
        auto *id = Declarators().front()->Id()->AsIdentifier();
        auto *type = Declarators().front()->TypeAnnotation();
        if (id->Name() == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY && type != nullptr) {
            dumper->Add("export default const: ");
            type->Dump(dumper);
            dumper->Add(";");
            return;
        }
    }

    switch (Kind()) {
        case VariableDeclarationKind::CONST:
            dumper->Add("const ");
            break;
        case VariableDeclarationKind::LET:
            dumper->Add("let ");
            break;
        case VariableDeclarationKind::VAR:
            dumper->Add("var ");
            break;
        default:
            ES2PANDA_UNREACHABLE();
    }

    for (auto declarator : Declarators()) {
        declarator->Dump(dumper);
        if (declarator != Declarators().back()) {
            dumper->Add(", ");
        }
    }

    auto const parent = Parent();
    if (parent != nullptr && (parent->IsModule() || parent->IsBlockStatement() || parent->IsBlockExpression() ||
                              parent->IsSwitchCaseStatement())) {
        dumper->Add(";");
    }
}

VariableDeclaration::VariableDeclaration([[maybe_unused]] Tag const tag, VariableDeclaration const &other,
                                         ArenaAllocator *const allocator)
    : AnnotationAllowed<Statement>(static_cast<AnnotationAllowed<Statement> const &>(other)),
      kind_(other.kind_),
      declarators_(allocator->Adapter())
{
    for (auto const &d : other.declarators_) {
        auto *dClone = d->Clone(allocator, nullptr);
        ES2PANDA_ASSERT(dClone != nullptr);
        declarators_.emplace_back(dClone->AsVariableDeclarator());
        declarators_.back()->SetParent(this);
    }

}

VariableDeclaration *VariableDeclaration::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const clone = allocator->New<VariableDeclaration>(Tag {}, *this, allocator);
    ES2PANDA_ASSERT(clone != nullptr);
    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    // Clone annotations if any
    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }

    clone->SetRange(Range());
    return clone;
}

}  // namespace ark::es2panda::ir
