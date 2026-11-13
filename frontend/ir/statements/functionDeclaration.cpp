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

#include "ir/base/scriptFunction.h"
#include "ir/astNodeHelpers.h"
#include "functionDeclaration.h"

#include "varbinder/variable.h"
#include "ir/astDump.h"
#include "ir/srcDump.h"

namespace ark::es2panda::ir {

void FunctionDeclaration::SetFunction(ScriptFunction *func)
{
    auto newNode = this->AsMutable<FunctionDeclaration>();
    newNode->func_ = func;

    if (func != nullptr) {
        func->SetParent(newNode);
    }
}

void FunctionDeclaration::TransformChildren(const NodeTransformer &cb)
{
    TransformAnnotations(cb);

    auto const func = Function();
    if (auto *transformedNode = cb(func); func != transformedNode) {
        func->SetTransformedNode(transformedNode);
        SetFunction(transformedNode->AsScriptFunction());
    }
}

void FunctionDeclaration::Iterate(const NodeTraverser &cb) const
{
    IterateAnnotations(cb);

    auto func = AsMutable()->AsFunctionDeclaration()->func_;
    cb(func);
}

void FunctionDeclaration::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", Function()->IsOverload() ? "TSDeclareFunction" : "FunctionDeclaration"},
                 {"annotations", AstDumper::Optional(Annotations())},
                 {"function", Function()}});
}

void FunctionDeclaration::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    auto func = Function();
    if (ir::IsExported(this)) {
        dumper->Add("export ");
    } else if (ir::IsDefaultExported(this)) {
        dumper->Add("export default ");
        dumper->SetDefaultExport();
    }
    if (func->HasAnyModifier(ir::ModifierFlags::DECLARE) && !(parent_ != nullptr && parent_->HasAnyModifier(ir::ModifierFlags::DECLARE))) {
        dumper->Add("declare ");
    }
    if (func->IsAsyncFunc()) {
        dumper->Add("async ");
    }
    if (func->HasAnyModifier(ir::ModifierFlags::NATIVE)) {
        dumper->Add("native ");
    }
    dumper->Add("function ");

    func->Id()->Dump(dumper);
    func->Dump(dumper);
}

}  // namespace ark::es2panda::ir
