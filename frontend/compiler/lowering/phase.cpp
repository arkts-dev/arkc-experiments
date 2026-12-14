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

#include "checker/checker.h"
#include "compiler/lowering/checkerPhase.h"
#include "compiler/lowering/ets/ambientLowering.h"
#include "compiler/lowering/ets/annotationCopyLowering.h"
#include "compiler/lowering/ets/annotationCopyPostLowering.h"
#include "compiler/lowering/ets/arrayConversionLowering.h"
#include "compiler/lowering/ets/arrayForOfLowering.h"
#include "compiler/lowering/ets/arrayLiteralLowering.h"
#include "compiler/lowering/ets/asyncMethodLowering.h"
#include "compiler/lowering/ets/asyncMethodLoweringStackless.h"
#include "compiler/lowering/ets/awaitLowering.h"
#include "compiler/lowering/ets/bigintLowering.h"
#include "compiler/lowering/ets/binaryExpressionLowering.h"
#include "compiler/lowering/ets/boxingForLocals.h"
#include "compiler/lowering/ets/classFromExpressionLowering.h"
#include "compiler/lowering/ets/conditionalSimplifyLowering.h"
#include "compiler/lowering/ets/constantExpressionLowering.h"
#include "compiler/lowering/ets/constructorInitLowering.h"
#include "compiler/lowering/ets/declGenPhase.h"
#include "compiler/lowering/ets/defaultParametersLowering.h"
#include "compiler/lowering/ets/destructuringPhase.h"
#include "compiler/lowering/ets/enumLowering.h"
#include "compiler/lowering/ets/enumPostCheckLowering.h"
#include "compiler/lowering/ets/expandBrackets.h"
#include "compiler/lowering/ets/exportAnonymousConst.h"
#include "compiler/lowering/ets/expressionLambdaLowering.h"
#include "compiler/lowering/ets/extensionAccessorLowering.h"
#include "compiler/lowering/ets/fixedarrayLowering.h"
#include "compiler/lowering/ets/initModuleLowering.h"
#include "compiler/lowering/ets/instantiateMethodsPhase.h"
#include "compiler/lowering/ets/interfaceObjectLiteralLowering.h"
#include "compiler/lowering/ets/interfacePropertyDeclarations.h"
#include "compiler/lowering/ets/internalAPICheck.h"
#include "compiler/lowering/ets/lambdaLowering.h"
#include "compiler/lowering/ets/lateInitialization.h"
#include "compiler/lowering/ets/methodBridgesLowering.h"
#include "compiler/lowering/ets/semanticLint.h"
#include "compiler/lowering/ets/objectIndexAccess.h"
#include "compiler/lowering/ets/objectIterator.h"
#include "compiler/lowering/ets/objectLiteralLowering.h"
#include "compiler/lowering/ets/opAssignment.h"
#include "compiler/lowering/ets/optionalArgumentsLowering.h"
#include "compiler/lowering/ets/optionalLowering.h"
#include "compiler/lowering/ets/overloadMappingLowering.h"
#include "compiler/lowering/ets/packageImplicitImport.h"
#include "compiler/lowering/ets/partialExportClassGen.h"
#include "compiler/lowering/ets/primitiveConversionPhase.h"
#include "compiler/lowering/ets/promiseVoid.h"
#include "compiler/lowering/ets/recordLowering.h"
#include "compiler/lowering/ets/resizableArrayLowering.h"
#include "compiler/lowering/ets/restArgsLowering.h"
#include "compiler/lowering/ets/setJumpTarget.h"
#include "compiler/lowering/ets/setterLowering.h"
#include "compiler/lowering/ets/spreadLowering.h"
#include "compiler/lowering/ets/stringComparison.h"
#include "compiler/lowering/ets/stringConstantsLowering.h"
#include "compiler/lowering/ets/stringConstructorLowering.h"
#include "compiler/lowering/ets/switchLowering.h"
#include "compiler/lowering/ets/topLevelStmts/topLevelStmts.h"
#include "compiler/lowering/ets/unboxLowering.h"
#include "compiler/lowering/ets/unionLowering.h"
#include "compiler/lowering/plugin_phase.h"
#include "compiler/lowering/resolveIdentifiers.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/metadata/deserialization.h"
#include "compiler/metadata/serialization.h"
#include "generated/diagnostic.h"
#include "lexer/token/sourceLocation.h"
#include "parser/parser.h"
#include "phase.h"
#include "public/es2panda_lib.h"
#include "util/plugin.h"

namespace ark::es2panda::compiler {

namespace {

class FinalizeDiagnostics final : public PhaseForProgramsToBeEmitted {
    std::string_view Name() const override
    {
        return "FinalizeDiagnostics";
    }

