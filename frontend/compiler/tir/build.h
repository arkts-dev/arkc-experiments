/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_TIR_BUILD_H
#define ES2PANDA_COMPILER_TIR_BUILD_H

#include "compiler/lowering/phase.h"

#include <string_view>
#include <vector>

namespace ark::es2panda::checker {
class Signature;
}

namespace ark::es2panda::ir {
class ClassProperty;
}

namespace ark::es2panda::compiler {

void BuildBridgeBody(public_lib::Context *ctx, ir::ScriptFunction *function, checker::Signature const *target);
void BuildInvokeBody(public_lib::Context *ctx, ir::ScriptFunction *function, checker::Signature const *target,
                     std::vector<ir::ClassProperty *> const &captures, size_t arity);
void BuildUnsafeCallBodies(public_lib::Context *ctx, ir::ScriptFunction *function, ir::ScriptFunction *arityGetter,
                           checker::Signature const *source, checker::Signature const *invoke,
                           checker::Signature const *packer);
void BuildTypedBody(public_lib::Context *context, ir::ScriptFunction *function);

class BuildTypedBodies final : public Phase {
public:
    std::string_view Name() const override
    {
        return "BuildTypedBodies";
    }

    bool Perform() override;
};

}  // namespace ark::es2panda::compiler

#endif
