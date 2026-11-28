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
#include "checker/checker.h"
#include "checker/conditionFacts.h"
#include "checker/controlFlow.h"
#include "checker/declarations.h"
#include "checker/diagnosticChecks.h"
#include "checker/flowTypes.h"
#include "checker/scopeContext.h"
#include "checker/semanticAnalyzer.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureRelations.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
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

#include <algorithm>
#include <string_view>
#include <tuple>
#include <type_traits>
#include <vector>

namespace ark::es2panda::checker {

static checker::Type *ReturnTypeForStatement([[maybe_unused]] const ir::Statement *const st)
{
    ES2PANDA_ASSERT(st->IsStatement());
    return nullptr;
}

bool SemanticAnalyzer::DeferArgumentCheck(Type const *source, Type const *target,
                                          std::function<bool(Substitution const &)> check)
{
    if (!ContainsInferenceParameter(source) && !ContainsInferenceParameter(target))
        return false;
    ES2PANDA_ASSERT(argumentInference_ != nullptr);
    argumentInference_->checks_.push_back(std::move(check));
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
    NodeChecker(Checker *checker, std::vector<const varbinder::Variable *> &catchParams)
        : checker_(checker), catchParamStack_(catchParams)
    {
    }
    checker::Type *Check(ir::AstNode *node);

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
    std::vector<const varbinder::Variable *> &catchParamStack_;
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
    const varbinder::Variable *catchVar = nullptr;
    if (st->Param() != nullptr && st->Param()->IsIdentifier()) {
        catchVar = st->Param()->AsIdentifier()->Variable();
        ES2PANDA_ASSERT(catchVar != nullptr);
        catchParamStack_.push_back(catchVar);
    }

    checker->Analyzer().CheckNode(st->Body());

    if (catchVar != nullptr) {
        catchParamStack_.pop_back();
    }

    return st->SetTsType(exceptionType);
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
            if (member->Object() && member->Object()->IsThisExpression() && member->Property() &&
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
        const std::string entityType = util::Helpers::IsGlobalClass(checker->Analyzer().State().ContainingClass()->GetDeclNode())
                                           ? "variable"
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

    checker::SavedCheckerContext savedContext(checker, checker->Analyzer().State().Status(),
                                              checker->Analyzer().State().ContainingClass(),
                                              checker->Analyzer().State().ContainingSignature());

    if (st->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        checker->Analyzer().AddStatus(checker::CheckerStatus::IN_STATIC_CONTEXT);
    }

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

    if (checker->Analyzer().HasStatus(checker::CheckerStatus::INNER_CLASS)) {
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
    checker::SavedCheckerContext savedContext(checker, checker->Analyzer().State().Status(),
                                              checker->Analyzer().State().ContainingClass());
    checker->Analyzer().AddStatus(checker::CheckerStatus::IN_STATIC_BLOCK | checker::CheckerStatus::IN_STATIC_CONTEXT);
    checker->Analyzer().CheckNode(func->Body());
    return st->TsType();
}

static void CheckAsyncFunctionReturnType(Checker *checker, ir::ScriptFunction *scriptFunc)
{
    ES2PANDA_ASSERT(scriptFunc);

    if (!scriptFunc->IsAsyncFunc() || scriptFunc->IsProxy() || scriptFunc->Signature() == nullptr) {
        return;
    }

    /*
     * NOTE(knazarov): To not break compatibility with existing behaviour,
     * we keep return type of the AsyncImpl methods as Object, so here we only check
     * AsyncFunc itself.
     */
    auto *asyncFuncReturnType = scriptFunc->Signature()->ReturnType();
    ES2PANDA_ASSERT(asyncFuncReturnType);

    if (!asyncFuncReturnType->IsObjectType() || !checker->IsPromiseType(asyncFuncReturnType->AsObjectType())) {
        checker->LogError(diagnostic::ASYNC_FUNCTION_RETURN_TYPE, {}, scriptFunc->Start());
        scriptFunc->SetSignature(scriptFunc->Signature()->WithReturnType(checker->GlobalTypeError()));
        return;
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

static bool IsInitializerBlockTransfer(std::string_view str)
{
    auto prefix = compiler::Signatures::INITIALIZER_BLOCK_INIT;
    return str.size() >= prefix.size() && str.compare(0, prefix.size(), prefix) == 0;
}

// CC-OFFNXT(G.NAM.03-CPP) project code style
static bool IsSignatureUnreachable(Checker *checker, Signature const *currSig, Signature const *prevSig,
                                   std::optional<lexer::SourcePosition> start_pos)
{
    if (checker::SignatureParametersCoveredBy(checker->Relation(), currSig, prevSig)) {
        auto start = start_pos.has_value() ? start_pos.value() : currSig->Function()->Id()->Start();
        checker->LogError(diagnostic::OVERLOAD_UNREACHABLE_WARNING,
                          {checker::TypePrinter::ToString(currSig), checker::TypePrinter::ToString(prevSig)}, start);
        return true;
    }
    return false;
}

static Type *CheckUnreachableSignatureInFunctionType(
    Checker *checker, Type *type,
    std::optional<lexer::SourcePosition> start_pos = std::optional<lexer::SourcePosition>())
{
    if (type == nullptr || !type->IsMethodType()) {
        return type;
    }

    auto &signatures = type->AsMethodType()->CallSignatures();
    for (size_t j = 1; j < signatures.size(); ++j) {
        for (size_t i = 0; i < j; ++i) {
            auto *currSig = signatures[j];
            auto *prevSig = signatures[i];

            if (IsSignatureUnreachable(checker, currSig, prevSig, start_pos)) {
                break;
            }
        }
    }

    return type;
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
        return ReturnTypeForStatement(node);
    }

    ES2PANDA_ASSERT(!(scriptFunc->IsGetter() && scriptFunc->IsSetter()));
    if (scriptFunc->IsGetter() || scriptFunc->IsSetter()) {
        auto status = scriptFunc->IsGetter() ? CheckerStatus::IN_GETTER : CheckerStatus::IN_SETTER;
        checker->Analyzer().AddStatus(status);
    }

    // NOTE: aszilagyi. make it correctly check for open function not have body
    if (!scriptFunc->HasBody() && !(node->HasAnyModifier(ir::ModifierFlags::ABSTRACT) || node->HasAnyModifier(ir::ModifierFlags::NATIVE) || node->HasAnyModifier(ir::ModifierFlags::DECLARE) ||
                                    checker->Analyzer().HasStatus(checker::CheckerStatus::IN_INTERFACE))) {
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

    if (IsInitializerBlockTransfer(scriptFunc->Id()->Name().Utf8())) {
        checker->Analyzer().AddStatus(CheckerStatus::IN_STATIC_BLOCK);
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
    return CheckUnreachableSignatureInFunctionType(checker, type);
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

    if ((node->HasAnyModifier(ir::ModifierFlags::ABSTRACT) || (!node->Function()->HasBody() && !node->HasAnyModifier(ir::ModifierFlags::NATIVE) && !node->HasAnyModifier(ir::ModifierFlags::DECLARE))) &&
        !(checker->Analyzer().HasStatus(checker::CheckerStatus::IN_ABSTRACT) ||
          checker->Analyzer().HasStatus(checker::CheckerStatus::IN_INTERFACE))) {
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
    return CheckUnreachableSignatureInFunctionType(checker, type, node->Id()->Start());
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
                                  : checker->GetElementTypeOfSpreadType(sourceType);
    expr->SetResolvedSpread(kind, sourceType, elementType);
}

checker::Type *NodeChecker::Check(ir::SpreadElement *expr)
{
    Checker *checker = GetChecker();
    if (expr->TsType() != nullptr) {
        if (expr->GetResolvedSpreadKind() == ir::SpreadElement::ResolvedSpreadKind::INVALID &&
            checker->IsValidSpreadType(expr->TsType())) {
            SetResolvedSpread(checker, expr, expr->TsType());
        }
        return expr->TsType();
    }

    if (expr->PreferredType() != nullptr) {
        expr->Argument()->SetPreferredType(expr->PreferredType());
    }

    auto const exprType = checker->Analyzer().CheckNode(expr->Argument());
    if (!checker->IsValidSpreadType(exprType)) {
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
                                 checker->Analyzer().State().ContainingClass());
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

static bool HasBareTypeParameter(checker::Type const *elementType)
{
    if (elementType->IsTypeParameter()) {
        return true;
    }
    if (elementType->IsUnionType()) {
        return false;
    }
    return elementType->TypeExpressionContains([](checker::Type const *tp) { return tp->IsTypeParameter(); });
}

// LEGACY fixed-array allocation/default-element policy, not an erasure query.
// This constructor-nesting heuristic does not compute E(T) or prove type
// preservation. Keep it outside TypeRelation until allocation rules are audited;
// assertion diagnostics must use EffectiveTypeQuery and ordinary judgments.
static bool ViolatesLegacyArrayElementPolicy(checker::Type const *elementType, bool isFirstCall = true);

// Apply the legacy allocation restriction to nested type arguments.
template <typename Container>
static bool AnyLegacyArrayElementRestriction(const Container &children, bool isFirstCall)
{
    for (auto *child : children) {
        if (ViolatesLegacyArrayElementPolicy(child, isFirstCall)) {
            return true;
        }
    }
    return false;
}

// Top-level union: reject only when type params are mixed with concrete types.
static bool CheckLegacyArrayElementUnion(checker::Type const *elementType)
{
    bool hasTypeParam = false;
    bool hasConcrete = false;
    for (auto *ct : elementType->AsUnionType()->ConstituentTypes()) {
        if (ct->IsUndefinedType() || ct->IsVoidType()) {
            continue;
        }
        if (ct->IsTypeParameter()) {
            hasTypeParam = true;
        } else {
            hasConcrete = true;
            if (ViolatesLegacyArrayElementPolicy(ct)) {
                hasTypeParam = true;
            }
        }
    }
    return hasTypeParam && hasConcrete;
}

// Classifies an element under the legacy allocation restriction.
// `isFirstCall` is true when checking the FixedArray element type itself;
// it is false when recursing into an erased position inside an erasing structure
// (where a concrete leaf type means the parent structure is not preserved).
static bool ViolatesLegacyArrayElementPolicy(checker::Type const *elementType, bool isFirstCall)
{
    // Preserve the historical allocation classification of parameters and arrays.
    if (elementType->IsTypeParameter()) {
        return false;
    }
    if (elementType->IsArrayType() || elementType->IsReadonlyArrayType()) {
        return false;
    }
    if (elementType->IsArrowType()) {
        return true;
    }
    if (elementType->IsUnionType()) {
        return isFirstCall ? CheckLegacyArrayElementUnion(elementType)
                           : AnyLegacyArrayElementRestriction(elementType->AsUnionType()->ConstituentTypes(), false);
    }
    if (elementType->IsTupleType()) {
        return AnyLegacyArrayElementRestriction(elementType->AsTupleType()->GetTupleTypesList(), false);
    }
    if (elementType->IsObjectType() && !elementType->AsObjectType()->TypeArguments().empty()) {
        return AnyLegacyArrayElementRestriction(elementType->AsObjectType()->TypeArguments(), false);
    }
    // Leaf type: preserved on the first call; concrete at an erased position.
    return !isFirstCall;
}

// Validates the element type for FixedArray / ValueArray construction.
template <typename T, typename = typename std::enable_if_t<std::is_base_of_v<ir::Expression, T>>>
static bool CheckArrayElementType(Checker *checker, T *newArrayInstanceExpr, checker::Type *elementType)
{
    ES2PANDA_ASSERT(checker != nullptr);
    ES2PANDA_ASSERT(newArrayInstanceExpr != nullptr);
    ES2PANDA_ASSERT(elementType != nullptr);
    ES2PANDA_ASSERT(!elementType->IsPrimitiveType());

    if (ViolatesLegacyArrayElementPolicy(elementType)) {
        checker->LogError(diagnostic::TYPE_NOT_PRESERVED_BY_ERASURE_FOR_FIXED_ARRAY, {elementType},
                          newArrayInstanceExpr->Start());
        return false;
    }
    if (elementType->IsObjectType()) {
        auto *calleeObj = elementType->AsObjectType();
        const auto flags = checker::ObjectFlags::ABSTRACT | checker::ObjectFlags::INTERFACE;
        if (!calleeObj->HasObjectFlag(flags)) {
            // A workaround check for new Interface[...] in test cases
            newArrayInstanceExpr->SetSignature(CollectParameterlessConstructor(
                checker, calleeObj->ConstructSignatures(checker), newArrayInstanceExpr->Start()));
            checker->ValidateSignatureAccessibility(calleeObj, newArrayInstanceExpr->Signature(),
                                                    newArrayInstanceExpr->Start());
        } else {
            checker->LogError(diagnostic::ABSTRACT_CLASS_AS_ARRAY_ELEMENT_TYPE, {}, newArrayInstanceExpr->Start());
            return false;
        }
    } else {
        if (HasBareTypeParameter(elementType)) {
            checker->LogError(diagnostic::TYPE_PARAMETER_AS_ARRAY_ELEMENT_TYPE, {}, newArrayInstanceExpr->Start());
            return false;
        }
        if (!checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), elementType) &&
            !checker->Relation()->IsIdenticalTo(checker->GetApparentType(elementType), elementType)) {
            checker->LogError(diagnostic::TYPE_PARAMETER_AS_ARRAY_ELEMENT_TYPE, {}, newArrayInstanceExpr->Start());
            return false;
        }
        if (elementType->IsArrowType() && newArrayInstanceExpr->IsNewClassInstanceExpression()) {
            return true;
        }
        if (!checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), elementType)) {
            checker->LogError(diagnostic::NON_SUPERTYPE_OF_UNDEFINED_AS_ARRAY_ELEMENT_TYPE, {},
                              newArrayInstanceExpr->Start());
            return false;
        }
    }
    return true;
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

    if (calleeObj->IsRequired() && !expr->HasAstNodeFlags(ir::AstNodeFlags::ALLOW_REQUIRED_INSTANTIATION)) {
        checker->LogError(diagnostic::NONLITERAL_INSTANTIATION, {}, expr->GetTypeRef()->Start());
        return checker->GlobalTypeError();
    }

    return calleeType;
}

/*
 * Object literals do not get checked in the process of call resolution; we need to check them separately
 * afterwards.
 */
static void CheckObjectLiteralArguments(Checker *checker, Signature const *signature,
                                        ArenaVector<ir::Expression *> const &arguments)
{
    for (uint32_t index = 0; index < arguments.size(); index++) {
        if (!arguments[index]->IsObjectExpression()) {
            continue;
        }

        Type *tp;
        if (index >= signature->Params().size()) {
            ES2PANDA_ASSERT(signature->RestVar());
            // Use element type as rest object literal type
            tp = checker->GetElementTypeOfArray(signature->RestVar()->TsType());
        } else {
            // #22952: infer optional parameter heuristics
            tp = checker->GetNonNullishType(signature->Params()[index]->TsType());
        }

        arguments[index]->SetPreferredType(tp);
        checker->Analyzer().CheckNode(arguments[index]);
    }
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
            auto *arg = expr->GetArguments()[1];
            if (!arg->IsArrowFunctionExpression()) {
                arg->SetPreferredType(type->AsArrayType()->ElementType());
            }
        }
        for (auto arg : expr->GetArguments()) {
            checker->Analyzer().CheckNode(arg);
        }
        checker->ValidateArrayIndex(expr->GetArguments()[0], true);
        CheckArrayElementType(checker, expr->AsNewClassInstanceExpression(), type->AsArrayType()->ElementType());
        expr->SetTsType(type);
        checker->CreateBuiltinArraySignature(expr->TsType()->AsArrayType(), 1);
        return type;
    }
    auto *calleeType = CheckInstantiatedNewType(checker, expr);
    FORWARD_TYPE_ERROR(checker, calleeType, expr);

    auto calleeObj = calleeType->AsObjectType();
    expr->SetTsType(calleeType);

    if (calleeType->IsResizableArrayType() && expr->GetArguments().size() == 2U &&
        expr->GetArguments()[1]->IsArrowFunctionExpression()) {
        expr->GetArguments()[1]->SetPreferredType(calleeType->AsResizableArrayType()->ElementType());
        if (!checker->ValidateResizableArrayDimension(expr->GetArguments()[0])) {
            return checker->InvalidateType(expr);
        }
    }

    auto *signature = checker->ResolveConstructExpression(calleeObj, expr);

    if (signature == nullptr) {
        return checker->InvalidateType(expr);
    }

    CheckObjectLiteralArguments(checker, signature, expr->GetArguments());

    checker->ValidateSignatureAccessibility(calleeObj, signature, expr->Start());

    expr->SetSignature(signature);

    return expr->TsType();
}

checker::Type *NodeChecker::Check(ir::NewMultiDimArrayInstanceExpression *expr)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }
    Checker *checker = GetChecker();

    auto *elementType = checker::TypeResolver(checker).Resolve(expr->TypeReference());
    CheckArrayElementType(checker, expr->AsNewMultiDimArrayInstanceExpression(), elementType);

    auto *fixedArrayType = elementType;
    std::size_t dimensionIndex = 1U;
    for (auto *dim : expr->Dimensions()) {
        checker->ValidateResizableArrayDimension(dim, dimensionIndex);
        ++dimensionIndex;
        fixedArrayType = checker->CreateArrayType(fixedArrayType, false);
    }
    expr->SetTsType(checker->CreateMultiDimResizableArrayType(elementType, expr->Dimensions().size()));
    if (expr->TsType()->IsArrayType()) {
        expr->SetSignature(
            checker->CreateBuiltinArraySignature(expr->TsType()->AsArrayType(), expr->Dimensions().size()));
    }

    return expr->TsType();
}

