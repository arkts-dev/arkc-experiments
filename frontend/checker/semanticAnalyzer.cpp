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

#include "checker/accessorResolution.h"
#include "checker/checkedOperations.h"
#include "checker/checker.h"
#include "checker/conditionFacts.h"
#include "checker/controlFlow.h"
#include "checker/declarations.h"
#include "checker/diagnosticChecks.h"
#include "checker/flowTypes.h"
#include "checker/literalValue.h"
#include "checker/loopFlow.h"
#include "checker/scopeContext.h"
#include "checker/semanticAnalyzer.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureMatch.h"
#include "checker/signatureRelations.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typeNarrowing.h"
#include "checker/typePrinter.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/differenceType.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/extensionFuncHelperType.h"
#include "checker/types/ets/intersectionType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "checker/types/ets/readonlyType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/stringType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/ets/wildcardType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/typeError.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/setJumpTarget.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/astNodeHelpers.h"
#include "ir/astNodeMapping.h"
#include "ir/base/catchClause.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/overloadDeclaration.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/base/templateElement.h"
#include "ir/brokenTypeNode.h"
#include "ir/ets/classLiteral.h"
#include "ir/ets/destructuring.h"
#include "ir/ets/functionType.h"
#include "ir/ets/genericInstantiatedNode.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/ets/keyofType.h"
#include "ir/ets/module.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/newMultiDimArrayInstanceExpression.h"
#include "ir/ets/nonNullishTypeNode.h"
#include "ir/ets/nullishTypes.h"
#include "ir/ets/packageDeclaration.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/primitiveType.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/ets/resolvedImportDeclaration.h"
#include "ir/ets/stringLiteralType.h"
#include "ir/ets/structDeclaration.h"
#include "ir/ets/tuple.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/ets/unionType.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/awaitExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/chainExpression.h"
#include "ir/expressions/conditionalExpression.h"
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
#include "ir/expressions/sequenceExpression.h"
#include "ir/expressions/superExpression.h"
#include "ir/expressions/templateLiteral.h"
#include "ir/expressions/thisExpression.h"
#include "ir/expressions/typeofExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/expressions/updateExpression.h"
#include "ir/intrinsicInfo.h"
#include "ir/module/importDeclaration.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statement.h"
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
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsNonNullExpression.h"
#include "ir/ts/tsQualifiedName.h"
#include "ir/ts/tsThisType.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "parser/program/program.h"
#include "util/helpers.h"
#include "varbinder/scope.h"

#include <algorithm>
#include <array>
#include <iterator>
#include <optional>
#include <string_view>
#include <tuple>
#include <type_traits>
#include <unordered_map>
#include <unordered_set>
#include <variant>
#include <vector>

namespace ark::es2panda::checker {

static Type *NumberLiteralType(Checker *checker, ir::NumberLiteral const *literal, Type *expected);

bool SemanticAnalyzer::DeferArgumentCheck(Type *source, Type *target, ir::Expression *value,
                                          std::function<bool(Type *, Type *, ir::Expression *)> check)
{
    if (!ContainsInferenceParameter(source) && !ContainsInferenceParameter(target)) {
        return false;
    }
    ES2PANDA_ASSERT(argumentInference_ != nullptr);
    bool const branches = value != nullptr && value->IsConditionalExpression();
    std::vector<std::pair<ir::Expression *, Type *>> results;
    if (branches) {
        auto collect = [&](auto &self, ir::Expression *expression) -> void {
            if (!expression->IsConditionalExpression()) {
                results.emplace_back(expression, expression->TsType());
                return;
            }
            for (auto *operand : GetConditionalValueOperands(checker_, expression->AsConditionalExpression())) {
                if (operand != nullptr) {
                    self(self, operand);
                }
            }
        };
        collect(collect, value);
    }
    auto *scope = value != nullptr ? ir::EnclosingScope(value) : nullptr;
    // The expression has already been checked. Substitution completes its
    // pending conversion using those operand types and its lexical scope.
    argumentInference_->checks_.push_back(
        [=, results = std::move(results), check = std::move(check)](Substitution const &substitution) {
            std::optional<ScopeContext> lexical;
            if (scope != nullptr) {
                lexical.emplace(checker_, scope);
            }
            auto *relation = checker_->Relation();
            auto *applied = target->Substitute(relation, &substitution);
            auto converted = [&](Type *type, ir::Expression *operand) {
                // The literal has no evaluation effects. Its width follows the
                // completed target without rechecking the enclosing argument.
                auto *from = operand != nullptr && operand->IsNumberLiteral()
                                 ? NumberLiteralType(checker_, operand->AsNumberLiteral(), applied)
                                 : type->Substitute(relation, &substitution);
                return check(from, applied, operand);
            };
            if (!branches) {
                return converted(source, value);
            }
            bool valid = true;
            for (auto [operand, type] : results) {
                valid = converted(type, operand) && valid;
            }
            return valid;
        });
    return true;
}

bool SemanticAnalyzer::ContainsInferenceParameter(Type const *type) const
{
    // Without a call-local inference scope, no type can contain one of its
    // parameters. In particular, do not repeatedly walk nested arrow/return
    // graphs during ordinary union construction just to rediscover false.
    return argumentInference_ != nullptr && type != nullptr &&
           type->TypeExpressionContains([this](Type const *candidate) {
               if (!candidate->IsTypeParameter())
                   return false;
               for (auto *scope = argumentInference_; scope != nullptr; scope = scope->parent_) {
                   auto const &parameters = scope->parameters_;
                   if (std::find(parameters.begin(), parameters.end(), candidate->AsTypeParameter()->GetOriginal()) !=
                       parameters.end())
                       return true;
               }
               return false;
           });
}

static std::string DiagnosticSourceSpelling(const ir::AstNode *node)
{
    const auto start = node->Start();
    const auto end = node->End();
    const auto *program = start.Program();
    if (program == nullptr || start.index >= end.index || end.index > program->SourceCode().size()) {
        return {};
    }
    return std::string(program->SourceCode().substr(start.index, end.index - start.index));
}

// Node dispatch borrows the analyzer's state for one visit. Its overloads and
// AST-friend access are implementation details, not part of SemanticAnalyzer's API.
class NodeChecker final {
public:
    explicit NodeChecker(Checker *checker) : checker_(checker)
    {
    }
    checker::Type *Check(ir::AstNode *node);
    checker::Type *CheckIdentifier(ir::Identifier *expr, Type *extracted);
    checker::Type *CheckMember(ir::MemberExpression *expr, Type *extracted);

private:
    Checker *GetChecker() const
    {
        return checker_;
    }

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

    Checker *checker_;
};

// Invalid or already lowered nodes must never reach this stage.
#define DEFINE_UNREACHABLE_CHECK(Node)                                        \
    inline checker::Type *NodeChecker::Check([[maybe_unused]] ir::Node *node) \
    {                                                                         \
        ES2PANDA_UNREACHABLE();                                               \
    }

DEFINE_UNREACHABLE_CHECK(ScriptFunction)
DEFINE_UNREACHABLE_CHECK(Module)
DEFINE_UNREACHABLE_CHECK(ResolvedImportDeclaration)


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

static Type *GetAppropriatePreferredType(Type *originalType, std::function<bool(Type *)> const &predicate);

static bool IsInsideObjectLiteralMethod(const ir::AstNode *ast)
{
    bool foundMethod = false;
    for (const ir::AstNode *curr = ast->Parent(); curr != nullptr; curr = curr->Parent()) {
        if (curr->IsProperty() && curr->AsProperty()->IsMethod()) {
            foundMethod = true;
        }
        if (foundMethod && curr->IsObjectExpression()) {
            return true;
        }
    }
    return false;
}

static ObjectType *GetObjectLiteralMethodThisType(const ir::AstNode *ast)
{
    if (!IsInsideObjectLiteralMethod(ast)) {
        return nullptr;
    }

    auto *ancestor = util::Helpers::FindAncestorGivenByType(ast, ir::AstNodeType::OBJECT_EXPRESSION);
    if (ancestor == nullptr) {
        return nullptr;
    }

    auto *preferredType = ancestor->AsObjectExpression()->PreferredType();
    if (preferredType == nullptr) {
        return nullptr;
    }

    if (preferredType->IsTypeAliasType()) {
        preferredType = preferredType->AsTypeAliasType()->GetTargetType();
    }

    if (preferredType->IsUnionType()) {
        preferredType = GetAppropriatePreferredType(preferredType, [](Type *type) { return type->IsObjectType(); });
    }

    return preferredType != nullptr && preferredType->IsObjectType() ? preferredType->AsObjectType() : nullptr;
}

static bool IsNotInStructFieldInitializer(const ir::AstNode *node)
{
    for (const ir::AstNode *current = node; current != nullptr; current = current->Parent()) {
        if (current->IsClassDefinition() && current->AsClassDefinition()->IsFromStruct()) {
            return false;
        }
    }
    return true;
}

static bool IsExpressionInClassPropertyInitializer(const ir::Expression *expr)
{
    for (const ir::AstNode *node = expr; node != nullptr && !node->IsClassDefinition(); node = node->Parent()) {
        if (node->IsClassProperty() && IsNotInStructFieldInitializer(node)) {
            return true;
        }
    }
    return false;
}

static void LogNonExportedTypeError(Checker *checker, checker::Type const *type, ir::AstNode const *decl)
{
    if (!util::Helpers::IsExported(decl) && !util::Helpers::IsStdLib(decl->Program())) {
        checker->LogError(diagnostic::USED_TYPE_IS_NOT_EXPORTED, {checker::TypePrinter::ToString(type)}, decl->Start());
    }
}

static void CheckPartialTypeExport(Checker *checker, checker::ObjectType const *partialType)
{
    auto *sourceDecl = partialType->PartialSourceDeclaration();
    auto *baseType = sourceDecl == nullptr ? nullptr : checker->Analyzer().CheckNode(sourceDecl)->AsObjectType();
    if (baseType == nullptr || baseType->HasObjectFlag(ObjectFlags::BUILTIN_TYPE)) {
        return;
    }
    LogNonExportedTypeError(checker, static_cast<Type const *>(baseType), baseType->GetDeclNode());
}

static void CheckExport(Checker *checker, checker::Type const *type)
{
    if (type == nullptr || type->IsTypeError()) {
        return;
    }

    auto const checkExported = [checker](Type const *testType) {
        if (testType->IsObjectType()) {
            if (testType->AsObjectType()->IsPartial()) {
                CheckPartialTypeExport(checker, testType->AsObjectType());
                return;
            }
            if (testType->AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_TYPE)) {
                return;
            }
            LogNonExportedTypeError(checker, testType, testType->AsObjectType()->GetDeclNode());
            return;
        }
        if (testType->IsTypeAliasType()) {
            LogNonExportedTypeError(checker, testType, testType->AsTypeAliasType()->GetDeclNode());
        }
    };

    // class AtomicInt {} need to write "export" qualifier (source
    // ./runtime_core/static_core/plugins/ets/stdlib/std/containers/ConcurrencyHelpers.ets) class AtomicInt {} need
    // to write "export" qualifier (source
    // ./runtime_core/static_core/plugins/ets/stdlib/std/concurrency/ConcurrencyHelpers.ets) class AtomicInt {} has
    // the same code in both sources after that need to remove util::Helpers::IsStdLib() condition

    type->IterateRecursively(checkExported);
}

//  Helper: checks that type parameter default types and constraints were declared exported
static void CheckExportForTypeParams(Checker *checker, ir::TSTypeParameterDeclaration *typeParams)
{
    if (typeParams == nullptr) {
        return;
    }

    for (auto *typeParam : typeParams->Params()) {
        auto *constraintType = typeParam->Constraint();
        if (constraintType != nullptr) {
            CheckExport(checker, checker::TypeResolver(checker).Resolve(constraintType));
        }
        auto *defaultType = typeParam->DefaultType();
        if (defaultType != nullptr) {
            CheckExport(checker, checker::TypeResolver(checker).Resolve(defaultType));
        }
    }
}

//  Helper: checks that type alias was declared exported
static void CheckExportForTypeAlias(checker::Checker *checker, const ir::AstNode *node)
{
    if (!node->IsTypeReferencePart()) {
        return;
    }
    auto *typeRef = node->AsTypeReferencePart();
    auto *baseName = typeRef->Name();
    if (baseName == nullptr || baseName->Variable() == nullptr) {
        return;
    }
    auto *declNode = baseName->Variable()->Declaration()->Node();
    if (declNode->IsTSTypeAliasDeclaration() && !util::Helpers::IsExported(declNode)) {
        checker->LogError(diagnostic::USED_TYPE_IS_NOT_EXPORTED, {baseName->AsIdentifier()->Name().Utf8()},
                          baseName->Start());
    }
}

//  from base folder
static Type *CheckCatchParameter(Checker *checker, ir::CatchClause *st)
{
    if (st->TsType() != nullptr) {
        return st->TsType();
    }
    checker::Type *exceptionType = checker->GlobalTypeError();

    if (st->Param() != nullptr) {
        ES2PANDA_ASSERT(st->Param()->IsIdentifier());

        ir::Identifier *paramIdent = st->Param()->AsIdentifier();
        if (!paramIdent->IsErrorPlaceHolder()) {
            if (paramIdent->TypeAnnotation() != nullptr) {
                checker::Type *catchParamAnnotationType =
                    checker::TypeResolver(checker).Resolve(paramIdent->TypeAnnotation());
                exceptionType = checker->CheckExceptionOrErrorType(catchParamAnnotationType, st->Param()->Start());
            } else {
                exceptionType = checker->GlobalBuiltinErrorType();
            }
            paramIdent->Variable()->SetTsType(exceptionType);
        }
        paramIdent->SetTsType(exceptionType);
    } else {
        ES2PANDA_ASSERT(checker->IsAnyError());
    }

    return st->SetTsType(exceptionType);
}

checker::Type *NodeChecker::Check(ir::CatchClause *st)
{
    auto *checker = GetChecker();
    auto *exceptionType = CheckCatchParameter(checker, st);
    checker->Analyzer().CheckNode(st->Body());
    return exceptionType;
}

checker::Type *NodeChecker::Check(ir::ClassDefinition *node)
{
    Checker *checker = GetChecker();

    if (node->TsType() == nullptr) {
        checker->BuildBasicClassProperties(node);
    }

    // NOTE(vpukhov): #31391
    if (!node->IsClassDefinitionChecked()) {
        checker->CheckClassDefinition(node);
    }

    if ((ir::IsExported(node) || ir::IsDefaultExported(node)) && node->TsType() != nullptr) {
        const auto *classType = node->TsType();
        if (classType->IsObjectType() && classType->AsObjectType()->SuperType() != nullptr) {
            CheckExport(checker, classType->AsObjectType()->SuperType());
        }
        CheckExportForTypeParams(checker, node->TypeParams());
    }
    return node->TsType();
}

static void CheckOverridenFieldImpl(ir::ClassProperty *st, Checker *checker, ir::ClassDefinition *classDef,
                                    varbinder::LocalVariable *propVar, util::StringView superTypeName)
{
    auto *propNode = propVar->Declaration()->Node();
    checker->Analyzer().CheckNode(propNode);
    if (propNode->HasAnyModifier(ir::ModifierFlags::PRIVATE)) {
        if (st->HasAnyModifier(ir::ModifierFlags::OVERRIDE)) {
            checker->LogError(diagnostic::OVERRIDE_NOT_PRIVATE, {propVar->Declaration()->Name(), superTypeName},
                              st->Start());
        }
        return;
    }

    if (st->HasAnnotations()) {
        checker->LogError(diagnostic::CANNOT_ANNOTATE, {propVar->Declaration()->Name(), superTypeName}, st->Start());
    }

    size_t baseAccessLevel = propNode->HasAnyModifier(ir::ModifierFlags::PRIVATE) ? 0 : propNode->HasAnyModifier(ir::ModifierFlags::PROTECTED) ? 1 : 2;
    size_t derivedAccessLevel = st->HasAnyModifier(ir::ModifierFlags::PRIVATE) ? 0 : st->HasAnyModifier(ir::ModifierFlags::PROTECTED) ? 1 : 2;
    if (baseAccessLevel != derivedAccessLevel) {
        checker->LogError(diagnostic::ACCESS_MODIFIER_MISMATCH,
                          {st->Id()->Name(), classDef->Ident()->Name(), superTypeName}, st->Start());
    }

    if (!st->TsType()->IsTypeParameter() && propVar->Declaration()->Node()->IsClassProperty()) {
        auto *baseProp = propVar->Declaration()->Node()->AsClassProperty();
        if (baseProp->TsType() != nullptr && baseProp->TsType()->IsTypeParameter()) {
            return;
        }
    }

    if (!checker->Relation()->IsIdenticalTo(propVar->TsType(), st->TsType())) {
        checker->LogError(diagnostic::INCOMPATIBLE_TYPE_FOR_OVERRIDE,
                          {st->Id()->Name(), "", classDef->Ident()->Name(), propVar->Name(), "", superTypeName},
                          st->Start());
    }

    st->AddModifiers(ir::ModifierFlags::OVERRIDE);
    st->SetBasePropertyVar(propVar);
    if (propNode->HasAnyModifier(ir::ModifierFlags::DEFINITE)) {
        st->AddModifiers(ir::ModifierFlags::DEFINITE);
    } else {
        st->ClearModifiers(ir::ModifierFlags::DEFINITE);
    }
}

static bool CheckFieldInitializationInBody(ir::AstNode *body, ir::ClassProperty *st)
{
    bool isInitialized = false;

    body->IterateRecursively([&](ir::AstNode *node) {
        if (isInitialized) {
            return;
        }
        if (!node->IsAssignmentExpression()) {
            return;
        }

        auto *assign = node->AsAssignmentExpression();
        auto *left = assign->Left();

        if (left->IsMemberExpression()) {
            auto *member = left->AsMemberExpression();
            if (member->Object() && IsInstanceThis(member->Object()) && member->Property() &&
                member->Property()->IsIdentifier() && member->Property()->AsIdentifier()->Name() == st->Id()->Name()) {
                isInitialized = true;
            }
        } else if (left->IsIdentifier() && left->AsIdentifier()->Name() == st->Id()->Name()) {
            isInitialized = true;
        }
    });

    return isInitialized;
}

static bool CheckOverridenFieldInitialization(ir::ClassProperty *st, ir::ClassDefinition *classDef)
{
    auto modifiers = st->Modifiers();
    const bool isDefinite = (modifiers & ir::ModifierFlags::DEFINITE) != 0;
    if (isDefinite) {
        return true;
    }
    if (st->Value() != nullptr) {
        return true;
    }

    for (const auto it : classDef->Body()) {
        if (!it->IsMethodDefinition()) {
            continue;
        }

        auto *methodDef = it->AsMethodDefinition();
        if (!methodDef->IsConstructor() || !methodDef->IsDefaultAccessModifier()) {
            continue;
        }

        auto *body = methodDef->Function()->Body();
        if (body == nullptr) {
            continue;
        }

        bool isInitialized = CheckFieldInitializationInBody(body, st);
        if (isInitialized) {
            return true;
        }
    }

    return false;
}

static void CheckOverridenField(ir::ClassProperty *st, Checker *checker, ir::ClassDefinition *classDef)
{
    auto *superType = classDef->Super()->TsType()->AsObjectType();
    ES2PANDA_ASSERT(classDef->Super() != nullptr && superType != nullptr);
    varbinder::LocalVariable *propVar = nullptr;
    while (superType != nullptr) {
        propVar = superType->GetProperty(checker, st->Id()->Name(), PropertySearchFlags::SEARCH_INSTANCE_FIELD);
        if (propVar != nullptr) {
            break;
        }
        superType = superType->SuperType();
    }

    if (superType == nullptr) {
        if (st->HasAnyModifier(ir::ModifierFlags::OVERRIDE)) {
            checker->LogError(diagnostic::OVERRIDE_NOT_IN_BASE, {classDef->Super()->TsType()->AsObjectType()->Name()},
                              st->Start());
        }
        ES2PANDA_ASSERT(st->BasePropertyVar() == nullptr);
        return;
    }

    bool isInitialized = CheckOverridenFieldInitialization(st, classDef);
    if (!isInitialized) {
        checker->LogError(diagnostic::OVERRIDE_FIELD_MUST_HAVE_INITIALIZER, {st->Id()->Name()}, st->Start());
        return;
    }

    ES2PANDA_ASSERT(propVar != nullptr);
    CheckOverridenFieldImpl(st, checker, classDef, propVar, superType->AsObjectType()->Name());
}

static void CheckFieldOverride(ir::ClassProperty *st, Checker *checker)
{
    if (st->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        if (st->HasAnyModifier(ir::ModifierFlags::OVERRIDE)) {
            checker->LogError(diagnostic::STATIC_OVERRIDE, {st->Id()->Name()}, st->Start());
        }
        return;
    }

    auto *parent = st->Parent();
    if (parent == nullptr || !parent->IsClassDefinition()) {
        return;
    }

    ir::ClassDefinition *classDef = parent->AsClassDefinition();
    util::StringView subClassName = classDef->Ident()->Name();
    if (classDef->Super() == nullptr) {
        if (st->HasAnyModifier(ir::ModifierFlags::OVERRIDE)) {
            checker->LogError(diagnostic::OVERRIDE_NOT_EXTENDS, {subClassName}, st->Start());
        }
        return;
    }
    if (classDef->Super() != nullptr && classDef->Super()->TsType() != nullptr &&
        classDef->Super()->TsType()->IsObjectType()) {
        CheckOverridenField(st, checker, classDef);
    }
}

static void TypeAnnoCheckForExportedMethod(checker::Checker *checker, ir::MethodDefinition *methodDef)
{
    if (!methodDef->IsConstructor() && !methodDef->Function()->IsSetter() &&
        methodDef->Function()->ReturnTypeAnnotation() == nullptr) {
        checker->LogError(diagnostic::EXPORTED_ENTITIES_DOESNOT_HAS_TYPEANNO, {"function", methodDef->Id()->Name()},
                          methodDef->Start());
    }
}

static void TypeAnnoCheckForExportedClassProp(checker::Checker *checker, ir::ClassProperty *classProp)
{
    if (classProp->TypeAnnotation() == nullptr && !classProp->Parent()->IsAnnotationUsage() &&
        classProp->Id()->Name() != compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
        const std::string entityType =
            util::Helpers::IsGlobalClass(util::Helpers::GetContainingTypeDeclaration(classProp)) ? "variable"
                                                                                                 : "class property";
        checker->LogError(diagnostic::EXPORTED_ENTITIES_DOESNOT_HAS_TYPEANNO, {entityType, classProp->Id()->Name()},
                          classProp->Start());
    }
}

checker::Type *NodeChecker::Check(ir::ClassProperty *st)
{
    if (st->TsType() != nullptr) {
        return st->TsType();
    }

    ES2PANDA_ASSERT(st->Id() != nullptr);

    Checker *checker = GetChecker();

    if (st->Id()->Variable() == nullptr) {
        // Now invalid or dummy nodes obtaining after parsing don't have associated variables at all, that leads to
        // incorrect AST and multiple reported errors in AST verifier. Need to create and bind [special]? variables for
        // them with default TypeError set[?]. Why can't we directly check the 'Id'? During the process of
        // resolveIdentifier, we might obtain the wrong variable, which breaks the consistency between the variable and
        // its tsType. see wrong_variable_binding.ets for more details.
        auto ident = st->Id();
        auto [decl, var] = checker->Binder()->NewVarDecl<varbinder::LetDecl>(
            ident->Start(), compiler::GenName(checker->Binder()->GetContext()).View());
        var->SetScope(checker->Binder()->GetScope());
        ident->SetVariable(var);
        decl->BindNode(ident);
        ident->SetTsType(var->SetTsType(checker->GlobalTypeError()));
    }

    ES2PANDA_ASSERT(st->Id()->Variable() != nullptr);

    checker->CheckAnnotations(st);
    if (st->TypeAnnotation() != nullptr) {
        checker->Analyzer().CheckNode(st->TypeAnnotation());
    }

    FlowScope flow(checker->Analyzer());

    checker::Type *propertyType =
        checker->CheckVariableDeclaration(st->Id(), st->TypeAnnotation(), st->Value(), st->Modifiers());

    propertyType = propertyType != nullptr ? propertyType : checker->GlobalTypeError();
    st->SetTsType(propertyType);

    if (st->HasAnyModifier(ir::ModifierFlags::DEFINITE) && !checker->Relation()->IsDisjointFromNullish(propertyType)) {
        checker->LogError(diagnostic::LATE_INITIALIZATION_FIELD_HAS_INVALID_TYPE, st->TypeAnnotation()->Start());
    }
    CheckFieldOverride(st, checker);

    if (!st->HasAnyModifier(ir::ModifierFlags::PRIVATE) && util::Helpers::IsExported(st)) {
        CheckExport(checker, propertyType);
        TypeAnnoCheckForExportedClassProp(checker, st);
    }

    return propertyType;
}

checker::Type *NodeChecker::Check(ir::ClassStaticBlock *st)
{
    Checker *checker = GetChecker();

    auto *owner = util::Helpers::GetContainingObjectType(st);
    if (owner != nullptr && owner->HasObjectFlag(ObjectFlags::INNER)) {
        checker->LogError(diagnostic::STATIC_INIT_IN_NESTED_CLASS, {}, st->Start());
        st->SetTsType(checker->GlobalTypeError());
        return st->TsType();
    }

    auto *func = st->Function();
    checker::BuildFunctionSignature(checker, func);

    if (func->Signature() == nullptr) {
        st->SetTsType(checker->GlobalTypeError());
    } else {
        st->SetTsType(checker::BuildMethodType(checker, func));
    }

    if (!func->HasBody() || (func->IsExternal() && !func->IsExternalOverload())) {
        return st->TsType();
    }

    checker::ScopeContext scopeCtx(checker, func->Scope());
    FlowScope flow(checker->Analyzer());
    CheckFunctionBody(checker, func);
    return st->TsType();
}

static void CheckAsyncFunctionReturnType(Checker *checker, ir::ScriptFunction *scriptFunc)
{
    ES2PANDA_ASSERT(scriptFunc);

    if (!scriptFunc->IsAsyncFunc() || scriptFunc->IsProxy() || scriptFunc->Signature() == nullptr) {
        return;
    }

    auto *asyncFuncReturnType = scriptFunc->Signature()->ReturnType();
    if (!asyncFuncReturnType->IsTypeError() &&
        (!asyncFuncReturnType->IsObjectType() || !checker->IsPromiseType(asyncFuncReturnType))) {
        auto *annotation = scriptFunc->ReturnTypeAnnotation();
        checker->LogError(diagnostic::ASYNC_FUNCTION_RETURN_TYPE, {},
                          annotation != nullptr ? annotation->Start() : scriptFunc->Start());
        scriptFunc->SetSignature(scriptFunc->Signature()->WithReturnType(checker->GlobalTypeError()));
    }
}

//  Extracted from 'NodeChecker::Check(ir::MethodDefinition *node)' to reduce its size
static checker::Type *CheckMethodDefinitionHelper(Checker *checker, ir::MethodDefinition *method) noexcept
{
    if (method->BridgeDeclaration() != nullptr) {
        // The generated method implements a runtime entry. Source overload and
        // override checks describe the declarations from which it was derived.
        return method->TsType();
    }
    // NOTE(gogabr): temporary, until we have proper bridges, see #16485
    // Don't check overriding for synthetic functional classes.
    if ((method->Parent()->Modifiers() & ir::ModifierFlags::FUNCTIONAL) == 0) {
        checker->CheckOverride(method->Function()->Signature());
    }

    for (auto *overload : method->Overloads()) {
        checker->Analyzer().CheckNode(overload);
    }
    auto *const methodType = method->TsType();

    if (!method->HasAnyModifier(ir::ModifierFlags::PRIVATE) && method->Function() != nullptr && util::Helpers::IsExported(method) &&
        method->Id()->Name().Utf8().find("lambda_invoke-") == std::string_view::npos) {
        CheckExport(checker, methodType);
        CheckExportForTypeParams(checker, method->Function()->TypeParams());
        TypeAnnoCheckForExportedMethod(checker, method);
    }

    return methodType;
}

// LEGACY W2323 estimates overload coverage using assignment conversions.
// Its arity comparison handles fixed parameters and array rests. Treating a
// tuple rest as an empty suffix used to mark (...xs: [string]) unreachable
// after (...xs: int[]), even though a call with a string selects it.
static bool EarlierOverloadCovers(Checker *checker, Signature const *earlier, Signature const *later)
{
    auto hasUnsupportedRest = [](Signature const *signature) {
        auto *rest = signature->RestVar();
        return rest != nullptr && !util::Helpers::IsArrayType(rest->TsType());
    };
    if (earlier->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER) !=
            later->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER) ||
        earlier->TypeParams().size() != later->TypeParams().size() ||
        earlier->MinArgCount() > later->MinArgCount() || (later->HasRestParameter() && !earlier->HasRestParameter()) ||
        hasUnsupportedRest(earlier) || hasUnsupportedRest(later)) {
        return false;
    }

    auto count = std::max(earlier->ArgCount(), later->ArgCount()) +
                 (earlier->HasRestParameter() || later->HasRestParameter());
    for (size_t i = 0; i < count; ++i) {
        auto *target = GetCallParameterType(checker, earlier, i, false);
        if (target == nullptr) {
            return false;
        }
        auto *source = GetCallParameterType(checker, later, i, false);
        if (source == nullptr) {
            break;
        }
        if (source->IsTypeError() || target->IsTypeError() ||
            (source != target && !checker->Relation()->IsAssignableTo(source, target))) {
            return false;
        }
    }
    return true;
}

static void CheckOverloadOrder(Checker *checker, Type const *type,
                               std::optional<lexer::SourcePosition> position = std::nullopt)
{
    if (type == nullptr || !type->IsMethodType()) {
        return;
    }
    auto const &signatures = type->AsMethodType()->CallSignatures();
    for (auto later = signatures.begin(); later != signatures.end(); ++later) {
        auto earlier = std::find_if(signatures.begin(), later, [&](auto *candidate) {
            return EarlierOverloadCovers(checker, candidate, *later);
        });
        if (earlier != later) {
            checker->LogError(diagnostic::OVERLOAD_UNREACHABLE_WARNING,
                              {TypePrinter::ToString(*later), TypePrinter::ToString(*earlier)},
                              position.has_value() ? *position : (*later)->Function()->Id()->Start());
        }
    }
}

static void CheckMethodModifiers(Checker *checker, ir::MethodDefinition *node);

checker::Type *NodeChecker::Check(ir::MethodDefinition *node)
{
    Checker *checker = GetChecker();
    auto *scriptFunc = node->Function();

    // CC-OFFNXT(G.FMT.14-CPP) project code style
    auto const returnErrorType = [checker, node]() -> checker::Type * {
        node->SetTsType(checker->GlobalTypeError());
        return node->TsType();
    };

    checker->CheckAnnotations(scriptFunc);
    checker->CheckFunctionSignatureAnnotations(scriptFunc->Params(), scriptFunc->TypeParams(),
                                               scriptFunc->ReturnTypeAnnotation());

    if (scriptFunc->IsProxy()) {
        return nullptr;
    }

    ES2PANDA_ASSERT(!(scriptFunc->IsGetter() && scriptFunc->IsSetter()));
    auto const *owner = util::Helpers::GetContainingTypeDeclaration(node);
    bool const isInterfaceMember = owner != nullptr && owner->IsTSInterfaceDeclaration();

    // NOTE: aszilagyi. make it correctly check for open function not have body
    if (!scriptFunc->HasBody() &&
        !node->HasAnyModifier(ir::ModifierFlags::ABSTRACT | ir::ModifierFlags::NATIVE | ir::ModifierFlags::DECLARE) &&
        !isInterfaceMember) {
        checker->LogError(diagnostic::FUNCTION_WITHOUT_BODY, {}, scriptFunc->Start());
        return returnErrorType();
    }

    if (CheckReturnTypeNecessity(node) && scriptFunc->ReturnTypeAnnotation() == nullptr) {
        checker->LogError(diagnostic::MISSING_RETURN_TYPE, {}, scriptFunc->Start());
        return returnErrorType();
    }

    if (node->TsType() == nullptr) {
        node->SetTsType(checker::BuildMethodSignature(checker, node));
    }

    if (node->TsType() != nullptr && node->TsType()->IsTypeError()) {
        return node->TsType();
    }

    CheckMethodModifiers(checker, node);
    CheckAsyncFunctionReturnType(checker, scriptFunc);
    DoBodyTypeChecking(checker, node, scriptFunc);
    CheckPredefinedMethodReturnType(checker, scriptFunc);
    if (node->TsType()->IsTypeError()) {
        return node->TsType();
    }

    auto *type = CheckMethodDefinitionHelper(checker, node);
    CheckOverloadOrder(checker, type);
    return type;
}

static void CheckMethodModifiers(Checker *checker, ir::MethodDefinition *node)
{
    auto const notValidInAbstract = ir::ModifierFlags::NATIVE | ir::ModifierFlags::PRIVATE |
                                    ir::ModifierFlags::OVERRIDE | ir::ModifierFlags::FINAL | ir::ModifierFlags::STATIC;

    if (node->HasAnyModifier(ir::ModifierFlags::ABSTRACT) && (node->Modifiers() & notValidInAbstract) != 0U) {
        checker->LogError(diagnostic::ABSTRACT_METHOD_INVALID_MODIFIER, {}, node->Start());
        node->SetTsType(checker->GlobalTypeError());
        return;
    }

    auto const *owner = util::Helpers::GetContainingTypeDeclaration(node);
    bool const abstractOwner =
        owner != nullptr && (owner->IsTSInterfaceDeclaration() || owner->HasAnyModifier(ir::ModifierFlags::ABSTRACT));
    if ((node->HasAnyModifier(ir::ModifierFlags::ABSTRACT) ||
         (!node->Function()->HasBody() &&
          !node->HasAnyModifier(ir::ModifierFlags::NATIVE | ir::ModifierFlags::DECLARE))) &&
        !abstractOwner) {
        checker->LogError(diagnostic::ABSTRACT_IN_CONCRETE, {}, node->Start());
        node->SetTsType(checker->GlobalTypeError());
    }

    auto const notValidInFinal = ir::ModifierFlags::ABSTRACT | ir::ModifierFlags::STATIC;

    if (node->HasAnyModifier(ir::ModifierFlags::FINAL) && (node->Modifiers() & notValidInFinal) != 0U) {
        checker->LogError(diagnostic::FINAL_METHOD_INVALID_MODIFIER, {}, node->Start());
        node->SetTsType(checker->GlobalTypeError());
    }

    auto const notValidInStatic = ir::ModifierFlags::ABSTRACT | ir::ModifierFlags::FINAL | ir::ModifierFlags::OVERRIDE;

    if (node->HasAnyModifier(ir::ModifierFlags::STATIC) && (node->Modifiers() & notValidInStatic) != 0U) {
        checker->LogError(diagnostic::STATIC_METHOD_INVALID_MODIFIER, {}, node->Start());
        node->SetTsType(checker->GlobalTypeError());
    }
}

static void CheckDuplicationInOverloadDeclaration(Checker *const checker, ir::OverloadDeclaration *const node)
{
    auto overloadedNameSet = ArenaSet<std::string>(checker->Allocator()->Adapter());
    for (ir::Expression *const overloadedName : node->OverloadedList()) {
        bool isQualifiedName = true;
        std::function<std::string(ir::Expression *const)> getFullOverloadedName =
            [&isQualifiedName, &getFullOverloadedName](ir::Expression *const expr) -> std::string {
            if (!isQualifiedName) {
                return "";
            }
            if (expr->IsIdentifier()) {
                return expr->AsIdentifier()->Name().Mutf8();
            }
            if (expr->IsMemberExpression()) {
                return getFullOverloadedName(expr->AsMemberExpression()->Object()) + "." +
                       getFullOverloadedName(expr->AsMemberExpression()->Property());
            }
            isQualifiedName = false;
            return "";
        };
        std::string fullOverloadedName = getFullOverloadedName(overloadedName);
        if (!isQualifiedName) {
            continue;
        }
        if (overloadedNameSet.find(fullOverloadedName) != overloadedNameSet.end()) {
            checker->LogError(diagnostic::DUPLICATE_OVERLOADED_NAME, overloadedName->Start());
            continue;
        }
        overloadedNameSet.insert(fullOverloadedName);
    }
}

