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

#include "checker/checker.h"

#include "checker/constantOperations.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "generated/diagnostic.h"
#include "generated/keywords.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classProperty.h"
#include "ir/ets/typeReference.h"
#include "ir/expression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/templateLiteral.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/module/importDeclaration.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsAsExpression.h"
#include "libarkbase/utils/small_vector.h"
#include "parser/program/program.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

namespace ark::es2panda::checker {

using Rank = lexer::Number::TypeRank;

static Rank NumericRank(const Type *type)
{
    if (!type->IsPrimitiveType()) {
        return Rank::INVALID;
    }
    switch (Checker::TypeKind(type)) {
        case TypeFlag::BYTE:
            return Rank::INT8;
        case TypeFlag::SHORT:
            return Rank::INT16;
        case TypeFlag::INT:
            return Rank::INT32;
        case TypeFlag::LONG:
            return Rank::INT64;
        case TypeFlag::FLOAT:
            return Rank::FLOAT;
        case TypeFlag::DOUBLE:
            return Rank::DOUBLE;
        default:
            return Rank::INVALID;
    }
}

std::optional<lexer::Number> ConvertNumber(const Checker *checker, const lexer::Number &value, const Type *target)
{
    return constant::Convert(value, NumericRank(checker->MaybeUnboxType(target)));
}

static std::optional<constant::Value> WithType(const Checker *checker, const Type *type, constant::Value value)
{
    if (type == nullptr || type->IsTypeError()) {
        return std::nullopt;
    }
    if (auto *number = std::get_if<lexer::Number>(&value)) {
        return ConvertNumber(checker, *number, type);
    }
    auto *unboxed = checker->MaybeUnboxType(type);
    if ((std::holds_alternative<bool>(value) && unboxed->IsBooleanType()) ||
        (std::holds_alternative<char16_t>(value) && unboxed->IsCharType()) ||
        (std::holds_alternative<util::StringView>(value) && type->IsStringType()) ||
        (std::holds_alternative<constant::Null>(value) && type->IsNullType()) ||
        (std::holds_alternative<constant::Undefined>(value) && type->IsUndefinedType()) ||
        (std::holds_alternative<constant::BigInt>(value) && type->IsBigIntType())) {
        return value;
    }
    return std::nullopt;
}

std::optional<constant::Value> Checker::ConstantValue(const ir::Expression *expr) const
{
    if (expr->IsLiteral()) {
        auto value = constant::FromLiteral(expr);
        if (!value || expr->TsType() == nullptr || !expr->IsNumberLiteral()) {
            return value;
        }
        auto typed = WithType(this, expr->TsType(), *value);
        return typed ? typed : value;
    }
    auto it = constants_.find(expr);
    if (it == constants_.end()) {
        return std::nullopt;
    }
    return it->second;
}

std::optional<lexer::Number> Checker::ConstantNumber(const ir::Expression *expr) const
{
    auto value = ConstantValue(expr);
    if (!value || !std::holds_alternative<lexer::Number>(*value)) {
        return std::nullopt;
    }
    return std::get<lexer::Number>(*value);
}

bool Checker::CanNarrowConstant(const ir::Expression *expr, const Type *target) const
{
    if (!expr->IsIdentifier() || expr->Parent() == nullptr) {
        return false;
    }
    auto *parent = expr->Parent();
    if (!parent->IsVariableDeclarator() && !parent->IsAssignmentExpression() && !parent->IsArrayExpression() &&
        !parent->IsClassProperty()) {
        return false;
    }
    auto *type = MaybeUnboxType(target);
    if (!type->IsByteType() && !type->IsShortType() && !type->IsIntType()) {
        return false;
    }
    auto number = ConstantNumber(expr);
    return number && number->IsInteger() && ConvertNumber(this, *number, target).has_value();
}

void Checker::ForgetConstant(const ir::Expression *expr)
{
    constants_.erase(expr);
}

// Follow only an earlier, immutable local. A field or a module read may trigger initialization.
static const ir::Expression *LocalInitializer(const ir::Identifier *use)
{
    auto *var = FindLexicalBinding(use);
    if (var == nullptr || var->Declaration() == nullptr || !var->Declaration()->IsConstDecl() ||
        var->GetScope() == nullptr) {
        return nullptr;
    }
    auto *owner = var->GetScope()->Node();
    if (owner == nullptr || (!owner->IsBlockStatement() && !owner->IsScriptFunction())) {
        return nullptr;
    }
    auto *binding = var->Declaration()->Node();
    if (binding == nullptr || binding->Parent() == nullptr || !binding->Parent()->IsVariableDeclarator()) {
        return nullptr;
    }
    auto *decl = binding->Parent()->AsVariableDeclarator();
    if (decl->End().Program() == nullptr || decl->End().Program() != use->Start().Program() ||
        decl->End().index > use->Start().index) {
        return nullptr;
    }
    return decl->Init();
}

template <typename Read>
static constant::Evaluation EvaluateOperation(ArenaAllocator *allocator, const ir::Expression *expr, const Read &lookup)
{
    // An unreachable arm is checked for diagnostics, but may have no value or type.
    if (expr->IsConditionalExpression()) {
        auto *conditional = expr->AsConditionalExpression();
        if (conditional->Consequent()->IsBrokenExpression() || conditional->Alternate()->IsBrokenExpression()) {
            return {};
        }
        auto test = lookup(conditional->Test());
        if (!test) {
            return {};
        }
        return {lookup(constant::Truthy(*test) ? conditional->Consequent() : conditional->Alternate())};
    }
    SmallVector<constant::Value, 2U> operands;
    auto read = [&](const ir::Expression *operand) {
        auto value = lookup(operand);
        if (!value) {
            return false;
        }
        operands.push_back(*value);
        return true;
    };
    if (expr->IsBinaryExpression()) {
        auto *binary = expr->AsBinaryExpression();
        if (!read(binary->Left())) {
            return {};
        }
        if (binary->IsLogical()) {
            auto const &left = operands.front();
            auto op = binary->OperatorType();
            bool const useRight = op == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING
                                      ? std::holds_alternative<constant::Null>(left) ||
                                            std::holds_alternative<constant::Undefined>(left)
                                      : constant::Truthy(left) == (op == lexer::TokenType::PUNCTUATOR_LOGICAL_AND);
            return {useRight ? lookup(binary->Right()) : left};
        }
        if (!read(binary->Right())) {
            return {};
        }
    } else if (expr->IsUnaryExpression()) {
        if (!read(expr->AsUnaryExpression()->Argument())) {
            return {};
        }
    } else {
        for (auto *part : expr->AsTemplateLiteral()->Expressions()) {
            if (!read(part)) {
                return {};
            }
        }
    }
    return constant::Evaluate(allocator, expr, {operands.data(), operands.size()});
}

static const ir::TypeNode *DeclaredType(const ir::Expression *expr);
static std::optional<lexer::Number> DeclaredNumber(Checker *checker, const lexer::Number &number,
                                                    lexer::TokenType type, const lexer::SourcePosition &position);

void Checker::CheckConstant(ir::Expression *expr)
{
    if (expr->IsNumberLiteral()) {
        if (auto *declared = DeclaredType(expr)) {
            DeclaredNumber(this, expr->AsNumberLiteral()->Number(), declared->BoundBuiltin(), declared->Start());
        }
        return;
    }
    std::optional<constant::Value> value;
    if (expr->IsIdentifier()) {
        auto *init = LocalInitializer(expr->AsIdentifier());
        if (init == nullptr) {
            return;
        }
        value = ConstantValue(init);
    } else if (expr->IsTSAsExpression()) {
        value = ConstantValue(expr->AsTSAsExpression()->Expr());
        if (!value || !std::holds_alternative<lexer::Number>(*value)) {
            return;
        }
    } else if (expr->IsBinaryExpression() || expr->IsUnaryExpression() || expr->IsConditionalExpression() ||
               expr->IsTemplateLiteral()) {
        if (constants_.count(expr) != 0) {
            return;
        }
        auto result = EvaluateOperation(Allocator(), expr, [this](const auto *operand) { return ConstantValue(operand); });
        if (result.error != nullptr) {
            LogError(*result.error, {}, expr->Start());
            expr->SetTsType(GlobalTypeError());
            return;
        }
        value = result.value;
    } else {
        return;
    }
    if (!value) {
        return;
    }
    // The operator has already selected its width. Only now can the result receive context.
    if (auto *number = std::get_if<lexer::Number>(&*value)) {
        auto *declared = DeclaredType(expr);
        if (declared != nullptr && !DeclaredNumber(this, *number, declared->BoundBuiltin(), declared->Start())) {
            return;
        }
        auto *expected = ExpectedType(expr);
        auto *parent = expr->Parent();
        bool const assignment = declared != nullptr || (parent != nullptr && parent->IsAssignmentExpression());
        bool const explicitCast = parent != nullptr && parent->IsTSAsExpression();
        if (expected != nullptr && !explicitCast && !expr->IsIdentifier() && (!assignment || !number->IsReal())) {
            if (auto *preferred = PreferredNumberType(this, *number, expected, expr->Start())) {
                expr->SetTsType(preferred);
            }
        }
    }
    if (auto typed = WithType(this, expr->TsType(), *value)) {
        constants_.insert_or_assign(expr, *typed);
    }
}

static lexer::TokenType TypeSpelling(const ir::TypeNode *type)
{
    if (type == nullptr || !type->IsTypeReference() || type->AsTypeReference()->IsQualified() ||
        type->AsTypeReference()->TypeArguments() != nullptr) {
        return lexer::TokenType::LITERAL_IDENT;
    }
    return lexer::ClassifyIdentifier(type->AsTypeReference()->TargetName()->Name().Utf8()).keyword;
}

constant::EnumBindings::EnumBindings(const parser::Program *program)
{
    auto addRoot = [this](const parser::Program *target) {
        if (target != nullptr && target->HasModuleDeclaration()) {
            auto path = target->ModuleName();
            imports_.insert(path.substr(0, path.find('.')));
        }
    };
    addRoot(program);
    for (auto *stmt : program->Ast()->Statements()) {
        if (!stmt->IsImportDeclaration()) {
            continue;
        }
        auto *import = stmt->AsImportDeclaration();
        if (import->IsModuleImport()) {
            addRoot(import->Target());
            continue;
        }
        for (auto *spec : import->Specifiers()) {
            if (auto *local = ir::ImportBinding(spec)) {
                imports_.insert(local->Name().Utf8());
            }
        }
    }
}

lexer::TokenType constant::EnumBindings::Builtin(const ir::TypeNode *type, const varbinder::Scope *scope) const
{
    using TT = lexer::TokenType;
    auto kind = TypeSpelling(type);
    if (kind == TT::LITERAL_IDENT || scope == nullptr) {
        return TT::LITERAL_IDENT;
    }
    auto *id = type->AsTypeReference()->TargetName();
    if (id->LookupOrigin() == ir::Identifier::Lookup::PRELUDE) {
        return kind;
    }
    return scope->FindLexical(id).variable == nullptr && imports_.count(id->Name().Utf8()) == 0 ? kind
                                                                                               : TT::LITERAL_IDENT;
}

static lexer::TokenType DependencyBuiltin(const ir::TypeNode *type)
{
    if (type == nullptr || !type->IsTypeReference() || type->AsTypeReference()->IsQualified() ||
        type->AsTypeReference()->TypeArguments() != nullptr) {
        return lexer::TokenType::LITERAL_IDENT;
    }
    auto *var = FindLexicalBinding(type->AsTypeReference()->TargetName());
    auto *decl = var == nullptr ? nullptr : var->Declaration();
    return decl != nullptr && decl->IsIntrinsicTypeDecl() ? decl->AsIntrinsicTypeDecl()->Builtin()
                                                         : lexer::TokenType::LITERAL_IDENT;
}

static Rank NumericRank(lexer::TokenType kind)
{
    using TT = lexer::TokenType;
    switch (kind) {
        case TT::KEYW_BYTE:
            return Rank::INT8;
        case TT::KEYW_SHORT:
            return Rank::INT16;
        case TT::KEYW_INT:
            return Rank::INT32;
        case TT::KEYW_LONG:
            return Rank::INT64;
        case TT::KEYW_FLOAT:
            return Rank::FLOAT;
        case TT::KEYW_DOUBLE:
        case TT::KEYW_NUMBER:
            return Rank::DOUBLE;
        default:
            return Rank::INVALID;
    }
}

static const ir::TypeNode *DeclaredType(const ir::Expression *expr)
{
    auto *parent = expr->Parent();
    if (parent == nullptr) {
        return nullptr;
    }
    if (parent->IsClassProperty() && parent->AsClassProperty()->Value() == expr) {
        return parent->AsClassProperty()->TypeAnnotation();
    }
    if (parent->IsVariableDeclarator() && parent->AsVariableDeclarator()->Init() == expr) {
        return parent->AsVariableDeclarator()->TypeAnnotation();
    }
    return nullptr;
}

static std::optional<lexer::Number> DeclaredNumber(Checker *checker, const lexer::Number &number,
                                                    lexer::TokenType type, const lexer::SourcePosition &position)
{
    auto rank = NumericRank(type);
    if (rank == Rank::INVALID || (rank >= Rank::FLOAT && number.IsReal())) {
        return number;
    }
    if (number.IsInteger() && ((rank == Rank::DOUBLE && !number.IntegerFitsFloating<double>()) ||
                                (rank == Rank::FLOAT && !number.IntegerFitsFloating<float>()))) {
        checker->LogError(diagnostic::UNREPRESENTABLE_NUMERIC_CONSTANT, {}, position);
        return std::nullopt;
    }
    auto result = constant::Convert(number, rank);
    if (!result) {
        checker->LogError(number.IsReal() ? diagnostic::INVALID_FLOAT_CONSTANT_CONVERSION
                                          : diagnostic::UNREPRESENTABLE_NUMERIC_CONSTANT,
                          {}, position);
    }
    return result;
}

static bool IsOperation(const ir::Expression *expr)
{
    return expr->IsBinaryExpression() || expr->IsUnaryExpression() || expr->IsConditionalExpression() ||
           expr->IsTemplateLiteral();
}

static bool CanBeConstant(const ir::Expression *expr)
{
    return expr->IsLiteral() || expr->IsIdentifier() || expr->IsTSAsExpression() || IsOperation(expr);
}

template <typename Read, typename Resolve>
static constant::Evaluation EvaluateSyntax(Checker *checker, const ir::Expression *expr, const Read &read,
                                           const Resolve &resolve)
{
    if (IsOperation(expr)) {
        return EvaluateOperation(checker->Allocator(), expr, read);
    }
    if (expr->IsTSAsExpression()) {
        auto *cast = expr->AsTSAsExpression();
        auto operand = read(cast->Expr());
        if (operand && std::holds_alternative<lexer::Number>(*operand)) {
            return {constant::Convert(std::get<lexer::Number>(*operand), NumericRank(resolve(cast->TypeAnnotation())))};
        }
        return {};
    }
    return {read(expr)};
}

// Enum signatures precede binding. A name read needs a real binding and stays in the constructor.
static std::optional<constant::Value> ClosedValue(Checker *checker, const ir::Expression *expr, bool &invalid,
                                                   const constant::EnumBindings &bindings)
{
    if (!IsOperation(expr) && !expr->IsTSAsExpression()) {
        return constant::FromLiteral(expr);
    }
    // Keep only the preceding result on long left-associated chains. The evaluator
    // still decides whether the right operand or a conditional arm is needed.
    auto *step = expr;
    while (step->IsBinaryExpression() && step->AsBinaryExpression()->Left()->IsBinaryExpression()) {
        step = step->AsBinaryExpression()->Left();
    }
    const ir::Expression *previous = nullptr;
    std::optional<constant::Value> value;
    for (;;) {
        auto read = [&](const auto *part) {
            return part == previous ? value : ClosedValue(checker, part, invalid, bindings);
        };
        auto result = EvaluateSyntax(checker, step, read, [&bindings](const auto *type) {
            return bindings.Builtin(type, ir::EnclosingScope(type));
        });
        if (result.error != nullptr) {
            checker->LogError(*result.error, {}, step->Start());
            invalid = true;
        }
        if (step == expr) {
            return result.value;
        }
        value = result.value;
        previous = step;
        step = step->Parent()->AsBinaryExpression();
    }
}

bool Checker::PrepareEnumValue(const ir::Expression *expr, lexer::TokenType base,
                               const constant::EnumBindings &bindings)
{
    bool invalid = false;
    auto value = ClosedValue(this, expr, invalid, bindings);
    if (!value) {
        return !invalid;
    }
    if (auto *number = std::get_if<lexer::Number>(&*value); number && number->IsInteger()) {
        // Check the integer range without widening the next successor. The enum checks
        // membership in its base type at each initializer, including floating-point values.
        if (!DeclaredNumber(this, *number, base, expr->Start())) {
            return false;
        }
    }
    if (!expr->IsLiteral()) {
        constants_.emplace(expr, *value);
    }
    return true;
}

void constant::Checks::ObserveDependency(ir::AstNode *node)
{
    if (!node->IsExpression()) {
        return;
    }
    auto *expr = node->AsExpression();
    if (expr->IsBinaryExpression()) {
        auto *binary = expr->AsBinaryExpression();
        if (!CanBeConstant(binary->Left()) || (!binary->IsLogical() && !CanBeConstant(binary->Right()))) {
            return;
        }
    } else if (expr->IsUnaryExpression()) {
        if (!CanBeConstant(expr->AsUnaryExpression()->Argument())) {
            return;
        }
    } else if (expr->IsTSAsExpression()) {
        auto *cast = expr->AsTSAsExpression();
        if (!CanBeConstant(cast->Expr()) || NumericRank(TypeSpelling(cast->TypeAnnotation())) == Rank::INVALID) {
            return;
        }
    } else if (expr->IsConditionalExpression()) {
        if (!CanBeConstant(expr->AsConditionalExpression()->Test())) {
            return;
        }
    } else if (!expr->IsTemplateLiteral()) {
        if (!expr->IsIdentifier() && !expr->IsNumberLiteral()) {
            return;
        }
        // A literal can be read directly unless a declaration converts it.
        // A local alias needs its value recorded for subsequent references.
        auto *parent = expr->Parent();
        bool const alias = expr->IsIdentifier() && parent != nullptr && parent->IsVariableDeclarator() &&
                           parent->AsVariableDeclarator()->Init() == expr;
        if (!alias && NumericRank(TypeSpelling(DeclaredType(expr))) == Rank::INVALID) {
            return;
        }
    }
    expressions.push_back(expr);
}

// An imported function does not require full type checking. Only inspect literal operations,
// explicit primitive conversions and earlier local constants in the completed binding scopes.
class DependencyConstants {
public:
    explicit DependencyConstants(Checker *checker) : checker_(checker) {}

