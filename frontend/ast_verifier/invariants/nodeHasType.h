/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_CORE_AST_VERIFIER_INVARIANTS_NODEHASTYPE_H
#define ES2PANDA_COMPILER_CORE_AST_VERIFIER_INVARIANTS_NODEHASTYPE_H

#include "ast_verifier/invariantBase.h"
#include "checker/types/type.h"
#include "checker/types/ets/enumType.h"

namespace ark::es2panda::compiler::ast_verifier {

class NodeHasType : public InvariantBase<VerifierInvariants::NODE_HAS_TYPE> {
public:
    using Base::Base;
    [[nodiscard]] CheckResult operator()(const ir::AstNode *ast);

private:
    const checker::Type *type_ {};

    class ExceptionsMatcher;

    friend class NoPrimitiveTypes;

    friend class EnumHasCorrectType;
};

class NoPrimitiveTypes final : public InvariantBase<VerifierInvariants::NO_PRIMITIVE_TYPES, NodeHasType> {
public:
    using Base::Base;

    void SetNumberLoweringOccured(bool v = true)
    {
        numberLoweringOccurred_ = v;
    }

    [[nodiscard]] CheckResult operator()(const ir::AstNode *ast)
    {
        const auto *type = Get<NodeHasType>().type_;
        // Method overload sets and extension helpers are not value types.
        if (numberLoweringOccurred_ || type == nullptr || type->IsMethodType() || type->IsExtensionFuncHelperType()) {
            return {CheckDecision::CORRECT, CheckAction::CONTINUE};
        }
        if (type->IsPrimitiveType()) {
            AddCheckMessage("The node has a primitive type before numeric lowering.", *ast);
            return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
        }
        return {CheckDecision::CORRECT, CheckAction::CONTINUE};
    }

private:
    bool numberLoweringOccurred_ {false};
};

class EnumHasCorrectType final : public InvariantBase<VerifierInvariants::ENUM_HAS_CORRECT_TYPE, NodeHasType> {
public:
    using Base::Base;

    [[nodiscard]] CheckResult operator()(const ir::AstNode *ast);
};

}  // namespace ark::es2panda::compiler::ast_verifier

#endif  // ES2PANDA_COMPILER_CORE_AST_VERIFIER_INVARIANTS_NODEHASTYPE_H
