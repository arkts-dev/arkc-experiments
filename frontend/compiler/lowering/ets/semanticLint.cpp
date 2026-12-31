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

#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/conditionFacts.h"
#include "checker/declarations.h"
#include "checker/queryCacheScope.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureMatch.h"
#include "checker/typeNarrowing.h"
#include "checker/typePrinter.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/semanticLint.h"
#include "compiler/lowering/util.h"
#include "generated/diagnostic.h"
#include "generated/signatures.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classProperty.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/property.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/module/importDeclaration.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/chainExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/classDeclaration.h"
#include "ir/statements/doWhileStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/ifStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/statements/whileStatement.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/visitor/IterateAstVisitor.h"
#include "lexer/token/token.h"
#include "parser/program/program.h"
#include "util/helpers.h"
#include "varbinder/binder.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <unordered_map>
#include <unordered_set>

namespace ark::es2panda::compiler {

static void WarnAboutTruthiness(checker::Checker *checker, ir::Expression *test)
{
    if (test == nullptr || test->TsType() == nullptr || test->TsType()->IsTypeError() ||
        checker->Relation()->IsSubtypeOf(test->TsType(), checker->GlobalBooleanBuiltinType())) {
        return;
    }
    // A presence test is unambiguous when only undefined can take the false branch.
    checker::QueryCacheScope proof;
    auto *falsy = checker::NarrowByTruthiness(checker, test->TsType(), false);
    if (!falsy->IsNeverType() && checker->Relation()->IsSubtypeOf(falsy, checker->GlobalUndefinedType()) &&
        proof.IsComplete()) {
        return;
    }
    checker->LogDiagnostic(diagnostic::LINT_TRUTHINESS, test->Start());
}

static checker::Type const *NumericType(checker::Checker *checker, checker::Type const *type)
{
    if (type == nullptr || type->IsTypeError()) {
        return nullptr;
    }
    auto const *bound = checker->Relation()->GetConversionBound(type);
    if (bound == nullptr) {
        return nullptr;
    }
    if (bound->IsNumericEnumType()) {
        bound = bound->AsEnumType()->Underlying();
    }
    auto *primitive = checker->MaybeUnboxType(bound);
    return primitive->HasTypeFlag(checker::TypeFlag::NUMERIC) ? primitive : nullptr;
}

static bool IsFloatingOperand(checker::Checker *checker, const ir::Expression *operand)
{
    auto *type = NumericType(checker, operand->TsType());
    return type != nullptr && type->HasTypeFlag(checker::TypeFlag::FLOATING_POINT);
}

static bool MayLosePrecision(const checker::Checker *checker, const ir::Expression *operand,
                             const checker::Type *source, const checker::Type *target)
{
    if (!checker::MayLosePrecision(source, target)) {
        return false;
    }
    if (auto number = checker->ConstantNumber(operand); number && number->IsInteger()) {
        return target->IsFloatType() ? !number->IntegerFitsFloating<float>() : !number->IntegerFitsFloating<double>();
    }
    return true;
}

static void WarnAboutNumericConversion(checker::Checker *checker, const ir::Expression *operand,
                                       const checker::Type *source, const checker::Type *operation)
{
    if (MayLosePrecision(checker, operand, source, operation)) {
        checker->LogDiagnostic(diagnostic::LINT_NUMERIC_PRECISION, {operation}, operand->Start());
    }
}

template <class Expression>
static void CheckNumericOperation(checker::Checker *checker, Expression const *expr)
{
    auto *operation = NumericType(checker, expr->OperationType());
    if (operation != nullptr && operation->HasTypeFlag(checker::TypeFlag::FLOATING_POINT)) {
        for (auto *operand : {expr->Left(), expr->Right()}) {
            WarnAboutNumericConversion(checker, operand, NumericType(checker, operand->TsType()), operation);
        }
    }
}

static void CheckBitwiseConversion(checker::Checker *checker, const ir::Expression *operation, lexer::TokenType token,
                                   const ir::Expression *left, const ir::Expression *right = nullptr)
{
    auto *type = operation->TsType();
    if (type == nullptr || type->IsTypeError() ||
        !(lexer::Token::IsBitwiseOperator(token) || lexer::Token::IsShiftOperator(token))) {
        return;
    }
    if (IsFloatingOperand(checker, left) || (right != nullptr && IsFloatingOperand(checker, right))) {
        checker->LogDiagnostic(diagnostic::LINT_FLOATING_POINT_BITWISE, operation->Start());
    }
}

namespace {

static bool IsRedundantCast(checker::Checker *checker, const ir::Expression *operand, const checker::Type *target)
{
    const auto *source = operand->TsType();
    while (operand->IsChainExpression()) {
        operand = operand->AsChainExpression()->GetExpression();
    }
    // Literal casts have their own typing rules. The cast target can also
    // influence the type of a lambda or conditional expression.
    if (operand->IsLiteral() || operand->IsTemplateLiteral() || operand->IsArrayExpression() ||
        operand->IsObjectExpression() || operand->IsArrowFunctionExpression() || operand->IsConditionalExpression()) {
        return false;
    }

    checker::QueryCacheScope proof;
    return checker->Relation()->IsIdenticalTo(source, target) && proof.IsComplete();
}

static bool EarlierOverloadCovers(checker::Checker *checker, checker::Signature const *earlier,
                                  checker::Signature const *later)
{
    // An external caller can select the later overload if the earlier one is less visible.
    if (earlier->ProtectionFlag() > later->ProtectionFlag() || earlier->HasTypeError() ||
        earlier->HasSignatureFlag(checker::SignatureFlags::GETTER_OR_SETTER) ||
        earlier->MinArgCount() > later->MinArgCount() || (later->HasRestParameter() && !earlier->HasRestParameter())) {
        return false;
    }

    // One extra argument covers an array rest, but cannot prove coverage of a tuple rest.
    auto hasTupleRest = [](checker::Signature const *signature) {
        auto *rest = signature->RestVar();
        return rest != nullptr && !util::Helpers::IsArrayType(rest->TsType());
    };
    checker::QueryCacheScope proof;
    if (hasTupleRest(earlier) || hasTupleRest(later) || earlier->TypeParams().size() != later->TypeParams().size() ||
        (!later->TypeParams().empty() && !checker::SameTypeParameterBounds(checker, earlier, later))) {
        return false;
    }

    auto count = later->HasRestParameter() ? std::max(earlier->ArgCount(), later->ArgCount()) + 1U : later->ArgCount();
    for (size_t i = 0; i < count; ++i) {
        auto *source = checker::GetCallParameterType(checker, later, i, false);
        auto *target = checker::GetCallParameterType(checker, earlier, i, false);
        if (source == nullptr || target == nullptr || !checker->Relation()->IsAssignableTo(source, target)) {
            return false;
        }
    }
    return proof.IsComplete();
}

static void SuggestFinal(checker::Checker *checker, parser::Program *program)
{
    std::unordered_set<const ir::AstNode *> extended;
    std::unordered_set<const ir::ScriptFunction *> overridden;
    program->Ast()->IterateRecursively([&](const ir::AstNode *child) {
        if (child->IsClassDefinition()) {
            auto *type = child->AsClassDefinition()->TsType();
            if (type != nullptr && type->IsObjectType()) {
                if (auto *base = type->AsObjectType()->SuperType()) {
                    extended.insert(base->GetDeclNode());
                }
            }
        } else if (child->IsMethodDefinition()) {
            auto bases = checker->OverriddenMethods(child->AsMethodDefinition()->Function());
            overridden.insert(bases.begin(), bases.end());
        }
    });

    auto *defaultExport = varbinder::Binder::FindDefaultExport(program);
    program->Ast()->IterateRecursively([&](const ir::AstNode *decl) {
        if (!decl->IsClassDeclaration()) {
            return;
        }
        auto *cls = decl->AsClassDeclaration()->Definition();
        if (cls->IsGlobal() || (defaultExport != nullptr && defaultExport == cls->Ident()->Variable()) ||
            ir::IsExported(decl) || ir::IsDefaultExported(decl) || ir::HasExportAlias(decl) ||
            cls->HasAnyModifier(ir::ModifierFlags::FINAL | ir::ModifierFlags::STATIC | ir::ModifierFlags::DECLARE)) {
            return;
        }
        if (!cls->HasAnyModifier(ir::ModifierFlags::ABSTRACT) && extended.count(cls) == 0) {
            checker->LogDiagnostic(diagnostic::LINT_SUGGEST_FINAL_CLASS, cls->Ident()->Start());
        }
        for (auto *member : cls->Body()) {
            if (!member->IsMethodDefinition() ||
                member->HasAnyModifier(ir::ModifierFlags::STATIC | ir::ModifierFlags::PRIVATE |
                                       ir::ModifierFlags::ABSTRACT | ir::ModifierFlags::FINAL)) {
                continue;
            }
            auto *method = member->AsMethodDefinition();
            auto *function = method->Function();
            if (!method->IsConstructor() && !function->IsSynthetic() && overridden.count(function) == 0) {
                checker->LogDiagnostic(diagnostic::LINT_SUGGEST_FINAL_METHOD, method->Id()->Start());
            }
        }
    });
}

static void CheckOverloadOrder(checker::Checker *checker, ir::MethodDefinition *method)
{
    auto *type = method->TsType();
    if (method->Overloads().empty() || type == nullptr || !type->IsMethodType()) {
        return;
    }
    auto const &signatures = type->AsMethodType()->CallSignatures();
    for (auto later = signatures.begin(); later != signatures.end(); ++later) {
        if ((*later)->HasTypeError() || (*later)->HasSignatureFlag(checker::SignatureFlags::GETTER_OR_SETTER)) {
            continue;
        }
        auto earlier = std::find_if(signatures.begin(), later,
                                    [&](auto *candidate) { return EarlierOverloadCovers(checker, candidate, *later); });
        if (earlier != later) {
            auto params = checker::TypePrinter::ForDiagnostic([&](auto &printer) {
                return util::DiagnosticMessageParams {printer.Render(*later), printer.Render(*earlier)};
            });
            checker->LogDiagnostic(diagnostic::LINT_UNREACHABLE_OVERLOAD, params, (*later)->Function()->Id()->Start());
        }
    }
}

static void CheckRecursiveAccessor(checker::Checker *checker, ir::MemberExpression const *member)
{
    auto const *access = member->Accessors();
    if (access == nullptr) {
        return;
    }
    auto const *function = util::Helpers::GetContainingFunction(member);
    if (function == nullptr || !function->IsGetterOrSetter()) {
        return;
    }
    // A compound update can invoke both accessors. Only one can be the enclosing function.
    auto const *selected = function->IsGetter() ? access->Getter() : access->Setter();
    if (selected != nullptr && selected->Function() == function &&
        (selected->HasSignatureFlag(checker::SignatureFlags::STATIC) || checker::IsInstanceThis(member->Object()))) {
        checker->LogDiagnostic(function->IsGetter() ? diagnostic::LINT_RECURSIVE_GETTER
                                                    : diagnostic::LINT_RECURSIVE_SETTER,
                               member->Property()->Start());
    }
}

// Check written modifiers before interface properties become accessors and
// the checker propagates the base field's initialization policy to overrides.
class DeclarationLintVisitor final : public ir::visitor::IterateAstVisitor {
public:
    explicit DeclarationLintVisitor(checker::Checker *checker) : checker_(checker) {}

