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

#include "checker/checker.h"
#include "compiler/lowering/ets/declGenPhase.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/srcDump.h"
#include "ir/statements/annotationUsage.h"
#include "parser/program/program.h"

#include <string>
#include <string_view>
#include <vector>

namespace ark::es2panda::compiler {

constexpr std::string_view MODULE_DECLARATION_NAME {"ModuleDeclaration"};
constexpr std::string_view DECLARATION_STRING {"declaration"};

static void GenerateAnnotation(public_lib::Context *ctx, ir::ClassDefinition *globalClass, const std::string &decls)
{
    auto *checker = ctx->GetChecker();
    auto *allocator = ctx->Allocator();

    auto *annotationUsage = CreateArkruntimeAnnotation(ctx, MODULE_DECLARATION_NAME);
    auto *valueParamName = checker->AllocNode<ir::Identifier>(DECLARATION_STRING, allocator);
    auto *declarationLiteral = checker->AllocNode<ir::StringLiteral>(util::UString(decls, allocator).View());
    auto *valueProp = checker->AllocNode<ir::ClassProperty>(valueParamName, declarationLiteral, nullptr,
                                                           ir::ModifierFlags::ANNOTATION_USAGE, allocator, false);
    valueProp->SetParent(annotationUsage);
    annotationUsage->AddProperty(valueProp);

    globalClass->EmplaceAnnotation(annotationUsage);
    CheckLoweredNode(checker->Binder(), checker, annotationUsage);
}

static void CallDeclgen(public_lib::Context *ctx, parser::Program *prog)
{
    ir::Declgen dg {ctx};
    ir::SrcDumper dumper {&dg};
    prog->Ast()->Dump(&dumper);
    dumper.GetDeclgen()->Run();

    auto res = dg.Header(*prog) + dumper.Str();
    GenerateAnnotation(ctx, prog->GlobalClass(), res);
}

bool DeclGenPhase::Perform()
{
    auto *context = Context();
    const auto *options = context->config->options;
    if (!options->IsGenStdlib() && !options->IsEmitDeclaration()) {
        return true;
    }

    // An imported source module can have unchecked declarations. Its owner
    // publishes the bridge layout when compiling that module; this consumer
    // must neither inspect those bodies nor attach producer annotations to it.
    return ProgramsToBeEmittedSelector::Apply(context, [context](parser::Program *program) {
        // The simultaneous root only coordinates the emitting source modules.
        if (!program->Is<util::ModuleKind::SIMULT_MAIN>() &&
            (program != context->parserProgram || !context->config->options->IsGenStdlib())) {
            CallDeclgen(context, program);
        }
    });
}

}  // namespace ark::es2panda::compiler
