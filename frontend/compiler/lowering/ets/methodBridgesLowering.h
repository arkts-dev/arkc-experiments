/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_METHOD_BRIDGES_LOWERING_H
#define ES2PANDA_METHOD_BRIDGES_LOWERING_H

#include "compiler/lowering/phase.h"
#include "libarkbase/utils/span.h"

#include <string>
#include <string_view>

namespace ark::es2panda::ir {
class AstNode;
}

namespace ark::es2panda::compiler {
// Generated declarations publish the layout only for explicitly listed owners.
// Ambient declarations do not promise an implementation in this artifact.
// Source contracts and overload groups exclude the generated entries.
inline constexpr std::string_view METHOD_BRIDGE_LAYOUT = "'use static'\n// arkts method bridge layout: 2\n";

std::string MethodBridgeDeclarationHeader(Span<ir::AstNode const *const> roots);

class MethodBridgesPhase final : public PhaseForProgramsToBeEmitted {
public:
    std::string_view Name() const override
    {
        return "CreateMethodBridges";
    }
    bool PerformForProgram(parser::Program *program) override;
};
}  // namespace ark::es2panda::compiler
#endif
