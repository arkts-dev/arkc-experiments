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

#include "ir/base/classDefinition.h"
#include "classDeclaration.h"

#include "ir/astDump.h"
#include "ir/srcDump.h"
#include "ir/ts/tsEnumDeclaration.h"

namespace ark::es2panda::ir {

void ClassDeclaration::SetDefinition(ClassDefinition *def)
{
    this->AsMutable<ClassDeclaration>()->def_ = def;
}

void ClassDeclaration::TransformChildren(const NodeTransformer &cb)
{
    def_ = cb(def_)->AsClassDefinition();
}

void ClassDeclaration::Iterate(const NodeTraverser &cb) const
{
    auto def = AsMutable<ClassDeclaration>()->def_;
    cb(def);
}

void ClassDeclaration::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ClassDeclaration"}, {"definition", Definition()}});
}

void ClassDeclaration::Dump(ir::SrcDumper *dumper) const
{
    if (dumper->IsDeclgen() && Definition() != nullptr && Definition()->OrigEnumDecl() != nullptr) {
        Definition()->OrigEnumDecl()->Dump(dumper);
    } else if (Definition() != nullptr) {
        Definition()->Dump(dumper);
    }
}

}  // namespace ark::es2panda::ir