    void VisitClassProperty(ir::ClassProperty *node) override
    {
        if (node->HasAnyModifier(ir::ModifierFlags::DEFINITE) &&
            !(node->Parent()->IsClassDefinition() && node->Parent()->AsClassDefinition()->IsLiteralClass())) {
            checker_->LogDiagnostic(diagnostic::LINT_LATE_INITIALIZATION, node->Key()->Start());
        }
        Iterate(node);
    }

    void VisitMethodDefinition(ir::MethodDefinition *node) override
    {
        if (node->IsGetter() && node->Parent()->IsTSInterfaceBody() &&
            node->HasAnyModifier(ir::ModifierFlags::OPTIONAL)) {
            checker_->LogDiagnostic(diagnostic::LINT_OPTIONAL_INTERFACE_PROPERTY, node->Id()->Start());
        }
        Iterate(node);
    }

private:
    checker::Checker *const checker_;
};

class SemanticLintVisitor final : public ir::visitor::IterateAstVisitor {
public:
    SemanticLintVisitor(checker::Checker *checker, bool checkAliasParameters)
        : checker_(checker), checkAliasParameters_(checkAliasParameters)
    {
    }

    void VisitMethodDefinition(ir::MethodDefinition *node) override
    {
        CheckOverloadOrder(checker_, node);
        Iterate(node);
    }

