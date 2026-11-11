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

#ifndef ES2PANDA_CHECKER_SEMANTICANALYZER_H
#define ES2PANDA_CHECKER_SEMANTICANALYZER_H

#include "ir/astNodeForwards.h"
#include "libarkbase/macros.h"

#include "checker/types/ets/objectTypeConstants.h"
#include "util/ustring.h"
#include <unordered_map>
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

class SemanticAnalyzer final {
public:
    checker::Type *Check(ir::AstNode *node) const;

public:
    explicit SemanticAnalyzer(Checker *checker)
    {
        checker_ = checker;
    }
    ~SemanticAnalyzer() = default;
    NO_COPY_SEMANTIC(SemanticAnalyzer);
    NO_MOVE_SEMANTIC(SemanticAnalyzer);
    /* CC-OFFNXT(G.PRE.02,G.PRE.09) name part*/
    // NOLINTNEXTLINE(cppcoreguidelines-macro-usage)

    /* CC-OFFNXT(G.PRE.02,G.PRE.09) name part*/
    // NOLINTNEXTLINE(cppcoreguidelines-macro-usage)

private:
    Checker *GetChecker() const
    {
        return checker_;
    }

private:
    Checker *checker_;

public:
// CC-OFFNXT(G.PRE.02,G.PRE.09) name part
// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define DECLARE_ANALYZER_CHECK_METHOD(_, nodeType) checker::Type *Check(ir::nodeType *node) const;
    ACTIVE_AST_NODE_MAPPING(DECLARE_ANALYZER_CHECK_METHOD)
#undef DECLARE_ANALYZER_CHECK_METHOD

// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define DECLARE_ANALYZER_CHECK_METHOD(_, __, nodeType, ___) \
    checker::Type *Check(ir::nodeType *node) const;  // CC-OFF(G.PRE.02,G.PRE.09) name part
    AST_NODE_REINTERPRET_MAPPING(DECLARE_ANALYZER_CHECK_METHOD)
#undef DECLARE_ANALYZER_CHECK_METHOD
    checker::Type *GetPreferredType(ir::ArrayExpression *expr) const;
    void GetUnionPreferredType(ir::Expression *expr, Type *originalType) const;
    void CollectNonOptionalProperty(const ObjectType *objType,
                                    std::unordered_map<util::StringView, ObjectType *> &props) const;
    void CheckObjectExprProps(const ir::ObjectExpression *expr, checker::ObjectType *objectTypeForProperties,
                              checker::PropertySearchFlags searchFlags) const;
    std::tuple<Type *, ir::Expression *> CheckAssignmentExprOperatorType(ir::AssignmentExpression *expr,
                                                                         Type *leftType) const;
    [[nodiscard]] checker::Type *ReturnTypeForStatement([[maybe_unused]] const ir::Statement *const st) const;
    checker::Type *CheckObjectExprBaseOnObjectType(ir::ObjectExpression *expr, checker::ObjectType *objType) const;
    checker::Type *CheckObjectExprBaseOnUnionType(ir::ObjectExpression *expr, checker::UnionType *preferredType) const;

private:
    void CheckInstantatedClass(ir::NewClassInstanceExpression *expr, ObjectType *&calleeObj) const;
    void CheckMethodModifiers(ir::MethodDefinition *node) const;
    checker::Type *GetFunctionReturnType(ir::ReturnStatement *st, ir::ScriptFunction *containingFunc) const;
    checker::Type *GetSmartTypeForAssignment(ir::AssignmentExpression *const expr, checker::Type *const leftType,
                                             checker::Type *const rightType, ir::Expression *const relationNode) const;
    bool SetAssignmentExpressionTarget(ir::AssignmentExpression *const expr, Checker *checker) const;
    bool CheckInferredFunctionReturnType(ir::ReturnStatement *st, ir::ScriptFunction *containingFunc,
                                         checker::Type *&funcReturnType, ir::TypeNode *returnTypeAnnotation,
                                         Checker *checker) const;
    bool CheckReturnStatementArgumentType(ir::ReturnStatement *st, ir::ScriptFunction *containingFunc,
                                          checker::Type *funcReturnType, Checker *checker) const;
    void CheckClassProperty(Checker *checker, ir::ScriptFunction *scriptFunc) const;

    checker::Type *ResolveMemberExpressionByBaseType(Checker *checker, checker::Type *baseType,
                                                     ir::MemberExpression *expr) const;

    mutable std::vector<const varbinder::Variable *> catchParamStack_ {};
};

// Invalid or already lowered nodes must never reach this stage.
#define DEFINE_UNREACHABLE_CHECK(Node)                                                   \
    inline checker::Type *SemanticAnalyzer::Check([[maybe_unused]] ir::Node *node) const \
    {                                                                                    \
        ES2PANDA_UNREACHABLE();                                                          \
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

#endif  // ES2PANDA_CHECKER_SEMANTICANALYZER_H