checker::Type *NodeChecker::Check([[maybe_unused]] ir::PackageDeclaration *st)
{
    return ReturnTypeForStatement(st);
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
    return ReturnTypeForStatement(node);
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
        elementTypes.emplace_back(checker->GetElementTypeOfSpreadType(spreadArgumentType), element);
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

    for (std::size_t idx = 0U; idx < expr->Elements().size(); ++idx) {
        ir::Expression *const element = expr->Elements()[idx];

        if (element->IsSpreadElement()) {
            element->SetPreferredType(exprPreferredType);
            AddSpreadElementTypes(checker, element->AsSpreadElement(), elementTypes);
            continue;
        }

        if (exprTupleType != nullptr) {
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

static Type *GetArrayElementType(Checker *checker, Type *preferredType)
{
    if (preferredType->IsArrayType()) {
        return checker->WidenStringLiterals(checker->GetElementTypeOfArray(preferredType));
    }
    ES2PANDA_ASSERT(preferredType->IsResizableArrayType());
    return preferredType->AsResizableArrayType()->ElementType();
}

static bool CheckElement(Checker *checker, Type *const preferredType,
                         std::vector<std::pair<Type *, ir::Expression *>> arrayExprElementTypes, std::size_t idx)
{
    auto [elementType, currentElement] = arrayExprElementTypes[idx];

    if (elementType->IsTypeError()) {
        return true;
    }

    Type *targetType = nullptr;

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
        if (!ctx.IsAssignable()) {
            return false;
        }

        targetType = compareType;
    } else {
        targetType = GetArrayElementType(checker, preferredType);
    }

    auto ctx = AssignmentContext(checker->Relation(), currentElement, elementType, targetType, currentElement->Start(),
                                 {{diagnostic::ARRAY_ELEMENT_INIT_TYPE_INCOMPAT, {idx, elementType, targetType}}});
    return ctx.IsAssignable();
}

static Type *InferPreferredTypeFromElements(Checker *checker, ir::ArrayExpression *arrayExpr)
{
    std::vector<Type *> arrayExpressionElementTypes;
    for (auto *const element : arrayExpr->Elements()) {
        element->RemoveAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        auto *elementType = *checker->Analyzer().CheckNode(element);
        if (element->IsSpreadElement() && elementType->IsTupleType()) {
            for (auto *typeFromTuple : elementType->AsTupleType()->GetTupleTypesList()) {
                arrayExpressionElementTypes.emplace_back(typeFromTuple);
            }

            continue;
        }

        if (element->IsSpreadElement()) {
            elementType = checker->GetElementTypeOfSpreadType(elementType);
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

static inline checker::Type *CheckElemUnder(checker::Checker *checker, ir::Expression *node, checker::Type *preferElem)
{
    auto *oldPref = node->PreferredType();
    node->SetPreferredType(preferElem);
    checker::Type *t = checker->Analyzer().CheckNode(node);
    node->SetPreferredType(oldPref);
    return t;
}

static bool CheckCandidateCompatibility(Checker *checker, ir::ArrayExpression *arrayLiteral, Type *candElem)
{
    return std::all_of(arrayLiteral->Elements().begin(), arrayLiteral->Elements().end(), [=](auto *el) {
        Type *elTy = CheckElemUnder(checker, el, candElem);
        if (elTy == nullptr || elTy->IsTypeError()) {
            return false;
        }
        AssignmentContext ctx(checker->Relation(), el, elTy, candElem, arrayLiteral->Start(), std::nullopt);
        return ctx.IsAssignable();
    });
}

static bool CheckElementTypeAssignabilityToTuple(Checker *checker, TupleType *tupleType, ir::ArrayExpression *arrayExpr)
{
    if (!ValidArrayExprSizeForTupleSize(checker, tupleType, arrayExpr)) {
        return false;
    }

    for (size_t i = 0; i < arrayExpr->Elements().size(); ++i) {
        ir::Expression *element = arrayExpr->Elements()[i];
        element->RemoveAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        auto *elementType = *checker->Analyzer().CheckNode(element);
        auto *targetType = tupleType->GetTypeAtIndex(i);
        if (const auto ctx = AssignmentContext(checker->Relation(), element, elementType, targetType,
                                               arrayExpr->Start(), std::nullopt);
            !ctx.IsAssignable()) {
            return false;
        }
    }

    return true;
}

static Type *ValidatePreferredTypeForArrayLiteral(Checker *checker, ir::ArrayExpression *arrayLiteral, Type *candidate)
{
    ES2PANDA_ASSERT(candidate->IsArrayType() || candidate->IsResizableArrayType() || candidate->IsTupleType());
    InferMatchContext specificTypeMatchCtx(checker, util::DiagnosticType::SEMANTIC, arrayLiteral->Range(), false);
    bool valid = true;
    if (candidate->IsArrayType() || candidate->IsResizableArrayType()) {
        Type *candidateElem = checker->GetElementTypeOfArray(candidate);
        valid = CheckCandidateCompatibility(checker, arrayLiteral, candidateElem);
    }

    if (candidate->IsTupleType()) {
        valid = CheckElementTypeAssignabilityToTuple(checker, candidate->AsTupleType(), arrayLiteral);
    }
    valid &= specificTypeMatchCtx.ValidMatchStatus();
    checker->Analyzer().DiscardUnreachableChecks(arrayLiteral);
    arrayLiteral->CleanCheckInformation();
    return valid ? candidate : nullptr;
}

static Type *SelectPreferredTypeForLiteral(Checker *checker, ir::ArrayExpression *arrayLiteral,
                                           UnionType *contextualType)
{
    for (auto *el : arrayLiteral->Elements()) {
        if (el->IsSpreadElement() || el->IsBrokenExpression()) {
            return nullptr;
        }
    }

    auto &alts = contextualType->ConstituentTypes();
    std::vector<Type *> matchedCandidates;
    checker->Analyzer().AddStatus(checker::CheckerStatus::IN_TYPE_INFER);
    for (Type *candidate : alts) {
        if (!candidate->IsArrayType() && !candidate->IsResizableArrayType() && !candidate->IsTupleType()) {
            continue;
        }

        if (auto select = ValidatePreferredTypeForArrayLiteral(checker, arrayLiteral, candidate); select != nullptr) {
            matchedCandidates.emplace_back(select);
        }
    }
    checker->Analyzer().RemoveStatus(checker::CheckerStatus::IN_TYPE_INFER);
    if (matchedCandidates.empty()) {
        return nullptr;
    }

    if (matchedCandidates.size() != 1) {
        checker->LogError(diagnostic::AMBIGUOUS_ARRAY_LITERAL_TYPE, {matchedCandidates[0], matchedCandidates[1]},
                          arrayLiteral->Start());
        return nullptr;
    }

    // get result and do final check.
    auto res = matchedCandidates.front();
    if (res->IsTupleType()) {
        CheckElementTypeAssignabilityToTuple(checker, res->AsTupleType(), arrayLiteral);
        return res;
    }

    Type *resElem = checker->GetElementTypeOfArray(res);
    CheckCandidateCompatibility(checker, arrayLiteral, resElem);
    return res;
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

static bool IsInitForSyntheticVariable(const ir::ArrayExpression *expr)
{
    bool hasSyntheticId = false;
    if (expr->Parent() != nullptr && expr->Parent()->IsVariableDeclarator()) {
        const auto *identifier = expr->Parent()->AsVariableDeclarator()->Id();
        if (identifier != nullptr) {
            hasSyntheticId = compiler::IsSyntheticIdentifier(identifier);
        }
    }
    return hasSyntheticId;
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

    if (preferredType->IsArrayType()) {
        auto *elementType = preferredType->AsArrayType()->ElementType();
        if (HasBareTypeParameter(elementType) && !IsInitForSyntheticVariable(expr)) {
            return checker->TypeError(expr, diagnostic::TYPE_PARAMETER_AS_ARRAY_ELEMENT_TYPE, expr->Start());
        }
        // Skip if the array literal is inside a call argument chain, where the
        // preferred type is cascaded from the parameter type rather than being
        // an explicit user annotation.  Stop at function boundaries.
        bool isInsideCallArg = false;
        for (auto *p = expr->Parent(); p != nullptr && !p->IsScriptFunction() && !p->IsArrowFunctionExpression();
             p = p->Parent()) {
            if (p->IsCallExpression()) {
                isInsideCallArg = true;
                break;
            }
        }
        if (ViolatesLegacyArrayElementPolicy(elementType) && !IsInitForSyntheticVariable(expr) && !isInsideCallArg) {
            return checker->TypeError(expr, diagnostic::TYPE_NOT_PRESERVED_BY_ERASURE_FOR_FIXED_ARRAY,
                                      {checker::TypePrinter::ToString(elementType)}, expr->Start());
        }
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

Type *InferReturnTypeFromBody(checker::Checker *checker, ir::ScriptFunction *func)
{
    ES2PANDA_ASSERT(func->ReturnTypeAnnotation() == nullptr && func->HasBody());

    // LEGACY edge coverage remains in the statement traversal: loop headers,
    // continue targets and catch prefixes are still conservative snapshots.
    // This computer consumes that traversal's recorded exits. It does not
    // independently prove reachability or repair missing execution edges.
    const auto isAsyncFunc = func->IsAsyncFunc();
    auto const completion = checker->Analyzer().State().Status() &
                            (CheckerStatus::MEET_RETURN | CheckerStatus::MEET_BREAK |
                             CheckerStatus::MEET_CONTINUE | CheckerStatus::MEET_THROW);
    bool const throwsOnly = completion == static_cast<uint32_t>(CheckerStatus::MEET_THROW);

    // UNDECIDED language rule: preserve the historical arrow-only
    // explicit-throw/no-return heuristic. The old helper was called only by
    // CheckArrowFunctionAfterSignatureBuild; sharing it with declaration
    // inference must not specialize named functions or methods to Never.
    // Their no-result contract remains void even when their body always throws,
    // so void overrides and predefined setters retain their source protocols.
    // Inferring Never from every nonreturning body needs a separate language
    // decision. These source flags and legacy completion kinds are not a
    // general definition of return inference.
    if (func->IsArrow() && !func->HasReturnStatement() && func->HasThrowStatement() && throwsOnly) {
        return isAsyncFunc ? checker->CreatePromiseOf(checker->GlobalNeverType()) : checker->GlobalNeverType();
    }

    std::vector<Type *> returnTypes {};
    for (auto *ret : checker->Analyzer().State().ReturnStatements()) {
        /*
         * 15.7.2: If at least one of return statements has no expression, then type undefined is added to the return
         * type union;
         */
        if (ret->Argument() == nullptr) {
            returnTypes.push_back(checker->GlobalUndefinedType());
            continue;
        }

        auto *source = ret->Argument()->TsType();
        ES2PANDA_ASSERT(source != nullptr);
        auto *widened = checker->WidenStringLiterals(source);
        auto *target = ret->ReturnType();
        auto *relation = checker->Relation();
        // A checked return conversion determines the produced value's type.
        // Otherwise preserve a proven contextual refinement (for example a
        // String literal result) instead of widening it away. An unresolved
        // inference target supplies no such evidence about its own solution.
        if (target != nullptr && !ContainsTypeError(source) && !ContainsTypeError(target) &&
            !checker->Analyzer().ContainsInferenceParameter(target) &&
            relation->GetAssignmentResult(source, target) == AssignmentResult::ACCEPTED &&
            (!relation->IsSubtypeOf(source, target) || relation->IsSubtypeOf(target, widened))) {
            returnTypes.push_back(target);
        } else {
            ES2PANDA_ASSERT(widened != nullptr);
            returnTypes.push_back(widened);
        }
    }

    Type *inferredReturnType = nullptr;

    if (returnTypes.empty()) {
        /*
         * 15.7.2: If there is no return statement, or if all return statements have no expressions, then the return
         * type is void;
         */
        inferredReturnType = checker->GlobalUndefinedType();
    } else {
        /*
         * 15.7.2: If there are k return statements (where k is 1 or more) with the same type expression R, then R is
         * the return type;
         * 15.7.2: If there are k return statements (where k is 2 or more) with expressions of types T1, ..., Tk, then R
         * is the union type of these types (T1 | ... | Tk), and its normalized version is the return type;
         */
        inferredReturnType = checker->GetNormalizedType(checker::CreateUnionType(checker, std::move(returnTypes)));
    }

    /*
     * 15.7.2: If a function, a method, or a lambda is async, a return type is inferred by applying the above rules, and
     * the return type T is not Promise, then the return type is assumed to be Promise<T>;
     */
    // NOTE(knazarov): Already implemented as `... and the return type is assumed to be Promise<Awaited<T>>` here, need
    // to consult with the spec before merge;
    inferredReturnType =
        isAsyncFunc ? checker->CreatePromiseOf(checker->UnwrapPromiseType(inferredReturnType)) : inferredReturnType;

    ES2PANDA_ASSERT(!isAsyncFunc || (inferredReturnType->IsObjectType() && checker->IsPromiseType(inferredReturnType)));

    return inferredReturnType;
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

Type *Checker::ResolvePreferredReturnTypeForAsyncFunction(ir::ScriptFunction *expr)
{
    ES2PANDA_ASSERT(expr);
    ES2PANDA_ASSERT(expr->IsAsyncFunc());
    ES2PANDA_ASSERT(expr->GetPreferredReturnType());

    auto preferredType = expr->GetPreferredReturnType();
    if (preferredType->IsTypeError()) {
        return preferredType;
    }

    // if preferredType <: Promise<Any> -- return immediately;
    if (IsPromiseType(preferredType)) {
        return preferredType;
    }

    // Try to first match the whole preferredType to a Promise type;
    Type *preferredReturnType = ExtractAsyncFunctionPreferredReturnType(this, preferredType);
    if (preferredReturnType != nullptr) {
        return preferredReturnType;
    }
    // GetAppropriatePreferredType will fail in case of ambiguity, so we collect all candidates separately here to later
    // join them in a single union;
    if (preferredType->IsUnionType()) {
        std::vector<Type *> possibleReturnTypes = {};
        for (const auto &ct : preferredType->AsUnionType()->ConstituentTypes()) {
            auto candidate = ExtractAsyncFunctionPreferredReturnType(this, ct);
            if (candidate) {
                possibleReturnTypes.push_back(candidate);
            }
        }
        if (!possibleReturnTypes.empty()) {
            return checker::CreateUnionType(this, std::move(possibleReturnTypes));
        }
    }

    // If no candidates found -- return original preferred type and fail down the line;
    return preferredType;
}

static void CheckArrowFunctionAfterSignatureBuild(checker::Checker *checker, ir::ArrowFunctionExpression *expr)
{
    if (expr->Function()->HasReceiver()) {
        checker->Analyzer().AddStatus(checker::CheckerStatus::IN_EXTENSION_METHOD);
        CheckExtensionMethod(checker, expr->Function(), expr);
    }

    checker->Analyzer().State().SetContainingSignature(expr->Function()->Signature());
    checker->Analyzer().State().ClearCompletion();

    if (!expr->Function()->HasBody()) {
        return;
    }
    checker->Analyzer().CheckNode(expr->Function()->Body());

    if (expr->Function()->ReturnTypeAnnotation() != nullptr || expr->Function()->Signature() == nullptr) {
        return;
    }
    ES2PANDA_ASSERT(expr->Function()->ReturnTypeAnnotation() == nullptr && expr->Function()->Signature() != nullptr);

    // A contextual result is an obligation, not proof that the body produces
    // such a value. Infer every unannotated arrow from its checked exits,
    // including empty bodies and bodies ending in a non-returning call.
    auto const *signature = expr->Function()->Signature();
    Type *computed = InferReturnTypeFromBody(checker, expr->Function());
    expr->Function()->SetSignature(signature->WithReturnType(computed));
    auto *operandType = GetReturnOperandType(checker, expr->Function(), computed);
    for (auto *statement : checker->Analyzer().State().ReturnStatements()) {
        ApplyReturnType(checker, statement, operandType);
    }
}

static bool TryInferPreferredType(ir::ArrowFunctionExpression *expr, checker::Type *preferredType, Checker *checker)
{
    ES2PANDA_ASSERT(preferredType->IsUnionType() || preferredType->IsArrowType());

    if (preferredType->IsArrowType()) {
        checker->TryInferTypeForLambdaTypeAlias(expr, preferredType->AsArrowType());
        checker::BuildFunctionSignature(checker, expr->Function());
        CheckArrowFunctionAfterSignatureBuild(checker, expr);
        return true;
    }

    ES2PANDA_ASSERT(preferredType->IsUnionType());
    auto entry = checker->Analyzer().State();
    for (auto &ct : preferredType->AsUnionType()->ConstituentTypes()) {
        if (!ct->IsArrowType()) {
            continue;
        }
        InferMatchContext specificTypeMatchCtx(checker, util::DiagnosticType::SEMANTIC, expr->Range(), false);
        checker->TryInferTypeForLambdaTypeAlias(expr, ct->AsArrowType());
        checker::BuildFunctionSignature(checker, expr->Function());
        CheckArrowFunctionAfterSignatureBuild(checker, expr);
        if (specificTypeMatchCtx.ValidMatchStatus()) {
            return true;
        }
        checker->Analyzer().DiscardUnreachableChecks(expr);
        expr->CleanCheckInformation();
        // Failed contextual alternatives own no executable exits or refinements.
        checker->Analyzer().State() = entry;
    }

    // Note: no matching preferred type, but the signature still need to be created.
    checker::BuildFunctionSignature(checker, expr->Function());
    return false;
}

static ir::Identifier const *WrittenIdentifier(ir::AstNode const *node)
{
    if (node->IsVariableDeclarator()) {
        node = node->AsVariableDeclarator()->Id();
    }
    return node->IsIdentifier() ? node->AsIdentifier() : nullptr;
}

static AssignedVariables WritesAfterClosure(ir::ArrowFunctionExpression const *closure, ir::AstNode const *body,
                                            AssignedVariables const &replacements)
{
    ControlFlowGraph graph(body);
    auto const &nodes = graph.Nodes();
    std::vector<bool> reached(nodes.size());
    std::vector<FlowPoint> pending;
    std::unordered_set<ir::Identifier const *> modeled;
    for (FlowPoint point = 0; point < nodes.size(); ++point) {
        auto const &node = nodes[point];
        if (node.operation == FlowOperation::FUNCTION && node.source == closure) {
            pending.push_back(point);
        } else if (node.operation == FlowOperation::WRITE || node.operation == FlowOperation::UNKNOWN_WRITE) {
            if (auto const *identifier = WrittenIdentifier(node.source); identifier != nullptr) {
                modeled.insert(identifier);
            }
        }
    }
    if (pending.empty()) {
        return replacements;
    }

    AssignedVariables written;
    // Each occurrence matters in shared finalizer syntax. A write with no
    // modeled evaluation point cannot establish stability for a capture.
    body->IterateRecursively([&](ir::AstNode const *node) {
        if (node->IsIdentifier() && ir::IsBindingWrite(node->AsIdentifier()) &&
            modeled.count(node->AsIdentifier()) == 0) {
            written.insert(node->AsIdentifier()->Variable());
        }
    });
    while (!pending.empty()) {
        auto point = pending.back();
        pending.pop_back();
        if (reached[point]) {
            continue;
        }
        reached[point] = true;
        auto const &node = nodes[point];
        if (node.operation == FlowOperation::WRITE || node.operation == FlowOperation::UNKNOWN_WRITE ||
            node.operation == FlowOperation::DEFAULT_INITIALIZATION) {
            if (auto const *identifier = WrittenIdentifier(node.source); identifier != nullptr) {
                written.insert(identifier->Variable());
            }
        }
        pending.insert(pending.end(), node.successors.begin(), node.successors.end());
    }
    return written;
}

checker::Type *NodeChecker::Check(ir::ArrowFunctionExpression *expr)
{
    Checker *checker = GetChecker();
    checker->CheckAnnotations(expr);
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }
    checker::ScopeContext scopeCtx(checker, expr->Function()->Scope());

    if (checker->Analyzer().HasStatus(checker::CheckerStatus::IN_EXTENSION_METHOD) && !expr->Function()->HasReceiver()) {
        /*
        example code:
        ```
            class A {
                prop:number
            }
            function method(this: A) {
                let a = () => {
                    console.log(this.prop)
                }
            }
        ```
        here the enclosing class of arrow function should be Class A
        */
        checker->Analyzer().State().SetContainingClass(
            checker->Scope()->Find(varbinder::Binder::MANDATORY_PARAM_THIS).variable->TsType()->AsObjectType());
    }

    auto lambdaFacts = checker->Analyzer().State().SaveFlowFacts();
    checker::SavedCheckerContext savedContext(checker, checker->Analyzer().State().Status(),
                                              checker->Analyzer().State().ContainingClass());

    if (!lambdaFacts.types.empty() || !lambdaFacts.conditions.empty()) {
        auto *call = expr->Parent()->IsCallExpression() ? expr->Parent()->AsCallExpression() : nullptr;
        bool const invokedHere = call != nullptr && call->Callee() == expr && !expr->Function()->IsAsyncFunc();
        if (invokedHere) {
            // Arguments execute after evaluating the callee and before entering its
            // body. Even an immediate invocation must kill facts for their writes.
            auto written = checker->Analyzer().State().GetReassignedVariablesInNode(call);
            lambdaFacts.types.erase(
                std::remove_if(lambdaFacts.types.begin(), lambdaFacts.types.end(),
                               [&](auto const &fact) { return written.count(fact.first) != 0; }),
                lambdaFacts.types.end());
        } else {
            AssignedVariables written;
            auto *enclosing = util::Helpers::GetContainingFunction(expr);
            for (auto *function = enclosing; function != nullptr;
                 function = util::Helpers::GetContainingFunction(function)) {
                auto replacements = checker->Analyzer().State().GetReassignedVariablesInNode(function->Body());
                if (function == enclosing && std::any_of(lambdaFacts.types.begin(), lambdaFacts.types.end(),
                                                        [&](auto const &fact) {
                                                            return replacements.count(fact.first) != 0;
                                                        })) {
                    // The current frame may replace a captured binding after
                    // creating the closure. Earlier writes only establish its
                    // present value. Enclosing callers still need the wider cover.
                    replacements = WritesAfterClosure(expr, function->Body(), replacements);
                }
                written.insert(replacements.begin(), replacements.end());
            }
            lambdaFacts.types.erase(
                std::remove_if(lambdaFacts.types.begin(), lambdaFacts.types.end(),
                               [&](auto const &fact) { return written.count(fact.first) != 0; }),
                lambdaFacts.types.end());
        }
    }
    checker->Analyzer().State().RestoreFlowFacts(lambdaFacts);

    checker->Analyzer().AddStatus(checker::CheckerStatus::IN_LAMBDA);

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
    CheckAsyncFunctionReturnType(checker, expr->Function());
    auto *funcType = checker->CreateArrowType(expr->Function()->Signature());
    checker->Analyzer().State().SetContainingSignature(nullptr);
    return expr->SetTsType(funcType);
}

static bool IsInvalidArrayMemberAssignment(const ir::AssignmentExpression *const expr, Checker *checker)
{
    if (!expr->Left()->IsMemberExpression()) {
        return false;
    }

    const auto *const leftExpr = expr->Left()->AsMemberExpression();
    auto const *objectType = leftExpr->ReceiverType();
    if (objectType == nullptr) {
        objectType = checker->GetApparentType(leftExpr->Object()->TsType());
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

// LEGACY binding refinement: retain the existing qualification and unique
// conversion-destination approximations while flow facts are migrated. This is
// a cover for a successful store, with invalid inputs used only for error
// recovery. Ordinary assignment checking decides whether the store is allowed.
static checker::Type *GetStoredValueType(Checker *checker, checker::Type *sourceType, checker::Type *targetType)
{
    // This legacy consumer needs materialized source views. Structural unions no
    // longer freeze a reduced snapshot, including readonly-dominated alternatives.
    sourceType = checker->GetNormalizedType(sourceType);
    targetType = checker->GetNormalizedType(targetType);
    //  For left-hand variable of primitive type leave it as is.
    ES2PANDA_ASSERT(!targetType->IsPrimitiveType() && !sourceType->IsPrimitiveType());

    //  For left-hand invalid variable set smart type to right-hand type.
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

    // LEGACY assignment-flow selection: the stored value has undergone the
    // accepted assignment conversion. For Int -> Long | undefined, retaining
    // Int is false and retaining the full union loses the established Long fact.
    // Select only a unique accepted conversion destination; this is not an
    // intersection or a proof that the original source was already its subtype.
    if (targetType->IsUnionType() &&
        checker->Relation()->GetAssignmentResult(sourceType, targetType) == AssignmentResult::ACCEPTED) {
        Type *convertedType = nullptr;
        for (auto *member : targetType->AsUnionType()->ConstituentTypes()) {
            if (checker->Relation()->GetAssignmentResult(sourceType, member) == AssignmentResult::ACCEPTED) {
                if (convertedType != nullptr) {
                    return targetType;
                }
                convertedType = member;
            }
        }
        if (convertedType != nullptr) {
            return MaybeReadonlyType(checker, convertedType, targetType);
        }
    }
    return targetType;
}

static checker::Type *GetSmartType(Checker *checker, ir::Identifier *ident, varbinder::Variable const *variable,
                                   checker::Type *sourceType, checker::Type *targetType)
{
    auto *const smartType = GetStoredValueType(checker, sourceType, targetType);

    //  Add/Remove/Modify smart cast for identifier
    // Shared fields and captured-modified bindings have no stable local fact.
    if (CanRefineVariable(variable)) {
        if (checker->Relation()->IsIdenticalTo(targetType, smartType)) {
            checker->Analyzer().State().RemoveSmartCast(variable);
        } else {
            ident->SetTsType(smartType);
            checker->Analyzer().State().SetSmartCast(variable, smartType);
        }
    }

    return smartType;
}

static checker::Type *GetSmartTypeForAssignment(Checker *checker, ir::AssignmentExpression *const expr,
                                                      checker::Type *const leftType, checker::Type *const rightType,
                                                      ir::Expression *const relationNode)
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

    auto *smartType = rightType;
    if (expr->Left()->IsIdentifier() && expr->Target() != nullptr) {
        smartType = GetSmartType(checker, expr->Left()->AsIdentifier(), expr->Target(), rightType, leftType);
    }
    return smartType;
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

static varbinder::Variable *ResolveInstanceExtension(Checker *checker, const ir::MemberExpression *const memberExpr)
{
    auto propertyName = memberExpr->Property()->AsIdentifier()->Name();
    auto *globalFunctionVar =
        checker->Scope()->FindInGlobal(propertyName, varbinder::ResolveBindingOptions::STATIC_METHODS).variable;
    if (globalFunctionVar == nullptr) {
        return nullptr;
    }

    auto *type = checker->GetTypeOfVariable(globalFunctionVar);
    if (!type->IsMethodType() || !type->AsMethodType()->IsExtensionFunctionType()) {
        return nullptr;
    }

    return globalFunctionVar;
}

static bool ShouldRemoveStaticSearchFlag(const ir::MemberExpression *const memberExpr,
                                         const varbinder::Variable *targetRef)
{
    if ((targetRef != nullptr && targetRef->Declaration() != nullptr && targetRef->Declaration()->IsLetOrConstDecl()) ||
        !memberExpr->Object()->TsType()->IsEnumType()) {
        auto object = memberExpr->Object();
        if (object->IsMemberExpression()) {
            object = object->AsMemberExpression()->Property();
        }
        if (object->IsTypeNode()) {
            return false;
        }
        if (!object->IsIdentifier() || (object->AsIdentifier()->Variable() == nullptr) ||
            object->AsIdentifier()->Variable()->HasFlag(varbinder::VariableFlags::INITIALIZED) ||
            !object->AsIdentifier()->Variable()->TsType()->IsObjectType()) {
            return true;
        }
    }
    return false;
}

static PropertySearchFlags GetSearchFlags(const ir::MemberExpression *const memberExpr,
                                          const varbinder::Variable *targetRef)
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
         //  NOTE (DZ):  need to investigate when and why `targetRef->TsType()->Variable()` can be `nullptr`
         //              (see ast/parser/ets/union_static_method.ets)
         (targetRef->HasFlag(varbinder::VariableFlags::TYPE_ALIAS) && targetRef->TsType()->Variable() != nullptr &&
          targetRef->TsType()->Variable()->HasFlag(varbinder::VariableFlags::CLASS_OR_INTERFACE)))) {
        searchFlag &= ~PropertySearchFlags::SEARCH_INSTANCE;
    } else if (ShouldRemoveStaticSearchFlag(memberExpr, targetRef)) {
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
    auto *owner = checker->Analyzer().State().ContainingClass();
    auto *enclosing = util::Helpers::FindAncestorGivenByType(target, ir::AstNodeType::SCRIPT_FUNCTION);
    auto *function = enclosing == nullptr ? nullptr : enclosing->AsScriptFunction();
    bool allowed = owner != nullptr && owner->GetDeclNode() == field->Parent() && function != nullptr;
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

static ir::Expression *AccessorWriteValue(ir::Expression *reference)
{
    auto *parent = reference->Parent();
    if (parent->IsAssignmentExpression() &&
        parent->AsAssignmentExpression()->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
        return parent->AsAssignmentExpression()->Right();
    }
    // Compound/update operations narrow the computed result back to their read
    // type before writing. Match that actual checked read, without fabricating
    // arguments or mutating a candidate signature.
    ES2PANDA_ASSERT(reference->TsType() != nullptr);
    return reference;
}

static Signature const *ResolveExtensionAccessor(Checker *checker, ir::MemberExpression *expression,
                                                 MethodType const *method, AccessorKind kind, bool reportErrors = false)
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
    arguments.push_back(expression->Object());
    if (kind == AccessorKind::SETTER) {
        arguments.push_back(AccessorWriteValue(expression));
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
                                         MethodType *extensions, PropertySearchFlags flags)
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
        checker->ValidateSignatureAccessibility(expression->ObjType(), getter, position);
        // The read is available before resolving the write half of a compound
        // use. This is expression checking metadata, never a signature mutation.
        expression->SetTsType(getter->ReturnType());
    }
    if ((flags & PropertySearchFlags::IS_SETTER) != 0) {
        bool const hasOrdinarySetter = ordinary != nullptr && HasOrdinaryAccessor(ordinary, AccessorKind::SETTER);
        setter = ResolveExtensionAccessor(checker, expression, extensions, AccessorKind::SETTER, !hasOrdinarySetter);
        if (setter == nullptr && ordinary != nullptr) {
            setter = ResolveOrdinarySetter(checker, ordinary, AccessorWriteValue(expression),
                                            expression->Parent()->AsExpression());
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
            }
            return nullptr;
        }
        if (setter->HasFunction() &&
            !CheckReadonlyFieldWrite(checker, setter->Function()->OriginalNode(), expression, expression->Start())) {
            return nullptr;
        }
        checker->ValidateSignatureAccessibility(expression->ObjType(), setter, position);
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
                                                     varbinder::Variable *const eAcc, PropertySearchFlags searchFlag)
{
    if ((eAcc != nullptr && !eAcc->TsType()->IsMethodType()) ||
        (oAcc != nullptr && !oAcc->TsType()->IsMethodType())) {
        memberExpr->SetTsType(checker->GlobalTypeError());
        return {};
    }
    auto *funcType = eAcc != nullptr ? eAcc->TsType()->AsMethodType() : nullptr;
    auto *propType = oAcc != nullptr ? oAcc->TsType()->AsMethodType() : nullptr;
    MethodType *finalRes = ResolveMemberAccessors(checker, memberExpr, propType, funcType, searchFlag);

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

static bool IsExtensionAccessorCallUse(const ir::MemberExpression *const memberExpr,
                                       ResolvedKind resolvedKind)
{
    return resolvedKind == ResolvedKind::EXTENSION_ACCESSOR &&
           memberExpr->Parent()->IsCallExpression() && memberExpr->Parent()->AsCallExpression()->Callee() == memberExpr;
}

static ResolvedKind DecideResolvedKind(Type *typeOfGlobalFunctionVar)
{
    ES2PANDA_ASSERT(typeOfGlobalFunctionVar != nullptr);
    ES2PANDA_ASSERT(typeOfGlobalFunctionVar->IsObjectType() || typeOfGlobalFunctionVar->IsMethodType());
    if (typeOfGlobalFunctionVar->IsObjectType()) {
        return ResolvedKind::EXTENSION_FUNCTION;
    }

    if (typeOfGlobalFunctionVar->AsMethodType()->IsExtensionAccessorType()) {
        return ResolvedKind::EXTENSION_ACCESSOR;
    }

    return ResolvedKind::EXTENSION_FUNCTION;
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
                                                             PropertySearchFlags searchFlag)
{
    std::vector<MemberResolution> resolveRes {};

    if (prop != nullptr && checker->IsVariableGetterSetter(prop) &&
        ((searchFlag & PropertySearchFlags::IS_GETTER) != 0 || (searchFlag & PropertySearchFlags::IS_SETTER) != 0)) {
        return ValidateAccessor(checker, memberExpr, prop, globalFunctionVar, searchFlag);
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

// checker->NOLINTNEXTLINE(readability-function-size)
static std::vector<MemberResolution> ResolveMemberReference(Checker *checker,
                                                           const ir::MemberExpression *const memberExpr,
                                                           ObjectType *const target)
{
    const auto *const targetRef = GetTargetRef(memberExpr);
    auto searchFlag = GetSearchFlags(memberExpr, targetRef);
    auto searchName = target->GetReExportAliasValue(memberExpr->Property()->AsIdentifier()->Name());
    auto *prop = PreferPartialInheritedField(checker, target, searchName, searchFlag);

    CheckAnnotationReference(checker, memberExpr, prop);
    CheckDerivedStaticMemberAccess(checker, targetRef, target, prop, memberExpr->Property()->AsIdentifier());

    varbinder::Variable *const globalFunctionVar = ResolveInstanceExtension(checker, memberExpr);
    if (targetRef != nullptr && targetRef->HasFlag(varbinder::VariableFlags::CLASS_OR_INTERFACE)) {
        // Note: extension function only for instance.
        ValidateResolvedProperty(checker, &prop, target, memberExpr->Property()->AsIdentifier(), searchFlag);

        return HandlePropertyResolution(checker, prop, const_cast<ir::MemberExpression *>(memberExpr),
                                        globalFunctionVar, searchFlag);
    }

    if (checker->Analyzer().HasStatus(CheckerStatus::IN_GETTER)) {
        checker->WarnForEndlessLoopInGetterSetter(memberExpr);
    }

    const bool preferClassPropertyAccessor = prop != nullptr && checker->IsVariableGetterSetterClassProperty(prop);
    // A generated property can resolve to its physical backing field. Only
    // method bindings represent accessor operations; preserve an actual field.
    if (preferClassPropertyAccessor && checker->IsVariableGetterSetter(prop) &&
        (searchFlag & (PropertySearchFlags::IS_GETTER | PropertySearchFlags::IS_SETTER)) != 0) {
        return ValidateAccessor(checker, const_cast<ir::MemberExpression *>(memberExpr), prop, nullptr, searchFlag);
    }
    // Note: validate originalAccessor and extensionAccessor.
    if ((checker->IsVariableGetterSetter(prop) || checker->IsVariableExtensionAccessor(globalFunctionVar)) &&
        ((searchFlag & PropertySearchFlags::IS_GETTER) != 0 || (searchFlag & PropertySearchFlags::IS_SETTER) != 0) &&
        !preferClassPropertyAccessor) {
        return ValidateAccessor(checker, const_cast<ir::MemberExpression *>(memberExpr), prop, globalFunctionVar,
                                searchFlag);
    }

    std::vector<MemberResolution> resolveRes {};
    if (globalFunctionVar != nullptr && !preferClassPropertyAccessor) {
        ResolvedKind resolvedKind = DecideResolvedKind(globalFunctionVar->TsType());
        if (IsExtensionAccessorCallUse(memberExpr, resolvedKind)) {
            checker->LogError(diagnostic::EXTENSION_ACCESSOR_INVALID_CALL, {}, memberExpr->Start());
            return resolveRes;
        }
        if (resolvedKind == ResolvedKind::EXTENSION_FUNCTION && !memberExpr->Parent()->IsCallExpression()) {
            checker->LogError(diagnostic::PROPERTY_NONEXISTENT,
                              {memberExpr->Property()->AsIdentifier()->Name(), memberExpr->ObjType()},
                              memberExpr->Property()->Start());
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
            auto resolved = ResolveMemberReference(checker, memberExpression, objectType->AsObjectType());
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

static bool IsReadonlyFieldSetter(Checker *checker, varbinder::Variable const *variable)
{
    auto *sig = checker->Analyzer().State().ContainingSignature();
    if (sig == nullptr || !sig->HasFunction()) {
        return false;
    }

    if (!sig->HasSignatureFlag(SignatureFlags::SETTER)) {
        return false;
    }

    const ir::ScriptFunction *func = sig->Function();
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
    if (IsReadonlyFieldSetter(checker, variable) ||
        !CheckReadonlyFieldWrite(checker, field, target, expr->Start()) ||
        Checker::IsVariableGetterSetter(variable)) {
        return;
    }
    const bool isConstVariable = variable->Declaration()->IsConstDecl();
    const bool isReadonlyVariable =
        variable->Declaration()->IsReadonlyDecl() || variable->HasFlag(varbinder::VariableFlags::READONLY);
    if (isConstVariable || isReadonlyVariable) {
        std::string_view fieldType = isConstVariable ? "constant" : "readonly";
        const bool inCtorOrStaticBlock =
            checker->Analyzer().HasStatus(CheckerStatus::IN_CONSTRUCTOR | CheckerStatus::IN_STATIC_BLOCK);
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
        if ((inCtorOrStaticBlock && !fieldAllowsExtraWriteInCtorOrStatic) || isRepeatWriteInStaticInitBlock) {
            std::ignore = checker->TypeError(expr, diagnostic::FIELD_REASSIGNMENT, {fieldType, variable->Name()},
                                             variable->Declaration()->Node()->Start());
            return;
        }
        if (checker->Analyzer().HasStatus(CheckerStatus::IN_CONSTRUCTOR)) {
            if (variable->HasFlag(varbinder::VariableFlags::STATIC) && isReadonlyVariable) {
                std::ignore =
                    checker->TypeError(expr, diagnostic::FIELD_ASSIGN_TO_READONLY, {variable->Name()}, expr->Start());
            }
        } else if (!checker->Analyzer().HasStatus(CheckerStatus::IN_STATIC_BLOCK)) {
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

checker::Type *NodeChecker::Check(ir::Destructuring *const expr)
{
    Checker *checker = GetChecker();

    std::vector<checker::Type *> tupleTypeList;

    for (auto *elem : expr->Elements()) {
        if (elem->IsOmittedExpression()) {
            continue;
        }
        if (elem->IsRestElement()) {
            checker->LogError(diagnostic::REST_UNSUPPORTED_IN_DESTRUCTURING, {}, elem->Start());
            continue;
        }
        if (elem->IsAssignmentPattern()) {
            checker->LogError(diagnostic::DEFAULT_UNSUPPORTED_IN_DESTRUCTURING, {}, elem->Start());
            continue;
        }
        checker->Analyzer().CheckNode(elem);
        tupleTypeList.emplace_back(elem->TsType());
    }

    return expr->SetTsType(checker->CreateTupleType(std::move(tupleTypeList), false));
}

static checker::Type *CheckArrayOrTupleTypeInDestructuring(Checker *checker, ir::Destructuring *dstrNode,
                                                           ir::Expression *initializer)
{
    bool isVarDecl = dstrNode->Parent()->IsVariableDeclarator();
    auto initType = checker->Analyzer().CheckNode(initializer);
    for (auto *variable : checker->Analyzer().State().GetReassignedVariablesInNode(dstrNode)) {
        checker->Analyzer().State().RemoveSmartCast(variable);
    }
    if (initType->IsAnyArrayOrTupleType()) {
        bool isTuple = initType->IsTupleType();
        auto *initArrayElementType = !isTuple ? GetArrayElementType(checker, initType) : nullptr;
        if (isTuple && initType->AsTupleType()->GetTupleSize() < dstrNode->Size()) {
            checker->LogError(diagnostic::INVALID_DESTRUCTURING_INIT_SIZE,
                              {initType->AsTupleType()->GetTupleSize(), dstrNode->Size()}, initializer->Start());
            return initType;
        }

        for (uint32_t idx = 0; idx < dstrNode->Size(); idx++) {
            auto *initElementType = isTuple ? initType->AsTupleType()->GetTypeAtIndex(idx) : initArrayElementType;
            auto *dstrElement = dstrNode->GetExpressionAtIndex(idx);
            auto *targetType = dstrElement->TsType();
            ES2PANDA_ASSERT(initElementType != nullptr);

            if (dstrElement->IsOmittedExpression() || dstrElement->IsRestElement() ||
                dstrElement->IsAssignmentPattern()) {
                continue;
            }

            if (isVarDecl) {
                dstrElement->SetTsType(initElementType);
                continue;
            }

            if (!checker->Relation()->IsAssignableTo(initElementType, targetType)) {
                checker->LogError(diagnostic::INVALID_ASSIGNMNENT, {initElementType, targetType}, dstrElement->Start());
            } else if (dstrElement->IsIdentifier() && dstrElement->Variable() != nullptr) {
                //  Now try to define the actual type of target so that smart cast can be used in further processing
                GetSmartType(checker, dstrElement->AsIdentifier(), dstrElement->Variable(), initElementType, targetType);
            }
        }
    } else {
        checker->LogError(diagnostic::INVALID_DESTRUCTURING_TARGET, {}, initializer->Start());
    }

    return initType;
}

// LEGACY destructuring admission checks read-side element types. It does not
// resolve a source write operation (setter selection, readonly receiver and
// binding permission) for each target. DestructuringPhase currently creates
// checked assignments later; success here is not a source write certificate.
// Replace this with explicit write contracts, without reconstructing accessors
// by name or fabricating typed operands for a signature matcher.
static checker::Type *CheckDestructuringExpression(Checker *checker, ir::Destructuring *dstrNode,
                                                   ir::Expression *initializer)
{
    if (initializer == nullptr) {
        return checker->GlobalTypeError();
    }

    bool isVarDecl = dstrNode->Parent()->IsVariableDeclarator();
    if (initializer->IsArrayExpression()) {
        std::vector<Type *> tupleTypeList;
        auto arrayElements = initializer->AsArrayExpression()->Elements();
        for (uint32_t idx = 0; idx < dstrNode->Size() && idx < arrayElements.size(); idx++) {
            auto *arrayElement = arrayElements.at(idx);
            auto *dstrElement = dstrNode->GetExpressionAtIndex(idx);

            // NOTE(mozgovoykirill): not supported nested destructuring #275
            if (dstrElement->IsArrayPattern()) {
                checker->LogError(diagnostic::NOT_IMPLEMENTED, {}, dstrElement->Start());
            }

            if (dstrElement->IsOmittedExpression() || dstrElement->IsRestElement() ||
                dstrElement->IsAssignmentPattern()) {
                tupleTypeList.emplace_back(checker->Analyzer().CheckNode(arrayElements.at(idx)));
                continue;
            }

            if (isVarDecl) {
                auto initElementType = checker->Analyzer().CheckNode(arrayElement);
                dstrElement->SetTsType(initElementType);
                tupleTypeList.emplace_back(initElementType);
                continue;
            }

            auto dstrType = dstrElement->TsType();
            checker->SetPreferredTypeForExpression(arrayElement, arrayElement, dstrType);
            auto initElementType = checker->Analyzer().CheckNode(arrayElement);
            if (checker->Relation()->IsAssignableTo(initElementType, dstrType)) {
                tupleTypeList.emplace_back(initElementType);
            } else {
                checker->LogError(diagnostic::INVALID_ASSIGNMNENT, {initElementType, dstrType}, arrayElement->Start());
                tupleTypeList.emplace_back(checker->GlobalTypeError());
            }
        }

        if (arrayElements.size() < dstrNode->Size()) {
            checker->LogError(diagnostic::INVALID_DESTRUCTURING_INIT_SIZE, {arrayElements.size(), dstrNode->Size()},
                              initializer->Start());
        } else {
            for (uint32_t idx = dstrNode->Size(); idx < arrayElements.size(); idx++) {
                tupleTypeList.emplace_back(checker->Analyzer().CheckNode(arrayElements.at(idx)));
            }
        }

        // Evaluate the whole RHS before publishing any target write. Later RHS
        // elements may read a binding that an earlier destructuring slot replaces.
        for (auto *variable : checker->Analyzer().State().GetReassignedVariablesInNode(dstrNode)) {
            checker->Analyzer().State().RemoveSmartCast(variable);
        }
        if (!isVarDecl) {
            for (size_t idx = 0; idx < dstrNode->Size() && idx < tupleTypeList.size(); ++idx) {
                auto *element = dstrNode->GetExpressionAtIndex(idx);
                if (element->IsIdentifier() && element->Variable() != nullptr && !tupleTypeList[idx]->IsTypeError()) {
                    GetSmartType(checker, element->AsIdentifier(), element->Variable(), tupleTypeList[idx],
                                 element->TsType());
                }
            }
        }
        return initializer->SetTsType(checker->CreateTupleType(std::move(tupleTypeList), false));
    }

    return CheckArrayOrTupleTypeInDestructuring(checker, dstrNode, initializer);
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

    if (checker->Analyzer().HasStatus(CheckerStatus::IN_SETTER) && expr->Left()->IsMemberExpression()) {
        checker->WarnForEndlessLoopInGetterSetter(expr->Left()->AsMemberExpression());
    }

    checker::Type *leftType = checker->Analyzer().CheckNode(expr->Left());

    if (expr->Left()->IsDestructuring()) {
        return expr->SetTsType(CheckDestructuringExpression(checker, expr->Left()->AsDestructuring(), expr->Right()));
    }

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

    return expr->SetTsType(GetSmartTypeForAssignment(checker, expr, leftType, rightType, relationNode));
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
        if (auto *preferredType = GetAppropriatePreferredType(leftType, [](Type *tp) { return tp->IsArrowType(); });
            preferredType != nullptr) {
            checker->TryInferTypeForLambdaTypeAlias(expr->Right()->AsArrowFunctionExpression(),
                                                    preferredType->AsArrowType());
        } else {
            // Try infer the type from the UnionType.
            expr->Right()->SetPreferredType(leftType);
        }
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

    expr->SetTsType(checker->HandleAwaitedUtilityType(checker->Analyzer().CheckNode(expr->argument_)));
    return expr->TsType();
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
        return checker->GetApparentType(reference->Arguments()[2]->TsType())->AsObjectType();
    }
    ES2PANDA_ASSERT(callee->IsIdentifier());
    return checker->Analyzer().State().ContainingClass();
}

static Type *MethodReceiverType(Checker *checker, ir::Expression *use)
{
    if (use->IsMemberExpression() && !use->AsMemberExpression()->Object()->IsSuperExpression()) {
        return use->AsMemberExpression()->Object()->TsType();
    }
    if (use->IsIntrinsicNode()) {
        auto *reference = use->AsIntrinsicNode();
        ES2PANDA_ASSERT(reference->Id() == "directmethod" || reference->Id() == "virtualmethod");
        return reference->Arguments()[2]->TsType();
    }
    return checker->Analyzer().State().ContainingClass();
}

static Type *ResolveThisTypeForThisReturnCall(Checker *checker, ir::CallExpression *expr, Type *calleeType)
{
    return expr->IsConstructorCall() ? GetCallExpressionCalleeObject(checker, expr, calleeType)
                                     : MethodReceiverType(checker, expr->Callee());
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

static ir::MemberExpression::ComponentAccessorView UnionCallBindings(ir::CallExpression const *call)
{
    if (!call->Callee()->IsMemberExpression()) {
        return {};
    }
    auto bindings = call->Callee()->AsMemberExpression()->GetComponentTypeMemberAccessors();
    return !bindings.empty() && std::holds_alternative<SignatureMatch const *>(bindings[0].second)
               ? bindings
               : ir::MemberExpression::ComponentAccessorView {};
}

static Type *GetReturnType(Checker *checker, ir::CallExpression *expr, Type *calleeType)
{
    if (calleeType->IsTypeError()) {
        return checker->GlobalTypeError();
    }

    auto arrows = checker->Relation()->GetArrowTypes(expr->Callee()->TsType());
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
    CheckObjectLiteralArguments(checker, signature, expr->Arguments());

    if (auto bindings = UnionCallBindings(expr); !bindings.empty()) {
        std::vector<Type *> results;
        results.reserve(bindings.size());
        for (auto const &[receiver, binding] : bindings) {
            auto *branch = std::get<SignatureMatch const *>(binding)->applied;
            auto *owner = checker->GetApparentType(receiver);
            if (owner->IsObjectType()) {
                checker->ValidateSignatureAccessibility(owner->AsObjectType(), branch, expr->Start());
            }
            auto *result = branch->HasSignatureFlag(SignatureFlags::THIS_RETURN_TYPE)
                               ? receiver
                               : WildcardReadType(branch->ReturnType());
            results.push_back(result);
        }
        expr->SetSignature(signature);
        return checker->GetNormalizedType(CreateUnionType(checker, Span<Type *const>(results)));
    }

    if (calleeType->IsMethodType()) {
        ObjectType *calleeObj = GetCallExpressionCalleeObject(checker, expr, calleeType);
        checker->ValidateSignatureAccessibility(calleeObj, signature, expr->Start());
    }

    if (signature->HasSignatureFlag(SignatureFlags::THIS_RETURN_TYPE)) {
        auto *receiver = signature->IsExtensionFunction() ? expr->Arguments().front()->TsType()
                                                         : ResolveThisTypeForThisReturnCall(checker, expr, calleeType);
        // A direct call retains its declaration's receiver-return contract.
        signature = signature->WithReturnType(receiver);
    }
    expr->SetSignature(signature);
    return signature->ReturnType();
}

static void CheckAbstractCall(Checker *checker, ir::CallExpression *expr)
{
    if (expr->Callee()->IsMemberExpression()) {
        auto obj = expr->Callee()->AsMemberExpression()->Object();
        if (obj != nullptr && obj->IsSuperExpression()) {
            if ((expr->Signature() != nullptr) && (expr->Signature()->HasSignatureFlag(SignatureFlags::ABSTRACT))) {
                checker->LogError(diagnostic::ABSTRACT_CALL, {}, expr->Start());
                expr->SetTsType(checker->GlobalTypeError());
            }
        }
    }
}

static bool IsDirectlyInStaticInit(const ir::AstNode *node)
{
    for (auto *iter = node->Parent(); iter != nullptr; iter = iter->Parent()) {
        if (iter->IsClassProperty()) {
            return iter->HasAnyModifier(ir::ModifierFlags::STATIC);
        }
        if (iter->IsScriptFunction()) {
            auto *func = iter->AsScriptFunction();
            if (func->IsStaticBlock()) {
                return true;
            }
            if (func->Id() != nullptr && IsInitializerBlockTransfer(func->Id()->Name().Utf8())) {
                return true;
            }
            return false;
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
            baseType = checker->GetApparentType(memberExpr->Object()->TsType());
        }
    } else if (expr->Callee()->IsIntrinsicNode()) {
        auto *reference = expr->Callee()->AsIntrinsicNode();
        ES2PANDA_ASSERT(reference->Id() == "directmethod" || reference->Id() == "virtualmethod");
        auto *receiver = reference->Arguments()[2];
        checker->CheckNonNullish(receiver);
        baseType = checker->GetApparentType(receiver->TsType());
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
    if (!expr->Callee()->IsMemberExpression() || !checker->IsOverloadDeclaration(expr->Callee())) {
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

    auto *oldCallee = expr->Callee();
    checker::Type *calleeType = checker->GetApparentType(checker->Analyzer().CheckNode(expr->Callee()));
    if (calleeType->IsTypeError()) {
        return checker->InvalidateType(expr);
    }

    if (expr->Callee() != oldCallee) {
        // If it is a static invoke, the callee will be transformed from an identifier to a member expression
        // Type check the callee again for member expression
        calleeType = checker->GetApparentType(checker->Analyzer().CheckNode(expr->Callee()));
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

    if (expr->UncheckedType() != nullptr) {
        ES2PANDA_ASSERT(expr->UncheckedType()->IsReferenceType());
        checker->ComputeApparentType(returnType);
    }

    CheckOverloadCall(checker, expr);
    CheckAbstractCall(checker, expr);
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

checker::Type *NodeChecker::Check(ir::ConditionalExpression *expr)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    Checker *const checker = GetChecker();

    auto &analyzer = checker->Analyzer();
    auto &state = analyzer.State();
    checker->CheckTruthinessOfType(expr->Test());
    auto testCompletion = state.TakeCompletion();
    auto entry = state.SaveFlowFacts();
    auto known = TryResolveConditionalTestValue(checker, expr->Test());
    std::optional<FlowFacts> normal;
    auto completion = testCompletion;
    auto visit = [&](ir::Expression *branch, bool whenTrue) -> Type * {
        state.RestoreFlowFacts(entry);
        state.ClearCompletion();
        if (testCompletion != CheckerStatus::NO_OPTS || (known.has_value() && *known != whenTrue)) {
            ApplyDiagnosticConditionRefinements(checker, expr->Test(), whenTrue);
            // LEGACY policy suppresses semantic diagnostics in a statically
            // unselected conditional operand. Its execution effects and return
            // exits must still be discarded independently of that policy.
            analyzer.CheckUnreachable(branch, [checker, branch] {
                InferMatchContext diagnostics(checker, util::DiagnosticType::SEMANTIC, branch->Range(), false);
                DiagnosticChecks nested(checker);
                checker->Analyzer().CheckNode(branch);
                nested.Drain();
            });
            return nullptr;
        }
        ApplyConditionRefinements(checker, expr->Test(), whenTrue);
        Type *type = analyzer.CheckNode(branch);
        auto branchCompletion = state.TakeCompletion();
        completion |= branchCompletion;
        if (branchCompletion == CheckerStatus::NO_OPTS) {
            if (normal.has_value()) {
                state.JoinFlowFacts(*normal);
            }
            normal = state.SaveFlowFacts();
        }
        return type;
    };
    auto *consequent = expr->Consequent();
    auto *alternate = expr->Alternate();
    Type *consequentType = visit(consequent, true);
    Type *alternateType = visit(alternate, false);
    state.RestoreFlowFacts(normal.value_or(entry));
    state.ClearCompletion();
    if (!normal.has_value()) {
        analyzer.AddStatus(completion);
    }
    if (known.has_value() && testCompletion == CheckerStatus::NO_OPTS) {
        return expr->SetTsType(checker->GetNormalizedType(*known ? consequentType : alternateType));
    }

    if (testCompletion != CheckerStatus::NO_OPTS) {
        expr->SetTsType(checker->GlobalNeverType());
    } else if (consequentType->IsNeverType()) {
        expr->SetTsType(alternateType);
    } else if (alternateType->IsNeverType()) {
        expr->SetTsType(consequentType);
    } else if (checker->IsTypeIdenticalTo(consequentType, alternateType)) {
        expr->SetTsType(consequentType);
    } else {
        Type *consequentTypeUnderly =
            consequentType->IsNumericEnumType() ? consequentType->AsEnumType()->Underlying() : consequentType;
        Type *alternateTypeUnderly =
            alternateType->IsNumericEnumType() ? alternateType->AsEnumType()->Underlying() : alternateType;
        if (IsNumericType(GetChecker(), consequentTypeUnderly) && IsNumericType(GetChecker(), alternateTypeUnderly)) {
            if (consequentType->IsNumericEnumType()) {
                expr->Consequent()->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
            }
            if (alternateType->IsNumericEnumType()) {
                expr->Alternate()->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
            }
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

static bool IsUsedAsCall(const ir::Expression *expr)
{
    auto *p = expr->Parent();
    return p != nullptr && p->IsCallExpression() && expr == p->AsCallExpression()->Callee();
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
    selected = BindMethodResult(selected, MethodReceiverType(checker, use));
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
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    Checker *checker = GetChecker();

    auto *type = checker->ResolveIdentifier(expr);
    auto *identType = TransformTypeForMethodReference(checker, expr, type);

    if (expr->TsType() != nullptr && expr->TsType()->IsTypeError()) {
        return expr->TsType();
    }
    ES2PANDA_ASSERT(expr->Variable() != nullptr);
    if (expr->Parent() != nullptr && (!ir::IsBindingWrite(expr) || expr->Parent()->IsUpdateExpression())) {
        auto *const smartType = checker->Analyzer().State().GetSmartCast(expr->Variable());
        if (smartType != nullptr) {
            auto *declared = checker->GetNormalizedType(identType);
            auto *refined = checker->GetNormalizedType(smartType);
            identType = checker->Relation()->IsIdenticalTo(declared, refined) ? declared : refined;
        }
    }

    ES2PANDA_ASSERT(identType != nullptr);
    expr->SetTsType(identType);
    ES2PANDA_ASSERT(identType != nullptr);
    return expr->TsType();
}

static std::pair<checker::Type *, util::StringView> SearchReExportsType(ObjectType *baseType,
                                                                        ir::MemberExpression *expr,
                                                                        util::StringView const &aliasName,
                                                                        Checker *checker)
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

        if (auto reExportType = SearchReExportsType(item, expr, name, checker); reExportType.first != nullptr) {
            return reExportType;
        }
    }

    return ret;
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

static std::pair<checker::Type *, varbinder::LocalVariable *> ResolveObjectMember(Checker *checker, ir::MemberExpression *expr)
{
    auto resolveRes = ResolveMemberReference(checker, expr, expr->ObjType());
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

static void CollectUnionAccessor(Checker *checker, ir::MemberExpression *expr, checker::Type *memberType,
                                 checker::Type *const type, checker::Type **commonPropType,
                                 varbinder::LocalVariable *prop)
{
    if (memberType == nullptr) {
        checker->LogError(diagnostic::MEMBER_TYPE_MISMATCH_ACROSS_UNION, {}, expr->Start());
        *commonPropType = checker->GlobalTypeError();
        return;
    }
    if (expr->Accessors() != nullptr) {
        expr->AddComponentTypeMemberAccessor(type, expr->Accessors());
    } else if (!memberType->IsMethodType()) {
        expr->AddComponentTypeMemberAccessor(type, prop);
    }
}

using UnionMethods = std::vector<std::pair<Type *, MethodType *>>;

static checker::Type *TraverseUnionMember(Checker *checker, ir::MemberExpression *expr, checker::UnionType *unionType,
                                         std::optional<ir::MemberExpression::ComponentTypeMemberAccessors> &accessors)
{
    checker::Type *commonPropType = nullptr;
    UnionMethods methods;
    auto *call = expr->Parent()->IsCallExpression() && expr->Parent()->AsCallExpression()->Callee() == expr
                     ? expr->Parent()->AsCallExpression()
                     : nullptr;

    auto const addPropType = [expr, checker, &commonPropType](checker::Type *memberType) {
        if (memberType == nullptr) {
            checker->LogError(diagnostic::MEMBER_TYPE_MISMATCH_ACROSS_UNION, {}, expr->Start());
            commonPropType = checker->GlobalTypeError();
            return;
        }

        if (memberType->IsMethodType() && memberType->Variable()->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
            checker->LogError(diagnostic::OVERLOADED_UNION_CALL, {}, expr->Start());
            commonPropType = checker->GlobalTypeError();
            return;
        }

        if (memberType->IsMethodType() && memberType->AsMethodType()->CallSignatures().size() > 1U) {
            if (!expr->Parent()->IsCallExpression() || expr->Parent()->AsCallExpression()->Callee() != expr) {
                checker->LogError(diagnostic::OVERLOADED_METHOD_AS_VALUE, expr->Start());
                commonPropType = checker->GlobalTypeError();
                return;
            }
        }

        if (memberType->IsMethodType()) {
            if (!expr->Parent()->IsCallExpression() || expr->Parent()->AsCallExpression()->Callee() != expr) {
                checker->LogError(diagnostic::UNION_MEMBER_METHOD_REFERENCE, {}, expr->Start());
                commonPropType = checker->GlobalTypeError();
                return;
            }
        }

        if (commonPropType == nullptr) {
            commonPropType = memberType;
            return;
        }

        if (!commonPropType->IsMethodType() && !memberType->IsMethodType()) {
            if (!checker->IsTypeIdenticalTo(commonPropType, memberType)) {
                checker->LogError(diagnostic::MEMBER_TYPE_MISMATCH_ACROSS_UNION, {}, expr->Start());
                commonPropType = checker->GlobalTypeError();
            }
            return;
        }

        if (!commonPropType->IsMethodType() || !memberType->IsMethodType()) {
            checker->LogError(diagnostic::MEMBER_TYPE_MISMATCH_ACROSS_UNION, {}, expr->Start());
            commonPropType = checker->GlobalTypeError();
            return;
        }

        // The receiver is a disjunction, not a synthetic method declaration.
        // Each call is checked against the selected declarations below.
        // Borrow the first group only for declaration metadata. No intersection
        // of unapplied generic binders is required or meaningful here.
    };

    if (accessors) {
        accessors->clear();
    }
    for (auto *const type : unionType->ConstituentTypes()) {
        expr->SetAccessors(nullptr);
        auto *const apparent = checker->GetApparentType(type);
        ES2PANDA_ASSERT(apparent != nullptr);
        if (apparent->IsObjectType()) {
            expr->SetObjectType(apparent->AsObjectType());
            auto resolvedMember = ResolveObjectMember(checker, expr);
            auto *memberType = resolvedMember.first;
            if (memberType != nullptr && memberType->IsTypeError()) {
                return checker->GlobalTypeError();
            }
            addPropType(memberType);
            if (call != nullptr && memberType != nullptr && memberType->IsMethodType()) {
                methods.emplace_back(type, memberType->AsMethodType());
            } else {
                CollectUnionAccessor(checker, expr, memberType, type, &commonPropType, resolvedMember.second);
            }
        } else if (type->IsArrayType() && expr->Property()->AsIdentifier()->Name() == "length") {
            addPropType(checker->GlobalIntBuiltinType());
            expr->AddComponentTypeMemberAccessor(type, static_cast<varbinder::LocalVariable *>(nullptr));
        } else {
            checker->LogError(diagnostic::UNION_MEMBER_ILLEGAL_TYPE, {unionType}, expr->Start());
            commonPropType = checker->GlobalTypeError();
        }
    }
    if (commonPropType != nullptr && !commonPropType->IsTypeError() && !methods.empty() &&
        !CheckUnionCall(checker, call, Span<std::pair<Type *, MethodType *> const>(methods))) {
        checker->LogError(diagnostic::MEMBER_TYPE_MISMATCH_ACROSS_UNION, {}, expr->Start());
        return checker->GlobalTypeError();
    }
    return commonPropType;
}

static checker::Type *CheckUnionMember(Checker *checker, ir::MemberExpression *expr, checker::Type *baseType,
                                      std::optional<ir::MemberExpression::ComponentTypeMemberAccessors> &accessors)
{
    accessors =
        ir::MemberExpression::ComponentTypeMemberAccessors {checker->Allocator()->Adapter()};
    auto *const unionType = baseType->AsUnionType();
    if (expr->Object()->Variable() != nullptr && expr->Object()->Variable()->Declaration() != nullptr &&
        expr->Object()->Variable()->Declaration()->IsTypeAliasDecl()) {
        checker->LogError(diagnostic::STATIC_UNION, {}, expr->Start());
        return checker->GlobalTypeError();
    }
    auto *const commonPropType = TraverseUnionMember(checker, expr, unionType, accessors);
    expr->SetReceiverType(baseType);
    return commonPropType;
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
            !checker->Relation()->IsRuntimeSubtypeOf(slot, query.Get(element))) {
            element = checker->GlobalAnyType();
        }
        uncheckedType = checker->GuaranteedTypeForUncheckedCast(element, type);
    } else if (expr->IsComputed() && objType->IsTupleType()) {
        if (!checker->ValidateTupleIndex(objType->AsTupleType(), expr, false)) {
            return checker->InvalidateType(expr);
        }
        uncheckedType =
            checker->GetApparentType(checker->MaybeBoxType(GetTypeOfTupleElement(checker, expr, objType)));
    }
    bool const isWrite = expr->Parent()->IsAssignmentExpression() &&
                         expr->Parent()->AsAssignmentExpression()->Left() == expr;
    expr->SetTsType(type == nullptr ? checker->GlobalTypeError() : isWrite ? type : WildcardReadType(type));
    return expr->TsType();
}

static checker::Type *ResolveMemberType(Checker *checker, ir::MemberExpression *expr, checker::ObjectType *objectType,
                                       EPtr<checker::Type> &uncheckedType)
{
    expr->SetObjectType(objectType);
    auto [resType, resVar] = ResolveObjectMember(checker, expr);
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

static checker::Type *ResolveIndexType(Checker *checker, ir::MemberExpression *expr, bool isSetter,
                                                                ArenaVector<ir::Expression *> &arguments,
                                                                const ArenaVector<checker::Signature const *> &signatures,
                                                                std::string_view const methodName)
{
    auto flags = checker::CallMode::NORMAL;
    auto *exprForMatching = isSetter ? expr->Parent()->AsExpression()  // assignment expression
                                     : expr;

    auto match = checker->MatchOrderSignatures(Span<Signature const *const>(signatures), arguments, exprForMatching,
                                               flags, "indexing");
    if (!match.has_value()) {
        if (isSetter) {
            expr->Parent()->AsAssignmentExpression()->Right()->SetParent(expr->Parent());
        }
        checker->LogError(diagnostic::MISSING_INDEX_ACCESSOR_WITH_SIG, {}, expr->Property()->Start());
        return nullptr;
    }
    auto *signature = match->applied;
    checker->ValidateSignatureAccessibility(expr->ObjType(), signature, expr->Start());

    ES2PANDA_ASSERT(signature->Function() != nullptr);

    if (isSetter) {
        if (checker->IsClassStaticMethod(expr->ObjType(), signature)) {
            checker->LogError(diagnostic::PROP_IS_STATIC, {methodName, expr->ObjType()->Name()},
                              expr->Property()->Start());
        }
        // Restore the right assignment node's parent to keep AST invariant valid.
        expr->Parent()->AsAssignmentExpression()->Right()->SetParent(expr->Parent());
        return signature->Params()[1]->TsType();
    }

    // #24301: requires enum refactoring
    if (!signature->Owner()->IsEnumType() && checker->IsClassStaticMethod(expr->ObjType(), signature)) {
        checker->LogError(diagnostic::PROP_IS_STATIC, {methodName, expr->ObjType()->Name()}, expr->Property()->Start());
        return nullptr;
    }
    return signature->ReturnType();
}

static bool IsMemberAssignment(ir::MemberExpression const *expr)
{
    return expr->Parent()->IsAssignmentExpression() && expr->Parent()->AsAssignmentExpression()->Left() == expr;
}

static varbinder::Variable *FindIndexMethod(Checker *checker, ObjectType *object, std::string_view methodName)
{
    checker::PropertySearchFlags searchFlag = checker::PropertySearchFlags::SEARCH_METHOD;
    searchFlag |= checker::PropertySearchFlags::SEARCH_IN_BASE | checker::PropertySearchFlags::SEARCH_IN_INTERFACES;
    // NOTE(DZ) maybe we need to exclude static methods: search_flag &= ~(checker::PropertySearchFlags::SEARCH_STATIC);

    if (!object->TypeArguments().empty()) {
        searchFlag |= checker::PropertySearchFlags::SEARCH_ALL;
    }
    return object->GetProperty(checker, methodName, searchFlag);
}

static checker::Type *CheckIndexAccessMethod(Checker *checker, ir::MemberExpression *expr)
{
    bool const isSetter = IsMemberAssignment(expr);
    std::string_view const methodName =
        isSetter ? compiler::Signatures::SET_INDEX_METHOD : compiler::Signatures::GET_INDEX_METHOD;
    auto *const method = FindIndexMethod(checker, expr->ObjType(), methodName);
    if (isSetter && expr->ObjType()->IsReadonlyArrayType()) {
        checker->LogError(diagnostic::READONLY_ARRAYLIKE_MODIFICATION, {},
                          expr->Parent()->AsAssignmentExpression()->Left()->Start());
        return nullptr;
    }

    if (method == nullptr || !method->HasFlag(varbinder::VariableFlags::METHOD)) {
        checker->LogError(diagnostic::NO_INDEX_ACCESS_METHOD, {}, expr->Start());
        return nullptr;
    }

    if (expr->ObjType()->IsResizableArrayType() && expr->Property()->IsNumberLiteral()) {
        CheckArrayIndexValue(checker, expr);
    }

    ArenaVector<ir::Expression *> arguments {checker->Allocator()->Adapter()};
    arguments.emplace_back(expr->Property());
    if (isSetter) {
        // Legacy matching still inspects the argument parent. Keep this temporary override
        // until MatchOrderSignatures accepts the assignment context explicitly.
        //  Temporary change the parent of right assignment node to check if correct "$_set" function presents.
        //  later on in lowering the entire assignment expression will be replace top the call to that method.
        auto *value = expr->Parent()->AsAssignmentExpression()->Right();
        value->SetParent(expr);
        arguments.emplace_back(value);
    }
    auto &signatures = checker->GetTypeOfVariable(method)->AsMethodType()->CallSignatures();

    return ResolveIndexType(checker, expr, isSetter, arguments, signatures, methodName);
}

static checker::Type *CheckComputedMember(Checker *checker, ir::MemberExpression *expr, checker::Type *baseType)
{
    if (baseType->IsArrayType()) {
        auto *dflt = baseType->AsArrayType()->ElementType();
        if (!checker->ValidateArrayIndex(expr->Property())) {
            // error already reported to log
            return dflt;
        }

        // Check if the index value is inside array bounds if it is defined explicitly
        if (expr->Property()->IsNumberLiteral() && !CheckArrayIndexValue(checker, expr)) {
            // error reported to log
            return dflt;
        }

        return dflt;
    }

    if (baseType->IsTupleType()) {
        // Slot selection reads the literal value, but the index is still a source
        // expression and must be checked even when lowering later removes it.
        checker->Analyzer().CheckNode(expr->Property());
        if (!checker->ValidateTupleIndex(baseType->AsTupleType(), expr)) {
            // error reported to log
            return baseType;
        }

        if (expr->Parent()->IsAssignmentExpression() && expr->Parent()->AsAssignmentExpression()->Left() == expr) {
            // NOTE (smartin): When an assignment to a tuple type happens, see it as the boxed (stored) type of the
            // element. This can be removed, when generics without type erasure is possible
            auto *typeOfTuple = GetTypeOfTupleElement(checker, expr, baseType);
            auto *storedTupleType = checker->MaybeBoxType(typeOfTuple);
            return storedTupleType;
        }


        // NOTE: apply capture conversion on expr type
        auto *res = GetTypeOfTupleElement(checker, expr, baseType);
        return (res == nullptr) ? baseType : res;
    }

    if (baseType->IsObjectType()) {
        expr->SetObjectType(baseType->AsObjectType());
        return CheckIndexAccessMethod(checker, expr);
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
    auto *object = receiver->IsObjectType() ? receiver->AsObjectType()
                  : receiver->IsTupleType() ? receiver->AsTupleType()->GetWrapperType()
                  : receiver->IsArrowType() ? checker->GlobalBuiltinFunctionType()
                  : receiver->IsArrayType() ? checker->GlobalObjectType()
                                            : nullptr;
    return object != nullptr &&
           PreferPartialInheritedField(checker, object, object->GetReExportAliasValue(name),
                                       GetSearchFlags(expr, GetTargetRef(expr))) != nullptr;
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
        auto *property =
            expression->IsComputed()
                ? FindIndexMethod(checker, object,
                                  IsMemberAssignment(expression) ? compiler::Signatures::SET_INDEX_METHOD
                                                                 : compiler::Signatures::GET_INDEX_METHOD)
                : PreferPartialInheritedField(
                      checker, object, object->GetReExportAliasValue(expression->Property()->AsIdentifier()->Name()),
                      GetSearchFlags(expression, GetTargetRef(expression)));
        auto *type = property == nullptr ? nullptr : checker->GetTypeOfVariable(property);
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
        contracts.emplace_back(receiver, BindMethodResult(signature, MethodReceiverType(checker, expression)));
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
    if (auto *receiver = SelectCommonMethodReceiver(checker, expr, receivers); receiver != nullptr) {
        return receiver;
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
                                                     GetSearchFlags(expr, GetTargetRef(expr)));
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
        // LEGACY contextual applicability trial. Restoring CheckerContext and
        // cleaning argument types below is not a full transaction: declaration
        // completion, binding changes and checker-side trailing-block rewrites
        // can survive it. Pending diagnostic syntax is explicitly discarded
        // below with the argument metadata. That limited ownership does not
        // make other check effects transactional; value-flow caches still need
        // a real attempt owner. The common-contract path performs no trial.
        auto savedState = checker->Analyzer().State();
        {
            InferMatchContext trial(checker, util::DiagnosticType::SEMANTIC, call->Range(), false);
            auto match = checker->FirstMatchSignatures(
                Span<Signature const *const>(type->AsMethodType()->CallSignatures()), call->Arguments(), call);
            if (match.has_value() && trial.ValidMatchStatus()) {
                applicable.emplace_back(receiver, match->applied);
            }
        }
        // Applicability trials do not execute the argument transfers. The
        // selected declaration checks them once in the caller's actual state.
        checker->Analyzer().State() = std::move(savedState);
        for (auto *argument : call->Arguments()) {
            checker->Analyzer().DiscardUnreachableChecks(argument);
            argument->CleanCheckInformation();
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
            if (expr->IsComputed()) {
                return nullptr;  // Computed union access has no dispatch protocol.
            }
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
        auto *apparent = checker->GetApparentType(type);
        if (apparent != type) {
            return self(self, apparent, readonly);
        }
        auto *receiver = readonly ? checker->GetReadonlyType(apparent) : apparent;
        return HasMemberForLookup(checker, expr, receiver) ? receiver : nullptr;
    };
    return lookup(lookup, source, false);
}

checker::Type *NodeChecker::Check(ir::MemberExpression *expr)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }
    ES2PANDA_ASSERT(!expr->IsOptional());
    Checker *checker = GetChecker();
    if (checker->IsCheckingSource() && expr->Object()->IsSuperExpression() &&
        IsExpressionInClassPropertyInitializer(expr)) {
        checker->LogDiagnostic(diagnostic::THIS_OR_SUPER_IN_FIELD_INITIALIZER, {"super"}, expr->Object()->Start());
    }
    Type *sourceType = checker->Analyzer().CheckNode(expr->Object());
    auto *baseType = checker->WidenStringLiterals(checker->GetApparentType(sourceType));
    //  Note: don't use possible smart cast to null-like types.
    //        Such situation should be correctly resolved in the subsequent lowering.
    ES2PANDA_ASSERT(baseType != nullptr);
    if (checker->Relation()->IsNullishOnly(baseType) && expr->Object()->IsIdentifier()) {
        baseType = expr->Object()->AsIdentifier()->Variable()->TsType();
    }

    if (baseType->IsObjectType() && !baseType->AsObjectType()->ReExports().empty() &&
        baseType->AsObjectType()->GetProperty(checker, expr->Property()->AsIdentifier()->Name(),
                                              PropertySearchFlags::SEARCH_ALL) == nullptr) {
        if (auto reExportType =
                SearchReExportsType(baseType->AsObjectType(), expr, expr->Property()->AsIdentifier()->Name(), checker);
            reExportType.first != nullptr) {
            baseType = reExportType.first;
            expr->object_->SetTsType(baseType);
            expr->property_->AsIdentifier()->SetName(reExportType.second);
        }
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
        return AdjustMemberType(checker, expr, CheckComputedMember(checker, expr, baseType), expr->uncheckedType_);
    }

    if (baseType->IsTupleType()) {
        baseType = baseType->AsTupleType()->GetWrapperType();
    }

    if (checker->IsPromiseType(baseType) &&
        expr->Property()->AsIdentifier()->Name().Is(compiler::Signatures::AWAIT_SYNC)) {
        checker->LogDiagnostic(diagnostic::AWAIT_ASYNC_USAGE, {}, expr->Start());
    }

    if (baseType->IsArrayType()) {
        if (expr->Property()->AsIdentifier()->Name().Is("length")) {
            return AdjustMemberType(checker, expr, checker->GlobalIntBuiltinType(), expr->uncheckedType_);
        }

        return ResolveMemberType(checker, expr, checker->GlobalObjectType(), expr->uncheckedType_);
    }

    if (baseType->IsTupleType()) {
        return ResolveMemberType(checker, expr, checker->GlobalObjectType(), expr->uncheckedType_);
    }

    if (baseType->IsArrowType()) {
        return ResolveMemberType(checker, expr, checker->GlobalBuiltinFunctionType(), expr->uncheckedType_);
    }

    if (baseType->IsObjectType()) {
        auto *memberType = ResolveMemberType(checker, expr, baseType->AsObjectType(), expr->uncheckedType_);
        if (!checker->CheckSuperMemberBeforeCtorCall(expr)) {
            return checker->InvalidateType(expr);
        }

        memberType = TransformTypeForMethodReference(checker, expr, memberType);
        bool const isWrite = expr->Parent()->IsAssignmentExpression() &&
                             expr->Parent()->AsAssignmentExpression()->Left() == expr;
        return expr->SetTsType(isWrite ? memberType : WildcardReadType(memberType));
    }

    if (baseType->IsUnionType()) {
        return AdjustMemberType(checker, expr,
                                CheckUnionMember(checker, expr, baseType, expr->componentTypeMemberAccessors_),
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

    return expr->SetTsType(
        checker->CheckThisOrSuperAccess(expr, checker->Analyzer().State().ContainingClass()->SuperType(), "super"));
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

    /*
    example code:
    ```
        class A {
            prop
        }
        function A.method() {
            let a = () => {
                console.println(this.prop)
            }
        }
        is identical to
        function method(this: A) {
            let a = () => {
                console.println(this.prop)
            }
        }
    ```
    here when "this" is used inside an extension function, we need to bind "this" to the first
    parameter(MANDATORY_PARAM_THIS), and capture the parameter's variable other than containing class's variable
    */
    auto *variable = checker->Scope()->Find(varbinder::Binder::MANDATORY_PARAM_THIS).variable;
    if (checker->Analyzer().HasStatus(checker::CheckerStatus::IN_EXTENSION_METHOD)) {
        ES2PANDA_ASSERT(variable != nullptr);
        expr->SetTsType(variable->TsType());
    } else {
        auto *thisContextType = checker->Analyzer().State().ContainingClass();
        if (auto *objectLiteralThisType = GetObjectLiteralMethodThisType(expr); objectLiteralThisType != nullptr) {
            // In object literal methods, ArkTS spec requires `this` to be the object literal type.
            thisContextType = objectLiteralThisType;
        }
        expr->SetTsType(checker->CheckThisOrSuperAccess(expr, thisContextType, "this"));
    }

    return expr->TsType();
}

// NOLINTNEXTLINE(readability-identifier-naming)
static checker::Type *checkUnboxedTypeKind(TypeFlag unboxedFlag, Checker *checker)
{
    switch (unboxedFlag) {
        case TypeFlag::BOOLEAN:
            return checker->CreateStringLiteralType("boolean");
        case TypeFlag::BYTE:
            return checker->CreateStringLiteralType("byte");
        case TypeFlag::CHAR:
            return checker->CreateStringLiteralType("char");
        case TypeFlag::SHORT:
            return checker->CreateStringLiteralType("short");
        case TypeFlag::INT:
            return checker->CreateStringLiteralType("int");
        case TypeFlag::LONG:
            return checker->CreateStringLiteralType("long");
        case TypeFlag::FLOAT:
            return checker->CreateStringLiteralType("float");
        case TypeFlag::DOUBLE:
            return checker->CreateStringLiteralType("number");
        case TypeFlag::VOID:
            return checker->CreateStringLiteralType("undefined");
        default:
            ES2PANDA_UNREACHABLE();
    }
}

// Get string literal type as potential typeof result type with respect to spec p.7.17
static checker::Type *GetTypeOfStringType(checker::Type *argType, Checker *checker)
{
    if (auto unboxed = checker->MaybeUnboxType(argType); unboxed->IsPrimitiveType()) {
        return checkUnboxedTypeKind(checker->TypeKind(unboxed), checker);
    }
    if (argType->IsUndefinedType()) {
        return checker->CreateStringLiteralType("undefined");
    }
    if (argType->IsArrayType() || argType->IsNullType() || argType->IsResizableArrayType()) {
        return checker->CreateStringLiteralType("object");
    }
    if (argType->IsStringType()) {
        return checker->CreateStringLiteralType("string");
    }
    if (argType->IsBigIntType()) {
        return checker->CreateStringLiteralType("bigint");
    }
    if (argType->IsArrowType()) {
        return checker->CreateStringLiteralType("function");
    }
    if (argType->IsNumericEnumType()) {
        auto unboxedType = checker->MaybeUnboxType(argType->AsEnumType()->Underlying());
        return checkUnboxedTypeKind(checker->TypeKind(unboxedType), checker);
    }
    if (argType->IsStringEnumType()) {
        return checker->CreateStringLiteralType("string");
    }
    return checker->GlobalBuiltinStringType();
}

static checker::Type *ComputeTypeOfType(Checker *checker, checker::Type *argType)
{
    checker::Type *ret = nullptr;
    std::vector<checker::Type *> types;
    ES2PANDA_ASSERT(argType != nullptr);
    if (argType->IsUnionType()) {
        for (auto *it : argType->AsUnionType()->ConstituentTypes()) {
            checker::Type *elType = ComputeTypeOfType(checker, it);
            types.push_back(elType);
        }
        ret = checker::CreateUnionType(checker, std::move(types));
    } else {
        ret = GetTypeOfStringType(argType, checker);
    }
    return ret;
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

    return expr->SetTsType(ComputeTypeOfType(checker, argType));
}

checker::Type *NodeChecker::Check(ir::UnaryExpression *expr)
{
    Checker *checker = GetChecker();

    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    checker::Type *argType = checker->Analyzer().CheckNode(expr->argument_);
    const auto isCondExpr = expr->OperatorType() == lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK;
    checker::Type *operandType = checker->ApplyUnaryOperatorPromotion(expr->argument_, argType, isCondExpr);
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

static bool CheckIfLiteralValueIsAppropriate(Checker *checker, Type *type, ir::NumberLiteral *expr)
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

checker::Type *NodeChecker::Check(ir::NumberLiteral *expr)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    Checker *checker = GetChecker();
    Type *type;

    if (auto *preferredType = GetAppropriatePreferredType(expr->PreferredType(), [&](Type *tp) {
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

    return expr->SetTsType(type);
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
        return ReturnTypeForStatement(st);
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

// LEGACY source transformation: trailing-call fallback can detach a parsed
// block during contextual checking. This must eventually move to lowering with
// an explicit source schedule. For now normal and deferred statement visits
// consume the same transfer exactly once; deferral must not lose original source
// or substitute manufactured checked syntax for that block.
static void CheckTransferredTrailingBlock(Checker *checker, ir::BlockStatement *owner, ir::Statement *statement)
{
    auto *block = owner->TakeTrailingBlock(statement);
    if (block == nullptr) {
        return;
    }
    bool const restricted = checker->Analyzer().HasStatus(CheckerStatus::RESTRICTED_RETURN_IN_BLOCK);
    if (checker->Analyzer().State().ContainingSignature() == nullptr && !restricted) {
        checker->Analyzer().AddStatus(CheckerStatus::RESTRICTED_RETURN_IN_BLOCK);
    }
    if (!checker->Analyzer().State().HasNormalContinuation() || checker->Analyzer().IsCheckingUnreachable()) {
        checker->Analyzer().CheckUnreachable(block);
    } else {
        checker->Analyzer().CheckNode(block);
    }
    if (!restricted) {
        checker->Analyzer().RemoveStatus(CheckerStatus::RESTRICTED_RETURN_IN_BLOCK);
    }
    auto const &statements = owner->Statements();
    auto position = std::find(statements.begin(), statements.end(), statement);
    ES2PANDA_ASSERT(position != statements.end());
    owner->AddStatement(static_cast<size_t>(position - statements.begin()), block);
}

// compile methods for STATEMENTS in alphabetical order
checker::Type *NodeChecker::Check(ir::BlockStatement *st)
{
    Checker *checker = GetChecker();
    checker::ScopeContext scopeCtx(checker, st->Scope());

    // Iterator type checking of statements is modified to index type, to allow modifying the statement list during
    // checking without invalidating the iterator
    //---- Don't modify this to iterator, as it may break things during checking
    for (std::size_t idx = 0; idx < st->Statements().size(); ++idx) {
        auto *stmt = st->Statements()[idx];

        if (!checker->Analyzer().State().HasNormalContinuation()) {
            checker->Analyzer().CheckUnreachable(stmt);
        } else {
            checker->Analyzer().CheckNode(stmt);
        }

        auto const count = st->Statements().size();
        CheckTransferredTrailingBlock(checker, st, stmt);
        if (st->Statements().size() != count) {
            ++idx;
        }
    }

    auto const *const scope = st->Scope();
    if (scope == nullptr) {
        return ReturnTypeForStatement(st);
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
        (checker->Analyzer().State().Status() & checker::CheckerStatus::IN_EXTERNAL) == 0) {
        CheckAllConstPropertyInitialized(checker, st->AsModule());
    }
    return ReturnTypeForStatement(st);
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

    if (!st->HasTarget()) {
        compiler::ResolveJumpTarget(checker->Binder(), st);
    }

    if (st->Target() == nullptr) {
        return checker->GlobalTypeError();
    }

    CheckJumpStatement(st, checker);

    checker->Analyzer().State().RecordJump(st);
    return ReturnTypeForStatement(st);
}

checker::Type *NodeChecker::Check(ir::ClassDeclaration *st)
{
    Checker *checker = GetChecker();
    checker->Analyzer().CheckNode(st->Definition());
    return ReturnTypeForStatement(st);
}

checker::Type *NodeChecker::Check(ir::AnnotationDeclaration *st)
{
    if (st->Expr()->TsType() != nullptr) {
        return ReturnTypeForStatement(st);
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

    return ReturnTypeForStatement(st);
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
        return ReturnTypeForStatement(st);
    }
    Checker *checker = GetChecker();
    checker->Analyzer().CheckNode(st->Expr());

    auto *baseName = st->GetBaseName();
    if (baseName->Variable() == nullptr || !baseName->Variable()->Declaration()->Node()->IsAnnotationDeclaration()) {
        if (!baseName->IsErrorPlaceHolder()) {
            checker->LogError(diagnostic::NOT_AN_ANNOTATION, {baseName->Name()}, baseName->Start());
        }

        ES2PANDA_ASSERT(checker->IsAnyError());
        return ReturnTypeForStatement(st);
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
        return ReturnTypeForStatement(st);
    }

    if (st->Properties().size() == 1 && st->Properties().at(0)->AsClassProperty()->Id() != nullptr &&
        st->Properties().at(0)->AsClassProperty()->Id()->Name() == compiler::Signatures::ANNOTATION_KEY_VALUE) {
        checker->CheckSinglePropertyAnnotation(st, annoDecl);
        fieldMap.clear();
    } else {
        checker->CheckMultiplePropertiesAnnotation(st, baseName->Name(), fieldMap);
    }

    ProcessRequiredFields(fieldMap, st, checker);
    return ReturnTypeForStatement(st);
}

checker::Type *NodeChecker::Check(ir::ContinueStatement *st)
{
    Checker *checker = GetChecker();

    if (!st->HasTarget()) {
        compiler::ResolveJumpTarget(checker->Binder(), st);
    }

    if (st->Target() == nullptr) {
        return checker->GlobalTypeError();
    }

    CheckJumpStatement(st, checker);

    checker->Analyzer().State().RecordJump(st);
    return ReturnTypeForStatement(st);
}

namespace {
// Entry uses bound syntax; exit uses only completed checking evidence. This
// owner never checks future operations or publishes provisional AST types.
class LoopFlow final {
public:
    LoopFlow(Checker *checker, ir::LoopStatement const &loop);
    void RefineExit() const;

    NO_COPY_SEMANTIC(LoopFlow);
    NO_MOVE_SEMANTIC(LoopFlow);

private:
    Checker *const checker_;
    ir::LoopStatement const &loop_;
    FlowFacts const entry_;
};

static FlowPoint FindLoopHeader(ControlFlowGraph const &graph, ir::LoopStatement const &loop)
{
    auto const &nodes = graph.Nodes();
    for (FlowPoint point = 0; point < nodes.size(); ++point) {
        if (nodes[point].operation == FlowOperation::LOOP_HEADER && nodes[point].source == &loop) {
            return point;
        }
    }
    ES2PANDA_UNREACHABLE();
}

LoopFlow::LoopFlow(Checker *checker, ir::LoopStatement const &loop)
    : checker_(checker), loop_(loop), entry_(checker->Analyzer().State().SaveFlowFacts())
{
    if (entry_.types.empty()) {
        return;
    }
    ControlFlowGraph graph(&loop);
    auto header = FindLoopHeader(graph, loop);
    FlowTypes values(checker_, graph, header, entry_);
    std::vector<std::pair<varbinder::Variable const *, Type *>> covers;
    covers.reserve(entry_.types.size());
    // All queries see the same entry. Updating facts while querying another
    // binding would make a copy cycle depend on unordered-map iteration order.
    for (auto const &[variable, type] : entry_.types) {
        (void)type;
        covers.emplace_back(variable, values.At(header, variable));
    }
    auto &state = checker_->Analyzer().State();
    for (auto const &[variable, type] : covers) {
        if (checker_->Relation()->IsIdenticalTo(type, variable->TsType())) {
            state.RemoveSmartCast(variable);
        } else {
            state.SetSmartCast(variable, type);
        }
    }
}

void LoopFlow::RefineExit() const
{
    auto &state = checker_->Analyzer().State();
    if (!state.HasNormalContinuation()) {
        return;
    }
    ControlFlowGraph graph(checker_, &loop_);
    FlowTypes values(checker_, graph, FindLoopHeader(graph, loop_), entry_);
    if (!values.IsReachable(graph.NormalExit())) {
        return;
    }
    AssignedVariables bindings;
    for (auto const &[variable, type] : entry_.types) {
        (void)type;
        bindings.insert(variable);
    }
    for (auto const &node : graph.Nodes()) {
        auto *variable = node.WrittenVariable();
        if (!CanRefineVariable(variable) || variable->TsType() == nullptr) {
            continue;
        }
        auto *declaration = variable->Declaration()->Node();
        auto *ancestor = declaration;
        while (ancestor != nullptr && ancestor != &loop_) {
            ancestor = ancestor->Parent();
        }
        if (ancestor == nullptr) {
            bindings.insert(variable);
        }
    }
    for (auto *variable : bindings) {
        auto *cover = values.At(graph.NormalExit(), variable);
        auto *current = state.GetSmartCast(variable);
        current = current != nullptr ? current : variable->TsType();
        // Preserve facts established by the exit predicate and joined breaks.
        // The reaching-store domain only tightens that cover; it does not
        // replace a predicate computer or infer feasibility of an edge.
        if (!checker_->Relation()->IsIdenticalTo(cover, current) && checker_->Relation()->IsSubtypeOf(cover, current)) {
            state.SetSmartCast(variable, cover);
        }
    }
}

}  // namespace

// A missing path is unreachable; an empty fact array is a reachable path
// carrying only declared storage covers. Never use an empty array to invent
// an exit from a known-true loop or a terminated body.
static std::optional<FlowFacts> NormalPath(CheckerContext &state)
{
    return state.HasNormalContinuation() ? std::make_optional(state.SaveFlowFacts()) : std::nullopt;
}

static void CompleteLoop(Checker *checker, ir::LoopStatement *loop, std::optional<FlowFacts> normal,
                         CheckerStatus completion)
{
    auto &state = checker->Analyzer().State();
    state.ClearCompletion();
    if (!state.JoinBreaks(loop, std::move(normal))) {
        // LEGACY completion encoding uses MEET_THROW for a non-returning loop
        // as well as a throw. This records absence of a normal edge only.
        checker->Analyzer().AddStatus(completion == CheckerStatus::NO_OPTS ? CheckerStatus::MEET_THROW : completion);
    }
}

checker::Type *NodeChecker::Check(ir::DoWhileStatement *st)
{
    auto *checker = GetChecker();
    checker::ScopeContext scopeCtx(checker, st->Scope());
    auto &analyzer = checker->Analyzer();
    auto &state = analyzer.State();
    LoopFlow flow(checker, *st);
    analyzer.CheckNode(st->Body());
    auto normal = NormalPath(state);
    auto completion = state.TakeCompletion();
    bool const reachesTest = state.JoinContinues(st, std::move(normal));
    if (reachesTest) {
        checker->CheckTruthinessOfType(st->Test());
    } else {
        analyzer.CheckUnreachable(st->Test());
    }
    normal.reset();
    auto known = reachesTest ? TryResolveConditionalTestValue(checker, st->Test()) : std::nullopt;
    if (reachesTest && state.HasNormalContinuation() && known != true) {
        ApplyConditionRefinements(checker, st->Test(), false);
        normal = state.SaveFlowFacts();
    }
    completion |= state.TakeCompletion();
    CompleteLoop(checker, st, std::move(normal), completion);
    flow.RefineExit();
    return ReturnTypeForStatement(st);
}

checker::Type *NodeChecker::Check([[maybe_unused]] ir::EmptyStatement *st)
{
    return ReturnTypeForStatement(st);
}

checker::Type *NodeChecker::Check(ir::ExpressionStatement *st)
{
    Checker *checker = GetChecker();
    return checker->Analyzer().CheckNode(st->GetExpression());
}

static bool IsUnsupportedMixedIterableUnion(Type *type)
{
    if (type == nullptr || !type->IsUnionType()) {
        return false;
    }

    bool hasFixedArray = false;
    bool hasOtherIterable = false;
    for (auto *const ct : type->AsUnionType()->ConstituentTypes()) {
        if (ct->IsResizableArrayType() || ct->IsStringType()) {
            continue;
        }
        if (ct->IsArrayType()) {
            hasFixedArray = true;
        } else {
            hasOtherIterable = true;
        }
    }

    return hasFixedArray && hasOtherIterable;
}

static bool ValidateAndProcessIteratorType(Checker *checker, Type *elemType, ir::ForOfStatement *const st)
{
    checker::Type *iterType = GetIteratorType(checker, elemType, st->Left());
    if (iterType->IsTypeError()) {
        return false;
    }

    const auto ident = st->Left()->IsVariableDeclaration()
                           ? st->Left()->AsVariableDeclaration()->Declarators().front()->Id()->AsIdentifier()
                           : st->Left()->AsIdentifier();
    if (auto ctx = checker::AssignmentContext(checker->Relation(), ident, elemType, iterType, ident->Start(),
                                              {{diagnostic::ITERATOR_ELEMENT_TYPE_MISMATCH, {elemType, iterType}}});
        !ctx.IsAssignable()) {
        return false;
    }

    const auto variable = ident->Variable();
    if (variable != nullptr) {
        // Set smart type for variable of 'for-of' statement
        const auto smartType = GetStoredValueType(checker, elemType, variable->TsType());
        checker->Analyzer().State().SetSmartCast(variable, smartType);
    }

    return true;
}

static Type *CreateUnionIteratorTypes(Checker *checker, ir::Expression const *source, checker::UnionType *exprType)
{
    std::vector<checker::Type *> types {};

    for (auto *const it : exprType->ConstituentTypes()) {
        if (it->IsStringType()) {
            types.emplace_back(checker->GlobalBuiltinStringType());
        } else if (it->IsObjectType()) {
            types.emplace_back(checker->GetElementTypeOfIteratorMethod(it->AsObjectType(), source, true));
        } else if (it->IsArrayType()) {
            // Literal types may be interned, and Clone can return the same type.
            // Widen the iteration result without changing published type facts.
            types.emplace_back(checker->WidenStringLiterals(it->AsArrayType()->ElementType()));
        } else if (it->IsTupleType()) {
            types.emplace_back(checker->GlobalAnyType());
        } else {
            return checker->GlobalTypeError();
        }
    }

    return checker::CreateUnionType(checker, std::move(types));
}

Type *GetForOfElementType(Checker *checker, Type *sourceType, ir::Expression const *source)
{
    // Protocol lookup reads the bound without replacing the source expression's
    // type. Checking and lowering must use this same element projection.
    // LEGACY: tuple iteration retains its Any cover, mixed indexed/method
    // iteration remains restricted, and iterator signatures are selected by
    // the existing declaration checker. Those policies need a separate audit.
    auto *const exprType = checker->GetApparentType(sourceType);
    if (IsUnsupportedMixedIterableUnion(exprType)) {
        checker->LogError(diagnostic::FOROF_UNSUPPORTED_MIXED_ITERABLE_UNION, {sourceType}, source->Start());
        return checker->GlobalTypeError();
    }

    checker::Type *elemType = checker->GlobalTypeError();

    if (exprType->IsStringType()) {
        elemType = checker->GlobalBuiltinStringType();
    } else if (exprType->IsArrayType() || exprType->IsResizableArrayType()) {
        elemType = checker->GetElementTypeOfArray(exprType);
    } else if (exprType->IsObjectType()) {
        elemType = checker->GetElementTypeOfIteratorMethod(exprType->AsObjectType(), source, true);
    } else if (exprType->IsUnionType()) {
        elemType = CreateUnionIteratorTypes(checker, source, exprType->AsUnionType());
    } else if (exprType->IsTupleType()) {
        elemType = checker->GlobalAnyType();
    }

    if (elemType->IsTypeError()) {
        checker->LogError(diagnostic::FOROF_SOURCE_NONITERABLE, {}, source->Start());
        return checker->GlobalTypeError();
    }
    return elemType;
}

checker::Type *NodeChecker::Check(ir::ForOfStatement *const st)
{
    Checker *checker = GetChecker();
    checker::ScopeContext scopeCtx(checker, st->Scope());
    Type *const sourceType = checker->Analyzer().CheckNode(st->Right());
    auto *const elemType = GetForOfElementType(checker, sourceType, st->Right());
    if (elemType->IsTypeError()) {
        return elemType;
    }

    LoopFlow flow(checker, *st);
    auto smartCasts = checker->Analyzer().State().SaveFlowFacts();
    checker->Analyzer().CheckNode(st->Left());

    if (!ValidateAndProcessIteratorType(checker, elemType, st)) {
        return checker->GlobalTypeError();
    };

    auto &state = checker->Analyzer().State();
    checker->Analyzer().CheckNode(st->Body());
    auto bodyNormal = NormalPath(state);
    auto completion = state.TakeCompletion();
    (void)state.JoinContinues(st, std::move(bodyNormal));
    CompleteLoop(checker, st, std::move(smartCasts), completion);
    flow.RefineExit();
    return ReturnTypeForStatement(st);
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
    auto completion = state.TakeCompletion();
    LoopFlow flow(checker, *st);
    if (st->Test() != nullptr) {
        if (initCompletes) {
            checker->CheckTruthinessOfType(st->Test());
        } else {
            analyzer.CheckUnreachable(st->Test());
        }
    }
    bool const testCompletes = initCompletes && state.HasNormalContinuation();
    completion |= state.TakeCompletion();
    auto known =
        st->Test() != nullptr ? TryResolveConditionalTestValue(checker, st->Test()) : std::optional<bool> {true};
    auto entry = state.SaveFlowFacts();
    if (testCompletes && known != false) {
        if (st->Test() != nullptr) {
            ApplyConditionRefinements(checker, st->Test(), true);
        }
        analyzer.CheckNode(st->Body());
    } else {
        if (st->Test() != nullptr) {
            ApplyDiagnosticConditionRefinements(checker, st->Test(), true);
        }
        analyzer.CheckUnreachable(st->Body());
    }
    auto bodyNormal = testCompletes && known != false ? NormalPath(state) : std::nullopt;
    completion |= state.TakeCompletion();
    bool const reachesUpdate = state.JoinContinues(st, std::move(bodyNormal));
    if (st->Update() != nullptr) {
        if (reachesUpdate) {
            analyzer.CheckNode(st->Update());
        } else {
            analyzer.CheckUnreachable(st->Update());
        }
    }
    completion |= state.TakeCompletion();
    state.RestoreFlowFacts(entry);
    if (st->Test() != nullptr) {
        ApplyConditionRefinements(checker, st->Test(), false);
    }
    auto normal = testCompletes && known != true ? std::make_optional(state.SaveFlowFacts()) : std::nullopt;
    CompleteLoop(checker, st, std::move(normal), completion);
    flow.RefineExit();
    return ReturnTypeForStatement(st);
}

checker::Type *NodeChecker::Check(ir::IfStatement *st)
{
    auto *checker = GetChecker();
    auto &analyzer = checker->Analyzer();
    auto &state = analyzer.State();
    checker->CheckTruthinessOfType(st->Test());
    auto testCompletion = state.TakeCompletion();
    auto known = TryResolveConditionalTestValue(checker, st->Test());
    auto entry = state.SaveFlowFacts();
    std::optional<FlowFacts> normal;
    auto completion = testCompletion;
    auto visit = [&](ir::Statement *arm, bool whenTrue) {
        state.RestoreFlowFacts(entry);
        state.ClearCompletion();
        if (testCompletion != CheckerStatus::NO_OPTS || (known.has_value() && *known != whenTrue)) {
            ApplyDiagnosticConditionRefinements(checker, st->Test(), whenTrue);
            if (arm != nullptr) {
                analyzer.CheckUnreachable(arm);
            }
            return;
        }
        ApplyConditionRefinements(checker, st->Test(), whenTrue);
        if (arm != nullptr) {
            analyzer.CheckNode(arm);
        }
        auto armCompletion = state.TakeCompletion();
        completion |= armCompletion;
        if (armCompletion == CheckerStatus::NO_OPTS) {
            if (normal.has_value()) {
                state.JoinFlowFacts(*normal);
            }
            normal = state.SaveFlowFacts();
        }
    };
    visit(st->Consequent(), true);
    visit(st->Alternate(), false);
    state.RestoreFlowFacts(normal.value_or(entry));
    state.ClearCompletion();
    if (!normal.has_value()) {
        analyzer.AddStatus(completion);
    }
    return ReturnTypeForStatement(st);
}

checker::Type *NodeChecker::Check(ir::LabelledStatement *st)
{
    Checker *checker = GetChecker();
    auto &state = checker->Analyzer().State();
    checker->Analyzer().CheckNode(st->body_);
    auto normal = NormalPath(state);
    auto completion = state.TakeCompletion();
    if (!state.JoinBreaks(st, std::move(normal))) {
        checker->Analyzer().AddStatus(completion);
    }
    return ReturnTypeForStatement(st);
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

static bool CheckReturnStatementArgumentType(ir::ReturnStatement *st, ir::ScriptFunction *containingFunc,
                                             checker::Type *funcReturnType, Checker *checker);

static bool CheckBareReturnType(Checker *checker, Type *source, Type *target, lexer::SourcePosition pos)
{
    // A bare return contributes undefined to callback inference just like a
    // return expression. Validate its requirement after the owning call has
    // substituted its parameters; never relax a core subtype judgment.
    if (checker->Analyzer().DeferArgumentCheck(source, target, [=](Substitution const &substitution) {
            auto *relation = checker->Relation();
            return CheckBareReturnType(checker, source->Substitute(relation, &substitution),
                                       target->Substitute(relation, &substitution), pos);
        })) {
        return true;
    }
    if (target->IsTypeError() || checker->Relation()->IsSubtypeOf(source, target)) {
        return true;
    }
    checker->LogError(diagnostic::RETURN_WITHOUT_VALUE, {}, pos);
    return false;
}

static bool CheckInferredFunctionReturnType(ir::ReturnStatement *st, ir::ScriptFunction *containingFunc,
                                             checker::Type *&funcReturnType, ir::TypeNode *returnTypeAnnotation,
                                             Checker *checker)
{
    if (!CheckIsValidReturnTypeAnnotation(st, containingFunc, returnTypeAnnotation, checker)) {
        return false;
    }

    if (containingFunc->ReturnTypeAnnotation() != nullptr) {
        /*
         * NOTE(knazarov): To not break compatibility with existing behaviour,
         * we keep return type of the AsyncImpl methods as Object, so here we only check
         * AsyncFunc itself.
         */
        const auto retType = checker::TypeResolver(checker).Resolve(containingFunc->ReturnTypeAnnotation());
        if (containingFunc->IsAsyncFunc()) {
            if (!retType->IsObjectType() || !checker->IsPromiseType(retType->AsObjectType())) {
                checker->LogError(diagnostic::ASYNC_FUNCTION_RETURN_TYPE, {},
                                  containingFunc->ReturnTypeAnnotation()->Start());
                return false;
            }
        }
        funcReturnType = retType;
    } else {
        funcReturnType = containingFunc->GetPreferredReturnType();
    }

    // Case when function's return type is defined explicitly:
    if (st->Argument() == nullptr) {
        ES2PANDA_ASSERT(funcReturnType != nullptr);
        const auto undef = containingFunc->IsDeclaredAsync() ? checker->CreatePromiseOf(checker->GlobalUndefinedType())
                                                             : checker->GlobalUndefinedType();
        return CheckBareReturnType(checker, undef, funcReturnType, st->Start());
    } else {
        return CheckReturnStatementArgumentType(st, containingFunc, funcReturnType, checker);
    }
    return true;
}

static bool CheckReturnStatementArgumentType(ir::ReturnStatement *st, ir::ScriptFunction *containingFunc,
                                             checker::Type *funcReturnType, Checker *checker)
{
    CheckMainFunctionReturnType(funcReturnType, checker, containingFunc, st);

    auto *preferredType = GetReturnOperandType(checker, containingFunc, funcReturnType);

    if (st->Argument()->IsMemberExpression()) {
        checker->SetArrayPreferredTypeForNestedMemberExpressions(st->Argument()->AsMemberExpression(), preferredType);
    } else {
        st->Argument()->SetPreferredType(preferredType);
    }

    checker::Type *argumentType = checker->Analyzer().CheckNode(st->Argument());
    auto *retAnn = containingFunc->ReturnTypeAnnotation();
    if (retAnn != nullptr && retAnn->IsTSThisType() && !containingFunc->HasReceiver()) {
        if (!ValidateThisReturnOperand(st->Argument(), st, checker)) {
            return false;
        }
    }
    if (funcReturnType->IsUnionType()) {
        IsAmbiguousUnionInit(funcReturnType->AsUnionType(), st->Argument(), checker);
    }
    return CheckReturnType(checker, funcReturnType, argumentType, st->Argument(), containingFunc);
}

static checker::Type *GetFunctionReturnType(ir::ReturnStatement *st, ir::ScriptFunction *containingFunc,
                                            Checker *checker)
{
    ES2PANDA_ASSERT(containingFunc->ReturnTypeAnnotation() != nullptr ||
                    containingFunc->Signature()->ReturnType() != nullptr ||
                    containingFunc->GetPreferredReturnType() != nullptr);

    checker::Type *funcReturnType = nullptr;

    if (auto *const returnTypeAnnotation = containingFunc->ReturnTypeAnnotation();
        returnTypeAnnotation != nullptr || containingFunc->GetPreferredReturnType() != nullptr) {
        if (!CheckInferredFunctionReturnType(st, containingFunc, funcReturnType, returnTypeAnnotation, checker)) {
            return checker->GlobalTypeError();
        }
    } else {
        //  Case when function's return type should be inferred from return statement(s):
        if (containingFunc->Signature()->HasSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE)) {
            funcReturnType = InferReturnType(checker, containingFunc,
                                             st->Argument());  // This removes the NEED_RETURN_TYPE flag, so only the
                                                               // first return statement going to land here...
        } else {
            //  All subsequent return statements:
            funcReturnType = ProcessReturnStatements(checker, containingFunc, st, st->Argument());
        }
    }

    return funcReturnType;
}

checker::Type *NodeChecker::Check(ir::ReturnStatement *st)
{
    Checker *checker = GetChecker();

    if (checker->Analyzer().HasStatus(checker::CheckerStatus::RESTRICTED_RETURN_IN_BLOCK) &&
        !checker->Analyzer().HasStatus(ark::es2panda::checker::CheckerStatus::IN_LAMBDA)) {
        checker->LogError(diagnostic::RETURN_IN_FUN_BODY, {}, st->Start());
    }

    ir::AstNode *ancestor = util::Helpers::FindAncestorGivenByType(st, ir::AstNodeType::SCRIPT_FUNCTION);
    ES2PANDA_ASSERT(ancestor != nullptr);
    ES2PANDA_ASSERT(ancestor->IsScriptFunction());

    auto *containingFunc = ancestor->AsScriptFunction();
    containingFunc->AddFlag(ir::ScriptFunctionFlags::HAS_RETURN);

    if (containingFunc->Signature() == nullptr) {
        ES2PANDA_ASSERT(checker->IsAnyError());
        return ReturnTypeForStatement(st);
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
            checker->Analyzer().AddStatus(CheckerStatus::MEET_RETURN);
        }
        return ReturnTypeForStatement(st);
    }

    if (containingFunc->IsConstructor()) {
        checker->Analyzer().AddStatus(CheckerStatus::MEET_RETURN);
        if (st->Argument() != nullptr) {
            checker->LogError(diagnostic::NON_VOID_RETURN_IN_CONSTRUCTOR, {}, st->Start());
            return checker->GlobalTypeError();
        }
        return ReturnTypeForStatement(st);
    }

    const auto functionRetType = GetReturnOperandType(
        checker, containingFunc, GetFunctionReturnType(st, containingFunc, checker));
    if (!st->ReturnType() || !checker->Relation()->IsSubtypeOf(st->ReturnType(), functionRetType)) {
        ApplyReturnType(checker, st, functionRetType);
    }
    bool const operandCompletes = checker->Analyzer().State().HasNormalContinuation();
    if (operandCompletes) {
        checker->Analyzer().AddStatus(CheckerStatus::MEET_RETURN);
    }
    if (!diagnosticOnly && operandCompletes && (st->Argument() == nullptr || st->Argument()->TsType() != nullptr)) {
        checker->Analyzer().State().RecordReturn(st);
    }

    return ReturnTypeForStatement(st);
}

checker::Type *NodeChecker::Check(ir::SwitchStatement *st)
{
    auto *checker = GetChecker();
    checker::ScopeContext scopeCtx(checker, st->Scope());
    auto &state = checker->Analyzer().State();
    checker->Analyzer().CheckNode(st->Discriminant());

    // Bytecode searches every non-default test before dispatching to default,
    // even when default is in the middle. Fallthrough enters a body without
    // evaluating that body's test. Mixing tests and bodies loses both effects.
    using Path = std::optional<FlowFacts>;
    std::vector<Path> matches(st->Cases().size());
    Path search = NormalPath(state);
    auto completion = state.TakeCompletion();
    AssignedVariables testWrites;
    for (auto *clause : st->Cases()) {
        auto written = state.GetReassignedVariablesInNode(clause->Test());
        testWrites.insert(written.begin(), written.end());
    }
    bool hasDefault = false;
    for (size_t i = 0; i < st->Cases().size(); ++i) {
        auto *clause = st->Cases()[i];
        if (clause->Test() == nullptr) {
            hasDefault = true;
            continue;
        }
        state.RestoreFlowFacts(search.value_or(FlowFacts {}));
        state.ClearCompletion();
        if (!search.has_value()) {
            checker->Analyzer().CheckUnreachable(clause->Test());
            continue;
        }
        auto *caseType = static_cast<Type *>(checker->Analyzer().CheckNode(clause->Test()));
        if (!state.HasNormalContinuation()) {
            search.reset();
        } else {
            search = state.SaveFlowFacts();
            // Case tests compare the saved discriminant. A replacement
            // during the search severs its identity with the binding.
            matches[i] = search;
            if (auto tested = GetEqualityRefinement(checker, st->Discriminant(), caseType, false, testWrites);
                tested.has_value()) {
                auto [variable, matched, missed] = *tested;
                checker->ApplySmartCast(variable, matched);
                matches[i] = state.SaveFlowFacts();
                state.RestoreFlowFacts(*search);
                checker->ApplySmartCast(variable, missed);
                search = state.SaveFlowFacts();
            }
        }
        completion |= state.TakeCompletion();
    }

    Path fallthrough;
    for (size_t i = 0; i < st->Cases().size(); ++i) {
        auto *clause = st->Cases()[i];
        Path entry = clause->Test() == nullptr ? search : matches[i];
        state.RestoreFlowFacts(entry.value_or(FlowFacts {}));
        if (fallthrough.has_value()) {
            if (entry.has_value()) {
                state.JoinFlowFacts(*fallthrough);
            } else {
                state.RestoreFlowFacts(*fallthrough);
                entry = fallthrough;
            }
        }
        state.ClearCompletion();
        for (auto *statement : clause->Consequent()) {
            if (!entry.has_value() || !state.HasNormalContinuation()) {
                checker->Analyzer().CheckUnreachable(statement);
            } else {
                checker->Analyzer().CheckNode(statement);
            }
        }
        auto caseCompletion = state.TakeCompletion();
        if (entry.has_value()) {
            completion |= caseCompletion;
        }
        fallthrough = entry.has_value() && caseCompletion == CheckerStatus::NO_OPTS ? Path {state.SaveFlowFacts()}
                                                                                    : std::nullopt;
    }
    if (!hasDefault && search.has_value()) {
        if (fallthrough.has_value()) {
            state.RestoreFlowFacts(*fallthrough);
            state.JoinFlowFacts(*search);
            fallthrough = state.SaveFlowFacts();
        } else {
            fallthrough = std::move(search);
        }
    }
    if (!state.JoinBreaks(st, std::move(fallthrough))) {
        checker->Analyzer().AddStatus(completion);
    }
    return ReturnTypeForStatement(st);
}

checker::Type *NodeChecker::Check(ir::ThrowStatement *st)
{
    Checker *checker = GetChecker();
    const auto *arg = st->argument_;
    checker::Type *argType = checker->Analyzer().CheckNode(st->argument_);

    bool isRethrow = false;
    if (arg->IsIdentifier() && !catchParamStack_.empty()) {
        const varbinder::Variable *sym = arg->AsIdentifier()->Variable();
        ES2PANDA_ASSERT(sym != nullptr);
        if (!catchParamStack_.empty() && sym == catchParamStack_.back()) {
            isRethrow = true;
        }
    }
    if (!isRethrow && !argType->IsTypeError()) {
        checker->CheckExceptionOrErrorType(argType, st->Start());
    }

    checker->Analyzer().AddStatus(CheckerStatus::MEET_THROW);
    return ReturnTypeForStatement(st);
}

static void RemoveWrittenFacts(FlowFacts &facts, AssignedVariables const &written)
{
    facts.types.erase(std::remove_if(facts.types.begin(), facts.types.end(),
                               [&written](auto const &fact) { return written.count(fact.first) != 0; }),
                facts.types.end());
}

static std::optional<FlowFacts> CatchEntryFacts(Checker *checker, ir::BlockStatement const *body, FlowFacts entry,
                                               AssignedVariables const &written)
{
    ControlFlowGraph graph(checker, body);
    if (!graph.IsReachable(graph.ExceptionExit())) {
        return std::nullopt;
    }
    FlowTypes values(checker, graph, graph.Entry(), entry);
    for (auto *variable : written) {
        auto *declaration = variable->Declaration();
        if (!CanRefineVariable(variable) || variable->TsType() == nullptr || declaration->Node() == nullptr) {
            continue;
        }
        bool visible = false;
        for (auto *scope = checker->Scope(); scope != nullptr; scope = scope->Parent()) {
            if (scope == variable->GetScope()) {
                visible = true;
                break;
            }
        }
        if (!visible) {
            continue;
        }
        auto original = std::find_if(entry.types.begin(), entry.types.end(),
                                     [variable](auto const &fact) { return fact.first == variable; });
        auto *cover = checker->GetNormalizedType(values.At(graph.ExceptionExit(), variable));
        if (original != entry.types.end()) {
            entry.types.erase(original);
        }
        if (!checker->Relation()->IsIdenticalTo(cover, variable->TsType())) {
            entry.types.emplace_back(variable, cover);
        }
    }
    return entry;
}

checker::Type *NodeChecker::Check(ir::TryStatement *st)
{
    auto *checker = GetChecker();
    auto &state = checker->Analyzer().State();
    std::vector<checker::ObjectType *> exceptions {};
    auto entry = state.SaveFlowFacts();
    auto protectedWrites = state.GetReassignedVariablesInNode(st->Block());

    // A catch may observe any completed prefix of the try, not its normal exit.
    // Conversely the continuation must include the normal try exit itself.
    state.ClearCompletion();
    checker->Analyzer().CheckNode(st->Block());
    std::optional<FlowFacts> normal;
    auto completion = state.TakeCompletion();
    if (completion == CheckerStatus::NO_OPTS) {
        normal = state.SaveFlowFacts();
    }
    auto catchEntry = st->CatchClauses().empty() ? std::optional<FlowFacts>(entry)
                                               : CatchEntryFacts(checker, st->Block(), entry, protectedWrites);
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
        if (!catchEntry.has_value()) {
            checker->Analyzer().CheckUnreachable(catchClause);
            continue;
        }
        auto writes = state.GetReassignedVariablesInNode(catchClause);
        protectedWrites.insert(writes.begin(), writes.end());
        state.RestoreFlowFacts(*catchEntry);
        state.ClearCompletion();
        checker->Analyzer().CheckNode(catchClause);
        auto catchCompletion = state.TakeCompletion();
        completion |= catchCompletion;
        if (catchCompletion == CheckerStatus::NO_OPTS) {
            if (normal.has_value()) {
                state.JoinFlowFacts(*normal);
            }
            normal = state.SaveFlowFacts();
        }
    }

    if (st->HasFinalizer()) {
        // Finally also runs on return, throw, break and continue. Normal exits
        // alone cannot describe its input: kill every possibly written binding
        // in the protected try/catches, including writes on abrupt paths.
        // This is deliberately a conservative cover, not an exception-edge CFG.
        RemoveWrittenFacts(entry, protectedWrites);
        state.RestoreFlowFacts(entry);
        state.ClearCompletion();
        checker->Analyzer().CheckNode(st->FinallyBlock());
        auto finalCompletion = state.TakeCompletion();
        auto finalFacts = state.SaveFlowFacts();
        auto finalWrites = state.GetReassignedVariablesInNode(st->FinallyBlock());
        state.CompleteFinally(st, normal, finalFacts, finalWrites, finalCompletion);
        if (finalCompletion != CheckerStatus::NO_OPTS) {
            checker->Analyzer().AddStatus(finalCompletion);
        } else if (!normal.has_value()) {
            checker->Analyzer().AddStatus(completion);
        }
    } else {
        state.RestoreFlowFacts(normal.value_or(FlowFacts {}));
        if (!normal.has_value()) {
            checker->Analyzer().AddStatus(completion);
        }
    }
    // A completion union is propagated only when no normal edge remains. A throw
    // encountered on just one arm must never erase a reachable normal path.
    return ReturnTypeForStatement(st);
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
        if (analyzer.State().HasNormalContinuation() && declaration->Id()->IsIdentifier() &&
            declaration->Init() != nullptr) {
            RecordInitializedAlias(checker, declaration->Id()->AsIdentifier()->Variable(), declaration->Init());
        }
    }

    return ReturnTypeForStatement(st);
}

checker::Type *NodeChecker::Check(ir::WhileStatement *st)
{
    auto *checker = GetChecker();
    checker::ScopeContext scopeCtx(checker, st->Scope());
    auto &analyzer = checker->Analyzer();
    auto &state = analyzer.State();
    LoopFlow flow(checker, *st);
    checker->CheckTruthinessOfType(st->Test());
    bool const testCompletes = state.HasNormalContinuation();
    auto completion = state.TakeCompletion();
    auto known = TryResolveConditionalTestValue(checker, st->Test());
    auto entry = state.SaveFlowFacts();
    if (testCompletes && known != false) {
        if (st->Test() != nullptr) {
            ApplyConditionRefinements(checker, st->Test(), true);
        }
        analyzer.CheckNode(st->Body());
    } else {
        if (st->Test() != nullptr) {
            ApplyDiagnosticConditionRefinements(checker, st->Test(), true);
        }
        analyzer.CheckUnreachable(st->Body());
    }
    auto bodyNormal = testCompletes && known != false ? NormalPath(state) : std::nullopt;
    completion |= state.TakeCompletion();
    (void)state.JoinContinues(st, std::move(bodyNormal));
    state.RestoreFlowFacts(entry);
    if (st->Test() != nullptr) {
        ApplyConditionRefinements(checker, st->Test(), false);
    }
    auto normal = testCompletes && known != true ? std::make_optional(state.SaveFlowFacts()) : std::nullopt;
    CompleteLoop(checker, st, std::move(normal), completion);
    flow.RefineExit();
    return ReturnTypeForStatement(st);
}

checker::Type *NodeChecker::Check(ir::TSArrayType *node)
{
    Checker *checker = GetChecker();
    checker->CheckAnnotations(node);
    checker->Analyzer().CheckNode(node->elementType_);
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
    } else if (checker->IsCheckingSource() && !checker->Relation()->IsSubtypeOf(source, target) &&
               !checker->Relation()->IsIntersectionSubtypeOf(
                   source, EffectiveTypeQuery(checker).GetCastUpperBound(source, target), target)) {
        auto *assertion = expression->Parent();
        bool generated = assertion != nullptr && assertion->OriginalNode() != nullptr;
        if (!generated && !compiler::IsSyntheticIdentifier(expression)) {
            checker->LogDiagnostic(diagnostic::UNCHECKED_CAST, {source, target},
                                   expression->Start());
        }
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
    if (sourceType->IsTypeError() && checker->Analyzer().HasStatus(checker::CheckerStatus::IN_TYPE_INFER)) {
        return expr->SetTsType(checker->GlobalTypeError());
    }
    FORWARD_TYPE_ERROR(checker, sourceType, expr);

    if (!ValueFitsTargetType(expr)) {
        checker->LogError(diagnostic::TOO_LARGE_TO_CAST,
                          {castExpr->AsNumberLiteral()->ToString(), DiagnosticSourceSpelling(expr->TypeAnnotation())},
                          castExpr->Start());
    }
    CheckTypeAssertion(checker, castExpr, sourceType, targetType);

    return expr->SetTsType(targetType);
}

checker::Type *NodeChecker::Check(ir::TSEnumDeclaration *st)
{
    // Some invalid TSEnumDeclaration will not be transformed to class.
    return ReturnTypeForStatement(st);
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
    auto savedContext = checker::SavedCheckerContext(checker, checker::CheckerStatus::IN_INTERFACE, interfaceType);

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
    auto exprType = checker->Analyzer().CheckNode(expr->expr_);

    checker::Type *currentType = exprType;
    if (checker->Relation()->IsSubtypeOf(currentType, checker->GlobalNeverType()))
        return expr->SetTsType(checker->GlobalNeverType());

    //  If the actual [smart] type is definitely 'null' or 'undefined' then probably CTE should be thrown.
    //  Anyway we'll definitely obtain NullPointerError at runtime.
    if (checker->Relation()->IsNullishOnly(currentType)) {
        checker->LogDiagnostic(diagnostic::NULLISH_OPERAND, {"ensure-not-nullish"}, expr->Expr()->Start());

        if (expr->expr_->IsIdentifier()) {
            ES2PANDA_ASSERT(expr->expr_->AsIdentifier()->Variable() != nullptr);
            auto originalType = expr->expr_->AsIdentifier()->Variable()->TsType();
            if (originalType != nullptr) {
                expr->SetTsType(checker->GetNonNullishType(originalType));
            }
        }
    } else if (checker->Relation()->IsDisjointFromNullish(currentType)) {
        checker->LogDiagnostic(diagnostic::NON_NULLISH_OPERAND, {"ensure-not-nullish"}, expr->Expr()->Start());
    }

    if (expr->TsType() == nullptr) {
        expr->SetTsType(checker->GetNonNullishType(exprType));
    }

    // Construction retains an immutable subtraction while declarations are
    // being published. A checked body expression must expose the current normal
    // form: X extends short implies NonNullable<X> = X, without replacing X by
    // short or mutating the deferred operator stored in a type annotation.
    return expr->SetTsType(checker->GetNormalizedType(expr->TsType()));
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
    auto checkerContext = SavedCheckerContext(checker, CheckerStatus::NO_OPTS, checker->Analyzer().State().ContainingClass());

    checker->CheckAnnotations(st);

    if (st->TypeParams() == nullptr) {
        if (st->TypeAnnotation()->TsType() == nullptr) {
            checker->Analyzer().CheckNode(st->TypeAnnotation());
        }
        if ((ir::IsExported(st) || ir::IsDefaultExported(st)) && st->TypeAnnotation()->TsType() != nullptr) {
            CheckExport(checker, st->TypeAnnotation()->TsType());
        }
        return ReturnTypeForStatement(st);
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

    return ReturnTypeForStatement(st);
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
    return expr->SetTsType(checker->CreateArrowType(applied));
}

}  // namespace ark::es2panda::checker

namespace ark::es2panda::checker {
checker::Type *NodeChecker::Check(ir::ForInStatement *st)
{
    ES2PANDA_ASSERT(GetChecker()->IsAnyError());
    return ReturnTypeForStatement(st);
}
}  // namespace ark::es2panda::checker

namespace ark::es2panda::checker {
Type *NodeChecker::Check(ir::ObjectExpression *node)
{
    return CheckObjectExpression(GetChecker(), node);
}

VerifiedType SemanticAnalyzer::CheckNode(ir::AstNode *node)
{
    auto *type = NodeChecker(checker_, catchParamStack_).Check(node);
    bool const evaluated = node->IsExpression() && !node->AsExpression()->IsTypeNode() &&
                           !node->IsParameterExpression() &&
                           (!node->IsIdentifier() || node->AsIdentifier()->IsReference());
    // A callee can denote a synthetic declaration group. Only its selected
    // call result is a value; source-value judgments do not admit these groups.
    if (evaluated && type != nullptr && !type->IsMethodType() && !type->IsExtensionFuncHelperType() &&
        checker_->Relation()->IsSubtypeOf(type, checker_->GlobalNeverType()) &&
        !ContainsTypeError(type)) {
        // LEGACY completion encoding: MEET_THROW covers a non-returning
        // expression too. It proves no normal edge, not a precise exception
        // effect. Catch-prefix analysis must remain conservative.
        AddStatus(CheckerStatus::MEET_THROW);
    }
    return {node, type};
}

bool SemanticAnalyzer::IsCheckingUnreachable() const
{
    auto *signature = state_.ContainingSignature();
    auto *function = signature != nullptr ? signature->Function() : nullptr;
    return !diagnosticBodies_.empty() && diagnosticBodies_.back() == function;
}

void SemanticAnalyzer::CheckUnreachable(ir::AstNode *node, std::function<void()> check)
{
    if (diagnosticChecks_ != nullptr) {
        diagnosticChecks_->Schedule(node, std::move(check));
    } else {
        auto saved = state_;
        CheckDiagnosticNow(node, check);
        state_ = std::move(saved);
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

void SemanticAnalyzer::CheckDiagnosticNow(ir::AstNode *node, std::function<void()> const &check)
{
    // The caller owns this disposable context. A queued visit already has its
    // own snapshot; cloning it again would double retained fact-map storage.
    auto *signature = state_.ContainingSignature();
    diagnosticBodies_.push_back(signature != nullptr ? signature->Function() : nullptr);
    state_.ClearCompletion();
    if (check) {
        check();
    } else {
        CheckNode(node);
    }
    // A dead sibling declarator can finish after its enclosing declaration
    // statement was visited. Consume any original trailing-block fallback using
    // that actual statement owner, just as for a deferred whole statement.
    auto *statement = node->IsVariableDeclarator() && node->Parent() != nullptr &&
                              node->Parent()->IsVariableDeclaration()
                          ? node->Parent()
                          : node;
    if (statement->IsStatement() && statement->Parent() != nullptr && statement->Parent()->IsBlockStatement()) {
        CheckTransferredTrailingBlock(checker_, statement->Parent()->AsBlockStatement(), statement->AsStatement());
    }
    diagnosticBodies_.pop_back();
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
