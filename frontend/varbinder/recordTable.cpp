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

#include "generated/signatures.h"
#include "ir/base/classDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "varbinder/binder.h"
#include "varbinder/recordTable.h"
#include "varbinder/scope.h"

namespace ark::es2panda::varbinder {
// A generated or deferred member may be bound while visiting a different class.
// The enclosing declaration already has its binary name when we bind its members.
static util::StringView EnclosingRecordName(const ir::AstNode *node)
{
    for (auto *owner = node->Parent(); owner != nullptr; owner = owner->Parent()) {
        if (owner->IsClassDefinition()) {
            return owner->AsClassDefinition()->InternalName();
        }
        if (owner->IsTSInterfaceDeclaration()) {
            return owner->AsTSInterfaceDeclaration()->InternalName();
        }
        if (owner->IsProgram()) {
            return util::StringView(owner->AsModule()->Program()->ModuleName());
        }
    }
    ES2PANDA_UNREACHABLE();
}

static util::StringView RecordName(const ir::AstNode *node, const ir::Identifier *id, ArenaAllocator *allocator)
{
    auto owner = EnclosingRecordName(node);
    ES2PANDA_ASSERT(!owner.Empty());
    util::UString name(owner, allocator);
    name.Append(compiler::Signatures::METHOD_SEPARATOR);
    if (node->IsClassDefinition() && node->AsClassDefinition()->IsLocal()) {
        name.Append("$" + std::to_string(node->AsClassDefinition()->LocalIndex()));
    }
    name.Append(id->Name());
    return name.View();
}

void Binder::RegisterRecord(ir::ClassDefinition *definition)
{
    auto *program = definition->Scope() == nullptr ? Program() : definition->Scope()->DeclaringProgram();
    if (definition->InternalName().Empty()) {
        definition->SetInternalName(definition->IsGlobal() ? util::StringView(program->ModuleName())
                                                           : RecordName(definition, definition->Ident(), Allocator()));
    }
    program->Records().classes_.insert(definition);
}

void Binder::RegisterRecord(ir::TSInterfaceDeclaration *declaration)
{
    if (declaration->InternalName().Empty()) {
        declaration->SetInternalName(RecordName(declaration, declaration->Id(), Allocator()));
    }
    auto *program = declaration->Scope() == nullptr ? Program() : declaration->Scope()->DeclaringProgram();
    program->Records().interfaces_.insert(declaration);
}

void Binder::RegisterRecord(ir::AnnotationDeclaration *declaration)
{
    if (declaration->InternalName().Empty()) {
        declaration->SetInternalName(RecordName(declaration, declaration->GetBaseName(), Allocator()));
    }
    declaration->Scope()->DeclaringProgram()->Records().annotations_.insert(declaration);
}

bool Binder::RegisterFunction(ir::ScriptFunction *function)
{
    auto *program = function->Scope()->DeclaringProgram();
    const bool external = !GetContext()->IsCompilationInput(program);
    if (external) {
        function->AddFlag(ir::ScriptFunctionFlags::EXTERNAL);
    }
    if (function->IsArrow()) {
        return true;
    }
    function->Scope()->BindName(EnclosingRecordName(function));
    bool const hasSource = function->Body() != nullptr;
    if (external || (!hasSource && GetContext()->bodies.count(function) == 0)) {
        return false;
    }
    // A stackful async function has a separate implementation method.
    if (!function->HasAnyModifier(ir::ModifierFlags::DECLARE) &&
        (!function->IsAsyncFunc() || GetContext()->options->IsStacklessCoros())) {
        functionScopes_.push_back(function->Scope());
    }
    return hasSource;
}
}  // namespace ark::es2panda::varbinder
