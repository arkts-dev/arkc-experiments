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

#include "tsConstructorType.h"
#include "checker/ETSchecker.h"

#include "checker/types/signature.h"
#include "compiler/core/ETSGen.h"
#include "compiler/core/pandagen.h"
#include "ir/astDump.h"
#include "ir/srcDump.h"

namespace ark::es2panda::ir {
void TSConstructorType::TransformChildren(const NodeTransformer &cb, std::string_view const transformationName)
{
    signature_.TransformChildren(cb, transformationName);
    TransformAnnotations(cb, transformationName);
}

void TSConstructorType::Iterate(const NodeTraverser &cb) const
{
    signature_.Iterate(cb);
    IterateAnnotations(cb);
}

void TSConstructorType::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "TSConstructorType"},
                 {"params", signature_.Params()},
                 {"typeParameters", AstDumper::Optional(signature_.TypeParams())},
                 {"returnType", signature_.ReturnType()},
                 {"abstract", AstDumper::Optional(abstract_)},
                 {"annotations", AstDumper::Optional(Annotations())}});
}

void TSConstructorType::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    dumper->Add("TSConstructorType");
}

void TSConstructorType::Compile([[maybe_unused]] compiler::PandaGen *pg) const
{
    pg->GetAstCompiler()->Compile(this);
}
void TSConstructorType::Compile(compiler::ETSGen *etsg) const
{
    etsg->GetAstCompiler()->Compile(this);
}

checker::VerifiedType TSConstructorType::Check([[maybe_unused]] checker::ETSChecker *checker)
{
    return {this, checker->GetAnalyzer()->Check(this)};
}
}  // namespace ark::es2panda::ir