    bool PerformForProgram(parser::Program *program) override
    {
        DE()->FinalizeProgramDiagnostics(*program);
        if (program->Is<util::ModuleKind::PACKAGE>()) {
            // A merged package retains each source file's diagnostic positions.
            const auto *imports = Context()->parser->GetImportPathManager();
            for (const auto &entry : imports->GetParseQueue()) {
                if (entry.isParsed && entry.program != program &&
                    imports->SearchResolved(entry.program->GetImportInfo()) == program) {
                    DE()->FinalizeProgramDiagnostics(*entry.program);
                }
            }
        }
        return true;
    }
};

}  // namespace

// CC-OFFNXT(huge_method, G.FUN.01-CPP) long initialization list
std::vector<Phase *> GetPhaseList()
{
    // clang-format off
    // NOLINTBEGIN
    return {
        new PluginPhase {"plugins-after-parse", ES2PANDA_STATE_PARSED, &util::Plugin::AfterParse},
        new PackageImplicitImport,
        new ExportAnonymousConstPhase,
        new InitModuleLowering,
        new TopLevelStatements,
        new ResizableArrayConvert,  // NOTE(dkofanov): #32419 should be a PhaseForSourcePrograms.
        new ExpressionLambdaConstructionPhase,
        new DefaultParametersLowering,
        new AmbientLowering,
        new ScopesInitPhase,
        new OptionalLowering,
        new PromiseVoidInferencePhase,
        new DeclarationLint,
        new InterfacePropertyDeclarationsPhase,  // NOTE(dkofanov): #32419 should be a PhaseForSourcePrograms.
        new ConstantExpressionLowering,
        new ArrayConversionLowering,
        new StringConstantsLowering,
        new EnumLoweringPhase,  // NOTE(dkofanov): #32419 should be a PhaseForSourcePrograms.
        new MetadataDeserializationPhase,
        new ResolveIdentifiers,
        new PluginPhase {"plugins-after-bind", ES2PANDA_STATE_BOUND, &util::Plugin::AfterBind},
        new SetJumpTargetPhase,
        new AnnotationCopyLowering,
        new CheckerPhase,
        new SemanticLint,
        // Checked-tree consumers require bound selectors, including on optional chains.
        new LowerCheckedOptionalChains,
        new MetadataSerializationPhase,
        new DeclGenPhase,
        new InternalAPICheck,
        new PluginPhase {"plugins-after-check", ES2PANDA_STATE_CHECKED, &util::Plugin::AfterCheck},
        // Rechecking plugins still see source calls and their bound operands.
        new CallTargetPhase,
        new SwitchLoweringPhase,
        new ConstructorInitLowering,
        new AwaitLoweringPhase,
        new FixedArrayLowering,
        new OpAssignmentLowering,
        new AnnotationCopyPostLowering,
        new AsyncMethodLowering,
        new AsyncMethodLoweringStackless,
        new EnumPostCheckLoweringPhase,
        new SpreadConstructionPhase,
        new RestArgsLowering,
        new DestructuringPhase,
        new BigIntLowering,
        new BinaryExpressionLowering, // should be after BigIntLowering and OpAssignmentLowering
        new LateInitializationConvert,
        new RecordLowering,
        new ObjectIteratorLowering,
        new ArrayForOfLowering,
        // Iteration and destructuring must expose their stores before capture boxing.
        new BoxingForLocals,
        new ConditionalSimplifyLowering,
        new OverloadMappingLowering,
        new InterfaceObjectLiteralLowering(true),
        // Iterator lowering creates union operations. Dispatch them before
        // accessor, arrow and primitive representation lowerings.
        new UnionLowering,
        new SetterLowering,  // must be put before ExtensionAccessorPhase and ObjectIndexLowering
        new ExtensionAccessorPhase,
        new LambdaConversionPhase,
        // Lambda bodies create checked tuple/array literals; materialize them here too.
        new ArrayLiteralLowering,
        new ExpandBracketsPhase,
        new PartialExportClassGen,
        new StringConstructorLowering,
        new StringComparisonLowering,
        new InterfaceObjectLiteralLowering,
        new ObjectLiteralLowering,
        new ConstructorInitLowering,
        new OptionalArgumentsLowering, // #22952 could be moved to earlier phase
        new ObjectIndexLowering,
        new MethodBridgesPhase,
        new ClassFromExpressionLowering,
        new PrimitiveConversionPhase,
        new InstantiateMethodsPhase,
        new UnboxPhase,
        // The last AST hook must run before diagnostics are finalized.
        new PluginPhase{"plugins-after-lowering", ES2PANDA_STATE_LOWERED,
                        &util::Plugin::AfterLowerings},
        new FinalizeDiagnostics,
    };
    // NOLINTEND
    // clang-format on
}

void DestroyPhaseList(std::vector<Phase *> &list)
{
    for (auto *phase : list) {
        delete phase;
    }
}

bool Phase::Apply(public_lib::Context *ctx)
{
    ctx_ = ctx;
    if (ctx_->state == ES2PANDA_STATE_ERROR) {
        return false;
    }
    Setup();

#ifndef NDEBUG
    if (!Precondition()) {
        ctx->GetChecker()->LogError(diagnostic::PRECOND_FAILED, {Name()}, lexer::SourcePosition {});
        return false;
    }
#endif

    if (!Perform() || ctx_->state == ES2PANDA_STATE_ERROR) {
        return false;  // NOLINT(readability-simplify-boolean-expr)
    }

#ifndef NDEBUG
    if (!Postcondition()) {
        ctx->GetChecker()->LogError(diagnostic::POSTCOND_FAILED, {Name()}, lexer::SourcePosition {});
        return false;
    }
#endif

    return true;
}

PhaseManager::~PhaseManager()
{
    DestroyPhaseList(phases_);
}

PhaseManager::PhaseManager(public_lib::Context *context) : context_(context), phases_(GetPhaseList()) {}

std::vector<Phase *> PhaseManager::AllPhases()
{
    return phases_;
}

std::vector<Phase *> PhaseManager::RebindPhases()
{
    return GetSubPhases({ScopesInitPhase::NAME, ResolveIdentifiers::NAME});
}

std::vector<Phase *> PhaseManager::GetSubPhases(const std::vector<std::string_view> &phaseNames)
{
    std::vector<Phase *> phases;
    for (auto &phaseName : phaseNames) {
        for (auto phase : phases_) {
            if (phase->Name() == phaseName) {
                phases.emplace_back(phase);
            }
        }
    }
    return phases;
}

std::vector<Phase *> PhaseManager::RecheckPhases()
{
    return GetSubPhases({ScopesInitPhase::NAME, ResolveIdentifiers::NAME, SetJumpTargetPhase::NAME, CheckerPhase::NAME});
}

}  // namespace ark::es2panda::compiler
