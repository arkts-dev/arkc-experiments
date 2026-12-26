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

#ifndef ES2PANDA_COMPILER_TIR_TRANSFORM_H
#define ES2PANDA_COMPILER_TIR_TRANSFORM_H

#include "compiler/lowering/ets/boxingForLocals.h"
#include "compiler/lowering/ets/lambdaLowering.h"
#include "compiler/tir/build.h"
#include "compiler/tir/value.h"

#include <unordered_map>
#include <variant>
#include <vector>

namespace ark::es2panda::compiler {

struct DeferredClosure {
    PreparedClosure closure;
    tir::Block code;
    tir::Value const *allocation;

    bool Install(public_lib::Context *ctx);
};

struct DeferredMethodReference {
    parser::Program *program;
    tir::Value const *value;
    ir::MethodDefinition *target;
    tir::Value const *receiver;
};

using EntryParameters = std::unordered_map<ir::ScriptFunction const *, tir::EntryLayout const *>;

tir::EntryLayout const *CreateEntryLayout(public_lib::Context *ctx, ir::ScriptFunction const *function,
                                          BodyTransforms const &transforms);

struct PlannedCalls {
    std::unordered_map<ir::ScriptFunction const *, LocalBindings> bindings;
    LocalUsage locals;
    std::vector<std::variant<DeferredClosure, DeferredMethodReference>> closures;

    tir::Value const *BuildClosure(public_lib::Context *ctx, ir::ArrowFunctionExpression const *source,
                                   LocalBindings const *outer, Span<varbinder::LocalVariable *const> inputs,
                                   ir::ScriptFunction const *enclosing, varbinder::LocalVariable *receiver);
    bool InstallClosures(public_lib::Context *ctx, EntryParameters const &entries);
};

struct LiftedInputs {
    static LiftedInputs FromClosure(PreparedClosure const &closure)
    {
        LiftedInputs inputs {closure.parameters, closure.receiver, {}};
        closure.BindCaptures(inputs.captures);
        return inputs;
    }

    Span<varbinder::LocalVariable *const> parameters;
    varbinder::LocalVariable *receiver;
    LocalBindings captures;
};

bool BuildAdaptedBody(public_lib::Context *ctx, ir::ScriptFunction const *source, tir::Block &code, PlannedCalls &calls,
                      Span<varbinder::LocalVariable *const> leading, FunctionBody::Transform const &transform,
                      LiftedInputs *lifted = nullptr);

}  // namespace ark::es2panda::compiler

#endif
