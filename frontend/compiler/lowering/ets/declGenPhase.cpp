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
#include "compiler/lowering/ets/methodBridgesLowering.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/srcDump.h"
#include "ir/statements/annotationUsage.h"
#include "ir/ts/tsQualifiedName.h"
#include "parser/program/program.h"
#include "util/nodeAllocator.h"

#include <string>
#include <string_view>
#include <vector>

namespace ark::es2panda::compiler {

constexpr std::string_view MODULE_DECLARATION_NAME {"ModuleDeclaration"};
constexpr std::string_view DECLARATION_STRING {"declaration"};

using UAlloc = util::NodeAllocator;

static void GenerateAnnotation(public_lib::Context *ctx, ir::ClassDefinition *globalClass, const std::string &decls)
{
    auto *checker = ctx->GetChecker();
    auto *allocator = ctx->Allocator();

    auto *const annoUsageIdent = checker->AllocNode<ir::Identifier>(
        util::UString(std::string(ARKRUNTIME_IMPORT_ALIAS_PREFIX) + "annotation", allocator).View(), allocator);
    annoUsageIdent->SetAnnotationUsage();

    auto *const annoName = checker->AllocNode<ir::Identifier>(MODULE_DECLARATION_NAME, allocator);

    auto defaultQualifiedAnnoName =
        UAlloc::ForceSetParent<ir::TSQualifiedName>(allocator, annoUsageIdent, annoName, allocator);
    auto defaultRefPart =
        UAlloc::ForceSetParent<ir::TypeReferencePart>(allocator, defaultQualifiedAnnoName, nullptr, nullptr, allocator);

    auto defaultRef = UAlloc::ForceSetParent<ir::TypeReference>(allocator, defaultRefPart, allocator);

    auto flags = ir::ModifierFlags::ANNOTATION_USAGE;
    ArenaVector<ir::AstNode *> properties(checker->Allocator()->Adapter());
    auto *valueParamName = checker->AllocNode<ir::Identifier>(DECLARATION_STRING, checker->Allocator());
    auto *declarationLiteral = checker->AllocNode<ir::StringLiteral>(util::UString(decls, allocator).View());
    auto *valueProp = checker->AllocNode<ir::ClassProperty>(valueParamName, declarationLiteral, nullptr, flags,
                                                            checker->Allocator(), false);
    properties.push_back(valueProp);

    auto *annotationUsage = checker->AllocNode<ir::AnnotationUsage>(defaultRef, std::move(properties));
    annotationUsage->AddModifiers(flags);
    annotationUsage->SetParent(globalClass);

    globalClass->EmplaceAnnotation(annotationUsage);
    CheckLoweredNode(checker->Binder(), checker, annotationUsage);
}

static void CallDeclgen(public_lib::Context *ctx, parser::Program *prog)
{
    ir::Declgen dg {ctx};
    ir::SrcDumper dumper {&dg};
    std::vector<ir::AstNode const *> roots;
    if (prog->Is<util::ModuleKind::PACKAGE>()) {
        for (const auto *fraction : prog->As<util::ModuleKind::PACKAGE>()->GetUnmergedPackagePrograms()) {
            roots.push_back(fraction->Ast());
            fraction->Ast()->Dump(&dumper);
        }
    } else {
        roots.push_back(prog->Ast());
        prog->Ast()->Dump(&dumper);
    }
    dumper.GetDeclgen()->Run();

    std::string res = MethodBridgeDeclarationHeader({roots.data(), roots.size()});
    dg.DumpImports(res);
    res += dumper.Str();
    GenerateAnnotation(ctx, prog->GlobalClass(), res);
}

static void HandleGenStdlib(public_lib::Context *context)
{
    // LEGACY: stdlib packages retain unmerged source fractions here. The
    // ordinary module selector does not cover all of those package declarations.
    // Keep their existing publication path until package merging is regularized.
    for (auto *package : context->parserProgram->GetExternalDecls()->Get<util::ModuleKind::PACKAGE>()) {
        CallDeclgen(context, package);
    }
}

bool DeclGenPhase::Perform()
{
    auto *context = Context();
    if (context->config->options->IsGenStdlib()) {
        HandleGenStdlib(context);
        return true;
    }
    if (!context->config->options->IsEmitDeclaration()) {
        return true;
    }

    // An imported source module can have unchecked declarations. Its owner
    // publishes the bridge layout when compiling that module; this consumer
    // must neither inspect those bodies nor attach producer annotations to it.
    return ProgramsToBeEmittedSelector::Apply(context, [context](parser::Program *program) {
        // The simultaneous root only coordinates the emitting source modules.
        if (!program->Is<util::ModuleKind::SIMULT_MAIN>()) {
            CallDeclgen(context, program);
        }
    });
}

}  // namespace ark::es2panda::compiler