static void CheckOverloadSameNameMethod(Checker *const checker, ir::OverloadDeclaration *const overloadDecl)
{
    Type *objectType;
    if (overloadDecl->Parent()->IsClassDefinition()) {
        auto *declaration = overloadDecl->Parent()->AsClassDefinition();
        objectType = declaration->TsType() != nullptr ? declaration->TsType()
                                                     : checker->BuildBasicClassProperties(declaration);
    } else {
        auto *declaration = overloadDecl->Parent()->Parent()->AsTSInterfaceDeclaration();
        objectType = checker->GetTypeOfVariable(declaration->Id()->Variable());
    }
    if (!objectType->IsObjectType()) {
        return;
    }

    if (!overloadDecl->IsClassMethodOverloadDeclaration() && !overloadDecl->IsFunctionOverloadDeclaration() &&
        !overloadDecl->IsInterfaceMethodOverloadDeclaration()) {
        return;
    }

    PropertySearchFlags searchFlags = PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION |
                                      (overloadDecl->HasAnyModifier(ir::ModifierFlags::STATIC) || overloadDecl->IsFunctionOverloadDeclaration()
                                           ? PropertySearchFlags::SEARCH_STATIC_METHOD
                                           : PropertySearchFlags::SEARCH_INSTANCE_METHOD);
    if (!overloadDecl->HasAnyModifier(ir::ModifierFlags::STATIC) && overloadDecl->IsClassMethodOverloadDeclaration()) {
        searchFlags |= PropertySearchFlags::SEARCH_IN_INTERFACES | PropertySearchFlags::SEARCH_IN_BASE;
    }
    auto *sameNameMethod = objectType->AsObjectType()->GetProperty(checker, overloadDecl->Id()->Name(), searchFlags);
    if (sameNameMethod == nullptr) {
        return;
    }

    auto *methodOwner = static_cast<checker::ObjectType *>(nullptr);
    if (sameNameMethod->TsType() != nullptr && sameNameMethod->TsType()->IsMethodType() &&
        !sameNameMethod->TsType()->AsMethodType()->CallSignatures().empty()) {
        methodOwner = sameNameMethod->TsType()->AsMethodType()->CallSignatures().front()->Owner();
        if (sameNameMethod->HasFlag(varbinder::VariableFlags::PRIVATE) && methodOwner != objectType->AsObjectType()) {
            return;
        }
    }

    auto serachName = overloadDecl->Id()->Name().Mutf8();
    auto hasSameNameMethod =
        std::find_if(overloadDecl->OverloadedList().begin(), overloadDecl->OverloadedList().end(),
                     [serachName](ir::Expression *overloadId) {
                         return overloadId->IsIdentifier() && overloadId->AsIdentifier()->Name().Is(serachName);
                     });
    if (hasSameNameMethod == overloadDecl->OverloadedList().end()) {
        checker->LogError(diagnostic::OVERLOAD_SAME_NAME_METHOD, {serachName}, overloadDecl->Start());
    }
}

checker::Type *NodeChecker::Check(ir::OverloadDeclaration *node)
{
    Checker *checker = GetChecker();
    ES2PANDA_ASSERT(node != nullptr);
    ES2PANDA_ASSERT(node->Key());

    CheckDuplicationInOverloadDeclaration(checker, node);
    CheckOverloadSameNameMethod(checker, node);

    if (node->IsConstructorOverloadDeclaration()) {
        ES2PANDA_ASSERT(node->Parent()->IsClassDefinition());
        checker->CheckConstructorOverloadDeclaration(checker, node);
    } else if (node->IsFunctionOverloadDeclaration()) {
        ES2PANDA_ASSERT(
            node->Parent()->IsClassDefinition() &&
            (compiler::HasGlobalClassParent(node) || node->Parent()->AsClassDefinition()->IsNamespaceTransformed()));
        checker->CheckFunctionOverloadDeclaration(checker, node);
    } else if (node->IsClassMethodOverloadDeclaration()) {
        ES2PANDA_ASSERT(node->Parent()->IsClassDefinition());
        checker->CheckClassMethodOverloadDeclaration(checker, node);
    } else if (node->IsInterfaceMethodOverloadDeclaration()) {
        ES2PANDA_ASSERT(node->Parent()->Parent()->IsTSInterfaceDeclaration());
        checker->CheckInterfaceMethodOverloadDeclaration(checker, node);
    }

    auto *type = checker->CreateSyntheticTypeFromOverload(node->Id()->Variable());
    CheckOverloadOrder(checker, type, node->Id()->Start());
    return type;
}

checker::Type *NodeChecker::Check([[maybe_unused]] ir::Property *expr)
{
    Checker *checker = GetChecker();
    return checker->GlobalTypeError();
}

static ir::SpreadElement::ResolvedSpreadKind GetResolvedSpreadKind(Checker *checker, Type *type)
{
    auto *const normalizedType = checker->NormalizeSpreadType(type);
    if (normalizedType->IsTypeError()) {
        return ir::SpreadElement::ResolvedSpreadKind::INVALID;
    }

    if (normalizedType->IsTupleType()) {
        return ir::SpreadElement::ResolvedSpreadKind::TUPLE;
    }

    if (normalizedType->IsUnionType()) {
        return ir::SpreadElement::ResolvedSpreadKind::ITERABLE;
    }

    if (normalizedType->IsStringType() || util::Helpers::IsArrayType(normalizedType)) {
        return ir::SpreadElement::ResolvedSpreadKind::INDEXABLE;
    }

    return ir::SpreadElement::ResolvedSpreadKind::ITERABLE;
}

static void SetResolvedSpread(Checker *checker, ir::SpreadElement *expr, Type *sourceType)
{
    auto const kind = GetResolvedSpreadKind(checker, sourceType);
    auto *const elementType = kind == ir::SpreadElement::ResolvedSpreadKind::INVALID
                                  ? checker->GlobalTypeError()
                                  : checker->GetElementTypeOfSpreadType(sourceType, expr);
    expr->SetResolvedSpread(kind, sourceType, elementType);
}

checker::Type *NodeChecker::Check(ir::SpreadElement *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() != nullptr) {
        if (expr->GetResolvedSpreadKind() == ir::SpreadElement::ResolvedSpreadKind::INVALID &&
            checker->IsValidSpreadType(expr->TsType(), expr)) {
            SetResolvedSpread(checker, expr, expr->TsType());
        }
        return expr->TsType();
    }

    if (expr->PreferredType() != nullptr) {
        expr->Argument()->SetPreferredType(expr->PreferredType());
    }

    auto const exprType = checker->Analyzer().CheckNode(expr->Argument());
    if (!checker->IsValidSpreadType(exprType, expr)) {
        if (!exprType->IsTypeError()) {
            // Don't duplicate error messages for the same error
            checker->LogError(diagnostic::SPREAD_OF_INVALID_TYPE, {exprType}, expr->Start());
        }
        expr->SetResolvedSpread(ir::SpreadElement::ResolvedSpreadKind::INVALID, checker->GlobalTypeError(),
                                checker->GlobalTypeError());
        return checker->InvalidateType(expr);
    }

    SetResolvedSpread(checker, expr, exprType);
    return expr->SetTsType(exprType);
}

checker::Type *NodeChecker::Check(ir::TemplateElement *expr)
{
    Checker *checker = GetChecker();
    expr->SetTsType(checker->CreateStringLiteralType(expr->Raw()));
    return expr->TsType();
}

checker::Type *NodeChecker::Check(ir::ClassLiteral *expr)
{
    Checker *checker = GetChecker();
    auto *const literal = expr->Expr();

    checker->LogError(diagnostic::UNSUPPORTED_CLASS_LITERAL, {}, literal->Start());
    expr->SetTsType(checker->GlobalTypeError());
    return expr->TsType();
}

checker::Type *NodeChecker::Check([[maybe_unused]] ir::IntrinsicNode *node)
{
    auto *checker = GetChecker();
    if (auto *info = ir::GetIntrinsicInfoFor(node); LIKELY(info != nullptr)) {
        return info->Check(checker, node);
    }
    checker->LogError(diagnostic::INVALID_INTRINSIC, {}, node->Start());
    return node->SetTsType(checker->GlobalTypeError());
}

checker::Type *NodeChecker::Check(ir::FunctionType *node)
{
    if (node->TsType() != nullptr) {
        return node->TsType();
    }
    Checker *checker = GetChecker();
    checker->CheckAnnotations(node);
    checker->CheckFunctionSignatureAnnotations(node->Params(), node->TypeParams(), node->ReturnType());

    auto *signatureInfo = checker::ComposeSignatureInfo(checker, node->TypeParams(), node->Params());
    if (signatureInfo == nullptr) {
        ES2PANDA_ASSERT(GetChecker()->IsAnyError());
        return node->SetTsType(checker->GlobalTypeError());
    }
    auto *returnType = node->IsExtensionFunction() && node->ReturnType()->IsTSThisType()
                           ? signatureInfo->params.front()->TsType()
                           : checker::ComposeReturnType(checker, node->ReturnType(), node->HasAnyModifier(ir::ModifierFlags::ASYNC));

    auto *const signature =
        checker->CreateSignature(signatureInfo, returnType, node->Flags(), node->IsExtensionFunction(),
                                 util::Helpers::GetContainingObjectType(node));
    if (signature == nullptr) {  // #23134
        ES2PANDA_ASSERT(GetChecker()->IsAnyError());
        return node->SetTsType(checker->GlobalTypeError());
    }

    return node->SetTsType(checker->CreateArrowType(signature));
}

static Signature const *ValidateParameterlessConstructor(Checker *checker, Signature const *signature,
                                                   const lexer::SourcePosition &pos, bool throwError)
{
    if (signature->MinArgCount() != 0) {
        if (throwError) {
            checker->LogError(diagnostic::NO_SUCH_PARAMLESS_CTOR_2, {signature->MinArgCount()}, pos);
        }
        return nullptr;
    }
    return signature;
}

static Signature const *CollectParameterlessConstructor(Checker *checker,
                                                        ArenaVector<Signature const *> const &signatures,
                                                        const lexer::SourcePosition &pos)
{
    // We are able to provide more specific error messages.
    bool throwError = signatures.size() == 1;
    for (auto *sig : signatures) {
        if (auto *concreteSig = ValidateParameterlessConstructor(checker, sig, pos, throwError);
            concreteSig != nullptr) {
            return concreteSig;
        }
    }
    checker->LogError(diagnostic::NO_SUCH_PARAMLESS_CTOR, {}, pos);
    return nullptr;
}

static bool CheckArrayClass(Checker *checker, Type *type, ir::Expression const *expr)
{
    if (!type->IsArrayType() || RuntimeTypeQuery(checker->Types()).HasKnownArrayClass(type->AsArrayType())) {
        return true;
    }
    checker->LogError(diagnostic::FIXED_ARRAY_ELEMENT_CLASS_UNKNOWN, {type}, expr->Start());
    return false;
}

static bool CheckRestArrayClass(Checker *checker, Signature const *signature, ir::Expression const *expr)
{
    return !signature->HasRestParameter() || !checker->IsCheckingSource() ||
           CheckArrayClass(checker, signature->RestVar()->TsType(), expr);
}

static bool CheckCallRestArrayClass(Checker *checker, Signature const *signature, ir::Expression const *call,
                                    ArenaVector<ir::Expression *> const &arguments, size_t implicitArguments = 0)
{
    if (!signature->HasRestParameter()) {
        return true;
    }
    if (signature->ArgCount() < implicitArguments) {
        return CheckRestArrayClass(checker, signature, call);
    }
    auto const prefix = signature->ArgCount() - implicitArguments;
    // LEGACY: collect<T>(...xs) packs the erased bound and may return an array of the wrong class.
    // Copying xs's class instead could reject writes through a wider rest parameter.
    if (arguments.size() > prefix &&
        std::all_of(arguments.begin() + prefix, arguments.end(), [](auto *arg) { return arg->IsSpreadElement(); })) {
        return true;
    }
    return CheckRestArrayClass(checker, signature, call);
}

static bool CheckUninitializedArrayElement(Checker *checker, ArrayType *array, ir::Expression const *expr)
{
    if (array->IsValueArray()) {
        return true;
    }
    auto *element = array->ElementType();
    auto *erased = EffectiveTypeQuery(checker).GetErasedType(element);
    if (!checker->Relation()->IsIdenticalTo(element, erased)) {
        checker->LogError(diagnostic::UNINITIALIZED_FIXED_ARRAY_ELEMENT,
                          {checker->GetNormalizedType(erased), element}, expr->Start());
        return false;
    }
    return true;
}

// A multidimensional resizable allocation constructs the innermost elements.
static void CheckDefaultArrayElement(Checker *checker, ir::NewMultiDimArrayInstanceExpression *expr, Type *elementType)
{
    if (elementType->IsObjectType()) {
        auto *calleeObj = elementType->AsObjectType();
        const auto flags = checker::ObjectFlags::ABSTRACT | checker::ObjectFlags::INTERFACE;
        if (!calleeObj->HasObjectFlag(flags)) {
            // A workaround check for new Interface[...] in test cases
            expr->SetSignature(CollectParameterlessConstructor(
                checker, calleeObj->ConstructSignatures(checker), expr->Start()));
            checker->ValidateSignatureAccessibility(calleeObj, expr->Signature(), expr);
        } else {
            checker->LogError(diagnostic::ABSTRACT_CLASS_AS_ARRAY_ELEMENT_TYPE, {}, expr->Start());
            return;
        }
    } else {
        if (!checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), elementType)) {
            checker->LogError(diagnostic::NON_SUPERTYPE_OF_UNDEFINED_AS_ARRAY_ELEMENT_TYPE, {},
                              expr->Start());
            return;
        }
    }
}

static checker::Type *CheckInstantiatedNewType(Checker *checker, ir::NewClassInstanceExpression *expr)
{
    auto calleeType = checker->Analyzer().CheckNode(expr->GetTypeRef());
    FORWARD_TYPE_ERROR(checker, calleeType, expr->GetTypeRef());

    if (calleeType->IsUnionType()) {
        return checker->TypeError(expr->GetTypeRef(), diagnostic::UNION_NONCONSTRUCTIBLE, expr->Start());
    }
    if (!ir::NewClassInstanceExpression::TypeIsAllowedForInstantiation(calleeType)) {
        return checker->TypeError(expr->GetTypeRef(), diagnostic::CALLEE_NONCONSTRUCTIBLE, {calleeType}, expr->Start());
    }
    if (!calleeType->IsObjectType()) {
        return checker->TypeError(expr->GetTypeRef(), diagnostic::EXPR_NONCONSTRUCTIBLE, {}, expr->Start());
    }

    auto calleeObj = calleeType->AsObjectType();
    if (calleeObj->HasObjectFlag(checker::ObjectFlags::ABSTRACT)) {
        checker->LogError(diagnostic::ABSTRACT_INSTANTIATION, {calleeObj->Name()}, expr->Start());
        return checker->GlobalTypeError();
    }

    if (calleeObj->HasObjectFlag(checker::ObjectFlags::INTERFACE)) {
        checker->LogError(diagnostic::INTERFACE_INSTANTIATION, {calleeObj->Name()}, expr->Start());
        return checker->GlobalTypeError();
    }

    if (calleeObj->IsRequired()) {
        checker->LogError(diagnostic::NONLITERAL_INSTANTIATION, {}, expr->GetTypeRef()->Start());
        return checker->GlobalTypeError();
    }

    return calleeType;
}

Type *CheckConstructorInvocation(Checker *checker, ir::NewClassInstanceExpression *expr, ObjectType *calleeObj)
{
    expr->SetTsType(calleeObj);

    if (calleeObj->IsResizableArrayType() && expr->GetArguments().size() == 2U &&
        expr->GetArguments()[1]->IsArrowFunctionExpression()) {
        expr->GetArguments()[1]->SetPreferredType(calleeObj->AsResizableArrayType()->ElementType());
        if (!checker->ValidateResizableArrayDimension(expr->GetArguments()[0])) {
            return checker->InvalidateType(expr);
        }
    }

    auto *signature = checker->ResolveConstructExpression(calleeObj, expr);

    if (signature == nullptr) {
        return checker->InvalidateType(expr);
    }

    if (!CheckCallRestArrayClass(checker, signature, expr, expr->GetArguments())) {
        return checker->InvalidateType(expr);
    }

    checker->ValidateSignatureAccessibility(calleeObj, signature, expr);

    expr->SetSignature(signature);

    return expr->TsType();
}

checker::Type *NodeChecker::Check(ir::NewClassInstanceExpression *expr)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    Checker *checker = GetChecker();

    checker->Analyzer().CheckNode(expr->GetTypeRef());
    auto *type = expr->GetTypeRef()->TsType();

    if (type != nullptr && type->IsArrayType()) {
        if (expr->GetArguments().empty()) {
            checker->LogError(diagnostic::MISSING_ARRAY_SIZE, {checker::TypePrinter::ToString(type)}, expr->Start());
            return expr->SetTsType(checker->GlobalTypeError());
        }
        if (expr->GetArguments().size() > 1) {
            expr->GetArguments()[1]->SetPreferredType(type->AsArrayType()->ElementType());
        }
        for (auto arg : expr->GetArguments()) {
            checker->Analyzer().CheckNode(arg);
        }
        bool validSize = checker->ValidateArrayIndex(expr->GetArguments()[0], true);
        if (expr->GetArguments().size() > 2U) {
            checker->LogError(diagnostic::PARAM_COUNT_MISMATCH, {2U, expr->GetArguments().size()}, expr->Start());
            return checker->InvalidateType(expr);
        }
        if (!validSize || !CheckArrayClass(checker, type, expr)) {
            return checker->InvalidateType(expr);
        }
        if (expr->GetArguments().size() == 1U) {
            if (!CheckUninitializedArrayElement(checker, type->AsArrayType(), expr)) {
                return checker->InvalidateType(expr);
            }
        } else {
            auto *value = expr->GetArguments()[1];
            FORWARD_TYPE_ERROR(checker, value->TsType(), expr);
            auto *element = type->AsArrayType()->ElementType();
            AssignmentContext assignment(checker->Relation(), value, value->TsType(), element, value->Start(),
                                         {{diagnostic::INVALID_ASSIGNMNENT, {value->TsType(), element}}});
            if (!assignment.IsAssignable()) {
                return checker->InvalidateType(expr);
            }
        }
        expr->SetTsType(type);
        checker->CreateBuiltinArraySignature(expr->TsType()->AsArrayType(), 1);
        return type;
    }
    auto *calleeType = CheckInstantiatedNewType(checker, expr);
    FORWARD_TYPE_ERROR(checker, calleeType, expr);

    return CheckConstructorInvocation(checker, expr, calleeType->AsObjectType());
}

checker::Type *NodeChecker::Check(ir::NewMultiDimArrayInstanceExpression *expr)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }
    Checker *checker = GetChecker();

    auto *elementType = checker::TypeResolver(checker).Resolve(expr->TypeReference());
    CheckDefaultArrayElement(checker, expr, elementType);
    std::size_t dimensionIndex = 1U;
    for (auto *dim : expr->Dimensions()) {
        checker->ValidateResizableArrayDimension(dim, dimensionIndex++);
    }
    expr->SetTsType(checker->CreateMultiDimResizableArrayType(elementType, expr->Dimensions().size()));
    return expr->TsType();
}

checker::Type *NodeChecker::Check([[maybe_unused]] ir::PackageDeclaration *st)
{
    return nullptr;
}

checker::Type *NodeChecker::Check(ir::ParameterExpression *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }
    ASSERT_PRINT(expr->Initializer() == nullptr, "default parameter was not lowered");

    if (expr->Ident()->TsType() != nullptr) {
        expr->SetTsType(expr->Ident()->TsType());
    } else if (expr->IsRestParameter()) {
        expr->SetTsType(checker->Analyzer().CheckNode(expr->RestParameter()));
    } else {
        expr->SetTsType(checker->Analyzer().CheckNode(expr->Ident()));
    }
    ES2PANDA_ASSERT(!expr->IsOptional() ||
                    checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), expr->TsType()));
    return expr->TsType();
}

checker::Type *NodeChecker::Check([[maybe_unused]] ir::PrimitiveType *node)
{
    Checker *checker = GetChecker();
    return checker::TypeResolver(checker).Resolve(node);
}

checker::Type *NodeChecker::Check(ir::StructDeclaration *node)
{
    ES2PANDA_ASSERT(GetChecker()->IsAnyError());
    Checker *checker = GetChecker();
    checker->Analyzer().CheckNode(node->Definition());
    return nullptr;
}

checker::Type *NodeChecker::Check(ir::TypeReference *node)
{
    Checker *checker = GetChecker();
    checker->CheckAnnotations(node);
    return checker::TypeResolver(checker).Resolve(node);
}

checker::Type *NodeChecker::Check(ir::TypeReferencePart *node)
{
    Checker *checker = GetChecker();
    return checker::TypeResolver(checker).Resolve(node);
}

checker::Type *NodeChecker::Check(ir::NonNullishTypeNode *node)
{
    if (node->TsType() != nullptr) {
        return node->TsType();
    }
    Checker *checker = GetChecker();
    return node->SetTsType(checker->GetNonNullishType(checker->Analyzer().CheckNode(node->GetTypeNode())));
}

checker::Type *NodeChecker::Check([[maybe_unused]] ir::NullType *node)
{
    Checker *checker = GetChecker();
    checker->CheckAnnotations(node);
    return node->SetTsType(checker->GlobalNullType());
}

checker::Type *NodeChecker::Check([[maybe_unused]] ir::UndefinedType *node)
{
    Checker *checker = GetChecker();
    checker->CheckAnnotations(node);
    return node->SetTsType(checker->GlobalUndefinedType());
}

checker::Type *NodeChecker::Check(ir::StringLiteralType *node)
{
    Checker *checker = GetChecker();
    checker->CheckAnnotations(node);
    return checker::TypeResolver(checker).Resolve(node);
}

checker::Type *NodeChecker::Check(ir::KeyofType *node)
{
    Checker *checker = GetChecker();
    return checker::TypeResolver(checker).Resolve(node);
}

// compile methods for EXPRESSIONS in alphabetical order

static void AddSpreadElementTypes(Checker *checker, ir::SpreadElement *const element,
                                  std::vector<std::pair<Type *, ir::Expression *>> &elementTypes)
{
    Type *const spreadType = checker->Analyzer().CheckNode(element);

    if (spreadType->IsTypeError()) {
        // error recovery
        return;
    }

    Type *const spreadArgumentType = element->Argument()->TsType();

    if (spreadArgumentType->IsTupleType()) {
        for (Type *type : spreadArgumentType->AsTupleType()->GetTupleTypesList()) {
            elementTypes.emplace_back(type, element);
        }
    } else {
        elementTypes.emplace_back(checker->GetElementTypeOfSpreadType(spreadArgumentType, element), element);
    }
}

static bool ValidArrayExprSizeForTupleSize(Checker *checker, Type *possibleTupleType, ir::Expression *possibleArrayExpr)
{
    if (!possibleArrayExpr->IsArrayExpression() || !possibleTupleType->IsTupleType()) {
        return true;
    }

    return checker->IsArrayExprSizeValidForTuple(possibleArrayExpr->AsArrayExpression(),
                                                 possibleTupleType->AsTupleType());
}

static std::vector<std::pair<Type *, ir::Expression *>> GetElementTypes(Checker *checker, ir::ArrayExpression *expr)
{
    std::vector<std::pair<Type *, ir::Expression *>> elementTypes {};

    auto *const exprPreferredType = expr->PreferredType();
    auto *const exprTupleType = exprPreferredType->IsTupleType() ? exprPreferredType->AsTupleType() : nullptr;
    checker::Type *elemPreferredType =
        exprPreferredType->IsTupleType() ? nullptr : checker->GetElementTypeOfArray(exprPreferredType);

    for (auto *element : expr->Elements()) {
        if (element->IsSpreadElement()) {
            element->SetPreferredType(exprPreferredType);
            AddSpreadElementTypes(checker, element->AsSpreadElement(), elementTypes);
            continue;
        }

        if (exprTupleType != nullptr) {
            auto idx = elementTypes.size();
            if (idx >= exprTupleType->GetTupleSize() ||
                !ValidArrayExprSizeForTupleSize(checker, exprTupleType->GetTypeAtIndex(idx), element)) {
                elementTypes.emplace_back(element->SetTsType(checker->GlobalTypeError()), element);
                continue;
            }
            elemPreferredType = exprTupleType->GetTypeAtIndex(idx);
        }

        element->SetPreferredType(elemPreferredType);
        elementTypes.emplace_back(checker->Analyzer().CheckNode(element), element);
    }

    return elementTypes;
}

static bool CheckElement(Checker *checker, Type *const preferredType,
                         std::vector<std::pair<Type *, ir::Expression *>> const &arrayExprElementTypes, std::size_t idx)
{
    auto [elementType, currentElement] = arrayExprElementTypes[idx];

    if (elementType->IsTypeError()) {
        return true;
    }

    if (preferredType->IsTupleType()) {
        const auto *const tupleType = preferredType->AsTupleType();
        if (tupleType->GetTupleSize() != arrayExprElementTypes.size()) {
            return false;
        }

        auto *const compareType = tupleType->GetTypeAtIndex(idx);
        if (compareType == nullptr) {
            checker->LogError(diagnostic::TUPLE_SIZE_MISMATCH, {tupleType->GetTupleSize()}, currentElement->Start());
            return false;
        }

        auto ctx = AssignmentContext(checker->Relation(), currentElement, elementType, compareType,
                                     currentElement->Start(), {{diagnostic::TUPLE_UNASSIGNABLE_ARRAY, {idx}}});
        return ctx.IsAssignable();
    }

    auto *targetType = checker->GetElementTypeOfArray(preferredType);
    auto ctx = AssignmentContext(checker->Relation(), currentElement, elementType, targetType, currentElement->Start(),
                                 {{diagnostic::ARRAY_ELEMENT_INIT_TYPE_INCOMPAT, {idx, elementType, targetType}}});
    return ctx.IsAssignable();
}

static Type *InferPreferredTypeFromElements(Checker *checker, ir::ArrayExpression *arrayExpr)
{
    std::vector<Type *> arrayExpressionElementTypes;
    for (auto *const element : arrayExpr->Elements()) {
        auto *elementType = *checker->Analyzer().CheckNode(element);
        if (element->IsSpreadElement() && elementType->IsTupleType()) {
            for (auto *typeFromTuple : elementType->AsTupleType()->GetTupleTypesList()) {
                arrayExpressionElementTypes.emplace_back(typeFromTuple);
            }

            continue;
        }

        if (element->IsSpreadElement()) {
            elementType = checker->GetElementTypeOfSpreadType(elementType, element);
        }

        arrayExpressionElementTypes.emplace_back(elementType);
    }

    // NOTE (smartin): optimize element access on constant array expressions (note is here, because the constant value
    // will be present on the type)
    auto *un = checker::CreateUnionType(checker, std::move(arrayExpressionElementTypes));
    return checker->CreateResizableArrayType(checker->WidenStringLiterals(checker->GetNormalizedType(un)));
}

static bool CheckArrayExpressionElements(Checker *checker, ir::ArrayExpression *arrayExpr)
{
    const std::vector<std::pair<Type *, ir::Expression *>> arrayExprElementTypes = GetElementTypes(checker, arrayExpr);

    bool allElementsAssignable = !std::any_of(arrayExprElementTypes.begin(), arrayExprElementTypes.end(),
                                              [](auto &pair) { return pair.first->IsTypeError(); });

    for (std::size_t idx = 0; idx < arrayExprElementTypes.size(); ++idx) {
        allElementsAssignable &= CheckElement(checker, arrayExpr->PreferredType(), arrayExprElementTypes, idx);
    }

    return allElementsAssignable;
}

static Type *GetAppropriatePreferredType(Type *originalType, std::function<bool(Type *)> const &predicate)
{
    if (originalType == nullptr) {
        return nullptr;
    }

    while (originalType->IsTypeAliasType()) {
        if (predicate(originalType)) {
            return originalType;
        }
        auto *targetType = originalType->AsTypeAliasType()->GetTargetType();
        if (targetType == nullptr) {
            return nullptr;
        }
        originalType = targetType;
    }

    if (originalType->IsTypeParameter()) {
        return GetAppropriatePreferredType(originalType->AsTypeParameter()->GetConstraintType(), predicate);
    }

    if (predicate(originalType)) {
        return originalType;
    }

    if (!originalType->IsUnionType()) {
        return nullptr;
    }

    Type *preferredType = nullptr;
    for (Type *type : originalType->AsUnionType()->ConstituentTypes()) {
        while (type->IsTypeAliasType()) {
            auto *targetType = type->AsTypeAliasType()->GetTargetType();
            if (targetType == nullptr) {
                type = nullptr;
                break;
            }
            type = targetType;
        }
        if (type != nullptr && predicate(type)) {
            if (preferredType != nullptr) {
                return nullptr;  // ambiguity
            }
            preferredType = type;
        }
    }
    return preferredType;
}

static bool CheckArrayLiteralCandidate(Checker *checker, ir::ArrayExpression *literal, Type *candidate)
{
    auto &analyzer = checker->Analyzer();
    FlowScope trial(analyzer, analyzer.State().ForkForTrial());
    ArgumentInferenceScope::Trial conversions(analyzer);
    InferMatchContext diagnostics(checker, util::DiagnosticType::SEMANTIC, literal->Range(), false);
    literal->SetPreferredType(candidate);
    bool valid = CheckArrayClass(checker, candidate, literal) &&
                 ValidArrayExprSizeForTupleSize(checker, candidate, literal) &&
                 CheckArrayExpressionElements(checker, literal) && diagnostics.ValidMatchStatus();
    diagnostics.Discard();
    DiscardExpressionTrial(checker, literal);
    return valid;
}

static Type *SelectPreferredTypeForLiteral(Checker *checker, ir::ArrayExpression *literal, UnionType *context)
{
    Type *match = nullptr;
    for (auto *candidate : context->ConstituentTypes()) {
        if ((!candidate->IsArrayType() && !candidate->IsResizableArrayType() && !candidate->IsTupleType()) ||
            !CheckArrayLiteralCandidate(checker, literal, candidate)) {
            continue;
        }
        if (match != nullptr) {
            // Readonly restricts access after construction. Both alternatives
            // request the same elements and storage if only that view differs.
            if (match->HasTypeFlag(TypeFlag::READONLY) != candidate->HasTypeFlag(TypeFlag::READONLY)) {
                auto *writable = match->HasTypeFlag(TypeFlag::READONLY) ? candidate : match;
                auto *readonly = writable == candidate ? match : candidate;
                if (checker->Relation()->IsIdenticalTo(checker->GetReadonlyType(writable), readonly)) {
                    match = writable;
                    continue;
                }
            }
            checker->LogError(diagnostic::AMBIGUOUS_ARRAY_LITERAL_TYPE, {match, candidate}, literal->Start());
            return nullptr;
        }
        match = candidate;
    }
    return match;
}

static Type *GetPreferredTypeFromArraySupertypes(Checker *checker, Type *originalType)
{
    if (originalType == nullptr || !originalType->IsObjectType() ||
        originalType->AsObjectType()->TypeArguments().empty()) {
        return nullptr;
    }
    auto *arrayType = checker->CreateResizableArrayType(originalType->AsObjectType()->TypeArguments().front());
    if (checker->Relation()->IsSubtypeOf(arrayType, originalType->AsObjectType())) {
        return arrayType;
    }
    return nullptr;
}

static Type *ExtractArrayPreferredType(Checker *checker, ir::ArrayExpression *expr)
{
    Type *preferredType = GetPreferredTypeFromArraySupertypes(checker, expr->PreferredType());

    if (preferredType == nullptr) {
        preferredType = GetAppropriatePreferredType(expr->PreferredType(), &Type::IsAnyArrayOrTupleType);
    }

    if (expr->PreferredType() != nullptr && expr->PreferredType()->IsUnionType()) {
        if (auto *picked = SelectPreferredTypeForLiteral(checker, expr, expr->PreferredType()->AsUnionType())) {
            preferredType = picked;
            expr->SetPreferredType(preferredType);
        }
    }

    if (preferredType != nullptr && preferredType->IsReadonlyArrayType()) {
        const auto elementType = preferredType->AsObjectType()->TypeArguments().front();
        preferredType = checker->CreateResizableArrayType(elementType);
    }

    return preferredType;
}

static Type *ResolvePreferredTypeForArrayLiteral(Checker *checker, ir::ArrayExpression *expr)
{
    Type *preferredType = ExtractArrayPreferredType(checker, expr);

    if (!IsArrayExpressionValidInitializerForType(checker, preferredType)) {
        checker->LogError(diagnostic::UNEXPECTED_ARRAY, {expr->PreferredType()}, expr->Start());
        return checker->InvalidateType(expr);
    }

    if (!expr->Elements().empty()) {
        if (preferredType == nullptr || checker->Relation()->IsSubtypeOf(checker->GlobalObjectType(), preferredType) ||
            checker->Analyzer().ContainsInferenceParameter(preferredType)) {
            preferredType = InferPreferredTypeFromElements(checker, expr);
        }

        expr->SetPreferredType(preferredType);
    }

    if (preferredType == nullptr) {
        return checker->TypeError(expr, diagnostic::UNRESOLVABLE_ARRAY, expr->Start());
    }

    if (!CheckArrayClass(checker, preferredType, expr)) {
        return checker->InvalidateType(expr);
    }
    return preferredType;
}

checker::Type *NodeChecker::Check(ir::ArrayExpression *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    Type *preferredType = ResolvePreferredTypeForArrayLiteral(checker, expr);
    if (preferredType->IsTypeError()) {
        return preferredType;
    }

    if (!ValidArrayExprSizeForTupleSize(checker, preferredType, expr) ||
        (!expr->Elements().empty() && !CheckArrayExpressionElements(checker, expr))) {
        return checker->InvalidateType(expr);
    }

    expr->SetTsType(preferredType);
    ES2PANDA_ASSERT(preferredType->IsResizableArrayType() || preferredType->IsTupleType() ||
                    preferredType->IsArrayType());
    return expr->TsType();
}

static Type *GetPreferredTypeFromPromiseSupertypes(Checker *checker, Type *originalType)
{
    /*
     * NOTE(knazarov): Emulate first step of intersection - try to match the type by constructing the
     * Promise<T> with the same type argument as originalType and check their compatibility;
     */
    const auto promiseTypeArgCount = checker->GlobalBuiltinPromiseType()->TypeArguments().size();
    if (originalType == nullptr || !originalType->IsObjectType() ||
        originalType->AsObjectType()->TypeArguments().size() != promiseTypeArgCount) {
        return nullptr;
    }
    const auto promiseType = checker->CreatePromiseOf(originalType->AsObjectType()->TypeArguments().front());
    if (!checker->Relation()->IsSubtypeOf(promiseType, originalType->AsObjectType())) {
        return nullptr;
    }
    return promiseType;
}

static Type *ExtractAsyncFunctionPreferredReturnType(Checker *checker, Type *origType)
{
    ES2PANDA_ASSERT(checker);
    ES2PANDA_ASSERT(origType);

    while (origType->IsTypeAliasType()) {
        origType = origType->AsTypeAliasType()->GetTargetType();
    }

    const auto preferredPromiseType = GetPreferredTypeFromPromiseSupertypes(checker, origType);
    if (preferredPromiseType != nullptr) {
        return preferredPromiseType;
    }

    return GetAppropriatePreferredType(origType, [&](Type *t) { return checker->IsPromiseType(t); });
}

static Type *PreferredAsyncReturnType(Checker *checker, Type *preferredType)
{
    if (preferredType->IsTypeError()) {
        return preferredType;
    }

    // if preferredType <: Promise<Any> -- return immediately;
    if (checker->IsPromiseType(preferredType)) {
        return preferredType;
    }

    // Try to first match the whole preferredType to a Promise type;
    Type *preferredReturnType = ExtractAsyncFunctionPreferredReturnType(checker, preferredType);
    if (preferredReturnType != nullptr) {
        return preferredReturnType;
    }
    // GetAppropriatePreferredType will fail in case of ambiguity, so we collect all candidates separately here to later
    // join them in a single union;
    if (preferredType->IsUnionType()) {
        std::vector<Type *> possibleReturnTypes = {};
        for (const auto &ct : preferredType->AsUnionType()->ConstituentTypes()) {
            auto candidate = ExtractAsyncFunctionPreferredReturnType(checker, ct);
            if (candidate) {
                possibleReturnTypes.push_back(candidate);
            }
        }
        if (!possibleReturnTypes.empty()) {
            return checker::CreateUnionType(checker, std::move(possibleReturnTypes));
        }
    }

    // If no candidates found -- return original preferred type and fail down the line;
    return preferredType;
}

