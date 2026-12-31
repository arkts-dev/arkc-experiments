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

#include "ir/base/catchClause.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/base/templateElement.h"
#include "ir/brokenTypeNode.h"
#include "ir/ets/destructuring.h"
#include "ir/ets/functionType.h"
#include "ir/ets/genericInstantiatedNode.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/ets/module.h"
#include "ir/ets/newArrayInstanceExpression.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/nullishTypes.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/ets/structDeclaration.h"
#include "ir/ets/tuple.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/unionType.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/awaitExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/chainExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/bigIntLiteral.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/charLiteral.h"
#include "ir/expressions/literals/nullLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/expressions/omittedExpression.h"
#include "ir/expressions/sequenceExpression.h"
#include "ir/expressions/superExpression.h"
#include "ir/expressions/templateLiteral.h"
#include "ir/expressions/thisExpression.h"
#include "ir/expressions/typeofExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/expressions/updateExpression.h"
#include "ir/module/exportNamedDeclaration.h"
#include "ir/module/exportSpecifier.h"
#include "ir/module/importDeclaration.h"
#include "ir/module/importDefaultSpecifier.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/module/importSpecifier.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/breakStatement.h"
#include "ir/statements/classDeclaration.h"
#include "ir/statements/continueStatement.h"
#include "ir/statements/doWhileStatement.h"
#include "ir/statements/emptyStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/forInStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/functionDeclaration.h"
#include "ir/statements/ifStatement.h"
#include "ir/statements/labelledStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/throwStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/statements/whileStatement.h"
#include "ir/ts/tsArrayType.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/indexSignature.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsNonNullExpression.h"
#include "ir/ts/tsThisType.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeAssertion.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/visitor/IterateAstVisitor.h"

namespace ark::es2panda::ir {

// This translation unit already sees every concrete node definition.
size_t NodeSize(AstNodeType nodeType)
{
    switch (nodeType) {
// NOLINTBEGIN(cppcoreguidelines-macro-usage)
#define NODE_SIZE(kind, type) \
    case AstNodeType::kind:   \
        return sizeof(type);
        ACTIVE_AST_NODE_MAPPING(NODE_SIZE)
#define PATTERN_SIZE(expr, pattern, type, alias) \
    case AstNodeType::pattern:                   \
        NODE_SIZE(expr, type)
        AST_NODE_REINTERPRET_MAPPING(PATTERN_SIZE)
#undef PATTERN_SIZE
#undef NODE_SIZE
            // NOLINTEND(cppcoreguidelines-macro-usage)
        default:
            ES2PANDA_UNREACHABLE();
    }
}
}  // namespace ark::es2panda::ir

namespace ark::es2panda::ir::visitor::detail {

// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define DEFINE_DEFAULT_VISIT(nodeType, className)                      \
    void DefaultBehaviourAstVisitor::Visit##className(className *node) \
    {                                                                  \
        HandleNode(static_cast<ir::AstNode *>(node));                  \
    }
ACTIVE_AST_NODE_MAPPING(DEFINE_DEFAULT_VISIT)

// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define DEFINE_REINTERPRET_VISIT(nodeType1, nodeType2, baseClass, reinterpretClass) \
    DEFINE_DEFAULT_VISIT(nodeType1, baseClass)
AST_NODE_REINTERPRET_MAPPING(DEFINE_REINTERPRET_VISIT)
#undef DEFINE_REINTERPRET_VISIT
#undef DEFINE_DEFAULT_VISIT

}  // namespace ark::es2panda::ir::visitor::detail
