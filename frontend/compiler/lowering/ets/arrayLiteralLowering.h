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

#ifndef ES2PANDA_COMPILER_LOWERING_ARRAY_LITERAL_LOWERING_H
#define ES2PANDA_COMPILER_LOWERING_ARRAY_LITERAL_LOWERING_H

#include "compiler/lowering/phase.h"

namespace ark::es2panda::compiler {

class ArrayLiteralLowering final : public PhaseForProgramsToBeEmitted {
public:
    std::string_view Name() const override;
    void Setup() override;
    bool PerformForProgram(parser::Program *program) override;

private:
    ArenaVector<ir::Statement *> GenerateDefaultCallToConstructor(ir::Identifier *arraySymbol, checker::Type *eleType,
                                                                  checker::Signature const *sig);
    ir::Statement *CreateNestedArrayCreationStatement(ArenaVector<ir::Identifier *> &identDims, size_t currentDim,
                                                      checker::Type *type, ir::Expression *expr,
                                                      checker::Signature const *sig);
    ir::AstNode *TryTransformLiteralArrayToRefArray(ir::ArrayExpression *literalArray);
    ir::AstNode *TryTransformNewArrayExprToRefArray(ir::NewArrayInstanceExpression *newExpr);
    ArenaVector<ir::Identifier *> TransformDimVectorToIdentVector(ArenaVector<ir::Expression *> &dimVector,
                                                                  ArenaVector<ir::Statement *> &stmts);
    ir::AstNode *TryTransformNewMultiDimArrayToRefArray(ir::NewMultiDimArrayInstanceExpression *newExpr);
    ir::AstNode *TryTransformTupleConstructor(ir::ArrayExpression *literalArray, checker::TupleType *tupleType);

    ArenaAllocator *Allocator();

    parser::Parser *parser_ {nullptr};
    varbinder::Binder *varbinder_ {nullptr};
    checker::Checker *checker_ {nullptr};
};

}  // namespace ark::es2panda::compiler

#endif
