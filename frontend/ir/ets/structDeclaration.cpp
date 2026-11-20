/*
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

#include "checker/checker.h"
#include "compiler/core/codeGen.h"
#include "ir/astDump.h"
#include "ir/base/classDefinition.h"
#include "ir/srcDump.h"
#include "structDeclaration.h"

namespace ark::es2panda::ir {
void StructDeclaration::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "StructDeclaration"}, {"definition", Definition()}});
}

void StructDeclaration::Dump(ir::SrcDumper *dumper) const
{
    if (Definition() != nullptr) {
        Definition()->Dump(dumper);
    }
}


}  // namespace ark::es2panda::ir
