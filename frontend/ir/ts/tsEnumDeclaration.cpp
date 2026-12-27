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

#include "ir/typeNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/astNode.h"
#include "ir/base/classDefinition.h"
#include "ir/expressions/identifier.h"
#include "ir/ts/tsEnumMember.h"
#include "tsEnumDeclaration.h"
#include <cstddef>

#include "util/helpers.h"
#include "ir/astDump.h"
#include "ir/srcDump.h"

namespace ark::es2panda::ir {

void TSEnumDeclaration::SetInternalName(util::StringView internalName)
{
    this->AsMutable<TSEnumDeclaration>()->internalName_ = internalName;
}

void TSEnumDeclaration::SetBoxedClass(ClassDefinition *boxedClass)
{
    this->AsMutable<TSEnumDeclaration>()->boxedClass_ = boxedClass;
}

void TSEnumDeclaration::TransformChildren(const NodeTransformer &cb)
{
    TransformAnnotations(cb);
    key_ = cb(key_)->AsIdentifier();
    if (typeAnnotation_ != nullptr) {
        typeAnnotation_ = cb(typeAnnotation_)->AsExpression()->AsTypeNode();
    }
    for (auto *&member : members_) {
        member = cb(member)->AsTSEnumMember();
    }
}

void TSEnumDeclaration::Iterate(const NodeTraverser &cb) const
{
    IterateAnnotations(cb);
    cb(key_);
    if (typeAnnotation_ != nullptr) {
        cb(typeAnnotation_);
    }

    for (auto *it : VectorIterationGuard(Members())) {
        cb(it);
    }
}

void TSEnumDeclaration::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "TSEnumDeclaration"},
                 {"id", Key()},
                 {"annotations", AstDumper::Optional(Annotations())},
                 {"typeAnnotation", AstDumper::Optional(TypeAnnotation())},
                 {"members", Members()},
                 {"const", IsConst()},
                 {"declare", HasAnyModifier(ir::ModifierFlags::DECLARE)}});
}

bool TSEnumDeclaration::RegisterUnexportedForDeclGen(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(dumper->IsDeclgen());

    if (dumper->GetDeclgen()->IsPostDumpIndirectDepsPhase()) {
        return false;
    }

    if (ir::IsDefaultExported(key_->Parent()) || ir::IsExported(key_->Parent())) {
        return false;
    }

    auto name = key_->AsIdentifier()->Name().Mutf8();
    dumper->GetDeclgen()->AddNode(name, this);
    return true;
}

void TSEnumDeclaration::Dump(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(isConst_ == false);
    ES2PANDA_ASSERT(key_ != nullptr);
    if (dumper->IsDeclgen() && RegisterUnexportedForDeclGen(dumper)) {
        return;
    }
    DumpAnnotations(dumper);
    if (ir::IsExported(key_->Parent()) && dumper->IsDeclgen()) {
        dumper->Add("export ");
    } else if (ir::IsDefaultExported(key_->Parent()) && dumper->IsDeclgen()) {
        dumper->Add("export default ");
        dumper->SetDefaultExport();
    }
    dumper->Add("enum ");
    Key()->Dump(dumper);
    if (typeAnnotation_ != nullptr) {
        dumper->Add(": ");
        dumper->Add(ir::SrcDumper::DumpEtsSrc(typeAnnotation_));
    }
    dumper->Add(" {");
    auto const &members = Members();
    if (!members.empty()) {
        dumper->IncrIndent();
        dumper->Endl();
        for (auto member : members) {
            member->Dump(dumper);
            if (member != members.back()) {
                dumper->Add(",");
                dumper->Endl();
            }
        }
        dumper->DecrIndent();
        dumper->Endl();
    }
    dumper->Add("}");
    dumper->Endl();
}

}  // namespace ark::es2panda::ir