static Type *ContextualLambdaParameterType(Checker *checker, Signature const *signature, size_t index, bool isRest)
{
    auto const &parameters = signature->Params();
    auto *rest = signature->RestVar();
    if (isRest) {
        return index == parameters.size() && rest != nullptr ? rest->TsType() : nullptr;
    }
    if (index < parameters.size()) {
        return parameters[index]->TsType();
    }
    if (rest == nullptr) {
        return nullptr;
    }
    auto *restType = rest->TsType();
    if (restType->IsTupleType()) {
        auto *tuple = restType->AsTupleType();
        auto offset = index - parameters.size();
        return offset < tuple->GetTupleSize() ? tuple->GetTypeAtIndex(offset) : nullptr;
    }
    return checker->GetElementTypeOfArray(restType);
}

static void ApplyLambdaContext(Checker *checker, ir::ScriptFunction *lambda, Signature const *signature)
{
    for (size_t i = 0; i < lambda->Params().size(); ++i) {
        if (!lambda->Params().at(i)->IsParameterExpression()) {
            checker->LogError(diagnostic::INVALID_LAMBDA_PARAMETER, lambda->Params().at(i)->Start());
            continue;
        }
        auto *const lambdaParam = lambda->Params().at(i)->AsParameterExpression()->Ident();
        if (lambdaParam->TypeAnnotation() == nullptr) {
            auto *type = ContextualLambdaParameterType(checker, signature, i,
                                                       lambda->Params()[i]->AsParameterExpression()->IsRestParameter());
            if (type != nullptr) {
                lambdaParam->Variable()->SetTsType(type);
                lambdaParam->SetTsType(type);
            }
        }
    }

    if (lambda->ReturnTypeAnnotation() == nullptr) {
        lambda->SetPreferredReturnType(signature->ReturnType());
        if (lambda->IsAsyncFunc()) {
            lambda->SetPreferredReturnType(PreferredAsyncReturnType(checker, lambda->GetPreferredReturnType()));
        }
    }
}

static void CheckArrowFunctionAfterSignatureBuild(checker::Checker *checker, ir::ArrowFunctionExpression *expr)
{
    if (expr->Function()->ReturnTypeAnnotation() != nullptr) {
        CheckAsyncFunctionReturnType(checker, expr->Function());
    }
    auto *header = expr->Function()->Signature();
    if (header != nullptr && header->IsExtensionFunction()) {
        CheckExtensionMethod(checker, expr->Function(), expr);
    }

    if (!expr->Function()->HasBody()) {
        return;
    }
    auto exits = CheckFunctionBody(checker, expr->Function());

    if (expr->Function()->ReturnTypeAnnotation() != nullptr || expr->Function()->Signature() == nullptr) {
        return;
    }
    ES2PANDA_ASSERT(expr->Function()->ReturnTypeAnnotation() == nullptr && expr->Function()->Signature() != nullptr);

    // A contextual result is an obligation, not proof that the body produces
    // such a value. Infer every unannotated arrow from its checked exits,
    // including empty bodies and bodies ending in a non-returning call.
    auto const *signature = expr->Function()->Signature();
    Type *computed = InferReturnTypeFromBody(checker, expr->Function(), exits);
    auto flags = signature->Flags();
    flags &= ~SignatureFlags::NEED_RETURN_TYPE;
    expr->Function()->SetSignature(signature->WithReturnType(computed)->WithFlags(flags));
    auto *operandType = GetReturnOperandType(checker, expr->Function(), computed);
    for (auto *statement : exits.returns) {
        ApplyReturnType(checker, statement, operandType);
    }
}

static bool TryInferPreferredType(ir::ArrowFunctionExpression *expr, checker::Type *preferredType, Checker *checker)
{
    ES2PANDA_ASSERT(preferredType->IsUnionType() || preferredType->IsArrowType());

    auto *call = expr->Parent()->IsCallExpression() ? expr->Parent()->AsCallExpression() : nullptr;
    bool const trailing = call != nullptr && call->TrailingLambda() == expr && !expr->Function()->HasReceiver();
    if (trailing && preferredType->IsUnionType()) {
        auto *withoutUndefined = checker->RemoveUndefinedType(preferredType);
        if (withoutUndefined->IsArrowType()) {
            preferredType = withoutUndefined;
        }
    }
    if (preferredType->IsArrowType()) {
        auto *context = preferredType->AsArrowType()->ArrowSignature();
        ApplyLambdaContext(checker, expr->Function(), context);
        auto *implicitReceiver = trailing && context->IsExtensionFunction() && !context->Params().empty()
                                     ? context->Params().front()
                                     : nullptr;
        checker::BuildFunctionSignature(checker, expr->Function(), implicitReceiver);
        CheckArrowFunctionAfterSignatureBuild(checker, expr);
        return true;
    }

    ES2PANDA_ASSERT(preferredType->IsUnionType());
    auto entry = checker->Analyzer().State();
    for (auto &ct : preferredType->AsUnionType()->ConstituentTypes()) {
        if (!ct->IsArrowType()) {
            continue;
        }
        ArgumentInferenceScope::Trial conversions(checker->Analyzer());
        InferMatchContext specificTypeMatchCtx(checker, util::DiagnosticType::SEMANTIC, expr->Range(), false);
        ApplyLambdaContext(checker, expr->Function(), ct->AsArrowType()->ArrowSignature());
        checker::BuildFunctionSignature(checker, expr->Function());
        CheckArrowFunctionAfterSignatureBuild(checker, expr);
        if (specificTypeMatchCtx.ValidMatchStatus()) {
            conversions.Commit();
            return true;
        }
        specificTypeMatchCtx.Discard();
        checker->Analyzer().DiscardUnreachableChecks(expr);
        expr->CleanCheckInformation();
        // Failed contextual alternatives own no executable exits or refinements.
        checker->Analyzer().State() = entry;
    }

    // Note: no matching preferred type, but the signature still need to be created.
    checker::BuildFunctionSignature(checker, expr->Function());
    return false;
}

ir::ScriptFunction const *FindExtensionReceiverFunction(ir::AstNode const *use)
{
    for (auto *owner = use->Parent(); owner != nullptr; owner = owner->Parent()) {
        if (owner->IsClassDefinition() || owner->IsTSInterfaceDeclaration()) {
            break;
        }
        if (!owner->IsScriptFunction()) {
            continue;
        }
        auto *function = owner->AsScriptFunction();
        auto const *expression = function->Parent();
        auto const *declaration = expression != nullptr ? expression->Parent() : nullptr;
        // Generated invocation methods can accept an extension receiver as
        // an argument. Their own `this` still denotes the generated object.
        bool const extensionMethod = declaration != nullptr && declaration->IsMethodDefinition() &&
                                     declaration->AsMethodDefinition()->IsExtensionMethod();
        auto *signature = function->Signature();
        bool const hasReceiver = function->HasReceiver() ||
                                 (signature != nullptr && signature->IsExtensionFunction() &&
                                  !signature->Params().empty());
        if ((function->IsArrow() || extensionMethod) && hasReceiver) {
            return function;
        }
        if (!function->IsArrow() || (declaration != nullptr && declaration->IsProperty() &&
                                     declaration->AsProperty()->IsMethod())) {
            break;
        }
    }
    return nullptr;
}

bool IsInstanceThis(ir::AstNode const *use)
{
    return use->IsThisExpression() && FindExtensionReceiverFunction(use) == nullptr;
}

static varbinder::Variable *ExtensionReceiverBinding(ir::ScriptFunction const *function)
{
    if (function->HasReceiver()) {
        return function->Params().front()->AsParameterExpression()->Variable();
    }
    return GetParameterBinding(function->Signature()->Params().front());
}

varbinder::Variable const *ReadBinding(ir::AstNode const *use)
{
    if (use->IsIdentifier()) {
        return use->AsIdentifier()->IsReference() ? use->Variable() : nullptr;
    }
    if (use->IsThisExpression()) {
        if (auto *function = FindExtensionReceiverFunction(use); function != nullptr) {
            return ExtensionReceiverBinding(function);
        }
    }
    return nullptr;
}

checker::Type *NodeChecker::Check(ir::ArrowFunctionExpression *expr)
{
    Checker *checker = GetChecker();
    checker->CheckAnnotations(expr);
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }
    checker::ScopeContext scopeCtx(checker, expr->Function()->Scope());

    auto const &incoming = checker->Analyzer().State().Facts();
    FlowFacts lambdaFacts {{}, incoming.conditions};
    auto *enclosing = util::Helpers::GetContainingFunction(expr);
    auto const *caller = incoming.types.empty() ? nullptr : CheckedOperations::BoundBody(checker, enclosing);
    FlowScope flow(checker->Analyzer());

    if (!incoming.types.empty()) {
        AssignedVariables captures;
        for (auto *variable : varbinder::FindCaptured(checker->Allocator(), expr)) {
            captures.insert(GetRefinementOrigin(checker, variable));
        }
        if (auto *receiver = FindExtensionReceiverFunction(expr); receiver != nullptr) {
            captures.insert(ExtensionReceiverBinding(receiver));
        }
        auto *call = DirectSynchronousCall(expr->Function());
        auto localSlot = [&](varbinder::Variable const *binding) {
            auto *declaration = binding->Declaration();
            auto *source = declaration->Node();
            return caller != nullptr && source != nullptr && !declaration->IsVarDecl() &&
                   !binding->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED) &&
                   util::Helpers::GetContainingFunction(source) == enclosing;
        };
        // For a lexical slot with no external writer, one walk after closure
        // creation finds the possible replacements in this activation.
        std::optional<AssignedVariables> futureWrites;
        if (call == nullptr && std::any_of(captures.begin(), captures.end(), [&](auto *binding) {
                return incoming.types.count(binding) != 0 && localSlot(binding) && caller->Assigns(binding);
            })) {
            futureWrites = caller->AssignmentsAfter(expr, FlowOperation::FUNCTION);
        }
        for (auto *binding : captures) {
            auto found = incoming.types.find(binding);
            if (found == incoming.types.end()) {
                continue;
            }
            bool const noLaterWrite = localSlot(binding) && futureWrites.has_value() &&
                                      futureWrites->count(nullptr) == 0 && futureWrites->count(binding) == 0;
            bool const stable = noLaterWrite || !CheckedOperations::MayBeReplaced(checker, binding, expr->Function());
            // A direct call enters the closure only after its arguments.
            if (stable && (call == nullptr || !FlowTypes::MayReplaceLocal(checker, call, binding, caller))) {
                lambdaFacts.types.emplace(*found);
            }
        }
    }
    checker->Analyzer().State().RestoreFlowFacts(std::move(lambdaFacts));

    bool bodyChecked = false;
    if (expr->PreferredType() != nullptr &&
        (expr->PreferredType()->IsArrowType() || expr->PreferredType()->IsUnionType())) {
        bodyChecked = TryInferPreferredType(expr, expr->PreferredType(), checker);
    } else {
        checker::BuildFunctionSignature(checker, expr->Function());
    }

    if (expr->Function()->Signature() == nullptr || util::Helpers::IsErrorPlaceHolder(expr->Function()->Id())) {
        return checker->InvalidateType(expr);
    }

    if (!bodyChecked) {
        CheckArrowFunctionAfterSignatureBuild(checker, expr);
    }
    auto *signature = expr->Function()->Signature();
    if (expr->Function()->IsAsyncFunc() && signature->ReturnType()->IsTypeError()) {
        return checker->InvalidateType(expr);
    }
    // An arrow implementing an object literal method receives the method's parameters directly.
    // A function value receives boxed arguments through invoke and builds its own rest array.
    if ((expr->PreferredType() == nullptr || !expr->PreferredType()->IsMethodType()) &&
        !CheckRestArrayClass(checker, signature, expr)) {
        return checker->InvalidateType(expr);
    }
    auto *funcType = checker->CreateArrowType(signature);
    return expr->SetTsType(funcType);
}

static bool IsInvalidArrayMemberAssignment(ir::AssignmentExpression *expr, Checker *checker)
{
    if (!expr->Left()->IsMemberExpression()) {
        return false;
    }

    auto *leftExpr = expr->Left()->AsMemberExpression();
    auto const *objectType = leftExpr->ReceiverType();
    if (objectType == nullptr) {
        objectType = checker->GetMemberLookupType(leftExpr->Object()->TsType());
    }
    if (objectType->IsArrayType() || objectType->IsTupleType() || objectType->IsResizableArrayType()) {
        if (objectType->IsArrayType() && leftExpr->Property()->IsIdentifier() &&
            leftExpr->Property()->AsIdentifier()->Name().Is("length")) {
            checker->LogError(diagnostic::ARRAY_LENGTH_MODIFICATION, {}, expr->Left()->Start());
            return true;
        }

        if (objectType->HasTypeFlag(TypeFlag::READONLY)) {
            checker->LogError(diagnostic::READONLY_ARRAYLIKE_MODIFICATION, {}, expr->Left()->Start());
            return true;
        }
    }

    return false;
}

static checker::Type *MaybeReadonlyType(Checker *checker, checker::Type *sourceType, checker::Type *targetType)
{
    //  For left-hand variable of builtin type leave it as is.
    if (targetType->IsBuiltinNumeric()) {
        return targetType;
    }

    // Preserve 'Readonly' type flag in smart type if it exists in declared type
    if (targetType->HasTypeFlag(TypeFlag::READONLY) && !sourceType->HasTypeFlag(TypeFlag::READONLY)) {
        // Array cloning may return its interned mutable type. Qualification
        // must construct a separate view instead of changing published facts.
        sourceType = checker->GetReadonlyType(sourceType);
    }

    if (targetType->IsReadonlyArrayType() && !sourceType->IsReadonlyArrayType()) {
        return targetType;
    }
    return sourceType;
}

static checker::Type *GetStoredValueType(Checker *checker, checker::Type *sourceType, checker::Type *targetType)
{
    sourceType = checker->GetNormalizedType(sourceType);
    targetType = checker->GetNormalizedType(targetType);
    ES2PANDA_ASSERT(!targetType->IsPrimitiveType() && !sourceType->IsPrimitiveType());

    if (targetType->IsTypeError() || targetType->IsWildcardType()) {
        return sourceType;
    }

    if (checker->Relation()->IsNullishOnly(sourceType)) {
        return sourceType;
    }

    // A parameter is preserved only when assignment leaves its source value
    // unchanged. T extends int can be implicitly converted to long; the stored
    // value and the assignment expression then have type Long, not T. Retaining
    // T inserts an invalid cast back to Int when the result is materialized.
    // Enum-bounded parameters expose the same defect. The subtype proof must
    // precede parameter preservation; reading a bound is not an identity proof.
    if (checker->Relation()->IsSubtypeOf(sourceType, targetType)) {
        // Preserve the existing parameter/qualification policy for unchanged
        // values. In particular, a numeric target must not discard T merely
        // because MaybeReadonlyType retains that target's numeric representation.
        return sourceType->IsTypeParameter() ? sourceType : MaybeReadonlyType(checker, sourceType, targetType);
    }

    // The result of Int -> Long | undefined is Long. For expression-specific
    // conversions without a single destination (such as conditional operands),
    // the write is covered by its declared target.
    auto conversion = checker->Relation()->CheckAssignment(sourceType, targetType);
    if (conversion.destination != nullptr) {
        return MaybeReadonlyType(checker, checker->MaybeBoxType(const_cast<Type *>(conversion.destination)), targetType);
    }
    return targetType;
}

static Type *RecordAssignment(Checker *checker, ir::Expression *target, varbinder::Variable const *variable,
                              Type *sourceType, Type *targetType)
{
    auto *stored = GetStoredValueType(checker, sourceType, targetType);
    if (target->IsIdentifier() && CanRefineVariable(variable)) {
        if (checker->Relation()->IsIdenticalTo(targetType, stored)) {
            checker->Analyzer().State().RemoveSmartCast(variable);
        } else {
            target->SetTsType(stored);
            checker->Analyzer().State().SetSmartCast(variable, stored);
        }
    }
    return stored;
}

static Type *CheckAssignmentValue(Checker *checker, ir::AssignmentExpression *expr, Type *leftType, Type *rightType,
                                  ir::Expression *relationNode)
{
    if (leftType->IsTypeError()) {
        return rightType;
    }

    if (const auto ctx =
            checker::AssignmentContext(checker->Relation(), relationNode, rightType, leftType, expr->Right()->Start(),
                                       {{diagnostic::INVALID_ASSIGNMNENT, {rightType, leftType}}});
        !ctx.IsAssignable()) {
        return rightType;
    }

    return RecordAssignment(checker, expr->Left(), expr->Target(), rightType, leftType);
}

namespace {
enum class ResolvedKind { PROPERTY, EXTENSION_FUNCTION, EXTENSION_ACCESSOR };

struct MemberResolution {
    varbinder::Variable *variable;
    ResolvedKind kind;
};
}  // namespace

static void ValidateNamespaceProperty(Checker *checker, varbinder::Variable *property, const ObjectType *target,
                                      const ir::Identifier *ident)
{
    if (property->TsType() != nullptr && !property->TsType()->IsTypeError()) {
        if (property->TsType()->IsMethodType()) {
            auto funcType = property->TsType()->AsMethodType();
            property = !property->HasFlag(varbinder::VariableFlags::OVERLOAD)
                           ? funcType->CallSignatures()[0]->OwnerVar()
                           : property;
            ES2PANDA_ASSERT(property != nullptr);
        } else if (auto *parent = ident->Parent();
                   parent->IsMemberExpression() && parent->AsMemberExpression()->Object()->IsSuperExpression()) {
            checker->LogError(diagnostic::SUPER_NOT_ACCESSIBLE, {ident->Name()}, ident->Start());
            const_cast<ir::AstNode *>(parent)->AsMemberExpression()->SetPreferredType(checker->GlobalTypeError());
            return;
        }
    }

    if (property->Declaration() == nullptr) {
        return;
    }

    auto node = property->Declaration()->Node();
    if (node == nullptr) {
        return;
    }

    ir::AstNode *parent = node->Parent();
    if (node->IsClassDefinition()) {
        parent = parent->Parent();
    }

    bool isExported = ir::IsExported(node) || ir::IsDefaultExported(node);
    if (parent != nullptr && parent->IsClassDefinition() && parent->AsClassDefinition()->IsNamespaceTransformed() &&
        !parent->AsClassDefinition()->HasAnyModifier(ir::ModifierFlags::DECLARE) && !isExported) {
        checker->LogError(diagnostic::NOT_EXPORTED, {ident->Name(), target->Name()}, ident->Start());
        if (auto *identParent = ident->Parent(); identParent->IsMemberExpression()) {
            const_cast<ir::AstNode *>(identParent)->AsMemberExpression()->SetPreferredType(checker->GlobalTypeError());
        }
    }
}

static const ObjectType *GetStaticPropertyDeclType(const varbinder::LocalVariable *property);

static void ValidateResolvedProperty(Checker *checker, varbinder::LocalVariable **property,
                                     const ObjectType *const target, const ir::Identifier *const ident,
                                     const PropertySearchFlags flags)
{
    if (*property != nullptr) {
        ValidateNamespaceProperty(checker, *property, target, ident);
        return;
    }

    if (ident->Name().Is(ERROR_LITERAL)) {
        return;
    }

    using Utype = std::underlying_type_t<PropertySearchFlags>;
    static constexpr uint32_t CORRECT_PROPERTY_SEARCH_ORDER_INSTANCE = 7U;
    static_assert(static_cast<Utype>(PropertySearchFlags::SEARCH_INSTANCE) == CORRECT_PROPERTY_SEARCH_ORDER_INSTANCE,
                  "PropertySearchFlags order changed");
    static constexpr uint32_t CORRECT_PROPERTY_SEARCH_ORDER_STATIC = 56U;
    static_assert(static_cast<Utype>(PropertySearchFlags::SEARCH_STATIC) == CORRECT_PROPERTY_SEARCH_ORDER_STATIC,
                  "PropertySearchFlags order changed");
    const auto flagsNum = static_cast<Utype>(flags);
    // This algorithm swaps the first 3 bits of a number with it's consecutive 3 bits, example: 0b110001 -> 0b001110
    // Effectively it changes PropertySearchFlags to search for the appropriate declarations
    const Utype x = (flagsNum ^ (flagsNum >> 3U)) & 7U;
    const auto newFlags = PropertySearchFlags {flagsNum ^ (x | (x << 3U))};

    auto *newProp = target->GetProperty(checker, ident->Name(), newFlags);
    if (newProp == nullptr) {
        if (ident->Name() == "setPrototypeOf") {
            checker->LogError(diagnostic::ERROR_ARKTS_NO_RUNTIME_PROTOTYPE_INHERITANCE, {}, ident->Start());
        } else {
            checker->LogError(diagnostic::PROPERTY_NONEXISTENT, {ident->Name(), target->Name()}, ident->Start());
        }
        return;
    }

    *property = newProp;  // trying to recover as much as possible; log the error but treat the property as legal

    if (checker->IsVariableStatic(newProp)) {
        const auto *declaringType =
            newProp->IsLocalVariable() ? GetStaticPropertyDeclType(newProp->AsLocalVariable()) : nullptr;
        checker->LogError(diagnostic::PROP_IS_STATIC,
                          {ident->Name(), declaringType != nullptr ? declaringType : target}, ident->Start());
        return;
    }

    checker->LogError(diagnostic::PROP_NOT_STATIC, {ident->Name(), target->Name()}, ident->Start());
}

static bool IsUsedAsCall(const ir::Expression *expr)
{
    auto *p = expr->Parent();
    return p != nullptr && p->IsCallExpression() && expr == p->AsCallExpression()->Callee();
}

static varbinder::Variable *ResolveInstanceExtension(Checker *checker, ir::MemberExpression const *memberExpr,
                                                     varbinder::LocalVariable const *member)
{
    auto propertyName = memberExpr->Property()->AsIdentifier()->Name();
    auto *scope = ir::EnclosingScope(memberExpr);
    if (scope == nullptr) {
        return nullptr;
    }
    auto *globalFunctionVar =
        scope->FindInGlobal(propertyName, varbinder::ResolveBindingOptions::STATIC_METHODS).variable;
    if (globalFunctionVar == nullptr) {
        return nullptr;
    }

    auto *type = checker->GetTypeOfVariable(globalFunctionVar);
    if (!type->IsMethodType() || !type->AsMethodType()->IsExtensionFunctionType()) {
        return nullptr;
    }

    if (member != nullptr && !IsUsedAsCall(memberExpr) && !type->AsMethodType()->IsExtensionAccessorType()) {
        return nullptr;
    }
    return globalFunctionVar;
}

static bool ShouldRemoveStaticSearchFlag(ir::MemberExpression const *memberExpr)
{
    auto *object = memberExpr->Object();
    if (object->IsMemberExpression()) {
        object = object->AsMemberExpression()->Property();
    }
    if (object->IsTypeNode()) {
        return false;
    }
    return !object->IsIdentifier() || object->Variable() == nullptr ||
           object->Variable()->HasFlag(varbinder::VariableFlags::INITIALIZED) ||
           !object->Variable()->TsType()->IsObjectType();
}

static PropertySearchFlags GetSearchFlags(ir::MemberExpression const *memberExpr,
                                          varbinder::Variable const *targetRef, ObjectType const *receiver)
{
    auto searchFlag = GetInitialSearchFlags(memberExpr);
    searchFlag |= PropertySearchFlags::SEARCH_IN_BASE | PropertySearchFlags::SEARCH_IN_INTERFACES;
    if (targetRef != nullptr && targetRef->Declaration() != nullptr &&
        targetRef->Declaration()->Node()->IsClassDefinition() &&
        targetRef->Declaration()->Node()->AsClassDefinition()->IsNamespaceTransformed()) {
        return searchFlag;
    }

    if (targetRef != nullptr &&
        (targetRef->HasFlag(varbinder::VariableFlags::CLASS_OR_INTERFACE_OR_ENUM) ||
         (targetRef->HasFlag(varbinder::VariableFlags::TYPE_ALIAS) &&
          (receiver->IsEnumType() ||
           (targetRef->TsType()->Variable() != nullptr &&
            targetRef->TsType()->Variable()->HasFlag(varbinder::VariableFlags::CLASS_OR_INTERFACE)))))) {
        searchFlag &= ~PropertySearchFlags::SEARCH_INSTANCE;
    } else if (receiver->IsEnumType() || ShouldRemoveStaticSearchFlag(memberExpr)) {
        searchFlag &= ~PropertySearchFlags::SEARCH_STATIC;
    }
    return searchFlag;
}

static const varbinder::Variable *GetTargetRef(const ir::MemberExpression *const memberExpr)
{
    if (memberExpr->Object()->IsIdentifier()) {
        return memberExpr->Object()->AsIdentifier()->Variable();
    }
    if (memberExpr->Object()->IsMemberExpression()) {
        return memberExpr->Object()->AsMemberExpression()->PropVar();
    }
    if (memberExpr->Object()->IsTypeNode() && memberExpr->Object()->TsType()->IsObjectType()) {
        return memberExpr->Object()->TsType()->Variable();
    }
    return nullptr;
}

static bool CheckReadonlyFieldWrite(Checker *checker, ir::AstNode const *field, ir::Expression *target,
                                   lexer::SourcePosition const &position)
{
    if (field == nullptr || !field->IsClassProperty() || !field->HasAnyModifier(ir::ModifierFlags::READONLY)) {
        return true;
    }

    // Write permission belongs to the declaration and receiver, not to a
    // definite-assignment slot. Inherited fields deliberately have no slot in
    // this constructor's analysis. The absence of one cannot authorize writes.
    // Likewise, being inside C's constructor does not put another C instance
    // back under construction. This check applies to diagnostic-only syntax too.
    auto const *owner = util::Helpers::GetContainingTypeDeclaration(target);
    auto *enclosing = util::Helpers::FindAncestorGivenByType(target, ir::AstNodeType::SCRIPT_FUNCTION);
    auto *function = enclosing == nullptr ? nullptr : enclosing->AsScriptFunction();
    auto const *write = target->Parent();
    if (write != nullptr && write->IsDestructuring()) {
        write = write->Parent();
    }
    // Read-modify-write expressions require an initialized value. Only a
    // simple assignment can initialize a readonly field.
    bool const isInitialization =
        write != nullptr && write->IsAssignmentExpression() &&
        write->AsAssignmentExpression()->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION;
    bool allowed = isInitialization && owner != nullptr && owner == field->Parent() && function != nullptr;
    if (field->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        allowed = allowed && function->IsStaticBlock();
    } else {
        auto withoutAssertions = [](ir::Expression *expression) {
            while (expression->IsTSAsExpression() || expression->IsTSNonNullExpression()) {
                expression = expression->IsTSAsExpression() ? expression->AsTSAsExpression()->Expr()
                                                            : expression->AsTSNonNullExpression()->Expr();
            }
            return expression;
        };
        target = withoutAssertions(target);
        allowed = allowed && function->IsConstructor() && target->IsMemberExpression() &&
                  withoutAssertions(target->AsMemberExpression()->Object())->IsThisExpression();
    }
    if (!allowed) {
        checker->LogError(diagnostic::FIELD_ASSIGN_TO_READONLY, {field->AsClassProperty()->Id()->Name()}, position);
    }
    return allowed;
}

static Signature const *ResolveExtensionAccessor(Checker *checker, ir::MemberExpression *expression,
                                                 MethodType const *method, AccessorKind kind, bool reportErrors = false,
                                                 Type *extracted = nullptr)
{
    if (method == nullptr) {
        return nullptr;
    }
    auto flag = kind == AccessorKind::GETTER ? SignatureFlags::GETTER : SignatureFlags::SETTER;
    ArenaVector<Signature const *> candidates(checker->Allocator()->Adapter());
    for (auto *signature : method->CallSignatures()) {
        if (signature->IsExtensionAccessor() && signature->HasSignatureFlag(flag)) {
            candidates.push_back(signature);
        }
    }
    if (candidates.empty()) {
        return nullptr;
    }
    ArenaVector<ir::Expression *> arguments(checker->Allocator()->Adapter());
    if (extracted != nullptr) {
        InferMatchContext diagnostics {checker, util::DiagnosticType::SEMANTIC, expression->Range(), reportErrors};
        const std::array<Type *, 2> operands {expression->Object()->TsType(), extracted};
        auto match = MatchArgumentsWithValues(checker, Span<Signature const *const>(candidates), arguments,
                                              Span<Type *const>(operands), expression);
        return match.has_value() && diagnostics.ValidMatchStatus() ? match->applied : nullptr;
    }
    arguments.push_back(expression->Object());
    if (kind == AccessorKind::SETTER) {
        arguments.push_back(std::get<ir::Expression *>(GetStoreOperand(expression)));
    }
    auto *use = kind == AccessorKind::SETTER ? expression->Parent()->AsExpression() : expression;
    // Overload rollback must cover the assigned operand too. A property-name
    // range excludes the RHS and would retain errors from rejected candidates.
    InferMatchContext context {checker, util::DiagnosticType::SEMANTIC, use->Range(), reportErrors};
    auto match =
        checker->MatchOrderSignatures(Span<Signature const *const>(candidates), arguments, use, CallMode::NORMAL);
    return match && context.ValidMatchStatus() ? match->applied : nullptr;
}

static MethodType *ResolveMemberAccessors(Checker *checker, ir::MemberExpression *expression, MethodType *ordinary,
                                         MethodType *extensions, PropertySearchFlags flags, Type *extracted)
{
    auto const &position = expression->Property()->Start();
    Signature const *getter = nullptr;
    Signature const *setter = nullptr;
    if ((flags & PropertySearchFlags::IS_GETTER) != 0) {
        getter = ResolveExtensionAccessor(checker, expression, extensions, AccessorKind::GETTER);
        if (getter == nullptr && ordinary != nullptr) {
            getter = ResolveOrdinaryGetter(checker, ordinary, position);
        }
        if (getter == nullptr) {
            if (ordinary == nullptr || !HasOrdinaryAccessor(ordinary, AccessorKind::GETTER)) {
                checker->LogError(diagnostic::READ_FROM_WRITEONLY_PROP, {}, position);
            }
            return nullptr;
        }
        checker->ValidateSignatureAccessibility(expression->ObjType(), getter, expression->Property());
        // The read is available before resolving the write half of a compound
        // use. This is expression checking metadata, never a signature mutation.
        expression->SetTsType(getter->ReturnType());
    }
    if ((flags & PropertySearchFlags::IS_SETTER) != 0) {
        bool const hasOrdinarySetter = ordinary != nullptr && HasOrdinaryAccessor(ordinary, AccessorKind::SETTER);
        setter = ResolveExtensionAccessor(checker, expression, extensions, AccessorKind::SETTER, !hasOrdinarySetter,
                                          extracted);
        if (setter == nullptr && ordinary != nullptr) {
            auto *use = extracted == nullptr ? expression->Parent()->AsExpression() : expression;
            setter = ResolveOrdinarySetter(checker, ordinary, GetStoreOperand(expression, extracted), use);
        }
        if (setter == nullptr) {
            bool const hasExtensionSetter = extensions != nullptr &&
                std::any_of(extensions->CallSignatures().begin(), extensions->CallSignatures().end(), [](auto *signature) {
                    return signature->IsExtensionAccessor() && signature->HasSignatureFlag(SignatureFlags::SETTER);
                });
            // An inapplicable setter has an argument diagnostic. It does not
            // make the property readonly, and a fallback probe must not retain
            // diagnostics from an extension that the ordinary operation replaces.
            if (!hasOrdinarySetter && !hasExtensionSetter) {
                checker->LogError(diagnostic::ASSIGN_TO_READONLY_PROP, {}, position);
            } else if (extracted != nullptr && !extracted->IsTypeError() && !hasOrdinarySetter) {
                checker->LogError(diagnostic::NO_MATCHING_SIG_2, {"setter"}, position);
            }
            return nullptr;
        }
        if (setter->HasFunction() &&
            !CheckReadonlyFieldWrite(checker, setter->Function()->OriginalNode(), expression, expression->Start())) {
            return nullptr;
        }
        checker->ValidateSignatureAccessibility(expression->ObjType(), setter, expression->Property());
    }
    if (setter != nullptr && setter->IsExtensionAccessor() && expression->Parent()->IsAssignmentExpression() &&
        !expression->Parent()->Parent()->IsExpressionStatement()) {
        checker->LogError(diagnostic::EXTENSION_GETTER_INVALID_CTX, {}, expression->Parent()->Start());
    }
    if (getter != nullptr && getter->IsExtensionAccessor() && expression->Parent()->IsCallExpression() &&
        expression->Parent()->AsCallExpression()->Callee() == expression) {
        checker->LogError(diagnostic::EXTENSION_ACCESSOR_INVALID_CALL, {}, expression->Start());
        return nullptr;
    }
    if (getter != nullptr && setter != nullptr &&
        !checker->Relation()->IsAssignableTo(getter->ReturnType(), setter->Params().back()->TsType())) {
        checker->LogError(diagnostic::INVALID_ASSIGNMNENT_2,
                          {getter->ReturnType(), setter->Params().back()->TsType()}, expression->Start());
    }
    expression->SetAccessors(checker->Allocator()->New<AccessorResolution>(getter, setter));
    // The binding records where the property name came from. The operation
    // itself is already resolved above, including mixed ordinary/extension uses.
    auto *operation = setter != nullptr ? setter : getter;
    return operation != nullptr && operation->IsExtensionAccessor() ? extensions : ordinary;
}

// Note: Need to validate extension Accessor and original Accessor.
static std::vector<MemberResolution> ValidateAccessor(Checker *checker, ir::MemberExpression *const memberExpr,
                                                     varbinder::LocalVariable *const oAcc,
                                                     varbinder::Variable *const eAcc, PropertySearchFlags searchFlag,
                                                     Type *extracted)
{
    if ((eAcc != nullptr && !eAcc->TsType()->IsMethodType()) ||
        (oAcc != nullptr && !oAcc->TsType()->IsMethodType())) {
        memberExpr->SetTsType(checker->GlobalTypeError());
        return {};
    }
    auto *funcType = eAcc != nullptr ? eAcc->TsType()->AsMethodType() : nullptr;
    auto *propType = oAcc != nullptr ? oAcc->TsType()->AsMethodType() : nullptr;
    MethodType *finalRes = ResolveMemberAccessors(checker, memberExpr, propType, funcType, searchFlag, extracted);

    auto *accessors = memberExpr->Accessors();
    for (auto *operation :
         {accessors == nullptr ? nullptr : accessors->Getter(), accessors == nullptr ? nullptr : accessors->Setter()}) {
        if (operation == nullptr || operation->IsExtensionAccessor() || !operation->HasFunction()) {
            continue;
        }
        auto *node = operation->Function()->Parent();
        if (node != nullptr && node->IsFunctionExpression()) {
            node = node->Parent();
        }
        if (node == nullptr) {
            continue;
        }
        auto *parent = operation->Owner() == nullptr ? nullptr : operation->Owner()->GetDeclNode();
        bool isExported = ir::IsExported(node) || ir::IsDefaultExported(node);
        if (parent != nullptr && parent->IsClassDefinition() && parent->AsClassDefinition()->IsNamespaceTransformed() &&
            !parent->AsClassDefinition()->HasAnyModifier(ir::ModifierFlags::DECLARE) && !isExported) {
            checker->LogError(diagnostic::NOT_EXPORTED,
                              {memberExpr->Property()->AsIdentifier()->Name(), memberExpr->ObjType()->Name()},
                              memberExpr->Property()->Start());
            memberExpr->SetTsType(checker->GlobalTypeError());
            return {};
        }
    }

    std::vector<MemberResolution> resolveRes = {};
    if (finalRes == nullptr) {
        return resolveRes;
    }

    if (finalRes == propType) {
        resolveRes.push_back({oAcc, ResolvedKind::PROPERTY});
        return resolveRes;
    }
    resolveRes.push_back({eAcc, ResolvedKind::EXTENSION_ACCESSOR});
    return resolveRes;
}

static varbinder::LocalVariable *PreferPartialInheritedField(Checker *checker, ObjectType *target,
                                                             util::StringView searchName,
                                                             PropertySearchFlags searchFlag)
{
    auto *prop = target->GetProperty(checker, searchName, searchFlag);
    if (prop == nullptr || !target->IsPartial() || !target->GetDeclNode()->IsClassDefinition() ||
        !checker->IsVariableGetterSetter(prop) || (searchFlag & PropertySearchFlags::SEARCH_FIELD) == 0) {
        return prop;
    }

    constexpr auto PARTIAL_FIELD_FLAGS =
        PropertySearchFlags::SEARCH_FIELD | PropertySearchFlags::SEARCH_DECL | PropertySearchFlags::SEARCH_IN_BASE;
    auto *fieldProp = target->GetProperty(checker, searchName, PARTIAL_FIELD_FLAGS);
    if (fieldProp != nullptr && !checker->IsVariableGetterSetter(fieldProp)) {
        return fieldProp;
    }

    return prop;
}