    std::optional<constant::Value> Read(const ir::Expression *expr) const
    {
        if (expr->IsIdentifier()) {
            expr = LocalInitializer(expr->AsIdentifier());
            if (expr == nullptr) {
                return std::nullopt;
            }
        }
        auto it = values_.find(expr);
        if (it != values_.end()) {
            return it->second;
        }
        return constant::FromLiteral(expr);
    }

    void Check(const ir::Expression *expr)
    {
        auto result = EvaluateSyntax(checker_, expr, [this](const auto *part) { return Read(part); },
                                     DependencyBuiltin);
        if (result.error != nullptr) {
            checker_->LogError(*result.error, {}, expr->Start());
        }
        auto &value = result.value;
        if (!value) {
            return;
        }
        if (auto *number = std::get_if<lexer::Number>(&*value)) {
            if (auto *declared = DeclaredType(expr)) {
                auto converted =
                    DeclaredNumber(checker_, *number, DependencyBuiltin(declared), declared->Start());
                if (!converted) {
                    return;
                }
                *number = *converted;
            }
        }
        values_.emplace(expr, *value);
    }

private:
    Checker *checker_;
    std::unordered_map<const ir::Expression *, constant::Value> values_;
};

void Checker::ValidateDependencyConstants(parser::Program *program)
{
    auto pending = constantChecks_.extract(program);
    if (pending.empty()) {
        return;
    }
    auto &checks = pending.mapped();
    DependencyConstants dependency(this);
    for (auto *expr : checks.expressions) {
        dependency.Check(expr);
    }
}

}  // namespace ark::es2panda::checker
