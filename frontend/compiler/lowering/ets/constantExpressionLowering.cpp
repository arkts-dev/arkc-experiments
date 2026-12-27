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
#include "checker/constantValue.h"
#include "compiler/lowering/util.h"
#include "constantExpressionLowering.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/newMultiDimArrayInstanceExpression.h"
#include "ir/ets/primitiveType.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literal.h"
#include "ir/expressions/literals/bigIntLiteral.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/charLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/templateLiteral.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/typeNode.h"
#include "lexer/token/token.h"
#include "libarkbase/utils/small_vector.h"
#include "util/helpers.h"

#include <cmath>
#include <cstdint>

namespace ark::es2panda::compiler {

static ir::PrimitiveKind TryExtractPrimitiveType(ir::TypeNode *constraint);
template <bool EXPLICIT = false>
static bool CheckCastLiteral(util::DiagnosticEngine *de, ir::TypeNode *constraint, ir::Literal *literal);
template <bool EXPLICIT>
static bool CheckCastNumber(util::DiagnosticEngine *de, ir::TypeNode *constraint, lexer::Number &number);

static ir::PrimitiveKind GetPrimitiveType(const lexer::Number &number)
{
    if (number.IsByte()) {
        return ir::PrimitiveKind::BYTE;
    }
    if (number.IsShort()) {
        return ir::PrimitiveKind::SHORT;
    }
    if (number.IsInt()) {
        return ir::PrimitiveKind::INT;
    }
    if (number.IsLong()) {
        return ir::PrimitiveKind::LONG;
    }
    if (number.IsFloat()) {
        return ir::PrimitiveKind::FLOAT;
    }
    if (number.IsDouble()) {
        return ir::PrimitiveKind::DOUBLE;
    }
    ES2PANDA_UNREACHABLE();
}

// NOTE(recep) To avoid bad accumulator verifier
// NOTE(dkofanov): DAG-collection stage shouldn't modify AST!
static void HandleUndefinedInLogicalExpression(public_lib::Context *context, ir::Expression *node, ir::Expression *init)
{
    if (init == nullptr || !init->IsUndefinedLiteral()) {
        return;
    }

    auto parent = node->Parent();
    if (parent == nullptr || !parent->IsBinaryExpression()) {
        return;
    }

    auto *bexpr = parent->AsBinaryExpression();

    if (!bexpr->IsLogicalExtended()) {
        return;
    }

    if (bexpr->Left() == node || bexpr->Right() == node) {
        auto *undef = util::NodeAllocator::Alloc<ir::UndefinedLiteral>(context->allocator);
        undef->SetTsType(context->GetChecker()->GlobalUndefinedType());
        undef->SetParent(parent);

        if (bexpr->Left() == node) {
            bexpr->SetLeft(undef);
        } else {
            bexpr->SetRight(undef);
        }
    }
}

template <typename T>
static bool TryCastInteger(lexer::Number &number)
{
    if (number.Is<T>()) {
        return true;
    }
    if (number.CanGetValue<T>()) {
        const bool preserveNegativeZero = number.IsNegativeZero();
        number = lexer::Number(number.GetValue<T>());
        if (preserveNegativeZero && number.IsZero()) {
            number.SetNegativeZero(true);
        }
        return true;
    }
    return false;
}

static ir::PrimitiveKind TryExtractPrimitiveType(ir::TypeNode *constraint)
{
    if (constraint->IsPrimitiveType()) {
        return constraint->AsPrimitiveType()->GetPrimitiveType();
    }
    // NOTE(dkofanov): Check for known primitive type alias. Need to consider a 'number'->'double' lowering.
    if (auto typeRef = Cast<ir::TypeReference>(constraint); typeRef != nullptr) {
        if (auto part = typeRef->Part(); part->Name()->IsIdentifier() && (part->Previous() == nullptr)) {
            const static std::map<std::string_view, ir::PrimitiveKind> MAP {
                {"Number", ir::PrimitiveKind::DOUBLE}, {"number", ir::PrimitiveKind::DOUBLE},
                {"Double", ir::PrimitiveKind::DOUBLE}, {"Float", ir::PrimitiveKind::FLOAT},
                {"Long", ir::PrimitiveKind::LONG},     {"Int", ir::PrimitiveKind::INT},
                {"Short", ir::PrimitiveKind::SHORT},   {"Char", ir::PrimitiveKind::CHAR},
                {"Byte", ir::PrimitiveKind::BYTE},     {"Boolean", ir::PrimitiveKind::BOOLEAN},
            };

            if (auto it = MAP.find(part->Name()->AsIdentifier()->Name().Utf8()); it != MAP.end()) {
                return it->second;
            }
        }
    }
    return ir::PrimitiveKind::VOID;
}

static void LogErrorUnconverted(ir::PrimitiveKind dst, ir::PrimitiveKind src, util::DiagnosticEngine *de,
                                lexer::SourcePosition pos)
{
    if ((dst == ir::PrimitiveKind::FLOAT) && (src == ir::PrimitiveKind::DOUBLE)) {
        de->LogDiagnostic(diagnostic::CONSTANT_FLOATING_POINT_COVERSION, util::DiagnosticMessageParams {}, pos);
    } else if (((dst != ir::PrimitiveKind::FLOAT) && (dst != ir::PrimitiveKind::DOUBLE)) &&
               ((src == ir::PrimitiveKind::FLOAT) || (src == ir::PrimitiveKind::DOUBLE))) {
        de->LogDiagnostic(diagnostic::CONSTANT_FLOATING_POINT_COVERSION, util::DiagnosticMessageParams {}, pos);
    } else {
        de->LogDiagnostic(diagnostic::CONSTANT_VALUE_OUT_OF_RANGE, util::DiagnosticMessageParams {}, pos);
    }
}

template <bool EXPLICIT>
static bool TryCastNumber(lexer::Number &number, ir::PrimitiveKind dst)
{
    bool converted = false;
    switch (dst) {
        case ir::PrimitiveKind::DOUBLE:
            // Keep the original floating-point literal kind. An unsuffixed real literal
            // must stay 'double', while an 'f'-suffixed literal must stay 'float'.
            // The checker applies regular assignment/widening rules afterwards.
            converted = EXPLICIT ? TryCastInteger<double>(number)
                                 : number.IsReal() ||
                                       (number.IntegerFitsFloating<double>() && TryCastInteger<double>(number));
            break;
        case ir::PrimitiveKind::FLOAT:
            // Do not narrow a real literal to 'float' during constant-expression lowering:
            // `3.14` must remain `double` so the checker can report the CTE for
            // `double -> float`, while `3.14f` already has the correct type. Explicit
            // `as float` is different: it must perform the conversion.
            converted = EXPLICIT ? TryCastInteger<float>(number)
                                 : number.IsReal() ||
                                       (number.IntegerFitsFloating<float>() && TryCastInteger<float>(number));
            break;
        case ir::PrimitiveKind::LONG:
            converted = TryCastInteger<int64_t>(number);
            break;
        case ir::PrimitiveKind::INT:
            converted = TryCastInteger<int32_t>(number);
            break;
        case ir::PrimitiveKind::SHORT:
            converted = TryCastInteger<int16_t>(number);
            break;
        case ir::PrimitiveKind::BYTE:
            converted = TryCastInteger<int8_t>(number);
            break;
        default:
            ES2PANDA_UNREACHABLE();
    }
    return converted;
}

template <bool EXPLICIT>
static bool CheckCastLiteral(util::DiagnosticEngine *de, ir::TypeNode *constraint, ir::Literal *literal)
{
    if (literal->IsStringLiteral()) {
        return true;
    }

    if (literal->IsBigIntLiteral()) {
        if (constraint->IsTSBigintKeyword()) {
            return true;
        }

        if (auto typeRef = Cast<ir::TypeReference>(constraint); typeRef != nullptr) {
            if (auto part = typeRef->Part(); part->Name()->IsIdentifier() && (part->Previous() == nullptr)) {
                auto name = part->Name()->AsIdentifier()->Name().Utf8();
                return name == "bigint" || name == "BigInt";
            }
        }
        return false;
    }

    auto dst = TryExtractPrimitiveType(constraint);
    if (dst == ir::PrimitiveKind::VOID) {
        // NOTE(dkofanov): ConstFolding supported only for primitives or strings.
        return false;
    }

    if (literal->IsBooleanLiteral() || literal->IsCharLiteral() || (dst == ir::PrimitiveKind::BOOLEAN) ||
        (dst == ir::PrimitiveKind::CHAR)) {
        return (literal->IsBooleanLiteral() && (dst == ir::PrimitiveKind::BOOLEAN)) ||
               (literal->IsCharLiteral() && (dst == ir::PrimitiveKind::CHAR));
    }

    auto &number = literal->AsNumberLiteral()->Number();
    bool converted = TryCastNumber<EXPLICIT>(number, dst);
    if (!converted && !EXPLICIT) {
        LogErrorUnconverted(dst, GetPrimitiveType(number), de, constraint->Start());
    }
    return converted;
}

template <bool EXPLICIT>
static bool CheckCastNumber(util::DiagnosticEngine *de, ir::TypeNode *constraint, lexer::Number &number)
{
    auto dst = TryExtractPrimitiveType(constraint);
    if (dst == ir::PrimitiveKind::VOID) {
        return false;
    }
    if (dst == ir::PrimitiveKind::BOOLEAN || dst == ir::PrimitiveKind::CHAR) {
        return false;
    }

    bool converted = TryCastNumber<EXPLICIT>(number, dst);
    if (!converted && !EXPLICIT) {
        LogErrorUnconverted(dst, GetPrimitiveType(number), de, constraint->Start());
    }
    return converted;
}

void ConvertEnumValues(util::DiagnosticEngine *de, ir::TSEnumDeclaration *decl)
{
    auto *base = decl->TypeAnnotation();
    if (base == nullptr) {
        return;
    }
    for (auto *node : decl->Members()) {
        auto *init = node->AsTSEnumMember()->Init();
        if (init != nullptr && init->IsNumberLiteral() && IsValidNumberLiteral(init->AsNumberLiteral())) {
            CheckCastNumber<false>(de, base, init->AsNumberLiteral()->Number());
        }
    }
}

static ir::TypeNode *GetTypeAnnotation(ir::AstNode *initParent)
{
    if (auto prop = Cast<ir::ClassProperty>(initParent); prop != nullptr) {
        ES2PANDA_ASSERT(prop->Key()->AsIdentifier()->TypeAnnotation() == nullptr);
        return prop->TypeAnnotation();
    }
    if (auto vardecl = Cast<ir::VariableDeclarator>(initParent);
        (vardecl != nullptr) && vardecl->Id()->IsIdentifier()) {
        return vardecl->Id()->AsIdentifier()->TypeAnnotation();
    }
    return nullptr;
}

static ir::Literal *Materialize(public_lib::Context *ctx, const checker::constant::Value &value)
{
    if (auto *number = std::get_if<lexer::Number>(&value)) {
        auto *literal = ctx->AllocNode<ir::NumberLiteral>(*number);
        std::string spelling;
        if (number->IsFloat() && !std::isfinite(number->GetFloat())) {
            spelling = std::isnan(number->GetFloat()) ? "Float.NaN"
                       : std::signbit(number->GetFloat()) ? "Float.NEGATIVE_INFINITY"
                                                         : "Float.POSITIVE_INFINITY";
        } else {
            spelling = literal->ToString();
            if (number->IsFloat()) {
                spelling += 'f';
            }
        }
        literal->Number().SetStr(util::UString(spelling, ctx->Allocator()).View());
        return literal;
    }
    if (auto *text = std::get_if<util::StringView>(&value)) {
        return ctx->AllocNode<ir::StringLiteral>(*text);
    }
    if (auto *boolean = std::get_if<bool>(&value)) {
        return ctx->AllocNode<ir::BooleanLiteral>(*boolean);
    }
    if (auto *ch = std::get_if<char16_t>(&value)) {
        return ctx->AllocNode<ir::CharLiteral>(*ch);
    }
    if (auto *bigint = std::get_if<checker::constant::BigInt>(&value)) {
        return ctx->AllocNode<ir::BigIntLiteral>(bigint->spelling);
    }
    return nullptr;
}

static ir::Literal *FoldOperation(public_lib::Context *ctx, ir::Expression *expr,
                                  Span<const checker::constant::Value> inputs)
{
    if (expr->IsIdentifier() || expr->IsMemberExpression()) {
        return Materialize(ctx, inputs[0]);
    }
    if (expr->IsTSAsExpression()) {
        auto *type = expr->AsTSAsExpression()->TypeAnnotation();
        if (!std::holds_alternative<lexer::Number>(inputs[0])) {
            return nullptr;
        }
        auto number = std::get<lexer::Number>(inputs[0]);
        if (!CheckCastNumber<true>(ctx->diagnosticEngine, type, number)) {
            return nullptr;
        }
        auto *literal = Materialize(ctx, number);
        literal->SetTsType(type->TsType());
        return literal;
    }
    auto result = checker::constant::Evaluate(ctx->Allocator(), expr, inputs);
    if (result.error != nullptr) {
        ctx->diagnosticEngine->LogDiagnostic(*result.error, util::DiagnosticMessageParams {}, expr->Start());
    }
    return result.value ? Materialize(ctx, *result.value) : nullptr;
}

bool ConstantExpressionLoweringImpl::CalculateAndCheck(DAGNode *user)
{
    auto *inputsIds = user->InputsIds();
    SmallVector<checker::constant::Value, 3U> inputs;
    for (auto inputId : *inputsIds) {
        auto value = checker::constant::FromLiteral(DNode(inputId)->Ir());
        ES2PANDA_ASSERT(value.has_value());
        inputs.push_back(*value);
    }
    auto *res = FoldOperation(context_, user->Ir(), {inputs.data(), inputs.size()});

    if (auto constr = GetTypeAnnotation(user->Ir()->Parent());
        (res == nullptr) || ((constr != nullptr) && !CheckCastLiteral(context_->diagnosticEngine, constr, res))) {
        user->UsersIds()->clear();
        return false;
    }

    // A folded operator disappears before the typed lint pass can inspect it.
    auto *expression = user->Ir();
    const auto &position = expression->Start();
    auto const *options = context_->options;
    auto const *program = position.Program();
    if (options->IsEtsSemanticLint() && !options->IsParseOnly() && program != nullptr &&
        context_->IsCompilationInput(program)) {
        const auto token = expression->IsUnaryExpression()    ? expression->AsUnaryExpression()->OperatorType()
                           : expression->IsBinaryExpression() ? expression->AsBinaryExpression()->OperatorType()
                                                              : lexer::TokenType::EOS;
        if ((lexer::Token::IsBitwiseOperator(token) || lexer::Token::IsShiftOperator(token)) &&
            std::any_of(inputsIds->begin(), inputsIds->end(), [this](auto id) {
                auto *input = DNode(id)->Ir();
                return input->IsNumberLiteral() && input->AsNumberLiteral()->Number().IsReal();
            })) {
            context_->diagnosticEngine->LogDiagnostic(diagnostic::LINT_FLOATING_POINT_BITWISE,
                                                      util::DiagnosticMessageParams {}, position);
        }
    }

    RegisterReplacement(user, res);
    return true;
}

static ir::Expression *ExtendIdentToQualifiedName(ir::Identifier *ident)
{
    if (ident == nullptr) {
        return nullptr;
    }
    ir::Expression *rvnode = ident;
    if (auto mexp = Cast<ir::MemberExpression>(ident->Parent()); mexp != nullptr) {
        if (mexp->Property() != ident) {
            return nullptr;
        }
        // NOTE(dkofanov): 'MemberExpressionKind' should be eliminated and 'ir::MemberExpression' should be splitted
        // accordingly:
        if (mexp->Kind() == ir::MemberExpressionKind::PROPERTY_ACCESS) {
            if (auto mexpPar = Cast<ir::MemberExpression>(mexp->Parent());
                (mexpPar != nullptr) && (mexpPar->Object() == mexp)) {
                return nullptr;
            }
            rvnode = mexp;
        }
    }
    return rvnode;
}

static bool IsFoldableParent(ir::AstNode *parent, ir::Expression *rvnode)
{
    if (parent->IsUnaryExpression() || parent->IsBinaryExpression() || parent->IsConditionalExpression()) {
        return true;
    }
    if (auto vardecl = Cast<ir::VariableDeclarator>(parent); (vardecl != nullptr) && vardecl->Init() == rvnode) {
        return true;
    }
    if (auto propdecl = Cast<ir::ClassProperty>(parent); (propdecl != nullptr) && propdecl->Value() == rvnode) {
        return true;
    }
    if (auto enummemb = Cast<ir::TSEnumMember>(parent); (enummemb != nullptr) && enummemb->Init() == rvnode) {
        return true;
    }
    if (auto casestmt = Cast<ir::SwitchCaseStatement>(parent); (casestmt != nullptr) && casestmt->Test() == rvnode) {
        return true;
    }
    if (auto assignexp = Cast<ir::AssignmentExpression>(parent);
        (assignexp != nullptr) && assignexp->Right() == rvnode) {
        return true;
    }
    if (auto asExpr = Cast<ir::TSAsExpression>(parent); (asExpr != nullptr) && asExpr->Expr() == rvnode) {
        return true;
    }
    return false;
}

// CC-OFFNXT(huge_method[C++], G.FUD.05, huge_cyclomatic_complexity, huge_cca_cyclomatic_complexity[C++]) solid logic
static ir::Expression *AsRValue(ir::Identifier *ident)
{
    ir::Expression *rvnode = ExtendIdentToQualifiedName(ident);
    if (rvnode == nullptr) {
        return nullptr;
    }
    auto parent = rvnode->Parent();
    ES2PANDA_ASSERT(parent != nullptr);
    if (IsFoldableParent(parent, rvnode)) {
        return rvnode;
    }
    auto isIn = [rvnode](auto &args) { return std::find(args.begin(), args.end(), rvnode) != args.end(); };
    // A list of contexts in which there will be an attempt to fold ident/mexp. May be revisited.
    if (auto callexp = Cast<ir::CallExpression>(parent); (callexp != nullptr) && isIn(callexp->Arguments())) {
        return rvnode;
    }
    if (auto arrexp = Cast<ir::ArrayExpression>(parent); (arrexp != nullptr) && isIn(arrexp->Elements())) {
        return rvnode;
    }
    if (auto ar = Cast<ir::NewMultiDimArrayInstanceExpression>(parent); (ar != nullptr) && isIn(ar->Dimensions())) {
        return rvnode;
    }
    if (auto cls = Cast<ir::NewClassInstanceExpression>(parent); (cls != nullptr) && isIn(cls->GetArguments())) {
        return rvnode;
    }
    if (auto indexexp = Cast<ir::MemberExpression>(parent);
        (indexexp != nullptr) && (indexexp->Kind() == ir::MemberExpressionKind::ELEMENT_ACCESS) &&
        indexexp->Property() == rvnode) {
        return rvnode;
    }
    return nullptr;
}

static bool IsValidScopeVarResult(const ir::Identifier *ident, varbinder::Variable *var)
{
    return ident->Parent()->IsMemberExpression() || !var->Declaration()->Node()->IsClassProperty() ||
           !var->GetScope()->Node()->IsClassDefinition() || var->GetScope()->Node()->AsClassDefinition()->IsGlobal();
}

static varbinder::Variable *ResolveIdentifier(const ir::Identifier *ident)
{
    if (ident->Variable() != nullptr) {
        return ident->Variable();
    }

    // NOLINTNEXTLINE(readability-identifier-naming)
    static constexpr varbinder::ResolveBindingOptions const option =
        varbinder::ResolveBindingOptions::ALL_DECLARATION | varbinder::ResolveBindingOptions::ALL_VARIABLES;

    varbinder::Scope *scope = NearestScope(ident);
    do {
        varbinder::Variable *res = scope->Find(ident->Name(), option).variable;
        if (res != nullptr && res->GetScope() != nullptr && res->Declaration() != nullptr &&
            IsValidScopeVarResult(ident, res)) {
            return res;
        }
        scope = scope->Parent();
    } while (scope != nullptr);

    return nullptr;
}

static varbinder::Variable *ResolveMemberExpressionProperty(const ir::MemberExpression *me)
{
    varbinder::Variable *var = nullptr;
    auto meObject = me->Object();
    if (meObject->IsMemberExpression()) {
        var = ResolveMemberExpressionProperty(meObject->AsMemberExpression());
    } else if (meObject->IsIdentifier()) {
        var = ResolveIdentifier(meObject->AsIdentifier());
    }

    if (var == nullptr) {
        return nullptr;
    }

    auto decl = var->Declaration();
    varbinder::LocalScope *scope = nullptr;
    if (decl->IsClassDecl()) {
        // The module binding refers to the declaration that owns the class definition.
        auto *declNode = decl->AsClassDecl()->Node();
        auto *classDef = declNode->IsClassDefinition()    ? declNode->AsClassDefinition()
                         : declNode->IsClassDeclaration() ? declNode->AsClassDeclaration()->Definition()
                                                          : nullptr;
        ES2PANDA_ASSERT(classDef != nullptr);

        // NOLINTNEXTLINE(clang-analyzer-core.CallAndMessage)
        scope = classDef->Scope();

    } else {
        return nullptr;
    }

    if (!me->Property()->IsIdentifier()) {
        return nullptr;
    }

    auto option =
        varbinder::ResolveBindingOptions::STATIC_DECLARATION | varbinder::ResolveBindingOptions::STATIC_VARIABLES;
    return scope->FindLocal(me->Property()->AsIdentifier()->Name(), option);
}

static varbinder::Variable *Resolve(const ir::Expression *identOrMexp)
{
    if (identOrMexp->IsIdentifier()) {
        return ResolveIdentifier(identOrMexp->AsIdentifier());
    }
    return ResolveMemberExpressionProperty(identOrMexp->AsMemberExpression());
}

static bool AllowConstSubstitution(const varbinder::Variable *var)
{
    if (var == nullptr) {
        return false;
    }

    auto *scope = var->GetScope();
    if (scope == nullptr) {
        return false;
    }

    auto *scopeNode = scope->Node();
    if (scopeNode == nullptr) {
        return false;
    }

    const bool isLocalScope = scopeNode->IsScriptFunction() || scopeNode->IsBlockStatement();
    if (!isLocalScope) {
        return false;
    }

    return true;
}

static bool IsInitializedBeforeUse(const ir::AstNode *declContainer, const ir::Expression *useSite)
{
    ES2PANDA_ASSERT(declContainer != nullptr);
    ES2PANDA_ASSERT(useSite != nullptr);

    const auto declEnd = declContainer->End();
    const auto useStart = useSite->Start();
    if (declEnd.Program() == nullptr || useStart.Program() == nullptr || declEnd.Program() != useStart.Program()) {
        return false;
    }

    return declEnd.index <= useStart.index;
}

// Access flags should be checked as use-site may be folded.
static bool CheckPrivateAccess(ir::ClassProperty *propDecl, ir::Expression *rval)
{
    ES2PANDA_ASSERT(propDecl->IsPrivateElement());
    auto *const cls = propDecl->Parent();
    auto *pred = rval->Parent();
    while (pred != nullptr) {
        if (pred == cls) {
            return true;
        }
        pred = pred->Parent();
    }
    return false;
}

static ir::Expression *GetConstSubstitutionInitializer(varbinder::Decl *decl, const varbinder::Variable *var,
                                                       ir::Expression *useSite)
{
    if ((!decl->IsConstDecl() && !decl->IsReadonlyDecl()) || !AllowConstSubstitution(var)) {
        return nullptr;
    }

    auto *declNode = decl->Node();
    if (auto *vardecl = Cast<ir::VariableDeclarator>(declNode->Parent());
        vardecl != nullptr && IsInitializedBeforeUse(vardecl, useSite)) {
        return vardecl->Init();
    }

    auto *prop = Cast<ir::ClassProperty>(declNode);
    if (prop != nullptr && !prop->IsPrivateElement() && CheckPrivateAccess(prop, useSite)) {
        return prop->Value();
    }

    return nullptr;
}

// CC-OFFNXT(huge_cyclomatic_complexity, huge_cca_cyclomatic_complexity[C++]) solid logic
void ConstantExpressionLoweringImpl::PopulateDAGs(ir::Expression *node)
{
    if (auto literal = AsSupportedLiteral(node); literal != nullptr) {
        if (auto constr = GetTypeAnnotation(node->Parent());
            (constr == nullptr) || CheckCastLiteral(context_->diagnosticEngine, constr, literal)) {
            AddRootDNode(literal);
        }
    } else if (auto numLiteral = Cast<ir::NumberLiteral>(node); numLiteral != nullptr) {
        ES2PANDA_ASSERT(numLiteral->Number().ConversionError());
        AddDNodeToPretransform(numLiteral);
    } else if (auto identOrMExp = AsRValue(Cast<ir::Identifier>(node)); identOrMExp != nullptr) {
        auto *var = Resolve(identOrMExp);
        auto *decl = (var != nullptr) ? var->Declaration() : nullptr;
        if (decl == nullptr || decl->Node() == nullptr) {
            return;
        }

        auto *init = GetConstSubstitutionInitializer(decl, var, identOrMExp);
        if (init != nullptr) {
            HandleUndefinedInLogicalExpression(context_, node, init);
            AddDNode(identOrMExp, init);
        }
    } else if (auto tmpl = Cast<ir::TemplateLiteral>(node); tmpl) {
        if (tmpl->Expressions().empty()) {
            AddDNodeToPretransform(tmpl);
        } else {
            AddDNode(tmpl, tmpl->Expressions());
        }
    } else if (auto asExpr = Cast<ir::TSAsExpression>(node); asExpr != nullptr) {
        AddDNode(asExpr, asExpr->Expr());
    } else if (auto unop = Cast<ir::UnaryExpression>(node); unop != nullptr) {
        AddDNode(unop, unop->Argument());
    } else if (auto binop = Cast<ir::BinaryExpression>(node); binop != nullptr) {
        AddDNode(binop, {binop->Left(), binop->Right()});
    } else if (auto condexpr = Cast<ir::ConditionalExpression>(node); condexpr != nullptr) {
        // Reduce conditional expression only if each input is known to avoid hiding errors in 'dead' code.
        AddDNode(condexpr, {condexpr->Test(), condexpr->Consequent(), condexpr->Alternate()});
    }
}

// Only constant declarations are independent of module initialization order.
// Check the folded initializers, so a constant expression and its literal value
// have the same effect. Ordinary assignments remain executable even for literals.
static bool IsConstantInitializer(ir::Statement *stmt)
{
    if (!stmt->IsExpressionStatement()) {
        return false;
    }
    auto *assignment = Cast<ir::AssignmentExpression>(stmt->AsExpressionStatement()->GetExpression());
    return assignment != nullptr && assignment->IsIgnoreConstAssign() && assignment->Right()->IsLiteral();
}

static void CheckModuleInitialization(public_lib::Context *context, parser::Program *program)
{
    const parser::Program *owner = nullptr;
    for (auto *element : program->GlobalClass()->Body()) {
        if (!element->IsClassStaticBlock()) {
            continue;
        }
        auto *body = element->AsClassStaticBlock()->Function()->Body()->AsBlockStatement();
        for (auto *stmt : body->Statements()) {
            if (IsConstantInitializer(stmt)) {
                continue;
            }
            const auto *source = stmt->Start().Program();
            if (owner != nullptr && source != owner) {
                context->diagnosticEngine->LogDiagnostic(diagnostic::MULTIPLE_MODULE_INITIALIZERS,
                                                         util::DiagnosticMessageParams {program->ModuleName()}, stmt->Start());
                return;
            }
            owner = source;
        }
    }
}

static void CheckArrayDimension(util::DiagnosticEngine *de, const ir::AstNode *node)
{
    if ((!node->IsCallExpression() && !node->IsNewClassInstanceExpression()) ||
        node->OriginalNode() == nullptr || !node->OriginalNode()->IsNewArrayInstanceExpression()) {
        return;
    }
    auto *size = node->IsCallExpression() ? node->AsCallExpression()->Arguments().front()
                                          : node->AsNewClassInstanceExpression()->GetArguments().front();
    if (size->IsNumberLiteral() && size->AsNumberLiteral()->Number().GetDouble() < 0) {
        de->LogDiagnostic(diagnostic::ARRAY_SIZE_IS_NEGATIVE, util::DiagnosticMessageParams {}, size->Start());
    }
}

bool ConstantExpressionLoweringImpl::PerformForProgram(parser::Program *program)
{
    program->Ast()->IterateRecursively([this](ir::AstNode *node) {
        if (node->IsExpression()) {
            PopulateDAGs(node->AsExpression());
        }
    });

    Pretransform();
    while (PerformStep()) {
    }

    // Preorder to match the "super"-expression.
    program->Ast()->PreTransformChildrenRecursively(
        // CC-OFFNXT(G.FMT.14-CPP) project code style
        [this](ir::AstNode *node) -> ir::AstNode * {
            if (!node->IsExpression()) {
                return node;
            }
            auto expr = node->AsExpression();
            if (replacements_.find(expr) == replacements_.end()) {
                return node;
            }
            auto folded = replacements_[expr];
            folded->SetParent(expr->Parent());
            folded->SetRange(expr->Range());
            if (folded->IsNumberLiteral()) {
                folded->AsNumberLiteral()->SetFolded();
            }
            return folded;
        },
        [this](ir::AstNode *node) { CheckArrayDimension(context_->diagnosticEngine, node); });

    if (program->HasModuleDeclaration() && !program->IsDeclarationModule()) {
        CheckModuleInitialization(context_, program);
    }
    return true;
}

}  // namespace ark::es2panda::compiler