static void CheckAnnotationReference(Checker *checker, const ir::MemberExpression *memberExpr,
                                     const varbinder::LocalVariable *prop)
{
    // Note: there might be a better way to handle annotations
    if (prop != nullptr && prop->Declaration() != nullptr && prop->Declaration()->IsAnnotationDecl() &&
        memberExpr->Parent()->IsCallExpression()) {
        checker->LogError(diagnostic::ANNOTATION_INSTANTIATION, {prop->Declaration()->Name()}, memberExpr->Start());
    }
}

static std::vector<MemberResolution> HandlePropertyResolution(Checker *checker, varbinder::LocalVariable *const prop,
                                                             ir::MemberExpression *const memberExpr,
                                                             varbinder::Variable *const globalFunctionVar,
                                                             PropertySearchFlags searchFlag, Type *extracted)
{
    std::vector<MemberResolution> resolveRes {};

    if (prop != nullptr && checker->IsVariableGetterSetter(prop) &&
        ((searchFlag & PropertySearchFlags::IS_GETTER) != 0 || (searchFlag & PropertySearchFlags::IS_SETTER) != 0)) {
        return ValidateAccessor(checker, memberExpr, prop, globalFunctionVar, searchFlag, extracted);
    }
    if (prop != nullptr) {
        resolveRes.push_back({prop, ResolvedKind::PROPERTY});
    }
    return resolveRes;
}

static bool IsClassStaticAccessTarget(const varbinder::Variable *targetRef)
{
    return targetRef != nullptr && (targetRef->HasFlag(varbinder::VariableFlags::CLASS) ||
                                    (targetRef->HasFlag(varbinder::VariableFlags::TYPE_ALIAS) &&
                                     targetRef->TsType() != nullptr && targetRef->TsType()->Variable() != nullptr &&
                                     targetRef->TsType()->Variable()->HasFlag(varbinder::VariableFlags::CLASS)));
}

static bool IsStaticInvokeOrInstantiate(const ir::Identifier *ident)
{
    return ident->Name().Is(compiler::Signatures::STATIC_INVOKE_METHOD) ||
           ident->Name().Is(compiler::Signatures::STATIC_INSTANTIATE_METHOD);
}

static const ObjectType *GetStaticPropertyDeclType(const varbinder::LocalVariable *property)
{
    if (!Checker::IsVariableStatic(property)) {
        return nullptr;
    }
    if (property->TsType() != nullptr && property->TsType()->IsMethodType()) {
        auto *funcType = property->TsType()->AsMethodType();
        if (funcType->CallSignatures().empty()) {
            return nullptr;
        }
        auto *owner = funcType->CallSignatures()[0]->Owner();
        if (owner == nullptr || owner->GetDeclNode() == nullptr || !owner->GetDeclNode()->IsClassDefinition()) {
            return nullptr;
        }
        return owner;
    }

    if (property->Declaration() == nullptr || property->Declaration()->Node() == nullptr) {
        return nullptr;
    }
    auto *owner = property->Declaration()->Node()->Parent();
    if (owner == nullptr || !owner->IsClassDefinition() || owner->AsClassDefinition()->TsType() == nullptr) {
        return nullptr;
    }
    auto *ownerTsType = owner->AsClassDefinition()->TsType();
    if (ownerTsType == nullptr || !ownerTsType->IsObjectType()) {
        return nullptr;
    }
    return ownerTsType->AsObjectType();
}

static void CheckDerivedStaticMemberAccess(Checker *checker, const varbinder::Variable *targetRef,
                                           const ObjectType *target, const varbinder::LocalVariable *prop,
                                           const ir::Identifier *ident)
{
    if (prop == nullptr || !IsClassStaticAccessTarget(targetRef) || !checker->IsVariableStatic(prop) ||
        IsStaticInvokeOrInstantiate(ident)) {
        return;
    }

    const auto *declaringType = GetStaticPropertyDeclType(prop);
    if (declaringType == nullptr || declaringType->IsSameBasedGeneric(checker->Relation(), target)) {
        return;
    }

    checker->LogDiagnostic(diagnostic::STATIC_PROP_INHERITANCE, {ident->Name(), declaringType}, ident->Start());
}

static std::pair<ObjectType *, util::StringView> FindReExport(ObjectType *baseType, ir::MemberExpression *expr,
                                                              util::StringView aliasName, Checker *checker)
{
    std::pair<ObjectType *, util::StringView> ret {};

    for (auto *const item : baseType->ReExports()) {
        auto name = item->GetReExportAliasValue(aliasName);
        if (name == aliasName && item->IsReExportHaveAliasValue(name)) {
            continue;
        }

        if (item->GetProperty(checker, name, PropertySearchFlags::SEARCH_ALL) != nullptr) {
            if (ret.first != nullptr) {
                checker->LogError(diagnostic::AMBIGUOUS_REFERENCE, {aliasName}, expr->Start());
                expr->SetTsType(checker->GlobalTypeError());
                return ret;
            }
            ret = {item, name};
        }

        if (auto reExportType = FindReExport(item, expr, name, checker); reExportType.first != nullptr) {
            return reExportType;
        }
    }

    return ret;
}

// checker->NOLINTNEXTLINE(readability-function-size)
static std::vector<MemberResolution> ResolveMemberReference(Checker *checker,
                                                           ir::MemberExpression const *memberExpr, ObjectType *target,
                                                           util::StringView name, Type *extracted = nullptr)
{
    const auto *const targetRef = GetTargetRef(memberExpr);
    auto searchFlag = GetSearchFlags(memberExpr, targetRef, target);
    auto searchName = target->GetReExportAliasValue(name);
    auto *prop = PreferPartialInheritedField(checker, target, searchName, searchFlag);

    CheckAnnotationReference(checker, memberExpr, prop);
    CheckDerivedStaticMemberAccess(checker, targetRef, target, prop, memberExpr->Property()->AsIdentifier());

    varbinder::Variable *const globalFunctionVar = ResolveInstanceExtension(checker, memberExpr, prop);
    if (targetRef != nullptr && targetRef->HasFlag(varbinder::VariableFlags::CLASS_OR_INTERFACE)) {
        // Note: extension function only for instance.
        ValidateResolvedProperty(checker, &prop, target, memberExpr->Property()->AsIdentifier(), searchFlag);

        return HandlePropertyResolution(checker, prop, const_cast<ir::MemberExpression *>(memberExpr),
                                        globalFunctionVar, searchFlag, extracted);
    }

    auto const *function = util::Helpers::GetContainingFunction(memberExpr);
    if (function != nullptr && function->IsGetter()) {
        checker->WarnForEndlessLoopInGetterSetter(memberExpr);
    }

    const bool preferClassPropertyAccessor = prop != nullptr && checker->IsVariableGetterSetterClassProperty(prop);
    // A generated property can resolve to its physical backing field. Only
    // method bindings represent accessor operations; preserve an actual field.
    if (preferClassPropertyAccessor && checker->IsVariableGetterSetter(prop) &&
        (searchFlag & (PropertySearchFlags::IS_GETTER | PropertySearchFlags::IS_SETTER)) != 0) {
        return ValidateAccessor(checker, const_cast<ir::MemberExpression *>(memberExpr), prop, nullptr, searchFlag,
                                extracted);
    }
    // Note: validate originalAccessor and extensionAccessor.
    if ((checker->IsVariableGetterSetter(prop) || checker->IsVariableExtensionAccessor(globalFunctionVar)) &&
        ((searchFlag & PropertySearchFlags::IS_GETTER) != 0 || (searchFlag & PropertySearchFlags::IS_SETTER) != 0) &&
        !preferClassPropertyAccessor) {
        return ValidateAccessor(checker, const_cast<ir::MemberExpression *>(memberExpr), prop, globalFunctionVar,
                                searchFlag, extracted);
    }

    std::vector<MemberResolution> resolveRes {};
    if (globalFunctionVar != nullptr && !preferClassPropertyAccessor) {
        auto resolvedKind = globalFunctionVar->TsType()->AsMethodType()->IsExtensionAccessorType()
                                ? ResolvedKind::EXTENSION_ACCESSOR
                                : ResolvedKind::EXTENSION_FUNCTION;
        if (resolvedKind == ResolvedKind::EXTENSION_ACCESSOR && IsUsedAsCall(memberExpr)) {
            checker->LogError(diagnostic::EXTENSION_ACCESSOR_INVALID_CALL, {}, memberExpr->Start());
            return resolveRes;
        }
        // LEGACY: without a declared member, f(x.ext) considers the extension function as a value,
        // but a standalone x.ext is rejected. Preserve the applied receiver in that diagnostic.
        if (resolvedKind == ResolvedKind::EXTENSION_FUNCTION && !memberExpr->Parent()->IsCallExpression()) {
            checker->LogError(diagnostic::PROPERTY_NONEXISTENT,
                              {memberExpr->Property()->AsIdentifier()->Name(), target}, memberExpr->Property()->Start());
            return resolveRes;
        }
        resolveRes.push_back({globalFunctionVar, resolvedKind});
    } else {
        ValidateResolvedProperty(checker, &prop, target, memberExpr->Property()->AsIdentifier(), searchFlag);
    }

    if (prop != nullptr) {
        resolveRes.push_back({prop, ResolvedKind::PROPERTY});
    }
    return resolveRes;
}

static checker::Type const *ResolveMethodDefinition(const ir::Expression *const expression, Checker *checker)
{
    if (!expression->IsMemberExpression()) {
        return nullptr;
    }

    auto const *memberExpression = expression->AsMemberExpression();
    if (memberExpression->Kind() != ir::MemberExpressionKind::PROPERTY_ACCESS ||
        memberExpression->Property() == nullptr || !memberExpression->Property()->IsIdentifier()) {
        return nullptr;
    }

    auto const *variable = memberExpression->Property()->Variable();
    if (variable == nullptr) {
        if (auto *objectType = const_cast<checker::Type *>(memberExpression->Object()->TsType());
            objectType != nullptr && objectType->IsObjectType()) {
            // Process possible case of the same name method with receiver defined
            auto *property = memberExpression->Property()->AsIdentifier();
            auto resolved = ResolveMemberReference(checker, memberExpression, objectType->AsObjectType(),
                                                   property->Name());
            if (resolved.size() == 2U && resolved[1].kind == ResolvedKind::PROPERTY) {
                variable = resolved[1U].variable->AsLocalVariable();
            }
        }
    }

    if (variable != nullptr) {
        return variable->TsType();
    }

    return nullptr;
}

static bool IsInvalidMethodAssignment(const ir::AssignmentExpression *const expr, Checker *checker)
{
    auto left = expr->Left();
    if (auto const *methodType = ResolveMethodDefinition(left, checker);
        methodType != nullptr && methodType->IsMethodType()) {
        auto const callSigs = methodType->AsMethodType()->CallSignatures();
        for (auto callSig : callSigs) {
            if (callSig->HasSignatureFlag(SignatureFlags::SETTER)) {
                return false;
            }
        }
        checker->LogError(diagnostic::METHOD_ASSIGNMENT, left->Start());
        return true;
    }
    return false;
}

static bool TryExtractNumberFromIdentifier(ir::Expression *expr, lexer::Number &outNum, std::string &outStr)
{
    auto *id = expr->AsIdentifier();
    auto *var = id->Variable();
    if (var == nullptr || var->Declaration() == nullptr || var->Declaration()->Node() == nullptr) {
        return false;
    }

    auto *declNode = var->Declaration()->Node();
    auto *parent = declNode->Parent();
    if (parent->IsClassProperty() || parent->IsVariableDeclarator()) {
        declNode = parent;
    }

    auto getNumberFromLiteral = [&](ir::Expression *literal) -> bool {
        if (literal == nullptr || !literal->IsNumberLiteral()) {
            return false;
        }
        outNum = literal->AsNumberLiteral()->Number();
        outStr = literal->AsNumberLiteral()->ToString();
        return true;
    };

    if (declNode->IsClassProperty()) {
        auto *prop = declNode->AsClassProperty();
        return prop->HasAnyModifier(ir::ModifierFlags::CONST) && getNumberFromLiteral(prop->Value());
    }

    if (declNode->IsVariableDeclarator()) {
        auto *decl = declNode->AsVariableDeclarator();
        bool isConst = decl->Flag() == ir::VariableDeclaratorFlag::CONST;
        return isConst && getNumberFromLiteral(decl->Init());
    }

    return false;
}

static bool TryExtractNumber(ir::Expression *expr, lexer::Number &outNum, std::string &outStr)
{
    if (expr->IsNumberLiteral()) {
        outNum = expr->AsNumberLiteral()->Number();
        outStr = expr->AsNumberLiteral()->ToString();
        return true;
    }
    if (expr->IsIdentifier()) {
        return TryExtractNumberFromIdentifier(expr, outNum, outStr);
    }
    return false;
}

static bool FitsNumericType(Type *ctype, const lexer::Number &number)
{
    if (!ctype->IsObjectType()) {
        return false;
    }

    auto *obj = ctype->AsObjectType();

    struct FitCase final {
        ObjectFlags flag;
        bool isInteger;
        std::function<bool()> canFit;
    };

    const std::vector<FitCase> fitCases = {
        {ObjectFlags::BUILTIN_BYTE, true, [&] { return number.CanGetValue<int8_t>(); }},
        {ObjectFlags::BUILTIN_SHORT, true, [&] { return number.CanGetValue<int16_t>(); }},
        {ObjectFlags::BUILTIN_INT, true, [&] { return number.CanGetValue<int32_t>(); }},
        {ObjectFlags::BUILTIN_LONG, true, [&] { return number.CanGetValue<int64_t>(); }},
        {ObjectFlags::BUILTIN_FLOAT, false, [&] { return number.CanGetValue<float>(); }},
        {ObjectFlags::BUILTIN_DOUBLE, false, [&] { return number.CanGetValue<double>(); }},
    };

    for (const auto &f : fitCases) {
        if (obj->HasObjectFlag(f.flag) && f.canFit() &&
            ((f.isInteger && number.IsInteger()) || (!f.isInteger && number.IsReal()))) {
            return true;
        }
    }

    return false;
}

static bool IsReadonlyFieldSetter(ir::Expression const *use, varbinder::Variable const *variable)
{
    auto const *func = util::Helpers::GetContainingFunction(use);
    if (func == nullptr || !func->IsSetter()) {
        return false;
    }
    auto *declaration = variable->Declaration();
    auto *field = declaration == nullptr ? nullptr : declaration->Node();
    return field != nullptr && field->IsClassProperty() && field->HasAnyModifier(ir::ModifierFlags::READONLY) &&
           func->OriginalNode() == field;
}

static void ValidateWriteTarget(Checker *checker, varbinder::Variable *variable, ir::Expression *expr)
{
    ES2PANDA_ASSERT(expr->IsAssignmentExpression() || expr->IsUpdateExpression());
    auto *target = expr->IsAssignmentExpression() ? expr->AsAssignmentExpression()->Left()
                                                  : expr->AsUpdateExpression()->Argument();
    auto *declaration = variable->Declaration();
    auto *field = declaration == nullptr ? nullptr : declaration->Node();
    if (IsReadonlyFieldSetter(expr, variable) || !CheckReadonlyFieldWrite(checker, field, target, expr->Start()) ||
        Checker::IsVariableGetterSetter(variable)) {
        return;
    }
    const bool isConstVariable = variable->Declaration()->IsConstDecl();
    const bool isReadonlyVariable =
        variable->Declaration()->IsReadonlyDecl() || variable->HasFlag(varbinder::VariableFlags::READONLY);
    if (isConstVariable || isReadonlyVariable) {
        std::string_view fieldType = isConstVariable ? "constant" : "readonly";
        auto const *function = util::Helpers::GetContainingFunction(expr);
        auto const *constructor = util::Helpers::GetContainingConstructor(expr);
        bool const inStaticBlock = function != nullptr && function->IsStaticBlock();
        // LEGACY initialization admission: EXPLICIT_INIT_REQUIRED and the
        // interface-property exemption still allow constructor/static writes;
        // INIT_IN_STATIC_BLOCK/INITIALIZED records source-check visitation, not
        // a converged per-path assignment fact. This is not a proof of unique
        // initialization. Keep its existing policy separate from declaration
        // and receiver permission above until initialization is migrated to
        // the common execution graph (including generated backing fields).
        const bool fieldAllowsExtraWriteInCtorOrStatic =
            variable->HasFlag(varbinder::VariableFlags::EXPLICIT_INIT_REQUIRED) ||
            Checker::IsVariableGetterSetterClassProperty(variable);
        const bool isRepeatWriteInStaticInitBlock = variable->HasFlag(varbinder::VariableFlags::INIT_IN_STATIC_BLOCK) &&
                                                    variable->HasFlag(varbinder::VariableFlags::INITIALIZED);
        if (((constructor != nullptr || inStaticBlock) && !fieldAllowsExtraWriteInCtorOrStatic) ||
            isRepeatWriteInStaticInitBlock) {
            std::ignore = checker->TypeError(expr, diagnostic::FIELD_REASSIGNMENT, {fieldType, variable->Name()},
                                             variable->Declaration()->Node()->Start());
            return;
        }
        if (constructor != nullptr) {
            if (variable->HasFlag(varbinder::VariableFlags::STATIC) && isReadonlyVariable) {
                std::ignore =
                    checker->TypeError(expr, diagnostic::FIELD_ASSIGN_TO_READONLY, {variable->Name()}, expr->Start());
            }
        } else if (!inStaticBlock) {
            const auto &diagKind =
                isConstVariable ? diagnostic::FIELD_ASSIGN_TO_CONST : diagnostic::FIELD_ASSIGN_TO_READONLY;
            std::ignore = checker->TypeError(expr, diagKind, {variable->Name()}, expr->Start());
        }
        if (variable->HasFlag(varbinder::VariableFlags::INIT_IN_STATIC_BLOCK)) {
            variable->AddFlag(varbinder::VariableFlags::INITIALIZED);
        }
    }
}

// Resolve the target without giving a helper access to AssignmentExpression's private metadata.
static std::optional<varbinder::Variable *> ResolveAssignmentExpressionTarget(ir::AssignmentExpression *const expr,
                                                                              Checker *checker)
{
    if (expr->Left()->IsIdentifier()) {
        return std::make_optional(expr->Left()->AsIdentifier()->Variable());
    }
    if (expr->Left()->IsMemberExpression()) {
        auto *member = expr->Left()->AsMemberExpression();
        auto *receiver = member->ReceiverType();
        if (!expr->IsIgnoreConstAssign() && receiver != nullptr && receiver->HasTypeFlag(TypeFlag::READONLY)) {
            checker->LogError(diagnostic::READONLY_PROPERTY_REASSIGN, {}, expr->Left()->Start());
        }
        return std::make_optional(expr->Left()->AsMemberExpression()->PropVar());
    }
    return std::nullopt;
}

static void IsAmbiguousUnionInit(checker::UnionType *unionType, ir::Expression *initExpr, Checker *checker)
{
    // A folded `as` expression already carries the explicit target type; the
    // ambiguity rule applies only to untyped integer literals.
    if (initExpr->IsNumberLiteral() && initExpr->AsNumberLiteral()->IsFolded() && initExpr->TsType() != nullptr) {
        return;
    }

    lexer::Number initNumber;
    std::string str;
    // CC-OFFNXT(G.FMT.17-CPP) false positive
    if (!TryExtractNumber(initExpr, initNumber, str)) {
        return;
    }
    // Per spec examples, real literals without explicit narrowing are inferred as 'double'
    // in union contexts (e.g. float|double <- 3.14), so ambiguity check applies to integer literals only.
    if (initNumber.IsReal()) {
        return;
    }
    lexer::Number number {initNumber.GetValueAndCastTo<int64_t>()};
    int fits = std::count_if(unionType->ConstituentTypes().begin(), unionType->ConstituentTypes().end(),
                             [&](Type *t) { return FitsNumericType(t, number); });
    if (fits > 1) {
        checker->LogError(diagnostic::AMBIGUOUS_UNION_VALUE, {str}, initExpr->Start());
    }
}

static Type *CheckDestructuringTarget(Checker *checker, ir::Expression *target, Type *element, bool declaration)
{
    if (target->IsOmittedExpression()) {
        return nullptr;
    }
    if (target->IsArrayPattern()) {
        checker->LogError(diagnostic::NOT_IMPLEMENTED, {}, target->Start());
        return nullptr;
    }
    if (target->IsRestElement()) {
        checker->LogError(diagnostic::REST_UNSUPPORTED_IN_DESTRUCTURING, {}, target->Start());
        return nullptr;
    }
    if (target->IsAssignmentPattern()) {
        checker->LogError(diagnostic::DEFAULT_UNSUPPORTED_IN_DESTRUCTURING, {}, target->Start());
        return nullptr;
    }
    if (declaration) {
        return target->SetTsType(element);
    }
    if (target->IsMemberExpression()) {
        return NodeChecker(checker).CheckMember(target->AsMemberExpression(), element);
    }
    if (target->IsIdentifier()) {
        return NodeChecker(checker).CheckIdentifier(target->AsIdentifier(), element);
    }
    return checker->Analyzer().CheckNode(target);
}

checker::Type *NodeChecker::Check(ir::Destructuring *const expr)
{
    auto *checker = GetChecker();
    std::vector<Type *> targets;
    for (auto *element : expr->Elements()) {
        if (auto *type = CheckDestructuringTarget(checker, element, checker->GlobalTypeError(), false); type != nullptr) {
            targets.push_back(type);
        }
    }
    return expr->SetTsType(checker->CreateTupleType(std::move(targets), false));
}

static Type *CheckDestructuringInitializer(Checker *checker, ir::Destructuring *pattern,
                                           ir::Expression *initializer, bool declaration)
{
    auto &analyzer = checker->Analyzer();
    if (!initializer->IsArrayExpression()) {
        return analyzer.CheckNode(initializer);
    }
    auto const &elements = initializer->AsArrayExpression()->Elements();
    std::vector<Type *> types;
    types.reserve(elements.size());
    for (size_t i = 0; i < elements.size(); ++i) {
        auto *element = elements[i];
        if (!declaration && i < pattern->Size()) {
            auto *target = pattern->GetExpressionAtIndex(i);
            auto *binding = target->IsIdentifier() ? target->Variable() : nullptr;
            if (HasLocalStorage(binding)) {
                // A local's write type does not require evaluating the target.
                checker->SetPreferredTypeForExpression(element, element, checker->GetTypeOfVariable(binding));
            }
        }
        types.push_back(analyzer.CheckNode(element));
    }
    return initializer->SetTsType(checker->CreateTupleType(std::move(types), false));
}

static Type *CheckDestructuringExpression(Checker *checker, ir::Destructuring *pattern,
                                          ir::Expression *initializer)
{
    if (initializer == nullptr) {
        return checker->GlobalTypeError();
    }
    bool const declaration = pattern->Parent()->IsVariableDeclarator();
    auto &analyzer = checker->Analyzer();
    auto *initializerType = CheckDestructuringInitializer(checker, pattern, initializer, declaration);
    auto *tuple = initializerType->IsTupleType() ? initializerType->AsTupleType() : nullptr;
    if (!initializerType->IsAnyArrayOrTupleType() || (tuple != nullptr && tuple->GetTupleSize() < pattern->Size())) {
        if (!declaration) {
            analyzer.CheckNode(pattern);
        }
        if (tuple == nullptr) {
            checker->LogError(diagnostic::INVALID_DESTRUCTURING_TARGET, {}, initializer->Start());
        } else {
            checker->LogError(diagnostic::INVALID_DESTRUCTURING_INIT_SIZE, {tuple->GetTupleSize(), pattern->Size()},
                              initializer->Start());
        }
        return initializerType;
    }

    auto *elementType = tuple == nullptr ? checker->GetElementTypeOfArray(initializerType) : nullptr;
    std::vector<Type *> targets;
    for (size_t index = 0; index < pattern->Size(); ++index) {
        auto *target = pattern->GetExpressionAtIndex(index);
        auto *value = tuple != nullptr ? tuple->GetTypeAtIndex(index) : elementType;
        ES2PANDA_ASSERT(value != nullptr);
        // Each target sees the local values left by earlier stores.
        auto *destination = CheckDestructuringTarget(checker, target, value, declaration);
        if (declaration || destination == nullptr) {
            continue;
        }
        targets.push_back(destination);
        if (ContainsTypeError(value) || ContainsTypeError(destination)) {
            continue;
        }
        if (!checker->Relation()->IsAssignableTo(value, destination)) {
            auto *source = initializer->IsArrayExpression() ? initializer->AsArrayExpression()->Elements()[index]
                                                            : target;
            checker->LogError(diagnostic::INVALID_ASSIGNMNENT, {value, destination}, source->Start());
        } else if (target->IsIdentifier() && target->Variable() != nullptr) {
            RecordAssignment(checker, target, target->Variable(), value, destination);
        }
    }
    if (!declaration) {
        pattern->SetTsType(checker->CreateTupleType(std::move(targets), false));
    }
    return initializerType;
}

struct AssignmentOperatorResult final {
    Type *sourceType;
    ir::Expression *relationNode;
    // Engaged for compound assignments, even when error recovery returns a null operation type.
    std::optional<Type *> operationType;
};

static bool CheckPrimitiveStoreType(Checker *checker, Type *type, lexer::SourcePosition pos)
{
    auto const *bound = checker->Relation()->GetConversionBound(type);
    ES2PANDA_ASSERT(bound != nullptr && checker->MaybeUnboxInRelation(type) != nullptr);
    auto const *storedType = checker->MaybeBoxType(bound);
    if (checker->Relation()->IsSubtypeOf(storedType, checker->MaybeBoxType(type))) {
        return true;
    }
    // Operator lowering restores numeric width or produces a Boolean, but that
    // does not establish an opaque T. Reading through a primitive bound is
    // valid; writing the computed value requires membership in T itself.
    // The assertion generated by operator lowering must not supply that proof.
    checker->LogError(diagnostic::INVALID_ASSIGNMNENT, {storedType, type}, pos);
    return false;
}

static AssignmentOperatorResult CheckAssignmentExprOperatorType(Checker *checker, ir::AssignmentExpression *expr,
                                                                 Type *leftType);

checker::Type *NodeChecker::Check(ir::AssignmentExpression *const expr)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    Checker *checker = GetChecker();

    auto const *function = util::Helpers::GetContainingFunction(expr);
    if (function != nullptr && function->IsSetter() && expr->Left()->IsMemberExpression()) {
        checker->WarnForEndlessLoopInGetterSetter(expr->Left()->AsMemberExpression());
    }

    if (expr->Left()->IsDestructuring()) {
        return expr->SetTsType(CheckDestructuringExpression(checker, expr->Left()->AsDestructuring(), expr->Right()));
    }

    checker::Type *leftType = checker->Analyzer().CheckNode(expr->Left());

    if (IsInvalidArrayMemberAssignment(expr, checker) || IsInvalidMethodAssignment(expr, checker)) {
        expr->SetTsType(checker->GlobalTypeError());
        return expr->TsType();
    }

    auto const target = ResolveAssignmentExpressionTarget(expr, checker);
    if (!target.has_value()) {
        checker->LogError(diagnostic::ASSIGNMENT_INVALID_LHS, {}, expr->Left()->Start());
        expr->SetTsType(checker->GlobalTypeError());
        return expr->TsType();
    }
    expr->target_ = *target;

    if (expr->target_ != nullptr && !expr->IsIgnoreConstAssign()) {
        ValidateWriteTarget(checker, expr->target_, expr);
    }

    checker->InferLambdaInAssignmentExpression(expr);

    auto *accessors = expr->Left()->IsIdentifier() ? expr->Left()->AsIdentifier()->Accessors()
                      : expr->Left()->IsMemberExpression() ? expr->Left()->AsMemberExpression()->Accessors()
                                                          : nullptr;
    if (accessors != nullptr && accessors->Setter() != nullptr &&
        expr->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
        leftType = accessors->Setter()->Params().back()->TsType();
        expr->Left()->SetTsType(leftType);
    }

    auto [rightType, relationNode, operationType] = CheckAssignmentExprOperatorType(checker, expr, leftType);
    if (operationType.has_value()) {
        expr->operationType_ = *operationType;
    }
    if (rightType->IsTypeError()) {
        return expr->SetTsType(leftType);
    }

    if (leftType->IsUnionType()) {
        IsAmbiguousUnionInit(leftType->AsUnionType(), expr->Right(), checker);
    }

    return expr->SetTsType(CheckAssignmentValue(checker, expr, leftType, rightType, relationNode));
}

static bool IsLoweredGlobalImmediateInitAssignment(ir::AssignmentExpression const *expr)
{
    if (expr->Parent() == nullptr || !expr->Parent()->IsExpressionStatement() || !expr->Left()->IsIdentifier()) {
        return false;
    }

    auto *lhsIdent = expr->Left()->AsIdentifier();
    if (lhsIdent->Variable() == nullptr || lhsIdent->Variable()->Declaration() == nullptr ||
        lhsIdent->Variable()->Declaration()->Node() == nullptr) {
        return false;
    }

    auto *declNode = lhsIdent->Variable()->Declaration()->Node();
    if (!declNode->IsClassProperty()) {
        return false;
    }

    auto *classProp = declNode->AsClassProperty();
    if (!classProp->IsImmediateInit() || classProp->TypeAnnotation() != nullptr || classProp->Value() == nullptr) {
        return false;
    }

    auto const *ownerClass = util::Helpers::GetContainingClassDefinition(classProp);
    auto const *exprClass = util::Helpers::GetContainingClassDefinition(expr);
    if (ownerClass == nullptr || exprClass == nullptr || ownerClass != exprClass ||
        !util::Helpers::IsGlobalClass(ownerClass)) {
        return false;
    }

    // Lowering contract:
    // GlobalDeclTransformer::CreateAssignmentStatement() sets generated statement range to classProperty range.
    // For unannotated immediate init, RHS is a clone of classProperty value with the same source range.
    bool sameStmtRange = !(expr->Parent()->Range() != classProp->Range());
    bool sameRhsRange = !(expr->Right()->Range() != classProp->Value()->Range());
    return sameStmtRange && sameRhsRange;
}

static bool ShouldSkipContextualTypingForArrayLiteral(Checker *checker, Type *leftType)
{
    if (!util::Helpers::IsArrayType(leftType)) {
        return false;
    }

    auto *elementType = checker->GetElementTypeOfArray(leftType);
    if (elementType == nullptr || !elementType->IsUnionType()) {
        return false;
    }

    size_t arrayLikeCandidates = 0;
    for (auto *candidate : elementType->AsUnionType()->ConstituentTypes()) {
        if (candidate->IsAnyArrayOrTupleType()) {
            if (++arrayLikeCandidates > 1) {
                return true;
            }
        }
    }

    return false;
}

static checker::Type *HandleSubstitution(Checker *checker, ir::AssignmentExpression *expr, Type *const leftType)
{
    bool possibleInferredTypeOfArray =
        util::Helpers::IsArrayType(leftType) || leftType->IsTupleType() || leftType->IsUnionType();
    if (expr->Right()->IsArrayExpression() && possibleInferredTypeOfArray) {
        auto *arrayExpr = expr->Right()->AsArrayExpression();
        // NOTE(likaizheng): Temporary narrow workaround for SPEC issue 838.
        // Top-level unannotated immediate-init declarations are lowered into GLOBAL_CLASS_NAME::cctor assignments.
        // Reapplying contextual typing on the lowered assignment may trigger ambiguity that does not appear for
        // function-local unannotated declarations. Keep this guard narrow and remove it after top-level and
        // function-body declaration checking paths are aligned.
        bool const skipContextualTyping = IsLoweredGlobalImmediateInitAssignment(expr) &&
                                          ShouldSkipContextualTypingForArrayLiteral(checker, leftType);
        checker->ModifyPreferredType(arrayExpr, skipContextualTyping ? nullptr : leftType);
    } else if (expr->Right()->IsArrowFunctionExpression() && (leftType->IsArrowType() || leftType->IsUnionType())) {
        auto *preferredType = GetAppropriatePreferredType(leftType, [](Type *type) { return type->IsArrowType(); });
        expr->Right()->SetPreferredType(preferredType != nullptr ? preferredType : leftType);
    } else if (expr->Right()->IsObjectExpression()) {
        expr->Right()->AsObjectExpression()->SetPreferredType(leftType);
    } else {
        checker->SetPreferredTypeForExpression(expr->Left(), expr->Right(), leftType);
    }

    return checker->Analyzer().CheckNode(expr->Right());
}