    void VisitTSTypeAliasDeclaration(ir::TSTypeAliasDeclaration *node) override
    {
        if (!checkAliasParameters_ || node->TypeParams() == nullptr) {
            Iterate(node);
            return;
        }

        auto const &params = node->TypeParams()->Params();
        for (auto *param : params) {
            if (auto *binding = param->Name()->Variable(); binding != nullptr) {
                unusedParameters_.insert(binding);
            }
        }
        // References in constraints and defaults count as uses too.
        Iterate(node);
        for (auto *param : params) {
            auto *name = param->Name();
            if (unusedParameters_.erase(name->Variable()) != 0) {
                checker_->LogDiagnostic(diagnostic::LINT_UNUSED_ALIAS_PARAMETER, {name->Name()}, name->Start());
            }
        }
    }

    void VisitTypeReference(ir::TypeReference *node) override
    {
        if (!unusedParameters_.empty()) {
            unusedParameters_.erase(node->BaseName()->Variable());
        }
        Iterate(node);
    }

    void VisitImportDeclaration(ir::ImportDeclaration *node) override
    {
        if (node->Parent()->IsReExportDeclaration()) {
            return;
        }

        for (auto *specifier : node->Specifiers()) {
            auto *local = ir::ImportBinding(specifier);
            if (local == nullptr || local->Variable() == nullptr || !IsSourceNode(local)) {
                continue;
            }

            auto &imports = node->IsTypeOnly(specifier) ? typeImports_ : imports_;
            auto &previous = imports[local->Name()];
            if (previous != nullptr && previous->Variable() == local->Variable() &&
                previous->Start().Program() == local->Start().Program()) {
                checker_->LogDiagnostic(diagnostic::LINT_DUPLICATE_IMPORT, {local->Name()}, local->Start());
            }
            previous = local;
        }
    }

