/**
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

#include "util/es2pandaMacros.h"
#include "util/diagnosticEngine.h"
#include "util/options.h"
#include "parser/program/program.h"

namespace ark::es2panda {
lexer::SourcePosition GetPositionForDiagnostic()
{
    return lexer::SourcePosition {};
}

void CompilerBugAction(const lexer::SourcePosition &position)
{
    if (g_diagnosticEngine != nullptr) {
        g_diagnosticEngine->FlushDiagnostic();
    }

    if (auto *program = position.Program(); program != nullptr) {
        const auto loc = position.ToLocation();
        std::cerr << "[" << util::BaseName(program->SourceFilePath().Utf8()) << ":" << loc.line << ":" << loc.col
                  << "] ";
    }
    std::cerr << "Internal compiler error. The compiler terminated unexpectedly." << std::endl;
    std::cerr << "If you report this crash, include a minimal example, the compiler options and the backtrace."
              << std::endl;
}
}  // namespace ark::es2panda