static AssignmentOperatorResult CheckAssignmentExprOperatorType(Checker *checker, ir::AssignmentExpression *expr,
                                                                 Type *leftType)
{
    auto *const relationNode = expr->Right();
    switch (expr->OperatorType()) {
        case lexer::TokenType::PUNCTUATOR_MULTIPLY_EQUAL:
        case lexer::TokenType::PUNCTUATOR_EXPONENTIATION_EQUAL:
        case lexer::TokenType::PUNCTUATOR_DIVIDE_EQUAL:
        case lexer::TokenType::PUNCTUATOR_MOD_EQUAL:
        case lexer::TokenType::PUNCTUATOR_MINUS_EQUAL:
        case lexer::TokenType::PUNCTUATOR_LEFT_SHIFT_EQUAL:
        case lexer::TokenType::PUNCTUATOR_RIGHT_SHIFT_EQUAL:
        case lexer::TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT_EQUAL:
        case lexer::TokenType::PUNCTUATOR_BITWISE_AND_EQUAL:
        case lexer::TokenType::PUNCTUATOR_BITWISE_XOR_EQUAL:
        case lexer::TokenType::PUNCTUATOR_BITWISE_OR_EQUAL:
        case lexer::TokenType::PUNCTUATOR_PLUS_EQUAL: {
            auto *operationType = std::get<1>(checker->CheckBinaryOperator(
                expr->Left(), expr->Right(), expr, expr->OperatorType(), expr->Start(), true));
            if (operationType != nullptr && !operationType->IsTypeError() &&
                checker->MaybeUnboxInRelation(leftType) != nullptr &&
                !CheckPrimitiveStoreType(checker, leftType, expr->Left()->Start())) {
                return {checker->GlobalTypeError(), expr, operationType};
            }
            return {leftType, expr, operationType};
        }
        case lexer::TokenType::PUNCTUATOR_SUBSTITUTION: {
            return {HandleSubstitution(checker, expr, leftType), relationNode, std::nullopt};
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
    return {nullptr, relationNode, std::nullopt};
}

checker::Type *NodeChecker::Check(ir::AwaitExpression *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    /*
     * NOTE(knazarov): Spec 16.3.4.
     * A compile-time error occurs if await is used outside of an asynchronous function, method or lambda body.
     * Check only the nearest ScriptFunction.
     */
    const auto ancestor = util::Helpers::FindAncestorGivenByType(expr, ir::AstNodeType::SCRIPT_FUNCTION);
    const auto isAncestorAsync = (ancestor != nullptr) && (ancestor->AsScriptFunction()->IsDeclaredAsync());
    if (!isAncestorAsync) {
        checker->LogError(diagnostic::AWAIT_IN_NON_ASYNC_DEPRECATED, {}, expr->Argument()->Start());
    }

    return expr->SetTsType(checker->HandleAwaitedUtilityType(checker->Analyzer().CheckNode(expr->argument_)));
}

checker::Type *NodeChecker::Check(ir::BinaryExpression *expr)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    Checker *checker = GetChecker();

    auto [newTsType, operationType] =
        checker->CheckBinaryOperator(expr->Left(), expr->Right(), expr, expr->OperatorType(), expr->Start());
    expr->SetTsType(newTsType);
    expr->SetOperationType(operationType);

    return expr->TsType();
}

checker::Type *NodeChecker::Check(ir::BlockExpression *st)
{
    if (st->TsType() != nullptr) {
        return st->TsType();
    }

    Checker *checker = GetChecker();
    checker::ScopeContext scopeCtx(checker, st->Scope());

    // NOLINTNEXTLINE(modernize-loop-convert)
    for (std::size_t idx = 0; idx < st->Statements().size(); idx++) {
        checker->Analyzer().CheckNode(st->Statements()[idx]);
    }

    auto lastStmt = st->Statements().back();
    ES2PANDA_ASSERT(lastStmt->IsExpressionStatement());
    st->SetTsType(lastStmt->AsExpressionStatement()->GetExpression()->TsType());
    return st->TsType();
}

static bool LambdaIsField(ir::CallExpression *expr)
{
    if (!expr->Callee()->IsMemberExpression()) {
        return false;
    }
    auto *me = expr->Callee()->AsMemberExpression();
    return me->PropVar() != nullptr;
}

static std::optional<SignatureMatch> ResolveSignature(Checker *checker, ir::CallExpression *expr,
                                                      checker::Type *calleeType,
                                                      std::vector<ArrowType const *> const &arrows)
{
    if (calleeType->IsExtensionFuncHelperType()) {
        auto match = ResolveCallForExtensionFuncHelperType(calleeType->AsExtensionFuncHelperType(), checker, expr);
        return match;
    }

    // when a lambda with receiver is a class field or interface property,
    // then it can only be called like a lambda without receiver.
    if (calleeType->IsMethodType() && calleeType->AsMethodType()->IsExtensionFunctionType() && !LambdaIsField(expr)) {
        auto match = ResolveCallExtensionFunction(calleeType->AsMethodType(), checker, expr);
        auto *accessors = expr->Callee()->IsIdentifier() ? expr->Callee()->AsIdentifier()->Accessors() : nullptr;
        if (match.has_value() && match->applied->IsExtensionAccessor() &&
            (accessors == nullptr ||
             (accessors->Getter() != match->applied && accessors->Setter() != match->applied))) {
            checker->LogError(diagnostic::EXTENSION_ACCESSOR_INVALID_CALL, {}, expr->Start());
            return std::nullopt;
        }
        return match;
    }

    if (!arrows.empty()) {
        ArenaVector<Signature const *> signatures(checker->Allocator()->Adapter());
        for (auto *arrow : arrows) {
            signatures.push_back(arrow->ArrowSignature());
        }
        // LEGACY: ordered applicability is still the declaration/call resolver's
        // policy, not an algebraic preference between simultaneous memberships.
        return checker->FirstMatchSignatures(Span<Signature const *const>(signatures), expr->Arguments(), expr);
    }
    if (expr->Callee()->IsMemberExpression()) {
        auto bindings = expr->Callee()->AsMemberExpression()->GetComponentTypeMemberAccessors();
        if (!bindings.empty()) {
            auto *match = std::get_if<SignatureMatch const *>(&bindings[0].second);
            ES2PANDA_ASSERT(match != nullptr);
            if (expr->Signature() == (*match)->applied) {
                // The common input check already checked these arguments once.
                return **match;
            }
            // Every alternative selected a concrete source declaration. A
            // lowering may reuse this callee with newly constructed arguments,
            // which still require ordinary checking. Check the selected source
            // candidate; do not search a synthetic intersection or another overload.
            auto checked = checker->FirstMatchSignatures({&(*match)->source, 1}, expr->Arguments(), expr);
            if (checked.has_value() &&
                !SignatureIsIdenticalTo(checker->Relation(), checked->applied, (*match)->applied)) {
                checker->LogError(diagnostic::MEMBER_TYPE_MISMATCH_ACROSS_UNION, {}, expr->Start());
                return std::nullopt;
            }
            return checked;
        }
    }
    auto const &signatures = expr->IsConstructorCall() ? calleeType->AsObjectType()->ConstructSignatures(checker)
                                                       : calleeType->AsMethodType()->CallSignatures();
    return checker->FirstMatchSignatures(Span<Signature const *const>(signatures), expr->Arguments(), expr);
}

static ObjectType *GetCallExpressionCalleeObject(Checker *checker, ir::CallExpression *expr, Type *calleeType)
{
    if (expr->IsConstructorCall()) {
        return calleeType->AsObjectType();
    }
    auto callee = expr->Callee();
    if (callee->IsMemberExpression()) {
        return callee->AsMemberExpression()->ObjType();
    }
    if (callee->IsIntrinsicNode()) {
        auto *reference = callee->AsIntrinsicNode();
        ES2PANDA_ASSERT(reference->Id() == "directmethod" || reference->Id() == "virtualmethod");
        auto *receiver = checker->GetMemberLookupType(reference->Arguments()[2]->TsType());
        if (receiver->IsObjectType()) {
            return receiver->AsObjectType();
        }
        // An intersection may supply the checked receiver for a particular component method.
        return reference->Arguments()[0]->TsType()->AsObjectType();
    }
    ES2PANDA_ASSERT(callee->IsIdentifier());
    return util::Helpers::GetContainingObjectType(expr);
}

static Type *MethodReceiverType(ir::Expression *use)
{
    if (use->IsMemberExpression() && !use->AsMemberExpression()->Object()->IsSuperExpression()) {
        return use->AsMemberExpression()->Object()->TsType();
    }
    if (use->IsIntrinsicNode()) {
        auto *reference = use->AsIntrinsicNode();
        ES2PANDA_ASSERT(reference->Id() == "directmethod" || reference->Id() == "virtualmethod");
        return reference->Arguments()[2]->TsType();
    }
    return util::Helpers::GetContainingObjectType(use);
}

static Type *ResolveThisTypeForThisReturnCall(Checker *checker, ir::CallExpression *expr, Type *calleeType)
{
    return expr->IsConstructorCall() ? GetCallExpressionCalleeObject(checker, expr, calleeType)
                                     : MethodReceiverType(expr->Callee());
}

static bool CalleeIsBuiltinArrayStaticCreate(ir::CallExpression *expr)
{
    auto *callee = expr->Callee();
    if (!callee->IsMemberExpression()) {
        return false;
    }
    auto *mem = callee->AsMemberExpression();
    auto *prop = mem->Property();
    if (!prop->IsIdentifier()) {
        return false;
    }
    static constexpr std::string_view ARRAY_CREATE = "create";
    if (prop->AsIdentifier()->Name() != ARRAY_CREATE) {
        return false;
    }
    auto *obj = mem->Object();
    if (obj->TsType() == nullptr || !obj->TsType()->IsObjectType()) {
        return false;
    }
    return obj->TsType()->AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_ARRAY);
}

static void EmitBuiltinArrayCreateMismatch(Checker *checker, ir::CallExpression *expr, Type *calleeType)
{
    static constexpr std::string_view SIG_KIND_CALL = "call";
    if (!calleeType->IsMethodType()) {
        return;
    }
    checker->LogSignatureMismatch(Span<Signature const *const>(calleeType->AsMethodType()->CallSignatures()), expr->Arguments(),
                                  expr->Start(), SIG_KIND_CALL);
}

static Type *WildcardReadType(Type *type)
{
    // A wildcard's upper bound is available on reads, never on writes.
    return type->IsWildcardType() ? type->AsWildcardType()->GetUnderlying()->GetConstraintType() : type;
}

static Type *MethodResultType(Type *receiver, Signature const *signature)
{
    return signature->HasSignatureFlag(SignatureFlags::THIS_RETURN_TYPE) ? receiver
                                                                         : WildcardReadType(signature->ReturnType());
}

static Type *UnionMethodResult(Checker *checker, Type *receiver, Signature const *signature, ir::Expression *use)
{
    auto *owner = checker->GetMemberLookupType(receiver);
    if (owner->IsObjectType()) {
        checker->ValidateSignatureAccessibility(owner->AsObjectType(), signature, use);
    }
    return MethodResultType(receiver, signature);
}

static ir::MemberExpression::ComponentAccessorView UnionCallBindings(ir::CallExpression const *call)
{
    if (!call->Callee()->IsMemberExpression() || call->Callee()->AsMemberExpression()->IsComputed()) {
        return {};
    }
    auto bindings = call->Callee()->AsMemberExpression()->GetComponentTypeMemberAccessors();
    return !bindings.empty() && std::holds_alternative<SignatureMatch const *>(bindings[0].second)
               ? bindings
               : ir::MemberExpression::ComponentAccessorView {};
}

static ir::Identifier *ClassCallIdentifier(ir::Expression *callee)
{
    ir::Identifier *identifier = nullptr;
    if (callee->IsIdentifier()) {
        identifier = callee->AsIdentifier();
    } else if (callee->IsMemberExpression() && !callee->AsMemberExpression()->IsComputed()) {
        identifier = callee->AsMemberExpression()->Property()->AsIdentifier();
    }
    auto *binding = identifier != nullptr ? identifier->Variable() : nullptr;
    return binding != nullptr && (binding->HasFlag(varbinder::VariableFlags::CLASS_OR_INTERFACE_OR_ENUM) ||
                                  IsClassStaticAccessTarget(binding))
               ? identifier
               : nullptr;
}

static Type *CheckClassCall(Checker *checker, ir::CallExpression *call, ObjectType *target)
{
    auto *ident = ClassCallIdentifier(call->Callee());
    if (ident == nullptr) {
        return nullptr;
    }

    constexpr auto search = PropertySearchFlags::SEARCH_IN_INTERFACES | PropertySearchFlags::SEARCH_IN_BASE |
                            PropertySearchFlags::SEARCH_STATIC_METHOD;
    auto *member = target->GetProperty(checker, compiler::Signatures::STATIC_INSTANTIATE_METHOD, search);
    bool const constructs = member != nullptr;
    if (!constructs) {
        member = target->GetProperty(checker, compiler::Signatures::STATIC_INVOKE_METHOD, search);
    }
    if (member == nullptr) {
        checker->LogError(diagnostic::NO_STATIC_INVOKE,
                          {compiler::Signatures::STATIC_INVOKE_METHOD, compiler::Signatures::STATIC_INSTANTIATE_METHOD,
                           ident->Name(), ident->Name()},
                          ident->Start());
        return nullptr;
    }
    auto *method = checker->GetTypeOfVariable(member);
    if (method->IsTypeError()) {
        return method;
    }
    ES2PANDA_ASSERT(method->IsMethodType());
    ObjectType *factoryClass = nullptr;
    Type *factory = nullptr;
    if (constructs) {
        // A type alias already supplied its class arguments. A class name
        // uses the same default arguments as its ordinary type reference.
        auto *constructed = ident->Variable()->HasFlag(varbinder::VariableFlags::TYPE_ALIAS)
                                ? target
                                : InstantiateType(checker, target, nullptr, ident->Start());
        if (constructed->IsTypeError()) {
            return constructed;
        }
        factoryClass = constructed->AsObjectType();
        auto *info = checker->Allocator()->New<SignatureInfo>(checker->Types());
        factory = checker->CreateArrowType(checker->Allocator()->New<Signature>(info, factoryClass));
    }
    auto match = MatchClassCall(checker, method->AsMethodType(), call, factory);
    if (!match.has_value() || !CheckCallRestArrayClass(checker, match->applied, call, call->Arguments(),
                                                       factory != nullptr ? 1U : 0U)) {
        return checker->GlobalTypeError();
    }
    checker->ValidateSignatureAccessibility(target, match->applied, call);
    call->SetSignature(match->applied);
    ir::SetFactoryClass(call, factoryClass);
    return match->applied->ReturnType();
}

static Type *GetReturnType(Checker *checker, ir::CallExpression *expr, Type *calleeType)
{
    if (calleeType->IsTypeError()) {
        return checker->GlobalTypeError();
    }

    auto arrows = checker->Relation()->GetArrowTypes(expr->Callee()->TsType());
    if (arrows.empty() && calleeType->IsObjectType() && !expr->IsConstructorCall()) {
        if (auto *result = CheckClassCall(checker, expr, calleeType->AsObjectType()); result != nullptr) {
            return result;
        }
    }
    if (arrows.empty() && !calleeType->IsMethodType() && !expr->IsConstructorCall() &&
        !calleeType->IsExtensionFuncHelperType()) {
        checker->LogError(diagnostic::NO_CALL_SIGNATURE, {calleeType}, expr->Start());
        return checker->GlobalTypeError();
    }

    if (CalleeIsBuiltinArrayStaticCreate(expr) && expr->Arguments().size() == 2U) {
        if (!checker->ValidateResizableArrayDimension(expr->Arguments()[0])) {
            EmitBuiltinArrayCreateMismatch(checker, expr, calleeType);
            return checker->GlobalTypeError();
        }
    }

    auto match = ResolveSignature(checker, expr, calleeType, arrows);

    if (!match.has_value()) {
        if (CalleeIsBuiltinArrayStaticCreate(expr)) {
            EmitBuiltinArrayCreateMismatch(checker, expr, calleeType);
        }
        return checker->GlobalTypeError();
    }

    if (!arrows.empty()) {
        auto selected = std::find_if(arrows.begin(), arrows.end(),
                                     [&](auto *arrow) { return arrow->ArrowSignature() == match->source; });
        ES2PANDA_ASSERT(selected != arrows.end());
        expr->SetArrowView(*selected);
    }
    auto *signature = match->applied;
    expr->SetSignature(signature);
    auto *extensionReceiver = ir::GetExtensionReceiver(expr);
    if (!CheckCallRestArrayClass(checker, signature, expr, expr->Arguments(), extensionReceiver != nullptr ? 1U : 0U)) {
        expr->SetSignature(nullptr);
        return checker->GlobalTypeError();
    }

    if (auto bindings = UnionCallBindings(expr); !bindings.empty()) {
        std::vector<Type *> results;
        results.reserve(bindings.size());
        for (auto const &[receiver, binding] : bindings) {
            results.push_back(
                UnionMethodResult(checker, receiver, std::get<SignatureMatch const *>(binding)->applied, expr));
        }
        return checker->GetNormalizedType(CreateUnionType(checker, Span<Type *const>(results)));
    }

    if (calleeType->IsMethodType()) {
        auto *calleeObj = extensionReceiver == nullptr ? GetCallExpressionCalleeObject(checker, expr, calleeType)
                                                       : util::Helpers::GetContainingObjectType(expr);
        checker->ValidateSignatureAccessibility(calleeObj, signature, expr);
    }

    if (signature->HasSignatureFlag(SignatureFlags::THIS_RETURN_TYPE)) {
        auto *receiver = signature->IsExtensionFunction()
                             ? (extensionReceiver != nullptr ? extensionReceiver : expr->Arguments().front())->TsType()
                             : ResolveThisTypeForThisReturnCall(checker, expr, calleeType);
        // A direct call retains its declaration's receiver-return contract.
        signature = signature->WithReturnType(receiver);
    }
    expr->SetSignature(signature);
    return signature->ReturnType();
}

static bool CheckSuperCall(Checker *checker, ir::Expression const *receiver, Signature const *signature,
                           lexer::SourcePosition const &position)
{
    if (receiver != nullptr && receiver->IsSuperExpression() && signature != nullptr &&
        signature->HasSignatureFlag(SignatureFlags::ABSTRACT)) {
        checker->LogError(diagnostic::ABSTRACT_CALL, {}, position);
        return false;
    }
    return true;
}

static bool IsDirectlyInStaticInit(const ir::AstNode *node)
{
    for (auto *iter = node->Parent(); iter != nullptr; iter = iter->Parent()) {
        if (iter->IsClassProperty()) {
            return iter->HasAnyModifier(ir::ModifierFlags::STATIC);
        }
        if (iter->IsScriptFunction()) {
            auto *func = iter->AsScriptFunction();
            return func->IsStaticBlock();
        }
    }
    return false;
}

static void CheckAsyncCallInStaticInit(Checker *checker, ir::CallExpression *expr)
{
    auto isAsync = [](Signature const *signature) {
        return signature != nullptr && signature->HasFunction() && signature->Function()->IsAsyncFunc();
    };
    auto bindings = UnionCallBindings(expr);
    bool const async = bindings.empty() ? isAsync(expr->Signature())
                                        : std::any_of(bindings.begin(), bindings.end(), [&](auto const &entry) {
                                              return isAsync(std::get<SignatureMatch const *>(entry.second)->applied);
                                          });
    if (async && IsDirectlyInStaticInit(expr)) {
        checker->LogError(diagnostic::ASYNC_CALL_IN_STATIC_INIT, {}, expr->Start());
    }
}

static void CheckCallee(Checker *checker, ir::CallExpression *expr)
{
    checker->CheckNonNullish(expr->Callee());
    Type *baseType = nullptr;
    if (expr->Callee()->IsMemberExpression()) {
        auto *memberExpr = expr->Callee()->AsMemberExpression();
        if (memberExpr->Object() == nullptr) {
            return;
        }
        baseType = memberExpr->ReceiverType();
        if (baseType == nullptr) {
            baseType = checker->GetMemberLookupType(memberExpr->Object()->TsType());
        }
    } else if (expr->Callee()->IsIntrinsicNode()) {
        auto *reference = expr->Callee()->AsIntrinsicNode();
        ES2PANDA_ASSERT(reference->Id() == "directmethod" || reference->Id() == "virtualmethod");
        auto *receiver = reference->Arguments()[2];
        checker->CheckNonNullish(receiver);
        baseType = checker->GetMemberLookupType(receiver->TsType());
    } else {
        return;
    }
    auto *baseTypeObj = baseType->IsObjectType() ? baseType->AsObjectType() : nullptr;
    if (baseTypeObj != nullptr && baseTypeObj->HasTypeFlag(TypeFlag::READONLY) && !baseType->IsAnyArrayOrTupleType()) {
        checker->LogError(diagnostic::READONLY_CALL, {}, expr->Start());
        expr->SetTsType(checker->GlobalTypeError());
    }
    // NOTE(fantianqi): #33001 Need remove method (even any getter or setter) of Required<T>
    if (baseTypeObj != nullptr && (baseTypeObj->IsRequired())) {
        checker->LogError(diagnostic::REQUIRED_CALL, {}, expr->Start());
        expr->SetTsType(checker->GlobalTypeError());
    }
}

static void CheckOverloadCall(Checker *checker, ir::CallExpression *expr)
{
    if (!expr->Callee()->IsMemberExpression() || ir::GetExtensionReceiver(expr) != nullptr ||
        !checker->IsOverloadDeclaration(expr->Callee())) {
        return;
    }

    auto *sig = expr->Signature();
    auto *functionNode = sig->OwnerVar()->Declaration()->Node();
    ir::AstNode *parent = functionNode->Parent();

    bool isExported = util::Helpers::IsExported(functionNode);
    if (parent != nullptr && parent->IsClassDefinition() && parent->AsClassDefinition()->IsNamespaceTransformed() &&
        !parent->AsClassDefinition()->HasAnyModifier(ir::ModifierFlags::DECLARE) && !isExported) {
        checker->LogError(diagnostic::NOT_EXPORTED,
                          {sig->OwnerVar()->Declaration()->Name(), parent->AsClassDefinition()->Ident()->Name()},
                          expr->Start());
    }
}

checker::Type *NodeChecker::Check(ir::CallExpression *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }
    ES2PANDA_ASSERT(!expr->IsOptional());
    expr->SetSignature(nullptr);
    expr->SetArrowView(nullptr);
    ir::SetFactoryClass(expr, nullptr);
    expr->SetUncheckedType(nullptr);

    checker::Type *calleeType = checker->GetMemberLookupType(checker->Analyzer().CheckNode(expr->Callee()));
    if (calleeType->IsTypeError()) {
        return checker->InvalidateType(expr);
    }

    CheckCallee(checker, expr);

    checker::TypeStackElement tse(checker, expr, {{diagnostic::CYCLIC_CALLEE, {}}}, expr->Start());
    ERROR_SANITY_CHECK(checker, !tse.HasTypeError(), return expr->SetTsType(checker->GlobalTypeError()));

    checker::Type *const returnType = WildcardReadType(GetReturnType(checker, expr, calleeType));
    expr->SetTsType(returnType);
    if (returnType->IsTypeError()) {
        return returnType;
    }
    if (expr->ArrowView() != nullptr) {
        expr->SetUncheckedType(
            checker->GuaranteedTypeForUncheckedCast(checker->GlobalAnyType(), expr->Signature()->ReturnType()));
    } else if (UnionCallBindings(expr).empty()) {
        expr->SetUncheckedType(checker->GuaranteedTypeForUncheckedCallReturn(expr->Signature()));
    }


    CheckOverloadCall(checker, expr);
    if (expr->Callee()->IsMemberExpression() && ir::GetExtensionReceiver(expr) == nullptr &&
        !CheckSuperCall(checker, expr->Callee()->AsMemberExpression()->Object(), expr->Signature(), expr->Start())) {
        expr->SetTsType(checker->GlobalTypeError());
    }
    CheckAsyncCallInStaticInit(checker, expr);
    return expr->TsType();
}

// Conditional value conversion applies only to concrete numeric operands.
// A declared numeric upper bound is not permission to discard a symbolic binder.
static bool IsNumericType(Checker *checker, Type *type)
{
    ES2PANDA_ASSERT(!type->IsNeverType());
    return checker->MaybeUnboxType(type)->HasTypeFlag(TypeFlag::NUMERIC);
}

static Type *BiggerNumericType(Checker *checker, Type *t1, Type *t2)
{
    ES2PANDA_ASSERT(IsNumericType(checker, t1));
    ES2PANDA_ASSERT(IsNumericType(checker, t2));

    auto *rel = checker->Relation();

    if (rel->IsSubtypeOf(t1, checker->GlobalDoubleBuiltinType()) ||
        rel->IsSubtypeOf(t2, checker->GlobalDoubleBuiltinType())) {
        return checker->GlobalDoubleBuiltinType();
    }
    if (rel->IsSubtypeOf(t1, checker->GlobalFloatBuiltinType()) ||
        rel->IsSubtypeOf(t2, checker->GlobalFloatBuiltinType())) {
        return checker->GlobalFloatBuiltinType();
    }
    if (rel->IsSubtypeOf(t1, checker->GlobalLongBuiltinType()) ||
        rel->IsSubtypeOf(t2, checker->GlobalLongBuiltinType())) {
        return checker->GlobalLongBuiltinType();
    }
    if (rel->IsSubtypeOf(t1, checker->GlobalIntBuiltinType()) ||
        rel->IsSubtypeOf(t2, checker->GlobalIntBuiltinType())) {
        return checker->GlobalIntBuiltinType();
    }
    if (rel->IsSubtypeOf(t1, checker->GlobalShortBuiltinType()) ||
        rel->IsSubtypeOf(t2, checker->GlobalShortBuiltinType())) {
        return checker->GlobalShortBuiltinType();
    }
    if (rel->IsSubtypeOf(t1, checker->GlobalByteBuiltinType()) ||
        rel->IsSubtypeOf(t2, checker->GlobalByteBuiltinType())) {
        return checker->GlobalByteBuiltinType();
    }
    ES2PANDA_UNREACHABLE();
}

checker::Type *NodeChecker::Check(ir::ChainExpression *chain)
{
    auto *expression = chain->GetExpression();
    expression->SetPreferredType(chain->PreferredType());
    return chain->SetTsType(GetChecker()->Analyzer().CheckNode(expression));
}

// With a null-only receiver there is no member or signature to resolve. The
// index and arguments are still source expressions with their own diagnostics.
static void CheckSkippedOptionalChain(Checker *checker, ir::Expression *expr)
{
    auto &analyzer = checker->Analyzer();
    if (expr->IsMemberExpression()) {
        auto *member = expr->AsMemberExpression();
        CheckSkippedOptionalChain(checker, member->Object());
        if (member->IsComputed()) {
            analyzer.CheckUnreachable(member->Property());
        }
    } else if (expr->IsCallExpression()) {
        auto *call = expr->AsCallExpression();
        CheckSkippedOptionalChain(checker, call->Callee());
        if (auto *types = call->TypeParams(); types != nullptr) {
            for (auto *type : types->Params()) {
                analyzer.CheckUnreachable(type);
            }
        }
        for (auto *argument : call->Arguments()) {
            analyzer.CheckUnreachable(argument);
        }
    } else if (expr->IsTSNonNullExpression()) {
        CheckSkippedOptionalChain(checker, expr->AsTSNonNullExpression()->Expr());
    } else {
        ES2PANDA_ASSERT(expr->IsIdentifier());
    }
}

checker::Type *NodeChecker::Check(ir::ConditionalExpression *expr)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    Checker *const checker = GetChecker();

    auto &analyzer = checker->Analyzer();
    auto &state = analyzer.State();
    auto entry = state.Facts();
    checker->CheckTruthinessOfType(expr->Test());
    auto diagnosticFacts = state.Facts();
    auto known = TryResolveConditionalTestValue(checker, expr->Test());
    auto visit = [&](ir::Expression *branch, bool whenTrue) -> Type * {
        if (expr->PreferredType() != nullptr) {
            branch->SetPreferredType(expr->PreferredType());
        }
        if (branch->IsChainExpression() && !whenTrue && known == true) {
            state.RestoreFlowFacts(diagnosticFacts);
            auto *chain = branch->AsChainExpression();
            checker->LogDiagnostic(diagnostic::NULLISH_OPERAND, {"optional chain"}, chain->Start());
            CheckSkippedOptionalChain(checker, chain->GetExpression());
            chain->SetTsType(checker->GlobalNeverType());
            return nullptr;
        }
        auto next = CheckedOperations::TransferExpression(checker, expr, entry, branch);
        if (!next.reachable) {
            state.RestoreFlowFacts(diagnosticFacts);
            ApplyDiagnosticConditionRefinements(checker, expr->Test(), whenTrue);
            analyzer.CheckUnreachable(branch);
            return nullptr;
        }
        state.RestoreFlowFacts(std::move(next));
        Type *type = analyzer.CheckNode(branch);
        return state.HasNormalContinuation() ? type : nullptr;
    };
    auto *consequent = expr->Consequent();
    auto *alternate = expr->Alternate();
    Type *consequentType = visit(consequent, true);
    Type *alternateType = visit(alternate, false);
    auto flow = CheckedOperations::TransferExpression(checker, expr, std::move(entry));
    if (flow.reachable) {
        state.RestoreFlowFacts(std::move(flow));
    } else {
        diagnosticFacts.reachable = false;
        state.RestoreFlowFacts(std::move(diagnosticFacts));
    }
    if (consequentType == nullptr || alternateType == nullptr) {
        auto *type = consequentType != nullptr ? consequentType : alternateType;
        return expr->SetTsType(type == nullptr ? checker->GlobalNeverType() : checker->GetNormalizedType(type));
    }

    if (checker->IsTypeIdenticalTo(consequentType, alternateType)) {
        expr->SetTsType(consequentType);
    } else {
        Type *consequentTypeUnderly =
            consequentType->IsNumericEnumType() ? consequentType->AsEnumType()->Underlying() : consequentType;
        Type *alternateTypeUnderly =
            alternateType->IsNumericEnumType() ? alternateType->AsEnumType()->Underlying() : alternateType;
        if (IsNumericType(GetChecker(), consequentTypeUnderly) && IsNumericType(GetChecker(), alternateTypeUnderly)) {
            expr->SetTsType(BiggerNumericType(GetChecker(), consequentTypeUnderly, alternateTypeUnderly));
        } else {
            expr->SetTsType(
                checker->GetNormalizedType(checker::CreateUnionType(checker, {consequentType, alternateType})));
        }
    }

    return expr->TsType();
}

static bool HasGenericTypeParams(const checker::Type *type)
{
    if (type == nullptr || type->IsTypeError()) {
        return false;
    }
    if (type->IsArrowType()) {
        return !type->AsArrowType()->ArrowSignature()->TypeParams().empty();
    }
    if (!type->IsMethodType()) {
        return false;
    }
    auto &sigs = type->AsMethodType()->CallSignatures();
    for (auto *sig : sigs) {
        if (!sig->TypeParams().empty()) {
            return true;
        }
    }
    return false;
}

// Generic function/method references used as values require explicit type arguments.
static Type *CheckExplicitTypeArgumentsRequired(Checker *checker, ir::Expression *const use, Type *type)
{
    ir::Expression *top = use;
    while (top->Parent()->IsMemberExpression() && !top->Parent()->AsMemberExpression()->IsComputed() &&
           top->Parent()->AsMemberExpression()->Property() == top) {
        top = top->Parent()->AsMemberExpression();
    }
    const bool usedAsCall = IsUsedAsCall(top);
    const bool usedAsExplicitInstantiation = top->Parent()->IsGenericInstantiatedNode();
    const bool hasGenericTypeParams = HasGenericTypeParams(type);
    if (hasGenericTypeParams && !usedAsCall && !usedAsExplicitInstantiation) {
        util::StringView name;
        util::StringView func = "function";
        if (use->IsIdentifier()) {
            name = use->AsIdentifier()->Name();
        } else {
            auto *prop = use->AsMemberExpression()->Property();
            name = prop->IsIdentifier() ? prop->AsIdentifier()->Name() : func;
        }
        checker->LogError(diagnostic::EXPLICIT_TYPE_ARGUMENTS_REQUIRED, {name}, use->Start());
        return checker->GlobalTypeError();
    }
    return nullptr;
}

// Handles non-method types and cases where the method reference is actually a call or overload declaration.
static Type *HandleNonMethodAndCallSite(Checker *checker, ir::Expression *use, Type *type)
{
    auto *parent = use->Parent();

    if (!type->IsMethodType()) {
        if (parent != nullptr && parent->IsCallExpression() && type->IsObjectType() && use->IsMemberExpression()) {
            checker->ValidateCallExpressionIdentifier(use->AsMemberExpression()->Property()->AsIdentifier(), type);
        }
        return type;
    }

    ir::Expression *expr = use;
    while (expr->Parent()->IsMemberExpression() && !expr->Parent()->AsMemberExpression()->IsComputed() &&
           expr->Parent()->AsMemberExpression()->Property() == expr) {
        expr = expr->Parent()->AsMemberExpression();
    }

    parent = expr->Parent();
    if (parent != nullptr) {
        if (parent->IsCallExpression() && parent->AsCallExpression()->Callee() == expr) {
            return type;
        }
        if (parent->IsOverloadDeclaration()) {
            return type;
        }
        if (parent->IsAssignmentExpression() && parent->AsAssignmentExpression()->Left() == expr) {
            return type;
        }
    }

    if (type->AsMethodType()->IsAccessor()) {
        auto *accessors =
            expr->IsIdentifier() ? expr->AsIdentifier()->Accessors() : expr->AsMemberExpression()->Accessors();
        // Property checking selected the actual read operation. An overload
        // collection or its first getter cannot replace that selection.
        ES2PANDA_ASSERT(accessors != nullptr || checker->IsAnyError());
        auto *getter = accessors == nullptr ? nullptr : accessors->Getter();
        return getter == nullptr ? checker->GlobalTypeError() : getter->ReturnType();
    }

    return nullptr;
}

// Binding a method fixes its receiver-dependent result. The declaration stays
// unchanged; the value contract names the actual captured receiver, including a
// symbolic membership or the derived object denoted by super.
static Signature const *BindMethodResult(Signature const *signature, Type *receiver)
{
    if (!signature->HasSignatureFlag(SignatureFlags::THIS_RETURN_TYPE)) {
        return signature;
    }
    ES2PANDA_ASSERT(receiver != nullptr);
    auto flags = signature->Flags();
    flags &= ~SignatureFlags::THIS_RETURN_TYPE;
    return signature->WithReturnType(receiver)->WithFlags(flags);
}

// Validates method reference usage and converts method types to arrow function types when valid.
static Type *TransformMethodTypeToArrow(Checker *checker, ir::Expression *use, Type *methodType)
{
    auto *functionType = methodType->AsMethodType();
    auto &signatures = functionType->CallSignatures();

    auto getUseSite = [use]() {
        return use->IsIdentifier() ? use->Start() : use->AsMemberExpression()->Property()->Start();
    };

    if (!signatures.empty()) {
        auto *first = signatures.front();
        if (first->HasSignatureFlag(SignatureFlags::PRIVATE)) {
            checker->LogError(diagnostic::PRIVATE_OR_PROTECTED_METHOD_AS_VALUE, {"Private"}, getUseSite());
            return checker->GlobalTypeError();
        }
        if (first->HasSignatureFlag(SignatureFlags::PROTECTED)) {
            checker->LogError(diagnostic::PRIVATE_OR_PROTECTED_METHOD_AS_VALUE, {"Protected"}, getUseSite());
            return checker->GlobalTypeError();
        }
    }

    if (signatures.size() != 1U) {
        checker->LogError(diagnostic::OVERLOADED_METHOD_AS_VALUE, getUseSite());
        return checker->GlobalTypeError();
    }
    auto *selected = signatures.front();
    selected = checker::ResolveInferredReturnType(checker, selected);
    if (selected->ReturnType()->IsTypeError()) {
        return checker->GlobalTypeError();
    }
    // A generic reference gets its array class after explicit type arguments are applied.
    if (selected->TypeParams().empty() && !CheckRestArrayClass(checker, selected, use)) {
        return checker->GlobalTypeError();
    }
    selected = BindMethodResult(selected, MethodReceiverType(use));
    return checker->CreateArrowType(selected);
}

// Method-reference handling: generic rules, call-site behavior, and performs arrow conversion.
static Type *TransformTypeForMethodReference(Checker *checker, ir::Expression *const use, Type *type)
{
    ES2PANDA_ASSERT(use->IsIdentifier() || use->IsMemberExpression());

    if (auto *errType = CheckExplicitTypeArgumentsRequired(checker, use, type); errType != nullptr) {
        return errType;
    }

    if (auto *early = HandleNonMethodAndCallSite(checker, use, type); early != nullptr) {
        return early;
    }

    return TransformMethodTypeToArrow(checker, use, type);
}

checker::Type *NodeChecker::Check(ir::Identifier *expr)
{
    return CheckIdentifier(expr, nullptr);
}

checker::Type *NodeChecker::CheckIdentifier(ir::Identifier *expr, Type *extracted)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    Checker *checker = GetChecker();

    auto *type = checker->ResolveIdentifier(expr, extracted);
    auto *identType = TransformTypeForMethodReference(checker, expr, type);

    if (expr->TsType() != nullptr && expr->TsType()->IsTypeError()) {
        return expr->TsType();
    }
    ES2PANDA_ASSERT(expr->Variable() != nullptr && identType != nullptr);
    return expr->SetTsType(identType);
}

static checker::Type *GetTypeOfTupleElement(checker::Checker *checker, ir::MemberExpression *expr,
                                            checker::Type *baseType)
{
    ES2PANDA_ASSERT(baseType->IsTupleType());
    auto const idxIfAny = checker->GetTupleElementAccessValue(expr->Property());
    return idxIfAny.has_value() ? baseType->AsTupleType()->GetTypeAtIndex(*idxIfAny) : nullptr;
}

static bool CheckRequiredCallError(ir::MemberExpression const *expression)
{
    auto *accessors = expression->Accessors();
    if (accessors == nullptr) {
        return false;
    }
    for (auto *operation : {accessors->Getter(), accessors->Setter()}) {
        auto *owner = operation == nullptr ? nullptr : operation->Owner();
        if (owner != nullptr && owner->GetDeclNode() != nullptr && owner->GetDeclNode()->IsClassDefinition()) {
            return true;
        }
    }
    return false;
}

