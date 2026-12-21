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

#include "compiler/lowering/ets/lambdaLowering.h"
#include "compiler/tir/build.h"
#include "compiler/tir/value.h"

#include <optional>
#include <unordered_map>
#include <unordered_set>
#include <variant>
#include <vector>

namespace ark::es2panda::compiler {

struct PlannedCall {
    CallAdaptation const *edit;
    ir::ScriptFunction const *caller;
    tir::Call *call {};
    Span<varbinder::LocalVariable *const> leading {};
};

struct DeferredClosure {
    PreparedClosure closure;
    tir::Block code;
    struct Argument {
        std::variant<tir::Call *, ir::CallExpression *> call;
        size_t index;
        CallbackArgument const &edit;
    };
    using Destination = std::variant<Argument, tir::Value *>;
    Destination destination;

    bool Install(public_lib::Context *ctx);
};

struct DeferredMethodReference {
    parser::Program *program;
    tir::Value *value;
    ir::MethodDefinition *target;
    tir::Value const *receiver;
};

using EntryParameters = std::unordered_map<ir::ScriptFunction const *, tir::EntryLayout *>;

struct PlannedCalls {
    std::unordered_map<ir::CallExpression const *, PlannedCall> sites;
    std::vector<PlannedCall *> ready;
    std::unordered_map<ir::ScriptFunction const *, LocalBindings> bindings;
    std::unordered_set<varbinder::Variable const *> shared;
    std::vector<std::variant<DeferredClosure, DeferredMethodReference>> closures;
    std::unordered_set<ir::ScriptFunction const *> capturesInputs;

    tir::Value const *BuildClosure(public_lib::Context *ctx, ir::ArrowFunctionExpression const *source,
                                   LocalBindings const *outer, Span<varbinder::LocalVariable *const> inputs,
                                   ir::ScriptFunction const *enclosing, varbinder::LocalVariable *receiver);
    bool InstallClosures(public_lib::Context *ctx, EntryParameters const &entries);
};

bool BuildAdaptedBody(public_lib::Context *ctx, ir::ScriptFunction const *source, tir::Block &code, PlannedCalls &calls,
                      Span<varbinder::LocalVariable *const> leading, FunctionBody::Transform const &transform,
                      PreparedClosure const *closure = nullptr, tir::EntryLayout const *layout = nullptr);
bool BuildThunkBody(public_lib::Context *ctx, PreparedClosure const &closure, tir::Block &code, PlannedCalls &calls);
std::optional<tir::Block> TryBuildBody(public_lib::Context *context, ir::ScriptFunction *function,
                                       PlannedCalls *calls = nullptr);

}  // namespace ark::es2panda::compiler

#endif
