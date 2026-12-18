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

#ifndef ES2PANDA_COMPILER_EXTENSION_ACCESSOR_LOWERING_H
#define ES2PANDA_COMPILER_EXTENSION_ACCESSOR_LOWERING_H

#include "compiler/lowering/phase.h"

namespace ark::es2panda::compiler {

// A plugin may rebuild a callback type from its parameter list. Expose the
// complete signature once overload selection has finished.
void MaterializeArrowParameters(public_lib::Context *context, ir::ScriptFunction *function);

class CallTargetPhase final : public PhaseForProgramsToBeEmitted {
public:
    std::string_view Name() const override
    {
        return "CallTargetPhase";
    }

    bool PerformForProgram(parser::Program *program) override;
};

class ExtensionAccessorPhase final : public PhaseForProgramsToBeEmitted {
public:
    std::string_view Name() const override
    {
        return "ExtentionAccessorPhase";
    }

    bool PerformForProgram(parser::Program *program) override;
};

}  // namespace ark::es2panda::compiler

#endif