static std::pair<checker::Type *, varbinder::LocalVariable *> ResolveObjectMember(Checker *checker,
                                                                                ir::MemberExpression *expr,
                                                                                Type *extracted)
{
    auto *owner = expr->ObjType();
    auto name = expr->Property()->AsIdentifier()->Name();
    if (!owner->ReExports().empty() && owner->GetProperty(checker, name, PropertySearchFlags::SEARCH_ALL) == nullptr) {
        if (auto [exporter, exportedName] = FindReExport(owner, expr, name, checker); exporter != nullptr) {
            // Resolution records the declaring object and binding. Keep the
            // source selector so it can resolve again during call inference.
            owner = exporter;
            name = exportedName;
            expr->SetReceiverType(exporter);
        }
    }
    auto resolveRes = ResolveMemberReference(checker, expr, owner, name, extracted);
    if (expr->ObjType() != nullptr && expr->ObjType()->IsRequired() && CheckRequiredCallError(expr)) {
        checker->LogError(diagnostic::REQUIRED_CALL, {}, expr->Start());
        return {checker->GlobalTypeError(), nullptr};
    }
    switch (resolveRes.size()) {
        case 0U: {
            /* resolution failed, error already reported */
            return {nullptr, nullptr};
        }
        case 1U: {
            if (resolveRes[0].kind == ResolvedKind::PROPERTY) {
                auto var = resolveRes[0].variable->AsLocalVariable();
                checker->ValidatePropertyAccess(var, expr->ObjType(), expr->Property());
                auto *accessors = expr->Accessors();
                if (accessors != nullptr) {
                    auto *getter = accessors->Getter();
                    auto *setter = accessors->Setter();
                    auto *type = getter != nullptr ? getter->ReturnType() : setter->Params().back()->TsType();
                    return {type, var};
                }
                return {checker->GetTypeOfVariable(var), var};
            }

            if (resolveRes[0].kind == ResolvedKind::EXTENSION_ACCESSOR) {
                auto *accessors = expr->Accessors();
                ES2PANDA_ASSERT(accessors != nullptr);
                auto *getter = accessors->Getter();
                auto *setter = accessors->Setter();
                return {getter != nullptr ? getter->ReturnType() : setter->Params().back()->TsType(), nullptr};
            }

            return {checker->GetTypeOfVariable(resolveRes[0].variable), nullptr};
        }
        case 2U: {
            auto classMethodType = checker->GetTypeOfVariable(resolveRes[1].variable);
            auto extensionMethodType = checker->GetTypeOfVariable(resolveRes[0].variable);
            auto *resolvedType = extensionMethodType;
            if (classMethodType->IsArrowType()) {
                return {resolveRes[0].variable->TsType(), nullptr};
            }

            if (classMethodType->IsMethodType()) {
                ES2PANDA_ASSERT(extensionMethodType->IsMethodType());
                resolvedType = checker->CreateExtensionFuncHelperType(classMethodType->AsMethodType(),
                                                                      extensionMethodType->AsMethodType());
            }
            return {resolvedType, nullptr};
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

// A tuple's named members are declared on its wrapper. Its indexed slots keep
// their individual source types.
static Type *NamedMemberReceiver(Type *type)
{
    return type->IsTupleType() ? type->AsTupleType()->GetWrapperType() : type;
}

static Type *CheckUnionMember(Checker *checker, ir::MemberExpression *expr, UnionType *receivers, Type *extracted)
{
    auto *binding = expr->Object()->Variable();
    if (binding != nullptr && binding->Declaration() != nullptr && binding->Declaration()->IsTypeAliasDecl()) {
        checker->LogError(diagnostic::STATIC_UNION, {}, expr->Start());
        return checker->GlobalTypeError();
    }
    auto mismatch = [&]() {
        checker->LogError(diagnostic::MEMBER_TYPE_MISMATCH_ACROSS_UNION, {}, expr->Start());
        return checker->GlobalTypeError();
    };
    auto *call = IsUsedAsCall(expr) ? expr->Parent()->AsCallExpression() : nullptr;
    bool const writes = (GetInitialSearchFlags(expr) & PropertySearchFlags::IS_SETTER) != 0;
    std::vector<std::pair<Type *, MethodType *>> methods;
    std::vector<Type *> properties;
    bool missing = false;
    for (auto *type : receivers->ConstituentTypes()) {
        auto *receiver = NamedMemberReceiver(type);
        auto *lookup = NamedMemberReceiver(checker->GetMemberLookupType(type));
        Type *member = nullptr;
        varbinder::LocalVariable *field = nullptr;
        expr->SetAccessors(nullptr);
        if (lookup->IsObjectType()) {
            expr->SetReceiverType(lookup->AsObjectType());
            std::tie(member, field) = ResolveObjectMember(checker, expr, extracted);
        } else if (lookup->IsArrayType() && expr->Property()->AsIdentifier()->Name() == "length") {
            member = checker->GlobalIntBuiltinType();
        } else {
            checker->LogError(diagnostic::UNION_MEMBER_ILLEGAL_TYPE, {receivers}, expr->Start());
            return checker->GlobalTypeError();
        }
        if (member == nullptr) {
            missing = true;  // ResolveObjectMember diagnoses the missing declaration on this receiver.
            continue;
        }
        if (member->IsTypeError()) {
            return member;
        }
        if (member->IsExtensionFuncHelperType()) {
            // LEGACY union dispatch selects virtual methods. If a method is
            // inapplicable on one receiver, an extension could still match an
            // ordinary call there. Union calls lack that static-call fallback.
            member = member->AsExtensionFuncHelperType()->ClassMethodType();
        }
        if (member->IsMethodType()) {
            auto *method = member->AsMethodType();
            if (method->Variable()->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
                checker->LogError(diagnostic::OVERLOADED_UNION_CALL, {}, expr->Start());
                return checker->GlobalTypeError();
            }
            if (call == nullptr) {
                checker->LogError(method->CallSignatures().size() > 1U ? diagnostic::OVERLOADED_METHOD_AS_VALUE
                                                                       : diagnostic::UNION_MEMBER_METHOD_REFERENCE,
                                  {}, expr->Start());
                return checker->GlobalTypeError();
            }
            methods.emplace_back(receiver, method);
        } else {
            // A read produces one of the declared results. A store uses one conversion
            // for the value supplied to every possible receiver.
            if (writes && !properties.empty() && !checker->IsTypeIdenticalTo(properties.front(), member)) {
                return mismatch();
            }
            properties.push_back(writes ? member : WildcardReadType(member));
            if (expr->Accessors() != nullptr) {
                expr->AddComponentTypeMemberAccessor(checker->Allocator(), receiver, expr->Accessors());
            } else {
                expr->AddComponentTypeMemberAccessor(checker->Allocator(), receiver, field);
            }
        }
    }
    if (missing) {
        return checker->GlobalTypeError();
    }
    if (methods.empty()) {
        expr->SetReceiverType(receivers);
        return CreateUnionType(checker, std::move(properties));
    }
    if (!properties.empty()) {
        return mismatch();
    }
    auto *signature = CheckUnionArguments(checker, expr, call, call->Arguments(),
                                          Span<std::pair<Type *, MethodType *> const>(methods));
    if (signature == nullptr) {
        return mismatch();
    }
    call->SetSignature(signature);
    expr->SetReceiverType(receivers);
    return methods.front().second;
}

static checker::Type *GetUnionMemberGuardType(Checker *checker, ir::MemberExpression const *expression)
{
    std::vector<checker::Type *> guards;
    for (auto const &[type, accessor] : expression->GetComponentTypeMemberAccessors()) {
        checker::Type *guard = nullptr;
        if (auto *operations = std::get_if<checker::AccessorResolution const *>(&accessor)) {
            if ((*operations)->Getter() != nullptr) {
                guard = checker->GuaranteedTypeForUncheckedCallReturn((*operations)->Getter());
            }
        } else if (auto *field = std::get_if<varbinder::LocalVariable *>(&accessor); field != nullptr && *field != nullptr) {
            guard = checker->GuaranteedTypeForUncheckedPropertyAccess(*field);
        }
        if (guard != nullptr) {
            guards.push_back(guard);
        }
    }
    // Absence of a guard is not the empty source type. Never here would change
    // the emitted member slot, including primitive getters such as Array.length.
    return guards.empty() ? nullptr : checker::CreateUnionType(checker, std::move(guards));
}

static bool IsMemberAssignment(ir::MemberExpression const *expr)
{
    auto *parent = expr->Parent();
    return parent->IsDestructuring() ? parent->Parent()->IsAssignmentExpression()
                                    : parent->IsAssignmentExpression() && parent->AsAssignmentExpression()->Left() == expr;
}

static checker::Type *AdjustMemberType(Checker *checker, ir::MemberExpression *expr, checker::Type *type,
                                      EPtr<checker::Type> &uncheckedType)
{
    auto *const objType = expr->ReceiverType();
    ES2PANDA_ASSERT(objType != nullptr);
    if (objType->IsUnionType()) {
        uncheckedType = GetUnionMemberGuardType(checker, expr);
    } else if (auto *accessors = expr->Accessors(); accessors != nullptr && accessors->Getter() != nullptr) {
        uncheckedType = checker->GuaranteedTypeForUncheckedCallReturn(accessors->Getter());
    } else if (expr->PropVar() != nullptr && !Checker::IsVariableGetterSetter(expr->PropVar())) {
        uncheckedType = checker->GuaranteedTypeForUncheckedPropertyAccess(expr->PropVar());
    } else if (expr->IsComputed() && objType->IsArrayType()) {
        auto *element = objType->AsArrayType()->ElementType();
        RuntimeTypeQuery query(objType->Domain());
        auto const &slot = query.GetArrayElement(objType);
        // A recursive descriptor may use a wider reference carrier. Reads still
        // need the source element's guard after writes through a broader view.
        if (slot.kind != RuntimeType::Kind::PRIMITIVE &&
            !TypeRelation::IsRuntimeSubtypeOf(objType->Domain(), slot, query.Get(element))) {
            element = checker->GlobalAnyType();
        }
        uncheckedType = checker->GuaranteedTypeForUncheckedCast(element, type);
    } else if (expr->IsComputed() && objType->IsTupleType()) {
        if (!checker->ValidateTupleIndex(objType->AsTupleType(), expr, false)) {
            return checker->InvalidateType(expr);
        }
        uncheckedType =
            checker->MaybeBoxType(GetTypeOfTupleElement(checker, expr, objType));
    }
    if (!IsMemberAssignment(expr) && type != nullptr) {
        type = WildcardReadType(type);
    }
    expr->SetTsType(type == nullptr ? checker->GlobalTypeError() : type);
    return expr->TsType();
}

static checker::Type *ResolveMemberType(Checker *checker, ir::MemberExpression *expr, checker::ObjectType *objectType,
                                       EPtr<checker::Type> &uncheckedType, Type *extracted)
{
    expr->SetReceiverType(objectType);
    auto [resType, resVar] = ResolveObjectMember(checker, expr, extracted);
    if (resType == nullptr) {
        return checker->InvalidateType(expr);
    }
    expr->SetPropVar(resVar);
    return AdjustMemberType(checker, expr, resType, uncheckedType);
}

static bool CheckArrayIndexValue(Checker *checker, ir::MemberExpression *expr)
{
    std::size_t index;

    auto const &number = expr->Property()->AsNumberLiteral()->Number();

    if (number.IsInteger()) {
        auto const value = number.GetValueAndCastTo<int64_t>();
        if (value < 0) {
            checker->LogError(diagnostic::NEGATIVE_INDEX, {}, expr->Property()->Start());
            return false;
        }
        index = static_cast<std::size_t>(value);
    } else {
        ES2PANDA_ASSERT(number.IsReal());
        auto value = number.GetValueAndCastTo<double>();
        double fraction = std::modf(value, &value);
        if (value < 0.0 || fraction >= std::numeric_limits<double>::epsilon()) {
            checker->LogError(diagnostic::INDEX_NEGATIVE_OR_FRACTIONAL, {}, expr->Property()->Start());
            return false;
        }
        index = static_cast<std::size_t>(value);
    }

    if (expr->Object()->IsArrayExpression() && expr->Object()->AsArrayExpression()->Elements().size() <= index) {
        checker->LogError(diagnostic::INDEX_OOB, {}, expr->Property()->Start());
        return false;
    }

    return true;
}

static Type *FindIndexMethod(Checker *checker, ObjectType *object, std::string_view methodName)
{
    // Include static methods so an invalid static index declaration gets its diagnostic.
    auto flags = PropertySearchFlags::SEARCH_METHOD | PropertySearchFlags::SEARCH_IN_BASE |
                 PropertySearchFlags::SEARCH_IN_INTERFACES;
    auto *method = object->GetProperty(checker, methodName, flags);
    auto *type = method == nullptr ? nullptr : checker->GetTypeOfVariable(method);
    if (type == nullptr || type->IsTypeError()) {
        return type;
    }

    const size_t arity = methodName == compiler::Signatures::SET_INDEX_METHOD ? 2 : 1;
    auto invalidIndexer = [arity](Signature const *signature) {
        return !signature->HasFunction() || signature->HasRestParameter() || signature->ArgCount() != arity ||
               signature->MinArgCount() != arity || signature->Function()->IsDeclaredAsync();
    };
    auto const &signatures = type->AsMethodType()->CallSignatures();
    auto firstInvalid = std::find_if(signatures.begin(), signatures.end(), invalidIndexer);
    if (firstInvalid == signatures.end()) {
        return type;
    }

    // Only the required indexer parameters participate in the lookup.
    // An overload alias can otherwise admit optional or rest arguments.
    ArenaVector<Signature const *> indexers(signatures.begin(), firstInvalid, checker->Allocator()->Adapter());
    std::remove_copy_if(std::next(firstInvalid), signatures.end(), std::back_inserter(indexers), invalidIndexer);
    return indexers.empty() ? nullptr : type->AsMethodType()->WithSignatures(std::move(indexers));
}

static checker::Type *CheckIndexAccessMethod(Checker *checker, ir::MemberExpression *expr, Type *extracted)
{
    bool const enumReceiver = expr->ObjType()->IsEnumType();
    if (enumReceiver) {
        auto *binding = GetTargetRef(expr);
        if (binding == nullptr || !binding->HasFlag(varbinder::VariableFlags::CLASS_OR_INTERFACE_OR_ENUM)) {
            return checker->TypeError(expr, diagnostic::ENUM_INDEX_REQUIRES_TYPE_NAME, {}, expr->Object()->Start());
        }
    }
    bool const writes = IsMemberAssignment(expr);
    std::string_view const methodName =
        writes ? compiler::Signatures::SET_INDEX_METHOD : compiler::Signatures::GET_INDEX_METHOD;
    auto *const method = FindIndexMethod(checker, expr->ObjType(), methodName);
    if (writes && expr->ObjType()->IsReadonlyArrayType()) {
        checker->LogError(diagnostic::READONLY_ARRAYLIKE_MODIFICATION, {}, expr->Start());
        return nullptr;
    }

    if (method == nullptr) {
        checker->LogError(diagnostic::NO_INDEX_ACCESS_METHOD, {}, expr->Start());
        return nullptr;
    }
    if (method->IsTypeError()) {
        return method;
    }

    if (expr->ObjType()->IsResizableArrayType() && expr->Property()->IsNumberLiteral()) {
        CheckArrayIndexValue(checker, expr);
    }

    auto const &signatures = method->AsMethodType()->CallSignatures();
    ArenaVector<ir::Expression *> arguments {checker->Allocator()->Adapter()};
    arguments.emplace_back(expr->Property());
    auto match = [&]() -> std::optional<SignatureMatch> {
        if (extracted != nullptr) {
            return MatchArgumentsWithValues(checker, Span<Signature const *const>(signatures), arguments,
                                            {&extracted, 1}, expr);
        }
        auto *assignment = writes ? expr->Parent()->AsAssignmentExpression() : nullptr;
        if (assignment != nullptr) {
            arguments.emplace_back(assignment->Right());
        }
        auto *source = assignment != nullptr ? static_cast<ir::Expression *>(assignment) : expr;
        return checker->MatchOrderSignatures(Span<Signature const *const>(signatures), arguments, source,
                                             CallMode::NORMAL, "indexing");
    }();
    if (!match.has_value()) {
        checker->LogError(diagnostic::MISSING_INDEX_ACCESSOR_WITH_SIG, {}, expr->Property()->Start());
        return nullptr;
    }

    auto *signature = match->applied;
    checker->ValidateSignatureAccessibility(expr->ObjType(), signature, expr);
    if (!CheckSuperCall(checker, expr->Object(), signature, expr->Start())) {
        return nullptr;
    }
    ES2PANDA_ASSERT(signature->Function() != nullptr);

    if ((writes || !enumReceiver) && checker->IsClassStaticMethod(expr->ObjType(), signature)) {
        checker->LogError(diagnostic::PROP_IS_STATIC, {methodName, expr->ObjType()->Name()}, expr->Property()->Start());
        if (!writes) {
            return nullptr;
        }
    }
    if (!signature->HasSignatureFlag(SignatureFlags::STATIC)) {
        expr->AddComponentTypeMemberAccessor(checker->Allocator(), expr->ObjType(),
                                             checker->Allocator()->New<SignatureMatch>(*match));
    }
    return writes ? GetCallParameterType(checker, signature, 1, false)
                  : MethodResultType(MethodReceiverType(expr), signature);
}

static Type *CheckUnionIndexRead(Checker *checker, ir::MemberExpression *expr, UnionType *receivers)
{
    auto *index = expr->Property();
    bool arrayIndex = false;
    std::vector<Type *> elements;
    std::vector<std::pair<Type *, MethodType *>> methods;
    for (auto *type : receivers->ConstituentTypes()) {
        auto *receiver = checker->GetMemberLookupType(type);
        if (receiver->IsTupleType()) {
            if (!checker->ValidateTupleIndex(receiver->AsTupleType(), expr)) {
                return checker->GlobalTypeError();
            }
            elements.push_back(GetTypeOfTupleElement(checker, expr, receiver));
        } else if (receiver->IsArrayType()) {
            elements.push_back(WildcardReadType(receiver->AsArrayType()->ElementType()));
            arrayIndex = true;
        } else if (receiver->IsEnumType()) {
            return checker->TypeError(expr, diagnostic::ENUM_INDEX_REQUIRES_TYPE_NAME, {}, expr->Object()->Start());
        } else if (receiver->IsObjectType()) {
            auto *method = FindIndexMethod(checker, receiver->AsObjectType(), compiler::Signatures::GET_INDEX_METHOD);
            if (method == nullptr) {
                checker->LogError(diagnostic::NO_INDEX_ACCESS_METHOD, {}, expr->Start());
                return checker->GlobalTypeError();
            }
            if (method->IsTypeError()) {
                return method;
            }
            methods.emplace_back(receiver, method->AsMethodType());
            continue;
        } else {
            checker->LogError(diagnostic::INDEX_ON_INVALID_TYPE, {}, expr->Object()->Start());
            return checker->GlobalTypeError();
        }
        expr->AddComponentTypeMemberAccessor(checker->Allocator(), receiver,
                                             static_cast<varbinder::LocalVariable *>(nullptr));
    }

    if (methods.empty()) {
        checker->Analyzer().CheckNode(index);
    } else {
        ArenaVector<ir::Expression *> operands {checker->Allocator()->Adapter()};
        operands.push_back(index);
        if (CheckUnionArguments(checker, expr, expr, operands, Span<std::pair<Type *, MethodType *> const>(methods)) ==
            nullptr) {
            checker->LogError(diagnostic::MISSING_INDEX_ACCESSOR_WITH_SIG, {}, index->Start());
            return checker->GlobalTypeError();
        }
    }
    if (arrayIndex &&
        (!checker->ValidateArrayIndex(index) || (index->IsNumberLiteral() && !CheckArrayIndexValue(checker, expr)))) {
        return checker->GlobalTypeError();
    }
    for (auto const &[receiver, binding] : expr->GetComponentTypeMemberAccessors()) {
        auto *match = std::get_if<SignatureMatch const *>(&binding);
        if (match == nullptr) {
            continue;
        }
        auto *signature = (*match)->applied;
        if (arrayIndex) {
            auto *source = index->TsType();
            auto *intrinsic = source->IsNumericEnumType() ? source->AsEnumType()->Underlying() : source;
            auto *parameter = GetCallParameterType(checker, signature, 0, false);
            auto *relation = checker->Relation();
            // A native array consumes an integer index. A nominal indexer can
            // share its conversion, or both can take the original value.
            if (!relation->IsIdenticalTo(intrinsic, parameter) &&
                !(relation->IsSubtypeOf(source, intrinsic) && relation->IsSubtypeOf(source, parameter))) {
                checker->LogError(diagnostic::MISSING_INDEX_ACCESSOR_WITH_SIG, {}, index->Start());
                return checker->GlobalTypeError();
            }
        }
        auto *owner = receiver->AsObjectType();
        if (checker->IsClassStaticMethod(owner, signature)) {
            checker->LogError(diagnostic::PROP_IS_STATIC, {compiler::Signatures::GET_INDEX_METHOD, owner->Name()},
                              index->Start());
            return checker->GlobalTypeError();
        }
        elements.push_back(UnionMethodResult(checker, receiver, signature, expr));
    }
    return checker->GetNormalizedType(CreateUnionType(checker, std::move(elements)));
}

static checker::Type *CheckComputedMember(Checker *checker, ir::MemberExpression *expr, checker::Type *baseType,
                                          Type *extracted)
{
    if (baseType->IsArrayType()) {
        auto *index = expr->Property();
        checker->Analyzer().CheckNode(index);
        if (checker->ValidateArrayIndex(index) && index->IsNumberLiteral()) {
            CheckArrayIndexValue(checker, expr);
        }
        return baseType->AsArrayType()->ElementType();
    }
    if (baseType->IsTupleType()) {
        // Slot selection uses the index literal after checking it as source.
        checker->Analyzer().CheckNode(expr->Property());
        if (!checker->ValidateTupleIndex(baseType->AsTupleType(), expr)) {
            return baseType;
        }
        auto *element = GetTypeOfTupleElement(checker, expr, baseType);
        if (element == nullptr) {
            return baseType;
        }
        // Tuple fields use the boxed element representation for stores.
        return IsMemberAssignment(expr) ? checker->MaybeBoxType(element) : element;
    }

    if (baseType->IsObjectType()) {
        return CheckIndexAccessMethod(checker, expr, extracted);
    }

    checker->LogError(diagnostic::INDEX_ON_INVALID_TYPE, {}, expr->Object()->Start());
    return checker->GlobalTypeError();
}

static void TypeErrorOnMissingProperty(ir::MemberExpression *expr, checker::Type *baseType, checker::Checker *checker)
{
    std::ignore = checker->TypeError(expr, diagnostic::PROPERTY_NONEXISTENT,
                                     {expr->Property()->AsIdentifier()->Name(), baseType}, expr->Object()->Start());
}

static bool HasMemberForLookup(Checker *checker, ir::MemberExpression const *expr, Type *receiver)
{
    if (expr->IsComputed()) {
        if (receiver->IsArrayType() || receiver->IsTupleType()) {
            return true;
        }
        return receiver->IsObjectType() &&
               FindIndexMethod(checker, receiver->AsObjectType(), IsMemberAssignment(expr)
                                                                    ? compiler::Signatures::SET_INDEX_METHOD
                                                                    : compiler::Signatures::GET_INDEX_METHOD) != nullptr;
    }
    auto name = expr->Property()->AsIdentifier()->Name();
    if (receiver->IsArrayType() && name == "length") {
        return true;
    }
    receiver = NamedMemberReceiver(receiver);
    auto *object = receiver->IsObjectType() ? receiver->AsObjectType()
                  : receiver->IsArrowType() ? checker->GlobalBuiltinFunctionType()
                  : receiver->IsArrayType() ? checker->GlobalObjectType()
                                            : nullptr;
    return object != nullptr &&
           PreferPartialInheritedField(checker, object, object->GetReExportAliasValue(name),
                                       GetSearchFlags(expr, GetTargetRef(expr), object)) != nullptr;
}

// Compare the contracts of applicable declarations without manufacturing an
// arrow or a combined method signature. Every result keeps its real receiver.
static bool IsMoreSpecificMemberCall(Checker *checker, Signature const *candidate, Signature const *other)
{
    if (candidate->ArgCount() != other->ArgCount() ||
        candidate->MinimumParameterCount() != other->MinimumParameterCount() ||
        candidate->HasRestParameter() != other->HasRestParameter()) {
        return false;
    }
    auto *relation = checker->Relation();
    for (size_t i = 0; i < candidate->ArgCount(); ++i) {
        if (!relation->IsSubtypeOf(candidate->Params()[i]->TsType(), other->Params()[i]->TsType())) {
            return false;
        }
    }
    if (candidate->HasRestParameter() &&
        !relation->IsSubtypeOf(candidate->RestVar()->TsType(), other->RestVar()->TsType())) {
        return false;
    }
    return relation->IsSubtypeOf(candidate->ReturnType(), other->ReturnType());
}

// A common complete contract can be selected without visiting arguments or
// manufacturing a combined method/arrow. Keep the real declaration receiver.
// Overloaded, unfinished or generic groups do not provide one closed value
// contract here. Value/index access currently needs an explicit receiver in that
// case; named calls still use the legacy applicability selection below.
static Type *SelectCommonMethodReceiver(Checker *checker, ir::MemberExpression *expression,
                                        std::vector<Type *> const &receivers)
{
    std::vector<std::pair<Type *, Signature const *>> contracts;
    for (auto *receiver : receivers) {
        if (!receiver->IsObjectType()) {
            return nullptr;
        }
        auto *object = receiver->AsObjectType();
        Type *type;
        if (expression->IsComputed()) {
            type = FindIndexMethod(checker, object, IsMemberAssignment(expression) ? compiler::Signatures::SET_INDEX_METHOD
                                                                                  : compiler::Signatures::GET_INDEX_METHOD);
        } else {
            auto *property = PreferPartialInheritedField(
                checker, object, object->GetReExportAliasValue(expression->Property()->AsIdentifier()->Name()),
                GetSearchFlags(expression, GetTargetRef(expression), object));
            type = property == nullptr ? nullptr : checker->GetTypeOfVariable(property);
        }
        if (type == nullptr || !type->IsMethodType() || type->AsMethodType()->IsAccessor()) {
            return nullptr;
        }
        auto const &signatures = type->AsMethodType()->CallSignatures();
        if (signatures.size() != 1U) {
            return nullptr;
        }
        auto *signature = signatures.front();
        if (!signature->TypeParams().empty() || signature->HasSignatureFlag(SignatureFlags::NEED_RETURN_TYPE) ||
            ContainsTypeError(signature->ReturnType())) {
            return nullptr;
        }
        contracts.emplace_back(receiver, BindMethodResult(signature, MethodReceiverType(expression)));
    }
    for (auto const &candidate : contracts) {
        if (std::all_of(contracts.begin(), contracts.end(), [&](auto const &other) {
                return SignatureIsSubtypeOf(checker->Relation(), candidate.second, other.second);
            })) {
            return candidate.first;
        }
    }
    return nullptr;
}

static Type *SelectIntersectionMemberReceiver(Checker *checker, ir::MemberExpression *expr,
                                              std::vector<Type *> const &receivers)
{
    if (receivers.empty()) {
        return nullptr;
    }
    if (receivers.size() == 1) {
        return receivers.front();
    }
    auto *call = expr->Parent()->IsCallExpression() && expr->Parent()->AsCallExpression()->Callee() == expr
                     ? expr->Parent()->AsCallExpression()
                     : nullptr;
    // A block on the call's line must be consumed by the call. A common
    // method contract can omit a callback accepted by another receiver.
    if (call == nullptr || call->TrailingLambda() == nullptr) {
        if (auto *receiver = SelectCommonMethodReceiver(checker, expr, receivers); receiver != nullptr) {
            return receiver;
        }
    }
    std::vector<std::pair<Type *, Signature const *>> applicable;
    std::vector<std::pair<Type *, Type *>> properties;
    auto name = expr->IsComputed() ? util::StringView {"indexing"} : expr->Property()->AsIdentifier()->Name();
    for (auto *receiver : receivers) {
        if (!receiver->IsObjectType() || expr->IsComputed()) {
            continue;
        }
        auto *object = receiver->AsObjectType();
        auto *property = PreferPartialInheritedField(checker, object, object->GetReExportAliasValue(name),
                                                     GetSearchFlags(expr, GetTargetRef(expr), object));
        auto *type = property == nullptr ? nullptr : checker->GetTypeOfVariable(property);
        if (type == nullptr) {
            continue;
        }
        if (!type->IsMethodType()) {
            properties.emplace_back(receiver, type);
            continue;
        }
        if (type->AsMethodType()->IsAccessor()) {
            if (!IsMemberAssignment(expr)) {
                auto *getter = ResolveOrdinaryGetter(checker, type->AsMethodType(), expr->Start());
                if (getter != nullptr) {
                    properties.emplace_back(receiver, getter->ReturnType());
                }
            }
            continue;
        }
        if (call == nullptr) {
            continue;
        }
        // LEGACY argument and declaration checking still cache trial types
        // on the source AST. Keep the trailing lambda in its source position
        // until a receiver contract has been selected.
        {
            auto &analyzer = checker->Analyzer();
            FlowScope flow(analyzer, analyzer.State().ForkForTrial());
            InferMatchContext trial(checker, util::DiagnosticType::SEMANTIC, call->Range(), false);
            auto match = checker->FirstMatchSignatures(
                Span<Signature const *const>(type->AsMethodType()->CallSignatures()), call->Arguments(), call,
                CallCheck::PROBE);
            if (match.has_value() && trial.ValidMatchStatus()) {
                applicable.emplace_back(receiver, match->applied);
            }
        }
        // Applicability trials do not execute the argument transfers. The
        // selected declaration checks them once in the caller's actual state.
        for (auto *argument : call->Arguments()) {
            DiscardExpressionTrial(checker, argument);
        }
    }
    if (!applicable.empty()) {
        // Select a contract contained in every other applicable contract. This
        // makes refinement order irrelevant, including duplicate inherited
        // declarations. Incomparable contracts require an explicit receiver.
        for (auto const &candidate : applicable) {
            auto *signature = candidate.second;
            bool const coversAll = std::all_of(applicable.begin(), applicable.end(), [&](auto const &other) {
                return IsMoreSpecificMemberCall(checker, signature, other.second);
            });
            if (coversAll) {
                return candidate.first;
            }
        }
        checker->LogError(diagnostic::AMBIGUOUS_CALL_2, {name}, expr->Start());
        return checker->GlobalTypeError();
    }
    for (auto const &candidate : properties) {
        if (std::all_of(properties.begin(), properties.end(), [&](auto const &other) {
                return checker->Relation()->IsSubtypeOf(candidate.second, other.second);
            })) {
            return candidate.first;
        }
    }
    // Ordinary property access can use a declaration from a narrower receiver.
    // Matching call diagnostics are produced by normal member/call checking.
    for (auto *receiver : receivers) {
        if (std::all_of(receivers.begin(), receivers.end(),
                        [&](auto *other) { return checker->Relation()->IsSubtypeOf(receiver, other); })) {
            return receiver;
        }
    }
    checker->LogError(expr->IsComputed() ? diagnostic::AMBIGUOUS_CALL_2 : diagnostic::AMBIGUOUS_REFERENCE, {name},
                      expr->Start());
    return checker->GlobalTypeError();
}

static Type *FindMemberReceiver(Checker *checker, ir::MemberExpression *expr, Type *source)
{
    std::vector<Type const *> active;
    auto lookup = [&](auto &&self, Type *type, bool readonly) -> Type * {
        if (std::find(active.begin(), active.end(), type) != active.end()) {
            return nullptr;
        }
        active.push_back(type);
        struct Pop final {
            std::vector<Type const *> &active;
            ~Pop()
            {
                active.pop_back();
            }
        } pop {active};
        if (type->IsReadonlyType()) {
            return self(self, type->AsReadonlyType()->GetUnderlying(), true);
        }
        if (type->IsDifferenceType()) {
            return self(self, type->AsDifferenceType()->Minuend(), readonly);
        }
        if (type->IsIntersectionType()) {
            auto const &members = type->AsIntersectionType()->ConstituentTypes();
            readonly |= std::any_of(members.begin(), members.end(), [](auto *member) {
                return member->IsReadonlyType() || member->HasTypeFlag(TypeFlag::READONLY);
            });
            std::vector<Type *> receivers;
            for (auto *member : members) {
                if (auto *receiver = self(self, member, readonly); receiver != nullptr) {
                    receivers.push_back(receiver);
                }
            }
            return SelectIntersectionMemberReceiver(checker, expr, receivers);
        }
        if (type->IsUnionType()) {
            std::vector<Type *> receivers;
            for (auto *member : type->AsUnionType()->ConstituentTypes()) {
                auto *receiver = self(self, member, readonly);
                if (receiver != nullptr) {
                    receivers.push_back(receiver);
                } else if (!checker->Relation()->IsIntersectionSubtypeOf(source, member, checker->GlobalNeverType())) {
                    return nullptr;
                }
            }
            return receivers.empty() ? nullptr : checker->GetNormalizedType(CreateUnionType(checker, std::move(receivers)));
        }
        auto *lookupType = checker->GetMemberLookupType(type);
        if (lookupType != type) {
            return self(self, lookupType, readonly);
        }
        auto *receiver = readonly ? checker->GetReadonlyType(type) : type;
        return HasMemberForLookup(checker, expr, receiver) ? receiver : nullptr;
    };
    return lookup(lookup, source, false);
}

checker::Type *NodeChecker::Check(ir::MemberExpression *expr)
{
    return CheckMember(expr, nullptr);
}

checker::Type *NodeChecker::CheckMember(ir::MemberExpression *expr, Type *extracted)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }
    ES2PANDA_ASSERT(!expr->IsOptional());
    expr->SetAccessors(nullptr);
    expr->SetReceiverType(nullptr);
    expr->uncheckedType_ = nullptr;
    expr->componentTypeMemberAccessors_.reset();
    Checker *checker = GetChecker();
    if (checker->IsCheckingSource() && expr->Object()->IsSuperExpression() &&
        IsExpressionInClassPropertyInitializer(expr)) {
        checker->LogDiagnostic(diagnostic::THIS_OR_SUPER_IN_FIELD_INITIALIZER, {"super"}, expr->Object()->Start());
    }
    Type *sourceType = checker->Analyzer().CheckNode(expr->Object());
    auto *baseType = checker->GetMemberLookupType(sourceType);
    //  Note: don't use possible smart cast to null-like types.
    //        Such situation should be correctly resolved in the subsequent lowering.
    ES2PANDA_ASSERT(baseType != nullptr);
    if (checker->Relation()->IsNullishOnly(baseType) && expr->Object()->IsIdentifier()) {
        baseType = expr->Object()->AsIdentifier()->Variable()->TsType();
    }

    if (!checker->CheckNonNullish(expr->Object())) {
        return checker->InvalidateType(expr);
    }

    auto isFlowCompound = [](Type const *type) { return type->IsIntersectionType() || type->IsDifferenceType(); };
    if (isFlowCompound(baseType) ||
        (baseType->IsUnionType() && baseType->AsUnionType()->AnyOfConstituentTypes(isFlowCompound))) {
        if (auto *receiver = FindMemberReceiver(checker, expr, sourceType); receiver != nullptr) {
            baseType = receiver;
        }
    }
    expr->SetReceiverType(baseType);
    if (baseType->IsTypeError()) {
        return checker->InvalidateType(expr);
    }
    if (expr->IsComputed()) {
        if (baseType->IsUnionType() && (GetInitialSearchFlags(expr) & PropertySearchFlags::IS_SETTER) == 0) {
            return AdjustMemberType(checker, expr, CheckUnionIndexRead(checker, expr, baseType->AsUnionType()),
                                    expr->uncheckedType_);
        }
        return AdjustMemberType(checker, expr, CheckComputedMember(checker, expr, baseType, extracted),
                                expr->uncheckedType_);
    }

    baseType = NamedMemberReceiver(baseType);

    if (checker->IsPromiseType(baseType) &&
        expr->Property()->AsIdentifier()->Name().Is(compiler::Signatures::AWAIT_SYNC)) {
        checker->LogDiagnostic(diagnostic::AWAIT_ASYNC_USAGE, {}, expr->Start());
    }

    if (baseType->IsArrayType()) {
        if (expr->Property()->AsIdentifier()->Name().Is("length")) {
            return AdjustMemberType(checker, expr, checker->GlobalIntBuiltinType(), expr->uncheckedType_);
        }

        return ResolveMemberType(checker, expr, checker->GlobalObjectType(), expr->uncheckedType_, extracted);
    }

    if (baseType->IsArrowType()) {
        return ResolveMemberType(checker, expr, checker->GlobalBuiltinFunctionType(), expr->uncheckedType_, extracted);
    }

    if (baseType->IsObjectType()) {
        auto *memberType = ResolveMemberType(checker, expr, baseType->AsObjectType(), expr->uncheckedType_, extracted);
        if (!checker->CheckSuperMemberBeforeCtorCall(expr)) {
            return checker->InvalidateType(expr);
        }

        memberType = TransformTypeForMethodReference(checker, expr, memberType);
        return expr->SetTsType(IsMemberAssignment(expr) ? memberType : WildcardReadType(memberType));
    }

    if (baseType->IsUnionType()) {
        return AdjustMemberType(checker, expr, CheckUnionMember(checker, expr, baseType->AsUnionType(), extracted),
                                expr->uncheckedType_);
    }

    TypeErrorOnMissingProperty(expr, baseType, checker);
    return expr->TsType();
}

checker::Type *NodeChecker::Check(ir::OpaqueTypeNode *expr)
{
    return TypeResolver(GetChecker()).Resolve(expr);
}

checker::Type *NodeChecker::Check([[maybe_unused]] ir::BrokenTypeNode *expr)
{
    return GetChecker()->GlobalTypeError();
}

checker::Type *NodeChecker::Check(ir::SequenceExpression *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    for (auto *it : expr->Sequence()) {
        checker->Analyzer().CheckNode(it);
    }
    ES2PANDA_ASSERT(!expr->Sequence().empty());
    return expr->SetTsType(expr->Sequence().back()->TsType());
}

checker::Type *NodeChecker::Check(ir::SuperExpression *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    auto *owner = util::Helpers::GetContainingObjectType(expr);
    return expr->SetTsType(
        checker->CheckThisOrSuperAccess(expr, owner != nullptr ? owner->SuperType() : nullptr, "super"));
}

checker::Type *NodeChecker::Check(ir::TemplateLiteral *expr)
{
    Checker *checker = GetChecker();

    for (auto *it : expr->Expressions()) {
        checker->Analyzer().CheckNode(it);
    }

    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    if (expr->Quasis().size() != expr->Expressions().size() + 1U) {
        checker->LogError(diagnostic::TEMPLATE_COUNT_MISMATCH, {}, expr->Start());
        return expr->SetTsType(checker->GlobalTypeError());
    }

    for (auto *it : expr->Quasis()) {
        checker->Analyzer().CheckNode(it);
    }

    return expr->SetTsType(checker->CreateStringLiteralType(expr->GetMultilineString()));
}

checker::Type *NodeChecker::Check(ir::ThisExpression *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    // Extension receivers are local parameters. Ordinary arrows can capture
    // that binding, and a candidate can give a trailing arrow its own receiver.
    if (auto *function = FindExtensionReceiverFunction(expr); function != nullptr) {
        auto *binding = ExtensionReceiverBinding(function);
        ES2PANDA_ASSERT(binding != nullptr);
        expr->SetVariable(binding);
        auto *narrowed = checker->Analyzer().State().GetSmartCast(expr);
        expr->SetTsType(narrowed != nullptr ? narrowed : binding->TsType());
    } else {
        expr->SetVariable(nullptr);
        auto *thisContextType = util::Helpers::GetContainingObjectType(expr);
        if (auto *objectLiteralThisType = GetObjectLiteralMethodThisType(expr); objectLiteralThisType != nullptr) {
            // In object literal methods, ArkTS spec requires `this` to be the object literal type.
            thisContextType = objectLiteralThisType;
        }
        expr->SetTsType(checker->CheckThisOrSuperAccess(expr, thisContextType, "this"));
    }

    return expr->TsType();
}

checker::Type *NodeChecker::Check([[maybe_unused]] ir::TypeofExpression *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    auto argType = checker->Analyzer().CheckNode(expr->Argument());
    if (argType->IsTypeError()) {
        return expr->SetTsType(checker->GlobalTypeError());
    }

    return expr->SetTsType(GetTypeofResult(checker, argType));
}

checker::Type *NodeChecker::Check(ir::UnaryExpression *expr)
{
    Checker *checker = GetChecker();

    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    checker::Type *argType = checker->Analyzer().CheckNode(expr->argument_);
    const auto isCondExpr = expr->OperatorType() == lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK;
    checker::Type *operandType = checker->ApplyUnaryOperatorPromotion(argType, isCondExpr);
    if (argType != nullptr && argType->IsBigIntType()) {
        switch (expr->OperatorType()) {
            case lexer::TokenType::PUNCTUATOR_MINUS:
            case lexer::TokenType::PUNCTUATOR_PLUS:
            case lexer::TokenType::PUNCTUATOR_TILDE:
                return expr->SetTsType(argType);
            default:
                break;
        }
    }

    SetTsTypeForUnaryExpression(checker, expr, operandType);

    return expr->TsType();
}

checker::Type *NodeChecker::Check(ir::UpdateExpression *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    checker::Type *operandType = checker->Analyzer().CheckNode(expr->argument_);
    FORWARD_TYPE_ERROR(checker, operandType, expr);

    if (expr->Argument()->IsIdentifier()) {
        ValidateWriteTarget(checker, expr->Argument()->AsIdentifier()->Variable(), expr);
    } else if (expr->Argument()->IsTSAsExpression()) {
        if (auto *const asExprVar = expr->Argument()->AsTSAsExpression()->Variable(); asExprVar != nullptr) {
            ValidateWriteTarget(checker, asExprVar, expr);
        }
    } else if (expr->Argument()->IsTSNonNullExpression()) {
        if (auto *const nonNullExprVar = expr->Argument()->AsTSNonNullExpression()->Variable();
            nonNullExprVar != nullptr) {
            ValidateWriteTarget(checker, nonNullExprVar, expr);
        }
    } else if (expr->Argument()->IsMemberExpression()) {
        varbinder::LocalVariable *propVar = expr->argument_->AsMemberExpression()->PropVar();
        if (propVar != nullptr) {
            ValidateWriteTarget(checker, propVar, expr);
        }
    } else {
        ES2PANDA_ASSERT(checker->IsAnyError());
        expr->Argument()->SetTsType(checker->GlobalTypeError());
        return expr->SetTsType(checker->GlobalTypeError());
    }

    if (operandType->IsBigIntType()) {
        return expr->SetTsType(operandType);
    }

    if (!checker->CheckIfNumeric(operandType)) {
        checker->LogError(diagnostic::OPERAND_NOT_NUMERIC, {}, expr->Argument()->Start());
        return expr->SetTsType(checker->GlobalTypeError());
    }

    if (!CheckPrimitiveStoreType(checker, operandType, expr->Argument()->Start())) {
        return expr->SetTsType(checker->GlobalTypeError());
    }

    return expr->SetTsType(operandType);
}

// compile methods for LITERAL EXPRESSIONS in alphabetical order
checker::Type *NodeChecker::Check([[maybe_unused]] ir::BigIntLiteral *expr)
{
    Checker *checker = GetChecker();
    expr->SetTsType(checker->GlobalBigIntType());
    return expr->TsType();
}

checker::Type *NodeChecker::Check(ir::BooleanLiteral *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() == nullptr) {
        expr->SetTsType(checker->GlobalBooleanBuiltinType());
    }
    return expr->TsType();
}

