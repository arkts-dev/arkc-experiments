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

#ifndef ES2PANDA_COMPILER_IMPLICIT_CONVERSION_LOWERING_H
#define ES2PANDA_COMPILER_IMPLICIT_CONVERSION_LOWERING_H

#include "compiler/lowering/phase.h"

#include <string_view>

namespace ark::es2panda::ir {
class CallExpression;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::compiler {

// Index lowering creates calls after the normal argument conversion pass.
void LowerArgumentConversions(public_lib::Context *ctx, ir::CallExpression *call);

class ImplicitConversionLowering final : public PhaseForProgramsToBeEmitted {
public:
    ImplicitConversionLowering() noexcept = default;
    std::string_view Name() const override
    {
        return "ImplicitConversionLowering";
    }
    bool PerformForProgram(parser::Program *program) override;
};

}  // namespace ark::es2panda::compiler

#endif  // ES2PANDA_COMPILER_IMPLICIT_CONVERSION_LOWERING_H
