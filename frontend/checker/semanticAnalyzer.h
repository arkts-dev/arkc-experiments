/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_CHECKER_SEMANTIC_ANALYZER_H
#define ES2PANDA_CHECKER_SEMANTIC_ANALYZER_H

#include "ir/astNodeForwards.h"
#include "checker/checkerContext.h"
#include "libarkbase/macros.h"

#include <vector>
namespace ark::es2panda::varbinder {
class Variable;
}
namespace ark::es2panda::checker {
class ObjectType;
class UnionType;
}  // namespace ark::es2panda::checker

namespace ark::es2panda::checker {
class Checker;
class Type;
class VerifiedType;

// Runs semantic checks for declarations and bodies within one checker generation,
// owning the current lexical/flow state. Nested bodies retain the existing
// SavedCheckerContext schedule; per-body contexts and the remaining Checker
// services are separate migrations.
class SemanticAnalyzer final {
public:
    // Owns semantic dispatch; AST nodes carry syntax and checked metadata only.
    VerifiedType CheckNode(ir::AstNode *node);

    CheckerContext &State() noexcept
    {
        return state_;
    }

    bool HasStatus(CheckerStatus status) const noexcept
    {
        return (state_.Status() & status) != 0;
    }

    void AddStatus(CheckerStatus status) noexcept
    {
        state_.Status() |= status;
    }

    void RemoveStatus(CheckerStatus status) noexcept
    {
        state_.Status() &= ~status;
    }

    void Reset()
    {
        state_ = CheckerContext(checker_, CheckerStatus::NO_OPTS);
        catchParamStack_.clear();
    }

public:
    explicit SemanticAnalyzer(Checker *checker) : checker_(checker), state_(checker, CheckerStatus::NO_OPTS) {}
    ~SemanticAnalyzer() = default;
    NO_COPY_SEMANTIC(SemanticAnalyzer);
    NO_MOVE_SEMANTIC(SemanticAnalyzer);

private:
    Checker *GetChecker() const
    {
        return checker_;
    }

private:
    Checker *checker_;
    CheckerContext state_;

private:
    checker::Type *Check(ir::AstNode *node);

// CC-OFFNXT(G.PRE.02,G.PRE.09) name part
// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define DECLARE_CHECK_METHOD(_, nodeType) checker::Type *Check(ir::nodeType *node);
    ACTIVE_AST_NODE_MAPPING(DECLARE_CHECK_METHOD)
#undef DECLARE_CHECK_METHOD

// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define DECLARE_CHECK_METHOD(_, __, nodeType, ___) \
    checker::Type *Check(ir::nodeType *node);  // CC-OFF(G.PRE.02,G.PRE.09) name part
    AST_NODE_REINTERPRET_MAPPING(DECLARE_CHECK_METHOD)
#undef DECLARE_CHECK_METHOD

private:
    checker::Type *ResolveMemberExpressionByBaseType(Checker *checker, checker::Type *baseType,
                                                     ir::MemberExpression *expr) const;

    std::vector<const varbinder::Variable *> catchParamStack_ {};
};

// Invalid or already lowered nodes must never reach this stage.
#define DEFINE_UNREACHABLE_CHECK(Node)                                                 \
    inline checker::Type *SemanticAnalyzer::Check([[maybe_unused]] ir::Node *node) \
    {                                                                                  \
        ES2PANDA_UNREACHABLE();                                                        \
    }

DEFINE_UNREACHABLE_CHECK(ScriptFunction)
DEFINE_UNREACHABLE_CHECK(Module)
DEFINE_UNREACHABLE_CHECK(ResolvedImportDeclaration)

DEFINE_UNREACHABLE_CHECK(ChainExpression)

DEFINE_UNREACHABLE_CHECK(FunctionExpression)
DEFINE_UNREACHABLE_CHECK(OmittedExpression)
DEFINE_UNREACHABLE_CHECK(YieldExpression)

DEFINE_UNREACHABLE_CHECK(ExportNamedDeclaration)
DEFINE_UNREACHABLE_CHECK(ExportSpecifier)
DEFINE_UNREACHABLE_CHECK(ImportDefaultSpecifier)
DEFINE_UNREACHABLE_CHECK(ImportSpecifier)
DEFINE_UNREACHABLE_CHECK(FunctionDeclaration)
DEFINE_UNREACHABLE_CHECK(SwitchCaseStatement)
DEFINE_UNREACHABLE_CHECK(TSClassImplements)
DEFINE_UNREACHABLE_CHECK(TSEnumMember)
DEFINE_UNREACHABLE_CHECK(TSInterfaceBody)
DEFINE_UNREACHABLE_CHECK(TSInterfaceHeritage)
DEFINE_UNREACHABLE_CHECK(TSModuleBlock)
DEFINE_UNREACHABLE_CHECK(TSModuleDeclaration)
DEFINE_UNREACHABLE_CHECK(TSTypeAssertion)
DEFINE_UNREACHABLE_CHECK(TSTypeParameter)
DEFINE_UNREACHABLE_CHECK(TSTypeParameterDeclaration)
DEFINE_UNREACHABLE_CHECK(TSTypeParameterInstantiation)
DEFINE_UNREACHABLE_CHECK(DummyNode)
DEFINE_UNREACHABLE_CHECK(NewArrayInstanceExpression)

#undef DEFINE_UNREACHABLE_CHECK
}  // namespace ark::es2panda::checker

#endif  // ES2PANDA_CHECKER_SEMANTIC_ANALYZER_H
