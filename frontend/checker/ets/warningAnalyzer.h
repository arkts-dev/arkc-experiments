/**
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_CHECKER__WARNING_ANALYZER_H
#define ES2PANDA_COMPILER_CHECKER__WARNING_ANALYZER_H

#include "ir/astNodeForwards.h"
#include "util/diagnostic.h"

#include <cstddef>

namespace ark::es2panda::util::gen::warnings {
enum Enum : std::size_t;
}  // namespace ark::es2panda::util::gen::warnings

namespace ark::es2panda::util {
class DiagnosticEngine;
}  // namespace ark::es2panda::util

namespace ark::es2panda::parser {
class Program;
}  // namespace ark::es2panda::parser

namespace ark::es2panda::checker {
class WarningAnalyzer final {
public:
    WarningAnalyzer(const ir::AstNode *node, parser::Program *program, util::gen::warnings::Enum warning,
                    util::DiagnosticEngine &diagnosticEngine);

private:
    void LogWarning(const diagnostic::DiagnosticKind &diagnostic, const util::DiagnosticMessageParams &diagnosticParams,
                    const lexer::SourcePosition &position) const;
    void LogWarning(const diagnostic::DiagnosticKind &diagnostic, const lexer::SourcePosition &position) const;

    void AnalyzeClassDefForFinalModifier(const ir::ClassDefinition *classDef);
    void AnalyzeClassMethodForFinalModifier(const ir::MethodDefinition *methodDef, const ir::ClassDefinition *classDef);
    void CheckTopLevelExpressions(const ir::Expression *expression);
    void CheckProhibitedTopLevelStatements(const ir::Statement *statement);

    void WarningAnnotationUnusedGenericAliasWarn(const ir::AstNode *node);
    void WarningSuggestFinal(const ir::AstNode *node);
    void WarningsProhibitTopLevelStatements(const ir::AstNode *node);
    void WarningBoostEqualityStatement(const ir::AstNode *node);
    void WarningRemoveAsync(const ir::AstNode *node);
    void WarningRemoveLambda(const ir::AstNode *node);

    parser::Program *program_;
    util::DiagnosticEngine &diagnosticEngine_;
};
}  // namespace ark::es2panda::checker

#endif