    void VisitIfStatement(ir::IfStatement *node) override
    {
        VisitCondition(node, node->Test());
    }

    void VisitWhileStatement(ir::WhileStatement *node) override
    {
        VisitCondition(node, node->Test());
    }

    void VisitDoWhileStatement(ir::DoWhileStatement *node) override
    {
        VisitCondition(node, node->Test());
    }

    void VisitForUpdateStatement(ir::ForUpdateStatement *node) override
    {
        VisitCondition(node, node->Test());
    }

    void VisitConditionalExpression(ir::ConditionalExpression *node) override
    {
        VisitCondition(node, node->Test());
    }

    void VisitClassProperty(ir::ClassProperty *node) override
    {
        CheckConversion(node->Value(), node->TsType());
        Iterate(node);
    }

    void VisitMemberExpression(ir::MemberExpression *node) override
    {
        auto *receiver = node->ReceiverType();
        bool const source = IsSourceNode(node);
        if (source && !node->IsComputed()) {
            CheckRecursiveAccessor(checker_, node);
            if (node->Property()->AsIdentifier()->Name().Is(Signatures::AWAIT_SYNC) && receiver != nullptr &&
                receiver->IsObjectType() &&
                receiver->AsObjectType()->GetOriginalBaseType() == checker_->GlobalBuiltinPromiseType()) {
                checker_->LogDiagnostic(diagnostic::LINT_AWAIT_SYNC, node->Start());
            }
        }
        if (source && receiver != nullptr && receiver->IsUnionType() &&
            !node->GetComponentTypeMemberAccessors().empty()) {
            auto *type = node->TsType();
            if (!node->IsComputed() && type != nullptr && type->IsMethodType()) {
                checker_->LogDiagnostic(diagnostic::LINT_UNION_CALL, node->Start());
            } else {
                checker_->LogDiagnostic(diagnostic::LINT_UNION_PROPERTY, node->Start());
            }
        }
        Iterate(node);
    }