checker::Type *NodeChecker::Check(ir::CharLiteral *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() == nullptr) {
        expr->SetTsType(checker->GlobalCharBuiltinType());
    }
    return expr->TsType();
}

checker::Type *NodeChecker::Check(ir::NullLiteral *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() == nullptr) {
        expr->SetTsType(checker->GlobalNullType());
    }
    return expr->TsType();
}

static bool CheckIfLiteralValueIsAppropriate(Checker *checker, Type *type, ir::NumberLiteral const *expr)
{
    auto number = expr->Number();
    auto relation = checker->Relation();
    if (relation->IsSubtypeOf(type, checker->GetGlobalTypesHolder()->GlobalIntegralBuiltinType())) {
        if (number.IsReal()) {
            return false;
        }
        auto val = number.GetValueAndCastTo<int64_t>();
        if (relation->IsIdenticalTo(type, checker->GlobalByteBuiltinType())) {
            return val >= std::numeric_limits<int8_t>::min() && val <= std::numeric_limits<int8_t>::max();
        }
        if (relation->IsIdenticalTo(type, checker->GlobalShortBuiltinType())) {
            return val >= std::numeric_limits<int16_t>::min() && val <= std::numeric_limits<int16_t>::max();
        }
        if (relation->IsIdenticalTo(type, checker->GlobalIntBuiltinType())) {
            return val >= std::numeric_limits<int32_t>::min() && val <= std::numeric_limits<int32_t>::max();
        }
    } else if (relation->IsIdenticalTo(type, checker->GlobalCharBuiltinType())) {
        auto val = number.GetValueAndCastTo<int64_t>();
        return !number.IsReal() && val >= std::numeric_limits<uint16_t>::min() &&
               val <= std::numeric_limits<uint16_t>::max();
    } else if (number.IsDouble()) {
        if (relation->IsIdenticalTo(type, checker->GlobalFloatBuiltinType())) {
            auto doubleVal = number.GetDouble();
            if (doubleVal < std::numeric_limits<float>::min() || doubleVal > std::numeric_limits<float>::max()) {
                return false;
            }
            auto floatVal = static_cast<float>(doubleVal);
            return static_cast<double>(floatVal) == doubleVal;
        }
        return relation->IsIdenticalTo(checker->GlobalDoubleBuiltinType(), type);
    }
    return true;
}

static Type *NumberLiteralType(Checker *checker, ir::NumberLiteral const *expr, Type *expected)
{
    Type *type;

    if (auto *preferredType = GetAppropriatePreferredType(expected, [&](Type *tp) {
            // A numeric read bound does not make a fresh literal a value of T.
            // Contextualize only when the written type denotes that bound.
            return checker->CheckIfNumeric(tp) &&
                   checker->Relation()->IsIdenticalTo(tp, checker->Relation()->GetConversionBound(tp));
        });
        preferredType != nullptr && CheckIfLiteralValueIsAppropriate(checker, preferredType, expr)) {
        type = preferredType;
    } else if (expr->Number().IsDouble()) {
        type = checker->GlobalDoubleBuiltinType();
    } else if (expr->Number().IsFloat()) {
        type = checker->GlobalFloatBuiltinType();
    } else if (expr->Number().IsLong()) {
        type = checker->GlobalLongBuiltinType();
    } else if (expr->Number().IsInt()) {
        type = checker->GlobalIntBuiltinType();
    } else if (expr->Number().IsShort()) {
        type = checker->GlobalShortBuiltinType();
    } else if (expr->Number().IsByte()) {
        type = checker->GlobalByteBuiltinType();
    } else {
        return checker->GlobalTypeError();
    }

    return type;
}

checker::Type *NodeChecker::Check(ir::NumberLiteral *expr)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }
    return expr->SetTsType(NumberLiteralType(GetChecker(), expr, expr->PreferredType()));
}

checker::Type *NodeChecker::Check(ir::StringLiteral *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() == nullptr) {
        expr->SetTsType(checker->CreateStringLiteralType(expr->Str()));
    }
    return expr->TsType();
}

static bool HasRealSourceLocation(const lexer::SourceRange &range)
{
    return range.start.line != 0 || range.start.index != 0 || range.end.line != 0 || range.end.index != 0;
}

static void ValidateImportTypeUsage(Checker *checker, ir::ImportDeclaration *st, ir::AstNode *spec)
{
    // to prevent auto-generated codes which has invalid sourcePosition (0:0)
    if (!HasRealSourceLocation(spec->Range())) {
        return;
    }

    if (st->IsTypeKind() && spec->IsImportSpecifier()) {
        auto importSpec = spec->AsImportSpecifier();
        if (importSpec->Local()->IsIdentifier() && importSpec->Local()->AsIdentifier()->Variable() != nullptr) {
            auto var = importSpec->Local()->AsIdentifier()->Variable();
            if (var->Declaration() != nullptr && var->Declaration()->Node()->IsAnnotationDeclaration()) {
                checker->LogError(diagnostic::IMPORT_TYPE_NOT_ALLOWED, {}, spec->Start());
            }
        }
    }
}

checker::Type *NodeChecker::Check(ir::ImportDeclaration *st)
{
    Checker *checker = GetChecker();
    checker::Type *type = nullptr;
    for (auto *spec : st->Specifiers()) {
        ValidateImportTypeUsage(checker, st, spec);
        if (spec->IsImportNamespaceSpecifier()) {
            type = checker->Analyzer().CheckNode(spec->AsImportNamespaceSpecifier());
        }
    }

    return type;
}

checker::Type *NodeChecker::Check(ir::ImportNamespaceSpecifier *st)
{
    Checker *checker = GetChecker();
    if (st->Local()->Name().Empty()) {
        return nullptr;
    }

    if (st->Local()->AsIdentifier()->TsType() != nullptr) {
        return st->Local()->TsType();
    }

    ir::ResolvedImportDeclaration *importDecl = nullptr;
    if (st->Parent()->IsResolvedImportDeclaration()) {
        importDecl = st->Parent()->AsResolvedImportDeclaration();
    } else if (st->Parent()->IsReExportDeclaration()) {
        importDecl = st->Parent()->AsReExportDeclaration()->GetResolvedImportDeclarations();
    } else {
        ES2PANDA_UNREACHABLE();
    }

    auto topScopeCtx = varbinder::TopScopeContext(
        checker->Binder(), importDecl->Parent() != nullptr ? importDecl->Parent()->AsModule()->Scope()->AsGlobalScope()
                                                           : checker->Binder()->GetScope()->AsGlobalScope());

    return checker->GetImportSpecifierObjectType(importDecl, st->Local()->AsIdentifier());
}

// compile methods for STATEMENTS in alphabetical order
checker::Type *NodeChecker::Check(ir::BlockStatement *st)
{
    Checker *checker = GetChecker();
    checker::ScopeContext scopeCtx(checker, st->Scope());

    for (auto *stmt : st->Statements()) {
        if (!checker->Analyzer().State().HasNormalContinuation()) {
            checker->Analyzer().CheckUnreachable(stmt);
        } else {
            checker->Analyzer().CheckNode(stmt);
        }
    }

    auto const *const scope = st->Scope();
    if (scope == nullptr) {
        return nullptr;
    }

    //  Remove possible smart casts for variables declared in inner scope:
    if (scope->IsFunctionScope() && st->Parent()->Parent()->Parent()->IsMethodDefinition()) {
        // When exiting method definition, just clear all smart casts
        checker->Analyzer().State().ClearFlowFacts();
    } else if (!scope->IsGlobalScope()) {
        // otherwise only check inner declarations
        for (auto const *const decl : scope->Decls()) {
            if (decl->IsLetOrConstDecl() && decl->Node() != nullptr && decl->Node()->IsIdentifier()) {
                checker->Analyzer().State().RemoveSmartCast(decl->Node()->AsIdentifier()->Variable());
            }
        }
    }

    // Note: Guarantee all the const property need to be initialized in initializer block is initialized.
    if (st->IsModule() && st->AsModule()->Program()->Is<util::ModuleKind::PACKAGE>() &&
        st->AsModule()->Program() == checker->Binder()->GetContext()->parserProgram) {
        CheckAllConstPropertyInitialized(checker, st->AsModule());
    }
    return nullptr;
}

static void CheckJumpStatement(ir::AstNode *st, Checker *checker)
{
    const ir::AstNode *target = nullptr;
    ir::Identifier *ident = nullptr;
    if (st->IsContinueStatement()) {
        target = st->AsContinueStatement()->Target();
        ident = st->AsContinueStatement()->Ident();
    } else {
        target = st->AsBreakStatement()->Target();
        ident = st->AsBreakStatement()->Ident();
    }

    // CTE if target is outside the function
    auto getEnclosingMethod = [](const ir::AstNode *node) {
        const ir::AstNode *enclosingMethod = node->Parent();
        while (enclosingMethod != nullptr && !enclosingMethod->IsMethodDefinition() &&
               !enclosingMethod->IsArrowFunctionExpression()) {
            enclosingMethod = enclosingMethod->Parent();
        }
        return enclosingMethod;
    };
    if (ident != nullptr && getEnclosingMethod(st) != getEnclosingMethod(target)) {
        checker->LogError(diagnostic::CONTINUE_OR_BREAK_TARGET_OUTSIDE_FUNCTION, {}, st->Start());
    }
}

checker::Type *NodeChecker::Check(ir::BreakStatement *st)
{
    Checker *checker = GetChecker();

    if (st->Target() == nullptr) {
        compiler::ValidateJumpTarget(checker->Binder(), st);
        return checker->GlobalTypeError();
    }

    CheckJumpStatement(st, checker);

    checker->Analyzer().State().EndPath();
    return nullptr;
}

checker::Type *NodeChecker::Check(ir::ClassDeclaration *st)
{
    Checker *checker = GetChecker();
    checker->Analyzer().CheckNode(st->Definition());
    return nullptr;
}

checker::Type *NodeChecker::Check(ir::AnnotationDeclaration *st)
{
    if (st->Expr()->TsType() != nullptr) {
        return nullptr;
    }
    Checker *checker = GetChecker();
    checker->Analyzer().CheckNode(st->Expr());

    if (st->HasAnnotations()) {
        for (auto *anno : st->Annotations()) {
            checker->CheckStandardAnnotation(anno);
            checker->Analyzer().CheckNode(anno);
        }
    }

    ScopeContext scopeCtx(checker, st->Scope());
    for (auto *it : st->Properties()) {
        auto *property = it->AsClassProperty();
        if (checker::Type *propertyType = checker->Analyzer().CheckNode(property); !propertyType->IsTypeError()) {
            checker->CheckAnnotationPropertyType(property);
        }
    }

    // Check if types used in properties are exported (for exported annotation declarations)
    if (ir::IsExported(st) || ir::IsDefaultExported(st)) {
        const auto checkTypeNode = [checker](const ir::AstNode *node) { CheckExportForTypeAlias(checker, node); };
        for (auto *it : st->Properties()) {
            auto *property = it->AsClassProperty();
            if (property->TypeAnnotation() == nullptr) {
                continue;
            }
            property->TypeAnnotation()->IterateRecursively(checkTypeNode);
        }
    }

    auto baseName = st->GetBaseName();
    if (!baseName->IsErrorPlaceHolder() && baseName->Variable()->Declaration()->Node()->IsAnnotationDeclaration()) {
        auto *annoDecl = baseName->Variable()->Declaration()->Node()->AsAnnotationDeclaration();
        if (annoDecl != st && annoDecl->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
            checker->CheckAmbientAnnotation(st, annoDecl);
        }
    }

    return nullptr;
}

static void ProcessRequiredFields(ArenaUnorderedMap<util::StringView, ir::ClassProperty *> &fieldMap,
                                  ir::AnnotationUsage *st, Checker *checker)
{
    for (const auto &entry : fieldMap) {
        if (entry.second->Value() == nullptr) {
            checker->LogError(diagnostic::ANNOT_FIELD_NO_VAL, {entry.first}, st->Start());
            continue;
        }
    }
}

checker::Type *NodeChecker::Check(ir::AnnotationUsage *st)
{
    if (st->Expr()->TsType() != nullptr) {
        return nullptr;
    }
    Checker *checker = GetChecker();
    checker->Analyzer().CheckNode(st->Expr());

    auto *baseName = st->GetBaseName();
    if (baseName->Variable() == nullptr || !baseName->Variable()->Declaration()->Node()->IsAnnotationDeclaration()) {
        if (!baseName->IsErrorPlaceHolder()) {
            checker->LogError(diagnostic::NOT_AN_ANNOTATION, {baseName->Name()}, baseName->Start());
        }

        ES2PANDA_ASSERT(checker->IsAnyError());
        return nullptr;
    }

    if (baseName->Name().Is(compiler::Signatures::ANNO_UNSAFE_VARIANCE) && !util::Helpers::IsStdLib(st->Program())) {
        checker->LogError(diagnostic::UNSAFE_VARIANCE_ONLY_IN_STDLIB, {}, st->Start());
    }

    auto *annoDecl = baseName->Variable()->Declaration()->Node()->AsAnnotationDeclaration();
    checker->Analyzer().CheckNode(annoDecl);

    auto *parentNode = st->Parent();
    if (parentNode != nullptr && (ir::IsExported(parentNode) || ir::IsDefaultExported(parentNode))) {
        if (!util::Helpers::IsExported(annoDecl)) {
            checker->LogError(diagnostic::USED_TYPE_IS_NOT_EXPORTED, {baseName->Name()}, st->Start());
        }
    }

    ArenaUnorderedMap<util::StringView, ir::ClassProperty *> fieldMap {checker->Allocator()->Adapter()};
    for (auto *it : annoDecl->Properties()) {
        auto *field = it->AsClassProperty();
        ES2PANDA_ASSERT(field->Id() != nullptr);
        fieldMap.insert(std::make_pair(field->Id()->Name(), field));
    }

    if (annoDecl->Properties().size() < st->Properties().size()) {
        checker->LogError(diagnostic::ANNOTATION_ARG_COUNT_MISMATCH, {}, st->Start());
        return nullptr;
    }

    if (st->Properties().size() == 1 && st->Properties().at(0)->AsClassProperty()->Id() != nullptr &&
        st->Properties().at(0)->AsClassProperty()->Id()->Name() == compiler::Signatures::ANNOTATION_KEY_VALUE) {
        checker->CheckSinglePropertyAnnotation(st, annoDecl);
        fieldMap.clear();
    } else {
        checker->CheckMultiplePropertiesAnnotation(st, baseName->Name(), fieldMap);
    }

    ProcessRequiredFields(fieldMap, st, checker);
    return nullptr;
}

checker::Type *NodeChecker::Check(ir::ContinueStatement *st)
{
    Checker *checker = GetChecker();

    if (st->Target() == nullptr) {
        compiler::ValidateJumpTarget(checker->Binder(), st);
        return checker->GlobalTypeError();
    }

    CheckJumpStatement(st, checker);

    checker->Analyzer().State().EndPath();
    return nullptr;
}

checker::Type *NodeChecker::Check(ir::DoWhileStatement *st)
{
    auto *checker = GetChecker();
    checker::ScopeContext scopeCtx(checker, st->Scope());
    auto &analyzer = checker->Analyzer();
    LoopFlow flow(checker, *st);
    analyzer.CheckNode(st->Body());
    if (flow.Enter(FlowOperation::LOOP_TAIL)) {
        checker->CheckTruthinessOfType(st->Test());
    } else {
        analyzer.CheckUnreachable(st->Test());
    }
    flow.Enter(FlowOperation::LOOP_EXIT);
    return nullptr;
}

checker::Type *NodeChecker::Check([[maybe_unused]] ir::EmptyStatement *st)
{
    return nullptr;
}

checker::Type *NodeChecker::Check(ir::ExpressionStatement *st)
{
    Checker *checker = GetChecker();
    return checker->Analyzer().CheckNode(st->GetExpression());
}

static Type *CheckIteratorStore(Checker *checker, Type *elemType, ir::ForOfStatement *const st)
{
    checker::Type *iterType = GetIteratorType(checker, elemType, st->Left());
    if (iterType->IsTypeError()) {
        return checker->GlobalTypeError();
    }

    const auto ident = st->Left()->IsVariableDeclaration()
                           ? st->Left()->AsVariableDeclaration()->Declarators().front()->Id()->AsIdentifier()
                           : st->Left()->AsIdentifier();
    if (auto ctx = checker::AssignmentContext(checker->Relation(), ident, elemType, iterType, ident->Start(),
                                              {{diagnostic::ITERATOR_ELEMENT_TYPE_MISMATCH, {elemType, iterType}}});
        !ctx.IsAssignable()) {
        return checker->GlobalTypeError();
    }

    return GetStoredValueType(checker, elemType, ident->Variable()->TsType());
}

static Type *IteratorElementType(Checker *checker, Type *type, ir::Expression const *source)
{
    if (type->IsStringType()) {
        return checker->GlobalBuiltinStringType();
    }
    if (type->IsArrayType()) {
        return type->AsArrayType()->ElementType();
    }
    if (type->IsObjectType()) {
        return checker->GetElementTypeOfIteratorMethod(type->AsObjectType(), source, true);
    }
    if (type->IsTupleType()) {
        // LEGACY: the tuple iterator currently exposes Any for every position.
        return checker->GlobalAnyType();
    }
    if (type->IsUnionType()) {
        std::vector<Type *> elements;
        for (auto *member : type->AsUnionType()->ConstituentTypes()) {
            auto *element = IteratorElementType(checker, member, source);
            if (element->IsTypeError()) {
                return element;
            }
            elements.push_back(element);
        }
        return CreateUnionType(checker, std::move(elements));
    }
    return checker->GlobalTypeError();
}

Type *GetForOfElementType(Checker *checker, Type *sourceType, ir::Expression const *source)
{
    auto *element = IteratorElementType(checker, checker->GetMemberLookupType(sourceType), source);
    if (element->IsTypeError()) {
        checker->LogError(diagnostic::FOROF_SOURCE_NONITERABLE, {}, source->Start());
    }
    return element;
}

Type *SemanticAnalyzer::CheckIterationBinding(ir::ForOfStatement *loop)
{
    if (checkedOperations_ != nullptr && !IsCheckingUnreachable()) {
        if (auto checked = checkedOperations_->ApplyCheckedOperation(loop->Left()); checked.has_value()) {
            return *checked;
        }
    }
    auto *element = GetForOfElementType(checker_, loop->Right()->TsType(), loop->Right());
    if (element->IsTypeError()) {
        return element;
    }
    // This is the ordinary iteration-binding operation, not an estimate of an
    // unchecked declaration's default value. The surrounding loop owns zero
    // iterations and executes the source expression only once.
    NodeChecker(checker_).Check(loop->Left());
    auto *stored = CheckIteratorStore(checker_, element, loop);
    if (stored->IsTypeError()) {
        return stored;
    }
    auto *binding = loop->Left()->IsVariableDeclaration()
                        ? loop->Left()->AsVariableDeclaration()->Declarators().front()->Id()->AsIdentifier()
                        : loop->Left()->AsIdentifier();
    binding->SetTsType(stored);
    if (loop->Left()->IsVariableDeclaration()) {
        loop->Left()->AsVariableDeclaration()->Declarators().front()->SetTsType(stored);
    }
    State().SetSmartCast(binding->Variable(), stored);
    return stored;
}

checker::Type *NodeChecker::Check(ir::ForOfStatement *const st)
{
    Checker *checker = GetChecker();
    checker::ScopeContext scopeCtx(checker, st->Scope());
    checker->Analyzer().CheckNode(st->Right());

    LoopFlow flow(checker, *st);
    if (checker->Analyzer().CheckIterationBinding(st)->IsTypeError()) {
        return checker->GlobalTypeError();
    };

    checker->Analyzer().CheckNode(st->Body());
    flow.Enter(FlowOperation::LOOP_EXIT);
    return nullptr;
}

static bool HasMissingInitOrType(ir::VariableDeclaration *varDecl, Checker *checker)
{
    for (auto *decl : varDecl->Declarators()) {
        if (decl->Id()->IsIdentifier() && (decl->Id()->AsIdentifier()->TypeAnnotation() == nullptr) &&
            (decl->Init() == nullptr)) {
            auto *ident = decl->Id()->AsIdentifier();
            checker->LogError(diagnostic::MISSING_INIT_OR_TYPE, {}, ident->Start());
            return true;
        }
    }
    return false;
}

checker::Type *NodeChecker::Check(ir::ForUpdateStatement *st)
{
    Checker *checker = GetChecker();
    checker::ScopeContext scopeCtx(checker, st->Scope());

    if (st->Init() != nullptr) {
        checker->Analyzer().CheckNode(st->Init());
        if (st->Init()->IsVariableDeclaration()) {
            auto *varDecl = st->Init()->AsVariableDeclaration();
            if (HasMissingInitOrType(varDecl, checker)) {
                return checker->GlobalTypeError();
            }
        }
    }

    auto &analyzer = checker->Analyzer();
    auto &state = analyzer.State();
    bool const initCompletes = state.HasNormalContinuation();
    LoopFlow flow(checker, *st);
    if (st->Test() != nullptr) {
        if (initCompletes) {
            checker->CheckTruthinessOfType(st->Test());
        } else {
            analyzer.CheckUnreachable(st->Test());
        }
    }
    if (flow.Enter(FlowOperation::LOOP_BODY)) {
        analyzer.CheckNode(st->Body());
    } else {
        if (st->Test() != nullptr) {
            ApplyDiagnosticConditionRefinements(checker, st->Test(), true);
        }
        analyzer.CheckUnreachable(st->Body());
    }
    if (st->Update() != nullptr) {
        if (flow.Enter(FlowOperation::LOOP_TAIL)) {
            analyzer.CheckNode(st->Update());
        } else {
            analyzer.CheckUnreachable(st->Update());
        }
    }
    flow.Enter(FlowOperation::LOOP_EXIT);
    return nullptr;
}

static FlowFacts TransferStatement(Checker *checker, ir::Statement const *statement, ir::AstNode const *source,
                                   ir::AstNode const *destination, FlowOperation operation, FlowFacts entry)
{
    auto entryPoint = [source](ControlFlowGraph const &graph) -> std::optional<FlowPoint> {
        if (source->IsExpression()) {
            auto evaluation = graph.EvaluationOf(source);
            return evaluation.has_value() ? std::optional<FlowPoint> {evaluation->entry} : std::nullopt;
        }
        return graph.FindPoint(source, FlowOperation::STATEMENT);
    };
    auto const *graph = CheckedOperations::BoundBody(checker, util::Helpers::GetContainingFunction(statement));
    auto begin = graph != nullptr ? entryPoint(*graph) : std::nullopt;
    std::optional<ControlFlowGraph> detached;
    if (!begin.has_value()) {
        // Standalone lowering can check a statement outside the body graph.
        graph = &detached.emplace(statement);
        begin = entryPoint(*graph);
    }
    ES2PANDA_ASSERT(begin.has_value());
    auto const &nodes = graph->Nodes();
    std::vector<FlowPoint> exits;
    for (auto point : graph->PointsFor(destination)) {
        if (nodes[point].operation == operation) {
            exits.push_back(point);
        }
    }
    return FlowTypes::Transfer(checker, *graph, *begin, *source, std::move(exits), std::move(entry));
}

static void ContinueAfterStatement(Checker *checker, ir::Statement const *statement, FlowFacts entry)
{
    auto transfer = TransferStatement(checker, statement, statement, statement, FlowOperation::STATEMENT_EXIT,
                                      std::move(entry));
    auto &types = transfer.types;
    for (auto fact = types.begin(); fact != types.end();) {
        auto *scope = fact->first->GetScope();
        fact = scope != nullptr && ir::IsInSubtree(scope->Node(), statement) ? types.erase(fact) : std::next(fact);
    }
    checker->Analyzer().State().RestoreFlowFacts(std::move(transfer));
}

checker::Type *NodeChecker::Check(ir::IfStatement *st)
{
    auto *checker = GetChecker();
    auto &analyzer = checker->Analyzer();
    auto &state = analyzer.State();
    auto entry = state.Facts();
    checker->CheckTruthinessOfType(st->Test());
    auto diagnosticFacts = state.Facts();
    auto visit = [&](ir::Statement *arm, bool whenTrue) {
        if (arm == nullptr) {
            return;
        }
        auto input = TransferStatement(checker, st, st->Test(), arm, FlowOperation::STATEMENT, entry);
        if (input.reachable) {
            state.RestoreFlowFacts(std::move(input));
            analyzer.CheckNode(arm);
            return;
        }
        state.RestoreFlowFacts(diagnosticFacts);
        ApplyDiagnosticConditionRefinements(checker, st->Test(), whenTrue);
        analyzer.CheckUnreachable(arm);
    };
    visit(st->Consequent(), true);
    visit(st->Alternate(), false);
    auto output = TransferStatement(checker, st, st, st, FlowOperation::STATEMENT_EXIT, std::move(entry));
    if (output.reachable) {
        state.RestoreFlowFacts(std::move(output));
    } else {
        diagnosticFacts.reachable = false;
        state.RestoreFlowFacts(std::move(diagnosticFacts));
    }
    return nullptr;
}

checker::Type *NodeChecker::Check(ir::LabelledStatement *st)
{
    auto *checker = GetChecker();
    auto &analyzer = checker->Analyzer();
    if (st->Body() == st->ContinueTarget()) {
        // A label immediately around a loop shares its normal continuation.
        // The loop graph includes both labelled and unlabelled breaks there.
        analyzer.CheckNode(st->Body());
    } else {
        auto entry = analyzer.State().Facts();
        analyzer.CheckNode(st->Body());
        ContinueAfterStatement(checker, st, std::move(entry));
    }
    return nullptr;
}

static bool ValidateThisReturnOperand(ir::Expression *arg, ir::ReturnStatement *st, Checker *checker)
{
    if (arg->IsThisExpression()) {
        return true;
    }
    if (arg->IsCallExpression()) {
        auto *sig = arg->AsCallExpression()->Signature();
        if (sig != nullptr && sig->HasSignatureFlag(SignatureFlags::THIS_RETURN_TYPE)) {
            return true;
        }
    }
    if (arg->IsConditionalExpression()) {
        auto operands = GetConditionalValueOperands(checker, arg->AsConditionalExpression());
        return std::all_of(operands.begin(), operands.end(), [&](auto *operand) {
            return operand == nullptr || ValidateThisReturnOperand(operand, st, checker);
        });
    }
    checker->LogError(diagnostic::RETURN_THIS_OUTSIDE_METHOD, {}, st->Start());
    return false;
}

static bool CheckIsValidReturnTypeAnnotation(ir::ReturnStatement *st, ir::ScriptFunction *containingFunc,
                                             ir::TypeNode *returnTypeAnnotation, Checker *checker)
{
    // check valid `this` type as return type
    if (containingFunc->GetPreferredReturnType() != nullptr ||
        (returnTypeAnnotation != nullptr && !returnTypeAnnotation->IsTSThisType())) {
        return true;
    }
    if (containingFunc->HasReceiver() && containingFunc->ReturnTypeAnnotation()->IsTSThisType()) {
        checker->LogError(diagnostic::THIS_INCORRECTLY_USED_AS_TYPE_ANNOTAITON, {},
                          containingFunc->ReturnTypeAnnotation()->Start());
        return false;
    }

    if (!containingFunc->HasReceiver()) {
        return true;
    }

    // only extension function could return `this` (instance methods validated after argument Check);
    bool inValidNormalFuncReturnThisType = st->Argument() == nullptr || !st->Argument()->IsThisExpression();
    bool inValidExtensionFuncReturnThisType =
        !containingFunc->HasReceiver() ||
        (containingFunc->HasReceiver() && (st->Argument() == nullptr || !st->Argument()->IsIdentifier() ||
                                           !st->Argument()->AsIdentifier()->IsReceiver()));
    if (inValidNormalFuncReturnThisType && inValidExtensionFuncReturnThisType) {
        checker->LogError(diagnostic::RETURN_THIS_OUTSIDE_METHOD, {}, st->Start());
        return false;
    }

    return true;
}

static bool CheckBareReturnType(Checker *checker, Type *source, Type *target, lexer::SourcePosition pos)
{
    // A bare return contributes undefined to callback inference just like a
    // return expression. Validate its requirement after the owning call has
    // substituted its parameters; never relax a core subtype judgment.
    if (checker->Analyzer().DeferArgumentCheck(source, target, nullptr, [=](Type *from, Type *to, ir::Expression *) {
            return CheckBareReturnType(checker, from, to, pos);
        })) {
        return true;
    }
    if (target->IsTypeError() || checker->Relation()->IsSubtypeOf(source, target)) {
        return true;
    }
    checker->LogError(diagnostic::RETURN_WITHOUT_VALUE, {}, pos);
    return false;
}

static Type *CheckReturnOperand(Checker *checker, ir::ScriptFunction *function, ir::ReturnStatement *statement)
{
    auto *annotation = function->ReturnTypeAnnotation();
    auto *expected = function->GetPreferredReturnType();
    auto *argument = statement->Argument();
    if (annotation == nullptr && expected == nullptr) {
        return argument != nullptr ? static_cast<Type *>(checker->Analyzer().CheckNode(argument))
                                   : checker->GlobalUndefinedType();
    }
    if (!CheckIsValidReturnTypeAnnotation(statement, function, annotation, checker)) {
        return checker->GlobalTypeError();
    }
    if (annotation != nullptr) {
        expected = function->IsAsyncFunc() && function->Signature()->ReturnType()->IsTypeError()
                       ? checker->GlobalTypeError()
                       : TypeResolver(checker).Resolve(annotation);
    }
    ES2PANDA_ASSERT(expected != nullptr);
    if (argument == nullptr) {
        auto *undefined = checker->GlobalUndefinedType();
        auto *type = function->IsDeclaredAsync() ? checker->CreatePromiseOf(undefined) : undefined;
        return CheckBareReturnType(checker, type, expected, statement->Start())
                   ? GetReturnOperandType(checker, function, expected)
                   : checker->GlobalTypeError();
    }

    CheckMainFunctionReturnType(expected, checker, function, statement->Start());
    auto *preferred = GetReturnOperandType(checker, function, expected);
    if (argument->IsMemberExpression()) {
        checker->SetArrayPreferredTypeForNestedMemberExpressions(argument->AsMemberExpression(), preferred);
    } else {
        argument->SetPreferredType(preferred);
    }
    Type *type = checker->Analyzer().CheckNode(argument);
    if (annotation != nullptr && annotation->IsTSThisType() && !function->HasReceiver() &&
        !ValidateThisReturnOperand(argument, statement, checker)) {
        return checker->GlobalTypeError();
    }
    if (expected->IsUnionType()) {
        IsAmbiguousUnionInit(expected->AsUnionType(), argument, checker);
    }
    return CheckReturnType(checker, expected, type, argument, function) ? preferred : checker->GlobalTypeError();
}

