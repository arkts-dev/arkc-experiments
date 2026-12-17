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

#include "ir/ets/module.h"
#include "ir/astNodeHelpers.h"
#include "ir/srcDump.h"
#include "parser/program/program.h"

namespace ark::es2panda::ir {

void Module::Dump(ir::SrcDumper *dumper) const
{
    if (IsNamespace()) {
        if (ir::IsExported(this)) {
            dumper->Add("export ");
        }

        if (ir::IsDefaultExported(this)) {
            dumper->Add("export default ");
            dumper->SetDefaultExport();
        }

        dumper->Add("namespace ");
        Ident()->Dump(dumper);
        dumper->Add(" {");
        dumper->IncrIndent();
    } else if (!dumper->IsDeclgen() && Program() != nullptr && Program()->HasModuleDeclaration()) {
        dumper->Add("module ");
        Ident()->Dump(dumper);
        dumper->Add(";");
    }

    if (!Statements().empty()) {
        dumper->Endl();
        for (auto elem : Statements()) {
            elem->Dump(dumper);
            if (elem != Statements().back()) {
                dumper->Endl();
            }
        }
    }
    if (IsNamespace()) {
        dumper->DecrIndent();
    }
    dumper->Endl();
    if (IsNamespace()) {
        dumper->Add("}");
    }
}

}  // namespace ark::es2panda::ir