    void VisitCallExpression(ir::CallExpression *node) override
    {
        auto *receiver = ir::GetExtensionReceiver(node);
        auto *signature = node->Signature();
        if (receiver != nullptr) {
            CheckConversion(receiver, checker::GetCallParameterType(checker_, signature, 0, false));
        }
        CheckArguments(signature, node->Arguments(), receiver != nullptr || node->Factory() != nullptr);
        Iterate(node);
    }

    void VisitNewClassInstanceExpression(ir::NewClassInstanceExpression *node) override
    {
        auto const &args = node->GetArguments();
        auto *type = node->TsType();
        if (type != nullptr && type->IsArrayType() && args.size() == 2U) {
            CheckConversion(args[1], checker_->GetElementTypeOfArray(type));
        } else {
            CheckArguments(node->Signature(), args);
        }
        Iterate(node);
    }

    void VisitVariableDeclarator(ir::VariableDeclarator *node) override
    {
        auto *binding = node->Id()->Variable();
        if (binding != nullptr) {
            CheckConversion(node->Init(), binding->TsType());
        }
        Iterate(node);
    }

    void VisitReturnStatement(ir::ReturnStatement *node) override
    {
        CheckConversion(node->Argument(), node->ReturnType());
        Iterate(node);
    }

    void VisitProperty(ir::Property *node) override
    {
        if (IsSourceNode(node) && node->Key()->IsStringLiteral() && node->Parent()->IsObjectExpression() &&
            node->Parent()->AsObjectExpression()->MapEntries() == nullptr) {
            checker_->LogDiagnostic(diagnostic::LINT_STRING_PROPERTY_NAME, node->Start());
        }
        CheckConversion(node->Value(), node->TsType());
        Iterate(node);
    }

    void VisitArrayExpression(ir::ArrayExpression *node) override
    {
        auto *type = node->TsType();
        if (type != nullptr && type->IsAnyArrayOrTupleType()) {
            auto *tuple = type->IsTupleType() ? type->AsTupleType() : nullptr;
            auto *element = tuple == nullptr ? checker_->GetElementTypeOfArray(type) : nullptr;
            size_t i = 0;
            for (auto *value : node->Elements()) {
                if (tuple != nullptr && value->IsSpreadElement()) {
                    auto *input = value->AsSpreadElement()->Argument();
                    auto *spread = checker_->NormalizeSpreadType(input->TsType());
                    if (!spread->IsTupleType()) {
                        break;
                    }
                    for (auto *slot : spread->AsTupleType()->GetTupleTypesList()) {
                        if (i >= tuple->GetTupleSize()) {
                            break;
                        }
                        CheckNumericConversion(value, slot, tuple->GetTypeAtIndex(i++));
                    }
                    continue;
                }
                if (tuple != nullptr && i >= tuple->GetTupleSize()) {
                    break;
                }
                CheckConversion(value, tuple == nullptr ? element : tuple->GetTypeAtIndex(i));
                ++i;
            }
        }
        Iterate(node);
    }

    void VisitTSAsExpression(ir::TSAsExpression *node) override
    {
        auto *source = node->Expr()->TsType();
        auto *target = node->TsType();
        if (IsSourceNode(node) && node->OriginalNode() == nullptr && !IsSyntheticIdentifier(node->Expr()) &&
            source != nullptr && target != nullptr && !checker::ContainsTypeError(source) &&
            !checker::ContainsTypeError(target)) {
            if (IsRedundantCast(checker_, node->Expr(), target)) {
                checker_->LogDiagnostic(diagnostic::LINT_REDUNDANT_CAST, node->Start());
            } else if (!source->IsNeverType()) {
                checker::QueryCacheScope proof;
                auto *accepted = checker::NarrowByCast(checker_, source, target);
                if (accepted != nullptr && accepted->IsNeverType() && proof.IsComplete()) {
                    checker_->LogDiagnostic(diagnostic::LINT_IMPOSSIBLE_CAST, {source, target}, node->Start());
                }
            }
        }
        Iterate(node);
    }

