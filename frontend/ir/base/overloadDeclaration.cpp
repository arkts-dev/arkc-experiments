/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
#include "ir/astNodeHelpers.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/srcDump.h"
#include "overloadDeclaration.h"
#include "compiler/lowering/util.h"

namespace ark::es2panda::ir {
PrivateFieldKind OverloadDeclaration::ToPrivateFieldKind(bool const isStatic) const
{
    return isStatic ? PrivateFieldKind::STATIC_OVERLOAD : PrivateFieldKind::OVERLOAD;
}

void OverloadDeclaration::ResolveReferences(const NodeTraverser &cb) const
{
    cb(key_);

    for (auto *it : VectorIterationGuard(overloadedList_)) {
        cb(it);
    }
}

void OverloadDeclaration::TransformChildren(const NodeTransformer &cb)
{
    cb(key_);
    for (auto *&it : VectorIterationGuard(overloadedList_)) {
        if (auto *transformedNode = cb(it); it != transformedNode) {
            it->SetTransformedNode(transformedNode);
            it = transformedNode->AsIdentifier();
        }
    }
}

void OverloadDeclaration::Iterate(const NodeTraverser &cb) const
{
    cb(key_);
    for (auto *it : VectorIterationGuard(overloadedList_)) {
        cb(it);
    }
}

void OverloadDeclaration::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "OverloadDeclaration"},
                 {"key", key_},
                 {"optional", AstDumper::Optional(AstDumper::ModifierToString(Modifiers()))},
                 {"static", HasAnyModifier(ir::ModifierFlags::STATIC)},
                 {"overloadedList", overloadedList_}});
}

void OverloadDeclaration::DumpModifier(ir::SrcDumper *dumper) const
{
    if (compiler::HasGlobalClassParent(this) || Parent()->IsModule()) {
        if (ir::IsExported(this)) {
            dumper->Add("export ");
        } else if (ir::IsDefaultExported(this)) {
            dumper->Add("export default ");
        }
    }

    if (dumper->IsDeclgen() || HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        dumper->TryDeclareAmbientContext();
    }

    if (Parent() != nullptr && Parent()->IsClassDefinition() && !Parent()->AsClassDefinition()->IsLocal() &&
        !compiler::HasGlobalClassParent(this)) {
        if (HasAnyModifier(ir::ModifierFlags::PRIVATE)) {
            dumper->Add("private ");
        } else if (HasAnyModifier(ir::ModifierFlags::PROTECTED)) {
            dumper->Add("protected ");
        } else {
            dumper->Add("public ");
        }

        if (HasAnyModifier(ir::ModifierFlags::STATIC)) {
            dumper->Add("static ");
        }
    }

    if (HasAnyModifier(ir::ModifierFlags::ASYNC)) {
        dumper->Add("async ");
    }
}

void OverloadDeclaration::Dump(ir::SrcDumper *dumper) const
{
    DumpModifier(dumper);
    dumper->Add("overload ");
    dumper->Add(HasAnyModifier(ir::ModifierFlags::CONSTRUCTOR) ? "constructor " : key_->AsIdentifier()->Name().Mutf8());
    dumper->Add("{ ");
    for (size_t i = 0; i < overloadedList_.size(); i++) {
        if (i != 0) {
            dumper->Add(", ");
        }
        overloadedList_[i]->Dump(dumper);
    }
    dumper->Add(" };\n");
}

}  // namespace ark::es2panda::ir