checker::Type *NodeChecker::Check(ir::ReturnStatement *st)
{
    Checker *checker = GetChecker();

    ir::AstNode *ancestor = util::Helpers::FindAncestorGivenByType(st, ir::AstNodeType::SCRIPT_FUNCTION);
    ES2PANDA_ASSERT(ancestor != nullptr);
    ES2PANDA_ASSERT(ancestor->IsScriptFunction());

    auto *containingFunc = ancestor->AsScriptFunction();
    auto const *owner = containingFunc->IsStaticBlock()
                            ? util::Helpers::FindAncestorGivenByType(containingFunc, ir::AstNodeType::CLASS_DEFINITION)
                            : nullptr;
    // Module and namespace statements have no source return target. Lowering
    // puts them in a static block, including blocks detached from a call.
    if (owner != nullptr && owner->AsClassDefinition()->IsModule()) {
        checker->LogError(diagnostic::RETURN_IN_FUN_BODY, {}, st->Start());
    }
    containingFunc->AddFlag(ir::ScriptFunctionFlags::HAS_RETURN);

    if (containingFunc->Signature() == nullptr) {
        ES2PANDA_ASSERT(checker->IsAnyError());
        return nullptr;
    }

    bool const diagnosticOnly = checker->Analyzer().IsCheckingUnreachable();
    if (diagnosticOnly && !containingFunc->IsConstructor()) {
        // A result contract constrains executable exits. Still check this
        // expression, but do not require an unreachable result to satisfy the
        // contract. This applies equally to written annotations and to the
        // annotations ordinary lambda lowering gives its generated methods.
        auto *type = st->Argument() != nullptr ? static_cast<Type *>(checker->Analyzer().CheckNode(st->Argument()))
                                               : checker->GlobalUndefinedType();
        ApplyReturnType(checker, st, type);
        if (checker->Analyzer().State().HasNormalContinuation()) {
            checker->Analyzer().State().EndPath();
        }
        return nullptr;
    }

    if (containingFunc->IsConstructor()) {
        checker->Analyzer().State().EndPath();
        if (st->Argument() != nullptr) {
            checker->LogError(diagnostic::NON_VOID_RETURN_IN_CONSTRUCTOR, {}, st->Start());
            return checker->GlobalTypeError();
        }
        return nullptr;
    }

    auto *functionRetType = CheckReturnOperand(checker, containingFunc, st);
    if (!st->ReturnType() || !checker->Relation()->IsSubtypeOf(st->ReturnType(), functionRetType)) {
        ApplyReturnType(checker, st, functionRetType);
    }
    if (checker->Analyzer().State().HasNormalContinuation()) {
        checker->Analyzer().State().EndPath();
    }

    return nullptr;
}

static ir::Expression *SwitchCaseValue(Checker *checker, ir::Expression *test)
{
    // An immutable local names the same value as its initializer. Follow
    // simple bindings only: a destructuring declaration selects a component.
    while (test != nullptr && test->IsIdentifier()) {
        auto *var = test->AsIdentifier()->Variable();
        auto *decl = var != nullptr ? var->Declaration() : nullptr;
        if (decl == nullptr || !decl->IsConstDecl() || decl->Node() == nullptr) {
            break;
        }
        auto *binding = decl->Node()->Parent();
        if (binding == nullptr || !binding->IsVariableDeclarator() ||
            binding->AsVariableDeclarator()->Id() != decl->Node()) {
            break;
        }
        auto *init = binding->AsVariableDeclarator()->Init();
        if (init == nullptr || init->Start().index >= test->Start().index || init->TsType() == nullptr ||
            test->TsType() == nullptr || !checker->Relation()->IsIdenticalTo(init->TsType(), test->TsType())) {
            break;
        }
        test = init;
    }
    return test;
}

// Booleans and enum members do not have singleton source types. A case of
// type Boolean or E alone cannot cover all values of that type.
static bool CasesCoverFiniteType(Checker *checker, ir::SwitchStatement *statement, Type *remaining)
{
    bool seenTrue = false;
    bool seenFalse = false;
    std::unordered_map<EnumType *, std::unordered_set<util::StringView>> members;
    for (auto *clause : statement->Cases()) {
        auto *test = SwitchCaseValue(checker, clause->Test());
        if (test == nullptr || test->TsType() == nullptr) {
            continue;
        }
        if (test->IsBooleanLiteral()) {
            seenTrue |= test->AsBooleanLiteral()->Value();
            seenFalse |= !test->AsBooleanLiteral()->Value();
        } else if (test->TsType()->IsEnumType() && test->IsMemberExpression() &&
                   test->AsMemberExpression()->Property()->IsIdentifier() &&
                   test->TsType()->AsEnumType()->NodeIsEnumLiteral(test)) {
            members[test->TsType()->AsEnumType()].insert(test->AsMemberExpression()->Property()->AsIdentifier()->Name());
        }
    }
    std::vector<Type *> covered;
    if (seenTrue && seenFalse) {
        covered.push_back(checker->GlobalBooleanBuiltinType());
    }
    for (auto const &entry : members) {
        auto *type = entry.first;
        auto const &names = entry.second;
        auto const &entries = type->GetDeclNode()->AsClassDefinition()->OrigEnumDecl()->Members();
        if (std::all_of(entries.begin(), entries.end(), [&](auto *entry) {
                return names.count(entry->AsTSEnumMember()->Name()) != 0;
            })) {
            covered.push_back(type);
        }
    }
    return !covered.empty() && checker->Relation()->IsSubtypeOf(remaining, CreateUnionType(checker, std::move(covered)));
}

static std::unordered_map<ir::SwitchCaseStatement const *, std::vector<FlowFacts>> SwitchEntries(
    Checker *checker, ir::SwitchStatement const *statement, FlowFacts const &input)
{
    if (!input.reachable) {
        return {};
    }
    auto *function = util::Helpers::GetContainingFunction(statement);
    auto const *graph = CheckedOperations::BoundBody(checker, function);
    auto entry = graph != nullptr ? graph->FindPoint(statement, FlowOperation::STATEMENT) : std::nullopt;
    std::optional<ControlFlowGraph> detached;
    if (!entry.has_value()) {
        // Standalone lowering can check a switch outside the body graph.
        graph = &detached.emplace(statement);
        entry = graph->FindPoint(statement, FlowOperation::STATEMENT);
    }
    ES2PANDA_ASSERT(entry.has_value());

    std::vector<FlowPoint> exits;
    std::vector<ir::SwitchCaseStatement const *> clauses;
    auto const &nodes = graph->Nodes();
    // Stop at every case body. Its dispatch edge has executed, but any
    // fallthrough from that body belongs to the later source check.
    for (auto *clause : statement->Cases()) {
        for (auto point : graph->PointsFor(clause)) {
            if (nodes[point].operation == FlowOperation::CASE_BODY) {
                exits.push_back(point);
                clauses.push_back(clause);
            }
        }
    }
    auto outputs = FlowTypes::TransferEach(checker, *graph, *entry, *statement, exits, input);
    std::unordered_map<ir::SwitchCaseStatement const *, std::vector<FlowFacts>> entries;
    for (size_t i = 0; i < outputs.size(); ++i) {
        if (outputs[i].reachable) {
            entries[clauses[i]].push_back(std::move(outputs[i]));
        }
    }
    return entries;
}

checker::Type *NodeChecker::Check(ir::SwitchStatement *st)
{
    auto *checker = GetChecker();
    checker::ScopeContext scopeCtx(checker, st->Scope());
    auto &analyzer = checker->Analyzer();
    auto &state = analyzer.State();
    auto input = state.Facts();
    Type *domain = analyzer.CheckNode(st->Discriminant());
    auto *remaining = domain;
    bool const distinctStrings = HasDistinctStringCases(checker, st, domain);
    auto *subject = SwitchSubject(checker, st->Discriminant());
    bool hasDefault = false;
    std::vector<Type *> labels;
    for (auto *clause : st->Cases()) {
        auto *test = clause->Test();
        if (test == nullptr) {
            hasDefault = true;
            continue;
        }
        if (!state.HasNormalContinuation()) {
            analyzer.CheckUnreachable(test);
            continue;
        }
        Type *caseType = analyzer.CheckNode(test);
        if (!state.HasNormalContinuation()) {
            continue;
        }
        if (distinctStrings) {
            labels.push_back(caseType);
            continue;
        }
        if (!ContainsTypeError(remaining) && !ContainsTypeError(caseType) && !caseType->IsMethodType() &&
            !remaining->IsMethodType() && !caseType->IsExtensionFuncHelperType() &&
            !remaining->IsExtensionFuncHelperType()) {
            remaining = NarrowByInequality(checker, checker->MaybeBoxType(remaining), caseType, false);
        }
        // A miss constrains the saved value. It constrains a later read of
        // the local only if the local still holds that value.
        if (subject != nullptr && !test->IsLiteral() && FlowTypes::MayReplaceLocal(checker, test, subject)) {
            subject = nullptr;
        }
        if (subject != nullptr) {
            ApplyCaseMiss(checker, st->Discriminant(), caseType);
        }
    }

    bool exhaustive = hasDefault;
    if (distinctStrings) {
        exhaustive |= checker->Relation()->IsSubtypeOf(domain, CreateUnionType(checker, std::move(labels)));
    } else if (!exhaustive && !ContainsTypeError(remaining) && !remaining->IsMethodType() &&
               !remaining->IsExtensionFuncHelperType()) {
        exhaustive = checker->Relation()->IsSubtypeOf(remaining, checker->GlobalNeverType());
        if (!exhaustive && state.HasNormalContinuation() && HasFiniteSwitchDomain(checker, domain)) {
            exhaustive = CasesCoverFiniteType(checker, st, remaining);
        }
    }
    st->SetExhaustive(exhaustive);

    auto entries = SwitchEntries(checker, st, input);
    state.EndPath();
    for (auto *clause : st->Cases()) {
        auto found = entries.find(clause);
        if (found != entries.end()) {
            // A case receives its checked dispatch paths and any normal
            // completion of the preceding case body.
            for (auto &transferred : found->second) {
                state.JoinFacts(std::move(transferred));
            }
        } else if (!state.HasNormalContinuation()) {
            state.RestoreFlowFacts(FlowFacts::Unreachable());
        }
        for (auto *statement : clause->Consequent()) {
            if (state.HasNormalContinuation()) {
                analyzer.CheckNode(statement);
            } else {
                analyzer.CheckUnreachable(statement);
            }
        }
    }
    ContinueAfterStatement(checker, st, std::move(input));
    return nullptr;
}

checker::Type *NodeChecker::Check(ir::ThrowStatement *st)
{
    Checker *checker = GetChecker();
    Type *argType = checker->Analyzer().CheckNode(st->argument_);
    if (!argType->IsTypeError()) {
        checker->CheckExceptionOrErrorType(argType, st->Start());
    }

    checker->Analyzer().State().EndPath();
    return nullptr;
}

static void KeepHandlerScope(varbinder::Scope const *scope, FlowFacts &transfer)
{
    auto outOfScope = [scope](auto const &fact) {
        for (auto *owner = scope; owner != nullptr; owner = owner->Parent()) {
            if (owner == fact.first->GetScope()) {
                return false;
            }
        }
        return true;
    };
    auto &types = transfer.types;
    for (auto fact = types.begin(); fact != types.end();) {
        fact = outOfScope(*fact) ? types.erase(fact) : std::next(fact);
    }
}

checker::Type *NodeChecker::Check(ir::TryStatement *st)
{
    auto *checker = GetChecker();
    auto &state = checker->Analyzer().State();
    std::vector<checker::ObjectType *> exceptions {};
    auto entry = state.Facts();
    auto *scope = ir::EnclosingScope(st);

    // A catch may observe any completed prefix of the try, not its normal exit.
    // Conversely the continuation must include the normal try exit itself.
    checker->Analyzer().CheckNode(st->Block());
    auto catchEntry = FlowFacts::Unreachable();
    if (!st->CatchClauses().empty()) {
        catchEntry = TransferStatement(checker, st, st->Block(), st, FlowOperation::CATCH_DISPATCH, entry);
        KeepHandlerScope(scope, catchEntry);
    }
    bool defaultCatchFound = false;
    for (auto *catchClause : st->CatchClauses()) {
        if (defaultCatchFound) {
            checker->LogError(diagnostic::CATCH_DEFAULT_NOT_LAST, {}, catchClause->Start());
            return checker->GlobalTypeError();
        }
        auto *exceptionType = CheckCatchParameter(checker, catchClause);
        if (!exceptionType->IsTypeError()) {
            auto *clauseType = exceptionType->AsObjectType();
            checker->CheckExceptionClauseType(exceptions, catchClause, clauseType);
            exceptions.emplace_back(clauseType);
        }
        defaultCatchFound = catchClause->IsDefaultCatchClause();
        if (!catchEntry.reachable) {
            checker->Analyzer().CheckUnreachable(catchClause);
            continue;
        }
        state.RestoreFlowFacts(catchEntry);
        checker->Analyzer().CheckNode(catchClause);
    }

    if (st->HasFinalizer()) {
        auto incoming = TransferStatement(checker, st, st, st->FinallyBlock(), FlowOperation::FINALLY_ENTRY, entry);
        KeepHandlerScope(scope, incoming);
        state.RestoreFlowFacts(std::move(incoming));
        if (state.HasNormalContinuation()) {
            checker->Analyzer().CheckNode(st->FinallyBlock());
        } else {
            checker->Analyzer().CheckUnreachable(st->FinallyBlock());
        }
    }
    ContinueAfterStatement(checker, st, std::move(entry));
    return nullptr;
}

// Helper function extracted from 'NodeChecker::Check(ir::VariableDeclarator *st)' to reduce its size.
static checker::Type *InferSmartType(Checker *checker, Type *variableType, ir::Identifier *ident, ir::Expression *init)
{
    TypeRelation *relation = checker->Relation();

    Type *smartType = variableType;
    Type *initType = nullptr;
    Type *undefinedType = checker->GlobalUndefinedType();

    if (init != nullptr) {
        initType = init->TsType();
    } else if (variableType != nullptr && relation->IsSubtypeOf(undefinedType, variableType)) {
        // For type 'undefined' and all its supertypes the default value is 'undefined'
        initType = undefinedType;
    }

    if (initType != nullptr) {
        smartType = GetStoredValueType(checker, initType, variableType);
        //  Set smart type for identifier if it differs from annotated type
        //  Top-level and captured variables are not processed here!
        if (!relation->IsIdenticalTo(variableType, smartType)) {
            ident->SetTsType(smartType);
            checker->Analyzer().State().SetSmartCast(ident->Variable(), smartType);
        }
    }

    return smartType;
}

checker::Type *NodeChecker::Check(ir::VariableDeclarator *st)
{
    bool initChecked = st->Init() != nullptr ? st->Init()->TsType() != nullptr : true;
    if (st->TsType() != nullptr && initChecked) {
        return st->TsType();
    }

    Checker *checker = GetChecker();

    if (st->Id()->IsDestructuring()) {
        return st->SetTsType(CheckDestructuringExpression(checker, st->Id()->AsDestructuring(), st->Init()));
    }

    ES2PANDA_ASSERT(st->Id()->IsIdentifier());
    auto *const ident = st->Id()->AsIdentifier();
    ir::ModifierFlags flags = ir::ModifierFlags::NONE;

    if (ident->Parent()->Parent()->AsVariableDeclaration()->Kind() ==
        ir::VariableDeclaration::VariableDeclarationKind::CONST) {
        flags |= ir::ModifierFlags::CONST;
    }

    if (ident->HasAnyModifier(ir::ModifierFlags::OPTIONAL)) {
        flags |= ir::ModifierFlags::OPTIONAL;
    }

    // Processing possible parser errors
    if (ident->Variable() == nullptr) {
        checker->Analyzer().CheckNode(ident);
    }

    auto *init = st->Init();
    auto *variableType = checker->CheckVariableDeclaration(ident, ident->TypeAnnotation(), init, flags);
    if (variableType != nullptr) {
        if (variableType->IsTypeError()) {
            return st->SetTsType(variableType);
        }
        if (variableType->IsWildcardType()) {
            variableType = variableType->AsWildcardType()->GetUnderlying()->GetConstraintType();
            ident->Variable()->SetTsType(variableType);
        }
    }

    // Record a cover of the value after its successful initialization conversion.
    auto *smartType = InferSmartType(checker, variableType, ident, init);

    if (variableType != nullptr && variableType->IsUnionType() && init != nullptr) {
        IsAmbiguousUnionInit(variableType->AsUnionType(), init, checker);
    }

    return st->SetTsType(smartType);
}

checker::Type *NodeChecker::Check(ir::VariableDeclaration *st)
{
    Checker *checker = GetChecker();

    checker->CheckAnnotations(st);

    auto &analyzer = checker->Analyzer();
    for (auto *declaration : st->Declarators()) {
        if (!analyzer.State().HasNormalContinuation() || analyzer.IsCheckingUnreachable()) {
            analyzer.CheckUnreachable(declaration);
            continue;
        }
        analyzer.CheckNode(declaration);
    }

    return nullptr;
}

checker::Type *NodeChecker::Check(ir::WhileStatement *st)
{
    auto *checker = GetChecker();
    checker::ScopeContext scopeCtx(checker, st->Scope());
    auto &analyzer = checker->Analyzer();
    LoopFlow flow(checker, *st);
    checker->CheckTruthinessOfType(st->Test());
    if (flow.Enter(FlowOperation::LOOP_BODY)) {
        analyzer.CheckNode(st->Body());
    } else {
        ApplyDiagnosticConditionRefinements(checker, st->Test(), true);
        analyzer.CheckUnreachable(st->Body());
    }
    flow.Enter(FlowOperation::LOOP_EXIT);
    return nullptr;
}

checker::Type *NodeChecker::Check(ir::TSArrayType *node)
{
    Checker *checker = GetChecker();
    checker->CheckAnnotations(node);
    checker->Analyzer().CheckNode(node->ElementType());
    node->SetTsType(checker::TypeResolver(checker).Resolve(node));

    ES2PANDA_ASSERT(node->TsType()->IsArrayType());

    return node->TsType();
}

static bool ValueFitsTargetType(ir::TSAsExpression *expr)
{
    if (!expr->Expr()->IsNumberLiteral() || !expr->TypeAnnotation()->IsPrimitiveType()) {
        return true;
    }

    auto primitiveType = expr->TypeAnnotation()->AsPrimitiveType()->GetPrimitiveType();
    lexer::Number number = expr->Expr()->AsNumberLiteral()->Number();
    if (!std::isfinite(number.GetValue<double>())) {
        return true;
    }

    if (number.IsReal() && primitiveType != ir::PrimitiveKind::FLOAT && primitiveType != ir::PrimitiveKind::DOUBLE) {
        auto val = number.GetDouble();
        val = val < 0 ? std::floor(val) : std::ceil(val);
        number.SetValue(int64_t(val));
    }

    switch (primitiveType) {
        case ir::PrimitiveKind::BYTE:
            return number.CanGetValue<int8_t>();
            break;
        case ir::PrimitiveKind::SHORT:
            return number.CanGetValue<int16_t>();
            break;
        case ir::PrimitiveKind::INT:
            return number.CanGetValue<int32_t>();
            break;
        case ir::PrimitiveKind::LONG:
            return number.CanGetValue<int64_t>();
            break;
        case ir::PrimitiveKind::FLOAT:
            return number.CanGetValue<float>();
            break;
        case ir::PrimitiveKind::DOUBLE:
            return number.CanGetValue<double>();
            break;
        default:
            break;
    }

    return true;
}

static void CheckTypeAssertion(Checker *checker, ir::Expression *expression, Type *source, Type *target)
{
    auto result = checker->Relation()->GetCastResult(source, target);
    if (result == TypeRelation::CastResult::REJECTED) {
        if (source->IsBuiltinNumeric() && target->IsBuiltinNumeric()) {
            checker->LogError(diagnostic::IMPROPER_NUMERIC_CAST, {source, target}, expression->Start());
        } else {
            checker->LogError(diagnostic::INVALID_CAST_CONVERSION, {source, target}, expression->Start());
        }
        return;
    }
    if (!checker->IsCheckingSource() || checker->Relation()->IsSubtypeOf(source, target)) {
        return;
    }
    auto *accepted = EffectiveTypeQuery(checker).GetCastUpperBound(source, target);
    if (ContainsTypeError(accepted)) {
        return;
    }
    if (!checker->Relation()->IsIntersectionSubtypeOf(source, accepted, target)) {
        auto *assertion = expression->Parent();
        bool generated = assertion != nullptr && assertion->OriginalNode() != nullptr;
        if (!generated && !compiler::IsSyntheticIdentifier(expression)) {
            checker->LogDiagnostic(diagnostic::UNCHECKED_CAST, {source, target},
                                   expression->Start());
        }
    }
    if (auto *binding = ReadBinding(expression); HasLocalStorage(binding)) {
        checker->Analyzer().State().RefineByPredicate(binding, expression,
                                                      NarrowByCast(checker, source, target, accepted));
    }
}

checker::Type *NodeChecker::Check(ir::TSAsExpression *expr)
{
    Checker *checker = GetChecker();

    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    checker->CheckAnnotations(expr->TypeAnnotation());
    auto *const targetType = checker::TypeResolver(checker).Resolve(expr->TypeAnnotation()->AsTypeNode());
    FORWARD_TYPE_ERROR(checker, targetType, expr);

    auto *castExpr = expr->Expr();
    castExpr->SetPreferredType(targetType);

    auto const sourceType = checker->Analyzer().CheckNode(castExpr);
    FORWARD_TYPE_ERROR(checker, sourceType, expr);

    if (!ValueFitsTargetType(expr)) {
        checker->LogError(diagnostic::TOO_LARGE_TO_CAST,
                          {castExpr->AsNumberLiteral()->ToString(), DiagnosticSourceSpelling(expr->TypeAnnotation())},
                          castExpr->Start());
    }
    CheckTypeAssertion(checker, castExpr, sourceType, targetType);

    return expr->SetTsType(targetType);
}

checker::Type *NodeChecker::Check(ir::TSEnumDeclaration *)
{
    // Some invalid TSEnumDeclaration will not be transformed to class.
    return nullptr;
}

checker::Type *NodeChecker::Check(ir::TSInterfaceDeclaration *st)
{
    if (st->TsType() != nullptr) {
        return st->TsType();
    }

    Checker *checker = GetChecker();
    auto *stmtType = checker->BuildBasicInterfaceProperties(st);
    ES2PANDA_ASSERT(stmtType != nullptr);

    FORWARD_TYPE_ERROR(checker, stmtType, st);

    auto *interfaceType = stmtType->AsObjectType();
    checker->CheckInterfaceAnnotations(st);

    interfaceType->SetSuperType(checker->GlobalObjectType());

    checker->CheckInvokeMethodsLegitimacy(interfaceType);

    st->SetTsType(stmtType);  // NOTE(vpukhov): #31391
    checker::ScopeContext scopeCtx(checker, st->Scope());
    FlowScope flow(checker->Analyzer());

    for (auto *it : st->Body()->Body()) {
        checker->Analyzer().CheckNode(it);
    }

    checker->CheckTypeParameterVariance(st);

    return st->TsType();
}

checker::Type *NodeChecker::Check(ir::TSNonNullExpression *expr)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    Checker *checker = GetChecker();
    Type *exprType = checker->Analyzer().CheckNode(expr->Expr());

    if (checker->Relation()->IsSubtypeOf(exprType, checker->GlobalNeverType())) {
        return expr->SetTsType(checker->GlobalNeverType());
    }

    auto *binding = ReadBinding(expr->Expr());
    bool nullish = checker->Relation()->IsNullishOnly(exprType);
    if (nullish) {
        checker->LogDiagnostic(diagnostic::NULLISH_OPERAND, {"ensure-not-nullish"}, expr->Expr()->Start());
        // Check a following member or call against the binding's declared
        // read type. CanCompleteNormally uses the checked operand type to
        // determine whether the assertion throws before that use.
        if (HasLocalStorage(binding)) {
            exprType = binding->TsType();
        }
    } else if (checker->Relation()->IsDisjointFromNullish(exprType)) {
        checker->LogDiagnostic(diagnostic::NON_NULLISH_OPERAND, {"ensure-not-nullish"}, expr->Expr()->Start());
    }
    // Construction retains an immutable subtraction while declarations are
    // being published. A checked body expression must expose the current normal
    // form: X extends short implies NonNullable<X> = X, without replacing X by
    // short or mutating the deferred operator stored in a type annotation.
    auto *result = checker->GetNormalizedType(checker->GetNonNullishType(exprType));
    if (HasLocalStorage(binding) && !nullish) {
        checker->Analyzer().State().RefineByPredicate(binding, expr->Expr(), result);
    }
    return expr->SetTsType(result);
}

checker::Type *NodeChecker::Check(ir::TSThisType *node)
{
    Checker *checker = GetChecker();
    return checker::TypeResolver(checker).Resolve(node);
}

static varbinder::Variable *FindInReExports(checker::Checker *checker, ObjectType *baseType, util::StringView &searchName)
{
    for (auto *reExport : baseType->ReExports()) {
        PropertySearchFlags flags = PropertySearchFlags::SEARCH_STATIC_FIELD | PropertySearchFlags::SEARCH_STATIC_DECL;
        if (auto *var = reExport->GetProperty(checker, searchName, flags); var != nullptr) {
            return var;
        }
        auto *result = FindInReExports(checker, reExport, searchName);
        if (result != nullptr) {
            return result;
        }
    }
    return nullptr;
}

static varbinder::Variable *FindNameForImportNamespace(Checker *checker, util::StringView &searchName,
                                                       ObjectType *baseType)
{
    /* This function try to find name1.name2, name1.A in file file1.ets,
     * ./file1.ets:
     * import * as name1 from "./file2"
     *
     * ./file2.ets:
     * import * as name2 from "./file3"
     * import {A} from "./file3"
     * export {name2}
     * export {A}
     *
     * ./file3.ets
     * export class A{}
     *
     * 1. Find in file2->program->ast->scope first
     * 2. Find in varbinder->selectiveExportAliasMultimap second
     * if both found, return variable
     */
    auto declNode = baseType->GetDeclNode();
    if (!declNode->IsIdentifier()) {
        return nullptr;
    }
    if (declNode->Parent() == nullptr || declNode->Parent()->Parent() == nullptr) {
        return nullptr;
    }
    auto importDeclNode = declNode->Parent()->Parent();
    if (!importDeclNode->IsResolvedImportDeclaration()) {
        return nullptr;
    }

    auto importDecl = importDeclNode->AsResolvedImportDeclaration();

    parser::Program *program = checker->Binder()->GetExternalProgram(importDecl);
    auto &bindings = program->Ast()->Scope()->Bindings();

    if (auto result = bindings.find(searchName); result != bindings.end()) {
        auto &sMap = checker
                         ->Binder()

                         ->GetSelectiveExportAliasMultimap()
                         .find(importDecl->ImportInfo().ResolvedSource())
                         ->second;
        if (auto it = sMap.find(searchName); it != sMap.end()) {
            return result->second;
        }
    }
    return FindInReExports(checker, baseType, searchName);
}

checker::Type *NodeChecker::Check(ir::TSQualifiedName *expr)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    Checker *checker = GetChecker();
    checker::Type *baseType = checker->Analyzer().CheckNode(expr->Left());
    if (baseType->IsObjectType()) {
        auto searchName = expr->Right()->Name();
        // NOTE (oeotvos) This should be done differently in the follow-up patch.
        if (searchName.Empty()) {
            searchName = expr->Right()->Name();
        }
        varbinder::Variable *prop = baseType->AsObjectType()->GetProperty(checker, searchName, PropertySearchFlags::SEARCH_DECL);

        if (prop == nullptr) {
            prop = FindNameForImportNamespace(GetChecker(), searchName, baseType->AsObjectType());
        }
        // NOTE(dslynko): in debugger evaluation mode must lazily generate module's properties here.
        if (prop == nullptr) {
            checker->LogError(diagnostic::NONEXISTENT_TYPE, {expr->Right()->Name()}, expr->Right()->Start());
            return checker->GlobalTypeError();
        }

        ValidateNamespaceProperty(checker, prop, baseType->AsObjectType(), expr->Right());
        expr->Right()->SetVariable(prop);
        return checker->GetTypeOfVariable(prop);
    }

    checker->LogError(diagnostic::NONEXISTENT_TYPE, {expr->Right()->Name()}, expr->Right()->Start());
    return checker->GlobalTypeError();
}

checker::Type *NodeChecker::Check(ir::TSTypeAliasDeclaration *st)
{
    Checker *checker = GetChecker();
    FlowScope flow(checker->Analyzer());

    checker->CheckAnnotations(st);

    if (st->TypeParams() == nullptr) {
        if (st->TypeAnnotation()->TsType() == nullptr) {
            checker->Analyzer().CheckNode(st->TypeAnnotation());
        }
        if ((ir::IsExported(st) || ir::IsDefaultExported(st)) && st->TypeAnnotation()->TsType() != nullptr) {
            CheckExport(checker, st->TypeAnnotation()->TsType());
        }
        return nullptr;
    }

    if (st->TypeParameterTypes().empty()) {
        auto [typeParamTypes, ok] = checker->CreateUnconstrainedTypeParameters(st->TypeParams());
        st->SetTypeParameterTypes(std::move(typeParamTypes));
        if (ok) {
            ok = checker->ValidateTypeParameterConstraints(st->TypeParams());
        }
        if (ok) {
            checker->AssignTypeParameterConstraints(st->TypeParams());
        }
    }

    if (st->TypeAnnotation()->TsType() == nullptr) {
        checker->Analyzer().CheckNode(st->TypeAnnotation());
    }
    if ((ir::IsExported(st) || ir::IsDefaultExported(st)) && st->TypeAnnotation()->TsType() != nullptr) {
        CheckExport(checker, st->TypeAnnotation()->TsType());
    }

    return nullptr;
}

checker::Type *NodeChecker::Check(ir::GenericInstantiatedNode *expr)
{
    ES2PANDA_ASSERT(expr->GetExpression()->IsIdentifier() || expr->GetExpression()->IsMemberExpression());

    Checker *checker = GetChecker();

    auto exprType = checker->Analyzer().CheckNode(expr->GetExpression());
    if (exprType->IsTypeError()) {
        expr->SetTsType(exprType);
    }
    if (!exprType->IsArrowType()) {
        return exprType;
    }

    // NOTE (smartin): If there more than 1 call signature exist for a function type, then the reference is ambiguous,
    // as inference from the context of a function reference is not implemented yet. This will need to be changed when
    // the selection of the overloaded target signature is implemented based on the type inference from the context.

    auto *callSig = exprType->AsArrowType()->ArrowSignature();

    if (callSig->TypeParams().empty()) {
        checker->LogError(diagnostic::TYPE_ARGS_FOR_NON_GENERIC_SIGNATURE, {callSig, std::to_string(expr->TypeParams()->Params().size())},
                          expr->Start());
        return checker->GlobalBuiltinErrorType();
    }

    const auto newSub = checker->CheckTypeParamsAndBuildSubstitutionIfValid(callSig, expr->TypeParams()->Params(),
                                                                            expr->TypeParams()->Start());
    if (!newSub.has_value()) {
        return checker->GlobalBuiltinErrorType();
    }

    auto *applied = callSig->ApplyTypeArguments(checker->Relation(), &newSub.value());
    if (!CheckRestArrayClass(checker, applied, expr)) {
        return checker->InvalidateType(expr);
    }
    return expr->SetTsType(checker->CreateArrowType(applied));
}

}  // namespace ark::es2panda::checker

namespace ark::es2panda::checker {
checker::Type *NodeChecker::Check(ir::ForInStatement *)
{
    ES2PANDA_ASSERT(GetChecker()->IsAnyError());
    return nullptr;
}
}  // namespace ark::es2panda::checker

namespace ark::es2panda::checker {
Type *NodeChecker::Check(ir::ObjectExpression *node)
{
    return CheckObjectExpression(GetChecker(), node);
}

VerifiedType SemanticAnalyzer::CheckNode(ir::AstNode *node)
{
    if (checkedOperations_ != nullptr && !IsCheckingUnreachable()) {
        if (auto cached = checkedOperations_->ApplyCheckedOperation(node); cached.has_value()) {
            return {node, *cached};
        }
    }
    auto *type = NodeChecker(checker_).Check(node);
    bool const evaluated = node->IsExpression() && !node->AsExpression()->IsTypeNode() &&
                           !node->IsParameterExpression() &&
                           (!node->IsIdentifier() || node->AsIdentifier()->IsReference());
    if (evaluated && !CanCompleteNormally(checker_, node->AsExpression(), type)) {
        State().EndPath();
    }
    return {node, type};
}

bool SemanticAnalyzer::IsCheckingUnreachable() const
{
    return flow_->diagnosticOnly_;
}

void SemanticAnalyzer::CheckUnreachable(ir::AstNode *node)
{
    if (diagnosticChecks_ != nullptr) {
        diagnosticChecks_->Schedule(node);
    } else {
        FlowScope flow(*this, State());
        CheckDiagnosticNow(node, !IsCheckingUnreachable());
    }
}

bool SemanticAnalyzer::DiscardUnreachableChecks(ir::AstNode const *owner)
{
    bool discarded = false;
    for (auto *checks = diagnosticChecks_; checks != nullptr; checks = checks->previous_) {
        discarded = checks->Discard(owner) || discarded;
    }
    return discarded;
}

void SemanticAnalyzer::CheckDiagnosticNow(ir::AstNode *node, bool warnAtEntry)
{
    auto *parent = node->Parent();
    auto *test = parent == nullptr ? nullptr
                 : parent->IsIfStatement() ? parent->AsIfStatement()->Test()
                 : parent->IsConditionalExpression() ? parent->AsConditionalExpression()->Test() : nullptr;
    // Warn on an arm excluded by the source literal itself. Defensive checks
    // can still matter at a boundary where a declared type was asserted.
    if (warnAtEntry && test != nullptr && GetLiteralTruthiness(test).has_value() &&
        test->End().index < node->Start().index) {
        checker_->LogDiagnostic(diagnostic::UNREACHABLE_STMT, node->Start());
    }
    // The caller owns this disposable context. A queued visit already has its
    // own snapshot; cloning it again would double retained fact-map storage.
    State().diagnosticOnly_ = true;
    State().facts_.reachable = true;
    CheckNode(node);
}

checker::Type *NodeChecker::Check(ir::AstNode *node)
{
    switch (node->Type()) {
#define DISPATCH_NODE(Tag, Node)                                                 \
    case ir::AstNodeType::Tag:                                                   \
        if constexpr (std::is_same_v<ir::Node, ir::ResolvedImportDeclaration>) { \
            return Check(static_cast<ir::ImportDeclaration *>(node));            \
        } else if constexpr (std::is_same_v<ir::Node, ir::Module>) {             \
            return Check(static_cast<ir::BlockStatement *>(node));               \
        } else {                                                                 \
            return Check(node->As##Node());                                      \
        }
        ACTIVE_AST_NODE_MAPPING(DISPATCH_NODE)
#undef DISPATCH_NODE
#define DISPATCH_PATTERN(ExprTag, PatternTag, Node, Pattern) \
    case ir::AstNodeType::ExprTag:                           \
        return Check(node->As##Node());                   \
    case ir::AstNodeType::PatternTag:                        \
        return Check(node->As##Pattern());
        AST_NODE_REINTERPRET_MAPPING(DISPATCH_PATTERN)
#undef DISPATCH_PATTERN
        default:
            ES2PANDA_UNREACHABLE();
    }
}
}  // namespace ark::es2panda::checker

namespace ark::es2panda::checker {
checker::Type *NodeChecker::Check([[maybe_unused]] ir::UnionType *node)
{
    auto *checker = GetChecker();
    for (auto *type : node->Types()) {
        checker->Analyzer().CheckNode(type);
    }
    return checker::TypeResolver(checker).Resolve(node);
}
}  // namespace ark::es2panda::checker

namespace ark::es2panda::checker {
checker::Type *NodeChecker::Check([[maybe_unused]] ir::Tuple *node)
{
    return checker::TypeResolver(GetChecker()).Resolve(node);
}
}  // namespace ark::es2panda::checker

namespace ark::es2panda::checker {
checker::Type *NodeChecker::Check([[maybe_unused]] ir::ReExportDeclaration *node)
{
    return nullptr;
}
}  // namespace ark::es2panda::checker

namespace ark::es2panda::checker {
checker::Type *NodeChecker::Check([[maybe_unused]] ir::UndefinedLiteral *node)
{
    return node->SetTsType(GetChecker()->GlobalUndefinedType());
}
}  // namespace ark::es2panda::checker
