/*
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

#ifndef ES2PANDA_COMPILER_LOWERING_ETS_FIELD_ACCESSOR_CONSTRUCTION_H
#define ES2PANDA_COMPILER_LOWERING_ETS_FIELD_ACCESSOR_CONSTRUCTION_H

#include "compiler/lowering/phase.h"

#include <vector>

namespace ark::es2panda {
namespace checker {
class Type;
}  // namespace checker
namespace ir {
class ClassProperty;
class MethodDefinition;
}  // namespace ir
namespace compiler {
class FieldAccessorPhase final : public Phase {
public:
    std::string_view Name() const override
    {
        return "FieldAccessorPhase";
    }

    bool Perform() override;
};

// Empty blocks establish scopes for generated constructors and accessors built in typed IR.
ir::MethodDefinition *CreateFieldConstructor(public_lib::Context *ctx, std::vector<ir::ClassProperty *> const &fields);
ir::MethodDefinition *CreateFieldAccessor(public_lib::Context *ctx, ir::ClassProperty *field, checker::Type *type,
                                          bool setter);
}  // namespace compiler
}  // namespace ark::es2panda

#endif