    void VisitSwitchStatement(ir::SwitchStatement *node) override
    {
        auto *source = node->Discriminant()->TsType();
        for (auto *clause : node->Cases()) {
            auto *test = clause->Test();
            if (test == nullptr || !IsSourceNode(test) || source == nullptr || test->TsType() == nullptr) {
                continue;
            }
            checker::QueryCacheScope proof;
            auto *match = checker::NarrowByEquality(checker_, source, test->TsType(), false);
            if (match->IsNeverType() && proof.IsComplete()) {
                WarnConstantCondition(test, false);
            }
        }
        Iterate(node);
    }

    void VisitBinaryExpression(ir::BinaryExpression *node) override
    {
        if (IsSourceNode(node)) {
            if ((node->IsEquality() || node->OperatorType() == lexer::TokenType::KEYW_INSTANCEOF) &&
                !IsSyntheticIdentifier(node->Left()) && !IsSyntheticIdentifier(node->Right())) {
                checker::QueryCacheScope proof;
                auto result = checker::GetKnownComparisonResult(checker_, node);
                if (result.has_value() && proof.IsComplete()) {
                    WarnConstantCondition(node, *result);
                } else {
                    CheckTypeofComparison(node);
                }
            } else if (node->IsLogicalExtended()) {
                WarnAboutTruthiness(checker_, node->Left());
            }
            CheckBitwiseConversion(checker_, node, node->OperatorType(), node->Left(), node->Right());
            if (node->IsEquality() || node->IsOrderedComparison()) {
                CheckComparison(node);
            } else if (!node->IsLogical()) {
                CheckNumericOperation(checker_, node);
            }
        }
        Iterate(node);
    }

    void VisitAssignmentExpression(ir::AssignmentExpression *node) override
    {
        if (node->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
            CheckConversion(node->Right(), node->TsType());
        } else if (IsSourceNode(node)) {
            CheckNumericOperation(checker_, node);
            CheckBitwiseConversion(checker_, node, node->OperatorType(), node->Left(), node->Right());
            auto *result = NumericType(checker_, node->OperationType());
            auto *storage = NumericType(checker_, node->Left()->TsType());
            if (result != nullptr && storage != nullptr && !checker_->Relation()->IsAssignableTo(result, storage)) {
                checker_->LogDiagnostic(diagnostic::LINT_NARROWING_ASSIGNMENT, {result, storage}, node->Start());
            }
        }
        Iterate(node);
    }

    void VisitUnaryExpression(ir::UnaryExpression *node) override
    {
        if (IsSourceNode(node)) {
            if (node->OperatorType() == lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK) {
                WarnAboutTruthiness(checker_, node->Argument());
            }
            CheckBitwiseConversion(checker_, node, node->OperatorType(), node->Argument());
        }
        Iterate(node);
    }

private:
    void CheckArguments(checker::Signature const *signature, ArenaVector<ir::Expression *> const &arguments,
                        size_t index = 0)
    {
        if (signature == nullptr) {
            return;
        }
        for (auto *argument : arguments) {
            auto *parameter = checker::GetCallParameterType(checker_, signature, index++, argument->IsSpreadElement());
            CheckConversion(argument, parameter);
        }
    }

    void CheckConversion(ir::Expression *value, checker::Type const *target)
    {
        if (value == nullptr || target == nullptr || value->TsType() == nullptr || !IsSourceNode(value) ||
            value->IsLiteral() || target->IsTypeError()) {
            return;
        }
        if (value->IsConditionalExpression()) {
            for (auto *branch : checker::GetConditionalValueOperands(checker_, value->AsConditionalExpression())) {
                CheckConversion(branch, target);
            }
            return;
        }
        auto *input =
            value->IsSpreadElement() ? value->AsSpreadElement()->GetResolvedSpreadElementType() : value->TsType();
        CheckNumericConversion(value, input, target);
    }

