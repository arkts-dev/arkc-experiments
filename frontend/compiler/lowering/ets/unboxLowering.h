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

#ifndef ES2PANDA_COMPILER_LOWERING_UNBOX_LOWERING_H
#define ES2PANDA_COMPILER_LOWERING_UNBOX_LOWERING_H

#include "checker/checker.h"
#include "compiler/lowering/phase.h"

#include <unordered_set>
#include <unordered_map>

namespace ark::es2panda::tir {
struct FieldLayout;
struct Value;
}

namespace ark::es2panda::compiler {

// NOLINTBEGIN(cppcoreguidelines-pro-type-member-init)
struct UnboxContext final {
    void Setup(public_lib::Context *ctx)
    {
        varbinder = ctx->GetChecker()->Binder();
        checker = ctx->GetChecker();
        allocator = ctx->Allocator();
    }

    // NOLINTBEGIN(misc-non-private-member-variables-in-classes)
    varbinder::Binder *varbinder;
    checker::Checker *checker;
    ArenaAllocator *allocator;
    std::unordered_set<ir::AstNode *> handled;
    std::unordered_set<tir::Value const *> resolving;
    std::unordered_map<ir::ClassProperty const *, tir::FieldLayout const *> fields;
    // NOLINTEND(misc-non-private-member-variables-in-classes)
};
// NOLINTEND(cppcoreguidelines-pro-type-member-init)

class UnboxPhase final : public PhaseForProgramsToBeEmitted {
public:
    std::string_view Name() const override
    {
        return "Unbox";
    }

    void Setup() override;

    bool PerformForProgram(parser::Program *program) override;

private:
    UnboxContext uctx_;
};

}  // namespace ark::es2panda::compiler

#endif
