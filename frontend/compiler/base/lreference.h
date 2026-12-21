/*
 * Copyright (c) 2021 - 2023 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_BASE_LREFERENCE_H
#define ES2PANDA_COMPILER_BASE_LREFERENCE_H

#include "compiler/core/vReg.h"

#include <cstddef>

namespace ark::es2panda::ir {
class AstNode;
class MemberExpression;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::checker {
class Checker;
class TupleType;
class Type;
}  // namespace ark::es2panda::checker

namespace ark::es2panda::varbinder {
class LocalVariable;
}  // namespace ark::es2panda::varbinder

namespace ark::es2panda::compiler {
class CodeGen;

checker::Type const *GetMemberReceiverType(ir::MemberExpression const *member);

// The wrapper defines the storage for a checked tuple's constant slot.
varbinder::LocalVariable *GetTupleField(checker::Checker *checker, checker::TupleType const *tuple, size_t index);
varbinder::LocalVariable *GetTupleField(checker::Checker *checker, ir::MemberExpression const *member);

// Evaluate the receiver and index before evaluating the right-hand side.
class LReference final {
public:
    LReference(CodeGen *cg, const ir::AstNode *target);
    void SetValue() const;

private:
    void SetValueComputed(const ir::MemberExpression *memberExpr) const;

    CodeGen *const etsg_;
    const ir::AstNode *const node_;
    VReg baseReg_ {};
    VReg propReg_ {};
};
}  // namespace ark::es2panda::compiler

#endif
