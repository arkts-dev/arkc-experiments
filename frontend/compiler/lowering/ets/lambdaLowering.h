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

#ifndef ES2PANDA_COMPILER_LOWERING_LAMDBA_LOWERING_H
#define ES2PANDA_COMPILER_LOWERING_LAMDBA_LOWERING_H

#include "compiler/tir/build.h"
#include "libarkbase/utils/span.h"

#include <optional>

namespace ark::es2panda::checker {
class ArrowType;
class Type;
}  // namespace ark::es2panda::checker

namespace ark::es2panda::ir {
class ArrowFunctionExpression;
class ClassDefinition;
class Expression;
class MethodDefinition;
class ScriptFunction;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::tir {
struct Block;
struct Value;
}  // namespace ark::es2panda::tir

namespace ark::es2panda::varbinder {
class LocalVariable;
}

namespace ark::es2panda::compiler {

struct Capture {
    varbinder::Variable *source;
    LocalBinding binding;
};

// Preparation only allocates an isolated declaration and its bound slots.
// The source arrow keeps its checked signature. The physical arrow describes
// the interface and implementation accepted by the adapted call.
struct PreparedClosure {
    ir::Expression const *source;
    ir::ScriptFunction *implementation;
    checker::ArrowType *physical;
    ir::ClassDefinition *owner;
    varbinder::LocalVariable *receiver;
    // Hidden inputs used by the body. An adapted arrow receives these
    // through invoke. An ordinary nested arrow captures them instead.
    Span<varbinder::LocalVariable *const> bodyInputs;
    Span<varbinder::LocalVariable *const> parameters;
    // Capture fields, constructor operands and callee parameters use this order.
    std::vector<Capture> captures;

    void BindCaptures(LocalBindings &locals) const;
};

std::optional<PreparedClosure> PrepareGeneratedClosure(public_lib::Context *ctx, ir::Expression const *source,
                                                       ir::ScriptFunction const *enclosing,
                                                       checker::ArrowType const *type, std::vector<Capture> captures);

std::optional<PreparedClosure> PrepareClosure(public_lib::Context *ctx, ir::ArrowFunctionExpression const *source,
                                              Span<checker::Type *const> leadingTypes,
                                              LocalBindings const *outer = nullptr,
                                              Span<varbinder::LocalVariable *const> inherited = {},
                                              ir::ScriptFunction const *enclosing = nullptr,
                                              varbinder::LocalVariable *receiver = nullptr);
std::optional<PreparedClosure> PrepareThunk(public_lib::Context *ctx, ir::Expression const *source,
                                            checker::ArrowType *type, LocalBindings const &outer);
tir::Value const *CommitClosure(public_lib::Context *ctx, PreparedClosure const &prepared, tir::Block &&code,
                                Span<tir::Value const *const> captureOperands = {});

bool InstallCallback(public_lib::Context *ctx, PreparedClosure const &prepared, tir::Block &&code,
                     ir::Expression *&argument);

ir::MethodDefinition *ReferencedMethod(ir::Expression const *expression);
tir::Value const *BuildMethodReference(public_lib::Context *ctx, parser::Program *program,
                                       ir::Expression const *expression, ir::MethodDefinition *target,
                                       tir::Value const *receiver, tir::EntryLayout const *layout);

class StackfulClosureLowering final : public PhaseForProgramsToBeEmitted {
public:
    std::string_view Name() const override
    {
        return "StackfulClosureLowering";
    }

    bool PerformForProgram(parser::Program *program) override;
    bool PostconditionForProgram(const parser::Program *program) override;
};

}  // namespace ark::es2panda::compiler

#endif