    void CheckNumericConversion(ir::Expression *value, checker::Type const *input, checker::Type const *target)
    {
        auto *source = NumericType(checker_, input);
        if (source == nullptr || (!source->IsLongType() && !source->IsIntType())) {
            return;
        }
        auto *destination = checker_->Relation()->CheckAssignment(input, target).destination;
        WarnAboutNumericConversion(checker_, value, source, NumericType(checker_, destination));
    }

    void CheckComparison(ir::BinaryExpression const *node)
    {
        auto numeric = [this](ir::Expression const *operand) {
            auto *type = operand->TsType();
            auto *bound = type == nullptr ? nullptr : checker_->Relation()->GetConversionBound(type);
            return bound != nullptr && bound->IsEnumType() ? nullptr : NumericType(checker_, type);
        };
        auto *lhs = numeric(node->Left());
        auto *rhs = numeric(node->Right());
        if (MayLosePrecision(checker_, node->Left(), lhs, rhs) || MayLosePrecision(checker_, node->Right(), rhs, lhs)) {
            checker_->LogDiagnostic(diagnostic::LINT_MIXED_NUMERIC_COMPARISON, node->Start());
        }
    }

    void CheckTypeofComparison(const ir::BinaryExpression *node)
    {
        auto comparison = checker::GetTypeofComparison(node);
        if (!comparison.has_value()) {
            return;
        }
        auto *source = const_cast<checker::Type *>(comparison->operand->TsType());
        if (source == nullptr || checker::ContainsTypeError(source)) {
            return;
        }
        checker::QueryCacheScope proof;
        auto *matching = checker::NarrowByTypeof(checker_, source, comparison->tag, true);
        auto *unboxed = checker_->MaybeUnboxType(matching);
        if ((unboxed->HasTypeFlag(checker::TypeFlag::NUMERIC | checker::TypeFlag::CHAR | checker::TypeFlag::BOOLEAN) ||
             matching->IsStringType() || matching->IsBigIntType()) &&
            proof.IsComplete()) {
            checker_->LogDiagnostic(diagnostic::LINT_TYPEOF_COMPARISON, node->Start());
        }
    }

    void WarnConstantCondition(const ir::AstNode *node, bool value)
    {
        checker_->LogDiagnostic(diagnostic::LINT_CONSTANT_CONDITION, {value ? "true" : "false"}, node->Start());
    }

    static bool IsSourceNode(const ir::AstNode *node)
    {
        // The phase already selects emitted programs. A merged package retains
        // source positions from its individual files, including namespace bodies.
        return node->Start().Program() != nullptr && node->Start().index != node->End().index;
    }

    void VisitCondition(ir::AstNode *node, ir::Expression *test)
    {
        if (IsSourceNode(node)) {
            WarnAboutTruthiness(checker_, test);
        }
        Iterate(node);
    }

    checker::Checker *const checker_;
    std::unordered_map<util::StringView, ir::Identifier const *> imports_;
    std::unordered_map<util::StringView, ir::Identifier const *> typeImports_;
    bool const checkAliasParameters_;
    std::unordered_set<varbinder::Variable const *> unusedParameters_;
};

}  // namespace

bool DeclarationLint::PerformForProgram(parser::Program *program)
{
    // Recovery can turn malformed expressions into apparent field declarations.
    if (Options()->IsEtsSemanticLint() && !Options()->IsParseOnly() && !DE()->IsAnyError()) {
        DeclarationLintVisitor visitor(Context()->GetChecker());
        visitor.Iterate(program->Ast());
    }
    return true;
}

bool SemanticLint::PerformForProgram(parser::Program *program)
{
    if (!Options()->IsEtsSemanticLint() || Options()->IsParseOnly()) {
        return true;
    }

    if (!program->IsDeclarationModule() && !DE()->IsAnyError() &&
        Options()->IsWarningEnabled(diagnostic::LINT_SUGGEST_FINAL_CLASS.Id())) {
        SuggestFinal(Context()->GetChecker(), program);
    }
    const bool checkAliases = Options()->IsWarningEnabled(diagnostic::LINT_UNUSED_ALIAS_PARAMETER.Id());
    SemanticLintVisitor visitor(Context()->GetChecker(), checkAliases);
    visitor.Iterate(program->Ast());
    return true;
}

}  // namespace ark::es2panda::compiler
