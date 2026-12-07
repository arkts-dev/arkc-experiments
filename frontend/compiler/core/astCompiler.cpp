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
#include "checker/controlFlow.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/byteType.h"
#include "checker/types/ets/intType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/shortType.h"
#include "checker/types/ets/stringType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/base/catchTable.h"
#include "compiler/base/condition.h"
#include "compiler/base/lreference.h"
#include "compiler/core/astCompiler.h"
#include "compiler/core/switchBuilder.h"
#include "compiler/core/targetTypeContext.h"
#include "compiler/core/vReg.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/base/catchClause.h"
#include "ir/base/classProperty.h"
#include "ir/base/spreadElement.h"
#include "ir/base/templateElement.h"
#include "ir/ets/classLiteral.h"
#include "ir/ets/functionType.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/newMultiDimArrayInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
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
#include "ir/intrinsicInfo.h"
#include "ir/module/importDeclaration.h"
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
#include "ir/statements/forOfStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/ifStatement.h"
#include "ir/statements/labelledStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/throwStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/statements/whileStatement.h"
#include "ir/ts/tsArrayType.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsNonNullExpression.h"
#include "ir/ts/tsQualifiedName.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "public/public.h"
#include "util/helpers.h"
#include "util/options.h"

#include <type_traits>

namespace ark::es2panda::compiler {

static checker::Type const *GetMemberReceiverType(ir::MemberExpression const *member)
{
    if (auto *receiver = member->ReceiverType(); receiver != nullptr) {
        return receiver;
    }
    // LEGACY manually bound lowering/plugin nodes can omit this metadata.
    return member->Object()->TsType();
}

void AstCompiler::Compile(const ir::CatchClause *st) const
{
    CodeGen *etsg = GetCodeGen();
    compiler::LocalRegScope lrs(etsg, st->Scope()->ParamScope());
    etsg->SetAccumulatorType(st->TsType());
    auto lref = compiler::LReference::Create(etsg, st->Param(), true);
    lref.SetValue();
    etsg->Compile(st->Body());
}

void AstCompiler::Compile(const ir::ClassProperty *st) const
{
    CodeGen *etsg = GetCodeGen();
    if (st->Value() == nullptr && (st->TsType()->IsPrimitiveType() || st->HasAnyModifier(ir::ModifierFlags::OVERRIDE))) {
        return;
    }

    auto ttctx = compiler::TargetTypeContext(etsg, st->TsType());
    compiler::RegScope rs(etsg);

    if (st->Value() == nullptr) {
        etsg->LoadDefaultValue(st, st->TsType());
    } else {
        etsg->Compile(st->Value());
        if (st->Value()->TsType()->IsNeverType()) {
            return;
        }
        etsg->ApplyConversion(st->Value(), st->TsType());
    }

    auto fullName = etsg->FormClassPropReference(st->Key()->Variable());
    if (st->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        etsg->StoreStaticProperty(st, st->TsType(), fullName);
    } else {
        etsg->StoreProperty(st, st->TsType(), etsg->GetThisReg(), fullName);
    }
}

void AstCompiler::Compile(const ir::TemplateElement *expr) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->LoadAccumulatorString(expr, expr->Cooked());
    etsg->SetAccumulatorType(expr->TsType());
    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

void AstCompiler::Compile(const ir::ClassLiteral *expr) const
{
    CodeGen *etsg = GetCodeGen();

    auto *literal = expr->Expr();
    auto *literalType = literal->TsType();

    bool const isPrimitive = !literalType->IsReferenceType();
    if (!isPrimitive) {
        etsg->Compile(literal);
    } else {
        ES2PANDA_ASSERT(literalType->IsPrimitiveType());
        etsg->SetAccumulatorType(literalType);
    }

    etsg->EmitLdaType(expr, checker::RuntimeTypeQuery(etsg->GetAccumulatorType()->AsObjectType()->Domain())
                                .Get(etsg->GetAccumulatorType()->AsObjectType())
                                .name);
    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

void AstCompiler::Compile([[maybe_unused]] const ir::IntrinsicNode *node) const
{
    if (auto *info = ir::GetIntrinsicInfoFor(node); LIKELY(info != nullptr)) {
        return info->Compile(GetCodeGen(), node);
    }
    ES2PANDA_UNREACHABLE();
}

void AstCompiler::Compile(const ir::FunctionType *node) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->LoadAccumulatorPoison(node, node->TsType());
}

static void ConvertRestArguments(checker::Checker *const checker, ir::Expression *expr,
                                 checker::Signature const *signature, ArenaVector<ir::Expression *> &arguments)
{
    if (signature->RestVar() == nullptr) {
        return;
    }

    auto *restType = signature->RestVar()->TsType();
    if (restType->IsArrayType() || restType->IsTupleType() || restType->IsResizableArrayType() ||
        restType->IsReadonlyArrayType()) {
        std::size_t const argumentCount = arguments.size();
        std::size_t const parameterCount = signature->Params().size();
        ES2PANDA_ASSERT(argumentCount >= parameterCount);

        std::size_t i = parameterCount;
        if (i < argumentCount && arguments[i]->IsSpreadElement()) {
            arguments[i] = arguments[i]->AsSpreadElement()->Argument();
        } else if (i < argumentCount && arguments[i]->IsTSAsExpression() &&
                   arguments[i]->AsTSAsExpression()->Expr()->Type() == ir::AstNodeType::SPREAD_ELEMENT) {
            arguments[i] = arguments[i]->AsTSAsExpression()->Expr()->AsSpreadElement()->Argument();
        } else if (!restType->IsTupleType() && !restType->IsResizableArrayType()) {
            ArenaVector<ir::Expression *> elements(checker->Allocator()->Adapter());
            for (; i < argumentCount; ++i) {
                elements.emplace_back(arguments[i]);
            }
            auto *arrayExpression = checker->AllocNode<ir::ArrayExpression>(std::move(elements), checker->Allocator());
            arrayExpression->SetParent(expr);
            arrayExpression->SetTsType(restType);
            arrayExpression->SetPreferredType(checker->GetElementTypeOfArray(restType));
            arguments.erase(arguments.begin() + parameterCount, arguments.end());
            arguments.emplace_back(arrayExpression);
        }
    }
}

void AstCompiler::Compile(const ir::NewClassInstanceExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();

    auto *nonConstExpr = const_cast<ir::NewClassInstanceExpression *>(expr);
    ConvertRestArguments(const_cast<checker::Checker *>(etsg->Checker()), nonConstExpr, expr->Signature(),
                         nonConstExpr->GetArguments());
    etsg->InitObject(expr, expr->Signature(), expr->GetArguments());
    etsg->SetAccumulatorType(expr->TsType());
}

void AstCompiler::Compile(const ir::NewMultiDimArrayInstanceExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();
    checker::RuntimeTypeQuery query(expr->TsType()->Domain());
    auto const &constructor = query.GetArrayConstructorForEmission(expr->TsType(), expr->Dimensions().size());
    ES2PANDA_ASSERT(constructor.name == expr->Signature()->InternalName());
    etsg->InitObject(expr, expr->Signature(), expr->Dimensions());
    etsg->SetAccumulatorType(expr->TsType());
}

void AstCompiler::Compile(const ir::ParameterExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->Compile(expr->Ident());

    if (auto *const paramType = expr->TsType();
        !etsg->Checker()->Relation()->IsIdenticalTo(paramType, etsg->GetAccumulatorType())) {
        etsg->SetAccumulatorType(paramType);
    }

    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

void AstCompiler::Compile(const ir::TypeReference *node) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->Compile(node->Part());
    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), node->TsType()));
}

void AstCompiler::Compile(const ir::TypeReferencePart *node) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->Compile(node->Name());
    if (node->TypeParams() != nullptr) {
        // Setting accumulator to exact type
        etsg->SetAccumulatorType(node->TsType());
    }
    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), node->TsType()));
}

void AstCompiler::Compile(const ir::OpaqueTypeNode *node) const
{
    GetCodeGen()->SetAccumulatorType(node->TsType());
}

void AstCompiler::CompileTupleCreation(const ir::ArrayExpression *tupleInitializer) const
{
    CodeGen *etsg = GetCodeGen();

    auto const *tupleType = tupleInitializer->TsType()->AsTupleType()->GetWrapperType();
    etsg->InitObject(tupleInitializer, tupleType->ConstructSignatures(etsg->Context()->GetChecker()).front(), tupleInitializer->Elements());
    etsg->SetAccumulatorType(tupleType);
}

void AstCompiler::CompileArrayCreation(const ir::ArrayExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();

    const auto arr = etsg->AllocReg();
    const auto dim = etsg->AllocReg();

    const auto *const arrayExprType = expr->TsType();

    const compiler::TargetTypeContext ttctx(etsg, etsg->Checker()->GlobalIntType());
    etsg->LoadAccumulatorInt(expr, static_cast<std::int32_t>(expr->Elements().size()));
    etsg->StoreAccumulator(expr, dim);
    etsg->NewArray(expr, arr, dim, expr->TsType());

    const auto indexReg = etsg->AllocReg();
    auto const *const elementType = arrayExprType->AsArrayType()->ElementType();

    for (std::uint32_t i = 0; i < expr->Elements().size(); ++i) {
        const auto *const expression = expr->Elements()[i];
        etsg->LoadAccumulatorInt(expr, i);
        etsg->StoreAccumulator(expr, indexReg);

        const compiler::TargetTypeContext ttctx2(etsg, elementType);
        etsg->Compile(expression);
        etsg->ApplyConversion(expression, elementType);

        if (expression->TsType()->IsArrayType()) {
            etsg->StoreArrayElement(expr, arr, indexReg, expression->TsType());
        } else {
            etsg->StoreArrayElement(expr, arr, indexReg, elementType);
        }
    }

    etsg->LoadAccumulator(expr, arr);
    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), arrayExprType));
}

void AstCompiler::Compile(const ir::ArrayExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();
    const compiler::RegScope rs(etsg);

    if (expr->TsType()->IsTupleType()) {
        CompileTupleCreation(expr);
    } else {
        CompileArrayCreation(expr);
    }
}

void AstCompiler::Compile(const ir::AssignmentExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();
    // All other operations are handled in OpAssignmentLowering
    ES2PANDA_ASSERT(expr->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION);
    const auto *const exprType = expr->TsType();

    compiler::RegScope rs(etsg);
    auto lref = compiler::LReference::Create(etsg, expr->Left(), false);
    auto ttctx = compiler::TargetTypeContext(etsg, exprType);

    etsg->Compile(expr->Right());
    etsg->ApplyConversion(expr->Right(), exprType);
    etsg->SetAccumulatorType(exprType);

    if (expr->Right()->TsType()->IsNeverType()) {
        return;
    }

    if (expr->Right()->TsType()->IsBigIntType()) {
        // For bigints we have to copy the bigint object when performing an assignment operation
        const VReg value = etsg->AllocReg();
        etsg->StoreAccumulator(expr, value);
        etsg->CreateBigIntObject(expr, value, Signatures::BUILTIN_BIGINT_CTOR_BIGINT);
    }

    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), exprType));
    lref.SetValue();
}

void AstCompiler::Compile([[maybe_unused]] const ir::AwaitExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();
    compiler::RegScope rs(etsg);
    compiler::VReg argumentReg = etsg->AllocReg();
    etsg->Compile(expr->Argument());
    etsg->StoreAccumulator(expr, argumentReg);

    if (etsg->Context()->config->options->IsStacklessCoros()) {
        etsg->EmitEtsAsyncAwait(expr, argumentReg);
        etsg->EmitEtsAsyncUnpack(expr, argumentReg);
    } else {
        etsg->CallVirtual(expr->Argument(), compiler::Signatures::BUILTIN_PROMISE_AWAIT_RESOLUTION, argumentReg);
    }

    etsg->CheckedReferenceNarrowing(expr->Argument(), expr->TsType());
    etsg->SetAccumulatorType(expr->TsType());
}

static void CompileNullishCoalescing(compiler::CodeGen *etsg, ir::BinaryExpression const *const node)
{
    auto const compileOperand = [etsg, optype = node->OperationType()](ir::Expression const *expr) {
        etsg->CompileAndCheck(expr);
        etsg->ApplyConversion(expr, nullptr);
    };

    compileOperand(node->Left());

    if (node->Left()->TsType()->IsVoidType()) {
        compileOperand(node->Right());
    } else if (etsg->Checker()->Relation()->IsDisjointFromNullish(node->Left()->TsType())) {
        // fallthrough
    } else if (etsg->Checker()->Relation()->IsNullishOnly(node->Left()->TsType())) {
        compileOperand(node->Right());
    } else {
        auto *ifLeftNullish = etsg->AllocLabel();
        auto *endLabel = etsg->AllocLabel();

        etsg->BranchIfNullish(node, ifLeftNullish);

        etsg->AssumeNonNullish(node, node->OperationType());
        etsg->ApplyConversion(node->Left(), node->OperationType());
        etsg->JumpTo(node, endLabel);

        etsg->SetLabel(node, ifLeftNullish);
        compileOperand(node->Right());

        etsg->SetLabel(node, endLabel);
    }
    etsg->SetAccumulatorType(node->TsType());
}

static void CompileLogical(compiler::CodeGen *etsg, const ir::BinaryExpression *expr)
{
    if (expr->OperatorType() == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING) {
        CompileNullishCoalescing(etsg, expr);
        return;
    }
    ES2PANDA_ASSERT(expr->IsLogicalExtended());
    // Always compile the left hand side
    etsg->CompileAndCheck(expr->Left());

    // If the Result is given, we can optimize the process.
    if (expr->Result() != nullptr) {
        if (expr->Result() != expr->Left()) {
            ES2PANDA_ASSERT(expr->Result() == expr->Right());
            etsg->Compile(expr->Result());
        }
        etsg->ApplyConversion(expr->Result(), expr->OperationType());
        etsg->ApplyConversion(expr, expr->TsType());
        etsg->SetAccumulatorType(expr->TsType());
        ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
        return;
    }
    auto ttctx = compiler::TargetTypeContext(etsg, expr->OperationType());
    compiler::RegScope rs(etsg);
    auto orgValue = etsg->AllocReg();

    if (expr->Left()->TsType()->IsVoidType()) {
        etsg->LoadAccumulatorUndefined(expr->Left());
    }
    etsg->StoreAccumulator(expr->Left(), orgValue);
    auto *rightLabel = etsg->AllocLabel();
    auto *endLabel = etsg->AllocLabel();

    if (expr->OperatorType() == lexer::TokenType::PUNCTUATOR_LOGICAL_AND) {
        etsg->BranchConditionalIfTrue(expr->Left(), rightLabel);
    } else {
        ES2PANDA_ASSERT(expr->OperatorType() == lexer::TokenType::PUNCTUATOR_LOGICAL_OR);
        etsg->BranchConditionalIfFalse(expr->Left(), rightLabel);
    }

    // Convert only the selected value. A discarded nullish operand of || is
    // allowed even when the resulting expression has a non-nullish Object type.
    etsg->LoadAccumulator(expr, orgValue);
    etsg->ApplyConversion(expr->Left(), expr->OperationType());
    etsg->JumpTo(expr, endLabel);
    etsg->SetLabel(expr, rightLabel);
    etsg->CompileAndCheck(expr->Right());
    etsg->ApplyConversion(expr->Right(), expr->OperationType());
    etsg->SetLabel(expr, endLabel);
    // Every normally completing operand leaves its converted value in the accumulator.
    etsg->SetAccumulatorType(expr->OperationType());
    etsg->ApplyConversion(expr, expr->TsType());

    etsg->SetAccumulatorType(expr->TsType());
}

static void CompileInstanceof(compiler::CodeGen *etsg, const ir::BinaryExpression *expr)
{
    ES2PANDA_ASSERT(expr->OperatorType() == lexer::TokenType::KEYW_INSTANCEOF);
    auto ttctx = compiler::TargetTypeContext(etsg, nullptr);
    compiler::RegScope rs(etsg);
    auto lhs = etsg->AllocReg();

    etsg->Compile(expr->Left());
    if (expr->Left()->TsType()->IsVoidType()) {
        etsg->LoadAccumulatorUndefined(expr->Left());
    }
    etsg->StoreAccumulator(expr->Left(), lhs);

    etsg->IsInstance(expr, lhs, expr->Right()->TsType());
    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

static std::map<lexer::TokenType, std::string_view> &GetBigintSignatures()
{
    static std::map<lexer::TokenType, std::string_view> bigintSignatures = {
        {lexer::TokenType::PUNCTUATOR_PLUS, compiler::Signatures::BUILTIN_BIGINT_OPERATOR_ADD},
        {lexer::TokenType::PUNCTUATOR_MINUS, compiler::Signatures::BUILTIN_BIGINT_OPERATOR_SUBTRACT},
        {lexer::TokenType::PUNCTUATOR_MULTIPLY, compiler::Signatures::BUILTIN_BIGINT_OPERATOR_MULTIPLY},
        {lexer::TokenType::PUNCTUATOR_DIVIDE, compiler::Signatures::BUILTIN_BIGINT_OPERATOR_DIVIDE},
        {lexer::TokenType::PUNCTUATOR_MOD, compiler::Signatures::BUILTIN_BIGINT_OPERATOR_MODULE},
        {lexer::TokenType::PUNCTUATOR_BITWISE_OR, compiler::Signatures::BUILTIN_BIGINT_OPERATOR_BITWISE_OR},
        {lexer::TokenType::PUNCTUATOR_BITWISE_AND, compiler::Signatures::BUILTIN_BIGINT_OPERATOR_BITWISE_AND},
        {lexer::TokenType::PUNCTUATOR_BITWISE_XOR, compiler::Signatures::BUILTIN_BIGINT_OPERATOR_BITWISE_XOR},
        {lexer::TokenType::PUNCTUATOR_LEFT_SHIFT, compiler::Signatures::BUILTIN_BIGINT_OPERATOR_LEFT_SHIFT},
        {lexer::TokenType::PUNCTUATOR_RIGHT_SHIFT, compiler::Signatures::BUILTIN_BIGINT_OPERATOR_RIGHT_SHIFT},
        {lexer::TokenType::PUNCTUATOR_GREATER_THAN, compiler::Signatures::BUILTIN_BIGINT_OPERATOR_GREATER_THAN},
        {lexer::TokenType::PUNCTUATOR_LESS_THAN, compiler::Signatures::BUILTIN_BIGINT_OPERATOR_LESS_THAN},
        {lexer::TokenType::PUNCTUATOR_GREATER_THAN_EQUAL,
         compiler::Signatures::BUILTIN_BIGINT_OPERATOR_GREATER_THAN_EQUAL},
        {lexer::TokenType::PUNCTUATOR_LESS_THAN_EQUAL, compiler::Signatures::BUILTIN_BIGINT_OPERATOR_LESS_THAN_EQUAL},
        {lexer::TokenType::PUNCTUATOR_EXPONENTIATION, compiler::Signatures::BUILTIN_BIGINT_OPERATOR_EXPONENTIATION},
        {lexer::TokenType::PUNCTUATOR_EXPONENTIATION_EQUAL,
         compiler::Signatures::BUILTIN_BIGINT_OPERATOR_EXPONENTIATION_EQUAL},
    };

    return bigintSignatures;
}

static bool CompileBigInt(compiler::CodeGen *etsg, const ir::BinaryExpression *expr)
{
    if ((expr->Left()->TsType() == nullptr) || (expr->Right()->TsType() == nullptr)) {
        return false;
    }

    if (!expr->Left()->TsType()->IsBigIntType()) {
        return false;
    }

    if (!expr->Right()->TsType()->IsBigIntType()) {
        return false;
    }

    auto map = GetBigintSignatures();
    if (map.find(expr->OperatorType()) == map.end()) {
        return false;
    }

    const checker::Type *operationType = expr->OperationType();
    auto ttctx = compiler::TargetTypeContext(etsg, operationType);
    compiler::RegScope rs(etsg);
    compiler::VReg lhs = etsg->AllocReg();
    etsg->Compile(expr->Left());
    etsg->ApplyConversionAndStoreAccumulator(expr->Left(), lhs, operationType);
    etsg->Compile(expr->Right());
    etsg->ApplyConversion(expr->Right(), operationType);
    compiler::VReg rhs = etsg->AllocReg();
    etsg->StoreAccumulator(expr, rhs);

    std::string_view signature = map.at(expr->OperatorType());
    switch (expr->OperatorType()) {
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN:
        case lexer::TokenType::PUNCTUATOR_LESS_THAN:
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN_EQUAL:
        case lexer::TokenType::PUNCTUATOR_LESS_THAN_EQUAL:
            etsg->CallBigIntBinaryComparison(expr, lhs, rhs, signature);
            break;
        default:
            etsg->CallBigIntBinaryOperator(expr, lhs, rhs, signature);
            break;
    }

    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
    return true;
}

void AstCompiler::Compile(const ir::BinaryExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();

    if (CompileBigInt(etsg, expr)) {
        return;
    }

    if (expr->IsLogical()) {
        CompileLogical(etsg, expr);
        return;
    }
    if (expr->OperatorType() == lexer::TokenType::KEYW_INSTANCEOF) {
        CompileInstanceof(etsg, expr);
        return;
    }

    auto ttctx = compiler::TargetTypeContext(etsg, expr->OperationType());
    compiler::RegScope rs(etsg);
    compiler::VReg lhs = etsg->AllocReg();

    if (expr->OperatorType() == lexer::TokenType::PUNCTUATOR_PLUS && expr->OperationType()->IsStringType()) {
        etsg->BuildString(expr, lhs);
        return;
    }

    expr->CompileOperands(etsg, lhs);
    if (expr->OperationType()->IsIntType()) {
        etsg->ApplyCast(expr->Right(), expr->OperationType());
    }

    etsg->Binary(expr, expr->OperatorType(), lhs);
    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

void AstCompiler::Compile(const ir::BlockExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();

    // Nasty hack: current sccope may not be expr's parent scope.
    // For example. when expr is a field initializer, the current scope will
    // be a constructor's scope, not the class scope where the field definition resides.
    auto *oldParent = expr->Scope()->Parent();
    expr->Scope()->SetParent(const_cast<varbinder::Scope *>(etsg->Scope()));

    compiler::LocalRegScope lrs(etsg, expr->Scope());

    etsg->CompileStatements(expr->Statements());

    expr->Scope()->SetParent(oldParent);
}

static bool IsCastCallName(util::StringView name)
{
    return name == Signatures::BYTE_CAST || name == Signatures::SHORT_CAST || name == Signatures::INT_CAST ||
           name == Signatures::LONG_CAST || name == Signatures::FLOAT_CAST || name == Signatures::DOUBLE_CAST ||
           name == Signatures::CHAR_CAST;
}

static bool IsCastCall(checker::Signature const *signature)
{
    ES2PANDA_ASSERT(signature->HasSignatureFlag(checker::SignatureFlags::STATIC));
    auto *func = signature->Function();
    return (func->Parent()->Parent()->IsMethodDefinition() && IsCastCallName(func->Id()->Name()) &&
            util::Helpers::ContainingClass(func)->AsObjectType()->IsBoxedPrimitive() &&
            (signature->Params().size() == 1) && signature->Params()[0]->TsType()->IsPrimitiveType());
}

void AstCompiler::EmitCall(const ir::CallExpression *expr, compiler::VReg &calleeReg,
                           checker::Signature const *signature) const
{
    CodeGen *etsg = GetCodeGen();
    if (signature->HasSignatureFlag(checker::SignatureFlags::STATIC)) {
        if (IsCastCall(signature)) {
            ES2PANDA_ASSERT(expr->Arguments().size() == 1);
            auto *param = expr->Arguments()[0];
            etsg->Compile(param);

            const auto *const targetType = expr->TsType();
            auto ttctx = compiler::TargetTypeContext(etsg, nullptr);
            CompileCastPrimitives(param, targetType);
            return;
        }
        etsg->CallExact(expr, expr->Signature(), expr->Arguments());
    } else if (const auto callee = expr->Callee(); callee->IsMemberExpression()) {
        auto me = callee->AsMemberExpression();
        auto obj = me->Object();
        if (obj->IsSuperExpression()) {
            etsg->CallExact(expr, signature, calleeReg, expr->Arguments());
        } else {
            etsg->CallVirtual(expr, signature, calleeReg, expr->Arguments());
        }
    } else if (expr->Callee()->IsIntrinsicNode() && expr->Callee()->AsIntrinsicNode()->Id() == "directmethod") {
        etsg->CallExact(expr, signature, calleeReg, expr->Arguments());
    } else {
        etsg->CallVirtual(expr, signature, calleeReg, expr->Arguments());
    }

    etsg->GuardUncheckedType(expr, expr->UncheckedType(), expr->TsType());

    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

void AstCompiler::Compile(const ir::CallExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();
    compiler::RegScope rs(etsg);
    compiler::VReg calleeReg = etsg->AllocReg();

    auto const callee = expr->Callee();
    checker::Signature const *const signature = expr->Signature();

    ES2PANDA_ASSERT(signature != nullptr);

    ES2PANDA_ASSERT(!callee->TsType()->IsArrowType());  // should have been lowered

    bool const isStatic = signature->HasSignatureFlag(checker::SignatureFlags::STATIC);

    auto *nonConstExpr = const_cast<ir::CallExpression *>(expr);
    ConvertRestArguments(const_cast<checker::Checker *>(etsg->Checker()), nonConstExpr, signature,
                         nonConstExpr->Arguments());

    if (callee->IsIdentifier()) {
        if (!isStatic) {
            etsg->LoadThis(expr);
            etsg->StoreAccumulator(expr, calleeReg);
        }
    } else if (callee->IsMemberExpression()) {
        if (!isStatic) {
            etsg->Compile(callee->AsMemberExpression()->Object());
            if (etsg->GetAccumulatorType()->IsNeverType()) {
                return;
            }
            auto const *receiver = GetMemberReceiverType(callee->AsMemberExpression());
            etsg->ApplyConversion(callee->AsMemberExpression()->Object(), receiver);
            etsg->SetAccumulatorType(receiver);
            etsg->StoreAccumulator(expr, calleeReg);
        }
    } else if (callee->IsSuperExpression() || callee->IsThisExpression()) {
        ES2PANDA_ASSERT(expr->IsConstructorCall());
        etsg->Compile(callee);  // ctor is not a value!
        etsg->StoreAccumulator(expr, calleeReg);
    } else if (callee->IsIntrinsicNode()) {
        auto *reference = callee->AsIntrinsicNode();
        ES2PANDA_ASSERT(reference->Id() == "directmethod" || reference->Id() == "virtualmethod");
        auto *receiver = reference->Arguments()[2];
        etsg->Compile(receiver);
        if (etsg->GetAccumulatorType()->IsNeverType()) {
            return;
        }
        auto *owner = reference->Arguments()[0]->TsType();
        etsg->ApplyConversion(receiver, owner);
        etsg->SetAccumulatorType(owner);
        etsg->StoreAccumulator(expr, calleeReg);
    } else {
        ES2PANDA_UNREACHABLE();
    }

    EmitCall(expr, calleeReg, signature);

    // NOTE(kurnevichstanislav): #34488
    // BCO-workaround: a never-returning call diverts control, but the
    // bytecode optimizer's IR builder doesn't know that and walks into the
    // consumer ops with an undefined accumulator. Emit `throw createNeverError()`
    // after the call so the basic block terminates cleanly. Statically dead.
    if (signature->ReturnType()->IsNeverType()) {
        etsg->EmitNeverError(expr);
    }
}

void AstCompiler::Compile(const ir::ConditionalExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();

    auto *falseLabel = etsg->AllocLabel();
    auto *endLabel = etsg->AllocLabel();

    compiler::RegScope rs(etsg);
    compiler::Condition::Compile(etsg, expr->Test(), falseLabel);

    auto ttctx = compiler::TargetTypeContext(etsg, expr->TsType());

    etsg->Compile(expr->Consequent());
    etsg->ApplyConversion(expr->Consequent());
    etsg->Branch(expr, endLabel);

    etsg->SetLabel(expr, falseLabel);
    etsg->Compile(expr->Alternate());
    etsg->ApplyConversion(expr->Alternate());

    etsg->SetLabel(expr, endLabel);
    etsg->ApplyConversion(expr, expr->TsType());
    etsg->SetAccumulatorType(expr->TsType());
}

bool AstCompiler::HandleTopLevelGetter(const ir::Identifier *expr, CodeGen *etsg) const
{
    if (auto const *const variable = expr->Variable(); checker::Checker::IsVariableStatic(variable)) {
        if (auto const *const varType = variable->TsType();
            (varType->IsMethodType() && varType->AsMethodType()->IsAccessor())) {
            ES2PANDA_ASSERT(expr->Accessors() != nullptr);
            auto const *source = expr->Accessors()->Getter();
            ES2PANDA_ASSERT(source != nullptr);
            auto const *sig = source->Function()->Signature();
            ES2PANDA_ASSERT(sig != nullptr);
            etsg->CallExact(expr, sig->InternalName());
            etsg->SetAccumulatorType(expr->TsType());

            ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
            return true;
        }
    }
    return false;
}

void AstCompiler::Compile(const ir::Identifier *expr) const
{
    CodeGen *etsg = GetCodeGen();

    auto const *const smartType = expr->TsType();
    ES2PANDA_ASSERT(smartType != nullptr);

    auto ttctx = compiler::TargetTypeContext(etsg, smartType);

    ES2PANDA_ASSERT(expr->Variable() != nullptr);

    // Top-level accessor
    if (HandleTopLevelGetter(expr, etsg)) {
        return;
    }
    if (!expr->Variable()->HasFlag(varbinder::VariableFlags::TYPE_ALIAS)) {
        etsg->LoadVar(expr, expr->Variable());
    }

    if (smartType->IsReferenceType()) {
        auto checker = etsg->Checker();
        etsg->SetAccumulatorType(expr->Variable()->TsType());
        // A source refinement can still have a wider declaration slot.
        // Establish its runtime representation before publishing the lookup
        // view as the accumulator type; a source subtype proof alone is insufficient.
        if (!checker->Relation()->IsSubtypeOf(etsg->GetAccumulatorType(), smartType) ||
            !checker->Relation()->IsRuntimeSubtypeOf(etsg->GetAccumulatorType(), smartType)) {
            etsg->CheckedReferenceNarrowing(expr, smartType);
        } else if (smartType->IsUndefinedType()) {  // #31356
            etsg->CheckedReferenceNarrowing(expr, smartType);
        }
    } else if (smartType->IsPrimitiveType()) {
        etsg->ApplyConversionCast(expr, smartType);
    }
    etsg->SetAccumulatorType(smartType);
}

bool AstCompiler::CompileComputed(compiler::CodeGen *etsg, const ir::MemberExpression *expr)
{
    if (!expr->IsComputed()) {
        return false;
    }
    auto const *objectType = GetMemberReceiverType(expr);

    auto ottctx = compiler::TargetTypeContext(etsg, objectType);
    etsg->CompileAndCheck(expr->Object());

    if (objectType->IsNeverType()) {
        etsg->SetAccumulatorType(objectType);
        return true;
    }

    etsg->ApplyConversion(expr->Object(), objectType);
    etsg->SetAccumulatorType(objectType);
    compiler::VReg objReg = etsg->AllocReg();
    etsg->StoreAccumulator(expr, objReg);

    auto pttctx = compiler::TargetTypeContext(etsg, expr->Property()->TsType());

    etsg->CompileAndCheck(expr->Property());
    etsg->ApplyConversion(expr->Property(), expr->Property()->TsType());

    auto ttctx = compiler::TargetTypeContext(etsg, expr->TsType());

    ES2PANDA_ASSERT(objectType->IsArrayType());
    etsg->LoadArrayElement(expr, objReg);

    etsg->GuardUncheckedType(expr, expr->UncheckedType(), expr->TsType());
    etsg->ApplyConversion(expr);

    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
    return true;
}

void AstCompiler::Compile(const ir::MemberExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();

    compiler::RegScope rs(etsg);

    if (CompileComputed(etsg, expr)) {
        return;
    }

    if (HandleArrayTypeLengthProperty(expr, etsg)) {
        return;
    }

    if (HandleStaticProperties(expr, etsg)) {
        return;
    }

    auto const *objectType = GetMemberReceiverType(expr);

    auto ottctx = compiler::TargetTypeContext(etsg, objectType);
    etsg->CompileAndCheck(expr->Object());

    if (objectType->IsNeverType()) {
        etsg->SetAccumulatorType(objectType);
        return;
    }

    etsg->ApplyConversion(expr->Object(), objectType);
    etsg->SetAccumulatorType(objectType);
    compiler::VReg objReg = etsg->AllocReg();
    etsg->StoreAccumulator(expr, objReg);
    ES2PANDA_ASSERT(expr->TsType() != nullptr);
    auto ttctx = compiler::TargetTypeContext(etsg, expr->TsType());
    ES2PANDA_ASSERT(expr->PropVar()->TsType() != nullptr);
    const checker::Type *const variableType = expr->PropVar()->TsType();
    ES2PANDA_ASSERT(variableType != nullptr);
    if ((variableType->IsMethodType() && variableType->AsMethodType()->IsAccessor())) {
        ES2PANDA_ASSERT(expr->Accessors() != nullptr);
        auto const *source = expr->Accessors()->Getter();
        ES2PANDA_ASSERT(source != nullptr);
        auto const *signature = source->Function()->Signature();
        ES2PANDA_ASSERT(signature != nullptr);
        if (expr->Object()->IsSuperExpression()) {
            etsg->CallExact(expr, signature->InternalName(), objReg);
        } else {
            etsg->CallVirtual(expr, signature, objReg);
        }
    } else {
        etsg->LoadProperty(expr, variableType, objReg, etsg->FormClassPropReference(expr->PropVar()));
    }

    etsg->GuardUncheckedType(expr, expr->UncheckedType(), expr->TsType());

    if (expr->TsType()->IsUndefinedType()) {
        etsg->CheckedReferenceNarrowing(expr, expr->TsType());
    }

    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

bool AstCompiler::HandleArrayTypeLengthProperty(const ir::MemberExpression *expr, CodeGen *etsg) const
{
    auto const *objectType = GetMemberReceiverType(expr);
    ES2PANDA_ASSERT(objectType != nullptr);
    auto &propName = expr->Property()->AsIdentifier()->Name();
    if (objectType->IsArrayType() && propName.Is("length")) {
        auto ottctx = compiler::TargetTypeContext(etsg, objectType);
        etsg->CompileAndCheck(expr->Object());
        etsg->ApplyConversion(expr->Object(), objectType);
        etsg->SetAccumulatorType(objectType);

        compiler::VReg objReg = etsg->AllocReg();
        etsg->StoreAccumulator(expr, objReg);

        auto ttctx = compiler::TargetTypeContext(etsg, expr->TsType());
        etsg->LoadArrayLength(expr, objReg);
        etsg->ApplyConversion(expr, expr->TsType());
        return true;
    }
    return false;
}

bool AstCompiler::HandleStaticProperties(const ir::MemberExpression *expr, CodeGen *etsg) const
{
    if (auto const *const variable = expr->PropVar(); checker::Checker::IsVariableStatic(variable)) {
        auto ttctx = compiler::TargetTypeContext(etsg, expr->TsType());

        if (auto const *const varType = variable->TsType();
            (varType->IsMethodType() && varType->AsMethodType()->IsAccessor())) {
            ES2PANDA_ASSERT(expr->Accessors() != nullptr);
            auto const *source = expr->Accessors()->Getter();
            ES2PANDA_ASSERT(source != nullptr);
            auto const *sig = source->Function()->Signature();
            ES2PANDA_ASSERT(sig != nullptr);
            etsg->CallExact(expr, sig->InternalName());
            etsg->SetAccumulatorType(expr->TsType());
        } else {
            util::StringView const fullName = etsg->FormClassPropReference(variable);
            etsg->LoadStaticProperty(expr, varType, fullName);
            etsg->ApplyConversion(expr, expr->TsType());
        }

        etsg->GuardUncheckedType(expr, expr->UncheckedType(), expr->TsType());
        ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));

        return true;
    }

    return false;
}

void AstCompiler::Compile([[maybe_unused]] const ir::ObjectExpression *expr) const
{
    ES2PANDA_UNREACHABLE();
}

void AstCompiler::Compile(const ir::SequenceExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();
    for (const auto *it : expr->Sequence()) {
        etsg->Compile(it);
    }
}

void AstCompiler::Compile(const ir::SuperExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->LoadThis(expr);
    etsg->SetAccumulatorType(etsg->GetAccumulatorType()->AsObjectType()->SuperType());
    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

void AstCompiler::Compile(const ir::TemplateLiteral *expr) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->BuildTemplateString(expr);
    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

void AstCompiler::Compile(const ir::ThisExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->LoadThis(expr);
    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

void AstCompiler::Compile([[maybe_unused]] const ir::TypeofExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();
    ir::Expression *arg = expr->Argument();
    etsg->Compile(arg);
    if (expr->TsType()->IsStringType() && expr->TsType()->HasTypeFlag(checker::TypeFlag::STRING_LITERAL)) {
        etsg->LoadAccumulatorString(expr, expr->TsType()->AsStringType()->GetValue());
        return;
    }
    auto argReg = etsg->AllocReg();
    etsg->StoreAccumulator(expr, argReg);
    etsg->EmitEtsTypeof(expr, argReg);
    etsg->SetAccumulatorType(expr->TsType());
}

void AstCompiler::Compile(const ir::UnaryExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();
    auto ttctx = compiler::TargetTypeContext(etsg, expr->Argument()->TsType());

    etsg->Compile(expr->Argument());
    etsg->ApplyConversion(expr->Argument(), expr->Argument()->TsType());

    etsg->Unary(expr, expr->OperatorType());
    etsg->ApplyConversion(expr, expr->TsType());

    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

void AstCompiler::Compile([[maybe_unused]] const ir::BigIntLiteral *expr) const
{
    CodeGen *etsg = GetCodeGen();
    compiler::TargetTypeContext ttctx = compiler::TargetTypeContext(etsg, expr->TsType());
    compiler::RegScope rs {etsg};
    etsg->LoadAccumulatorBigInt(expr, expr->Str());
    const compiler::VReg value = etsg->AllocReg();
    etsg->StoreAccumulator(expr, value);
    etsg->CreateBigIntObject(expr, value);
    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

void AstCompiler::Compile(const ir::BooleanLiteral *expr) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->LoadAccumulatorBoolean(expr, expr->Value());
    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

void AstCompiler::Compile(const ir::CharLiteral *expr) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->LoadAccumulatorChar(expr, expr->Char());
    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

void AstCompiler::Compile(const ir::NullLiteral *expr) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->LoadAccumulatorNull(expr);
}

void AstCompiler::Compile(const ir::NumberLiteral *expr) const
{
    CodeGen *etsg = GetCodeGen();
    auto ttctx = compiler::TargetTypeContext(etsg, expr->TsType());

    if (expr->Number().IsInt()) {
        if (util::Helpers::IsTargetFitInSourceRange<checker::ByteType::UType, checker::IntType::UType>(
                expr->Number().GetInt())) {  // CC-OFF(G.FMT.06-CPP) project code style
            etsg->LoadAccumulatorByte(expr, static_cast<int8_t>(expr->Number().GetInt()));
        } else if (util::Helpers::IsTargetFitInSourceRange<checker::ShortType::UType, checker::IntType::UType>(
                       expr->Number().GetInt())) {  // CC-OFF(G.FMT.06-CPP) project code style
            etsg->LoadAccumulatorShort(expr, static_cast<int16_t>(expr->Number().GetInt()));
        } else {
            etsg->LoadAccumulatorInt(expr, static_cast<int32_t>(expr->Number().GetInt()));
        }
    } else if (expr->Number().IsLong()) {
        etsg->LoadAccumulatorWideInt(expr, expr->Number().GetLong());
    } else if (expr->Number().IsFloat()) {
        etsg->LoadAccumulatorFloat(expr, expr->Number().GetFloat());
    } else {
        etsg->LoadAccumulatorDouble(expr, expr->Number().GetDouble());
    }

    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), expr->TsType()));
}

void AstCompiler::Compile(const ir::StringLiteral *expr) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->LoadAccumulatorString(expr, expr->Str());
    etsg->SetAccumulatorType(expr->TsType());
}

void AstCompiler::Compile(const ir::BlockStatement *st) const
{
    CodeGen *etsg = GetCodeGen();
    compiler::LocalRegScope lrs(etsg, st->Scope());

    etsg->CompileStatements(st->Statements());
}

template <typename CodeGen>
static void CompileImpl(const ir::BreakStatement *self, [[maybe_unused]] CodeGen *cg)
{
    compiler::Label *target = cg->ControlFlowChangeBreak(self->Ident());
    cg->Branch(self, target);
}

void AstCompiler::Compile(const ir::BreakStatement *st) const
{
    CodeGen *etsg = GetCodeGen();
    if (etsg->ExtendWithFinalizer(st->Parent(), st)) {
        return;
    }
    CompileImpl(st, etsg);
}

void AstCompiler::Compile([[maybe_unused]] const ir::ClassDeclaration *st) const {}
void AstCompiler::Compile([[maybe_unused]] const ir::AnnotationDeclaration *st) const {}
void AstCompiler::Compile([[maybe_unused]] const ir::AnnotationUsage *st) const {}

static void CompileImpl(const ir::ContinueStatement *self, CodeGen *etsg)
{
    compiler::Label *target = etsg->ControlFlowChangeContinue(self->Ident());
    etsg->Branch(self, target);
}

void AstCompiler::Compile(const ir::ContinueStatement *st) const
{
    CodeGen *etsg = GetCodeGen();
    if (etsg->ExtendWithFinalizer(st->Parent(), st)) {
        return;
    }
    CompileImpl(st, etsg);
}

static void CompileImpl(const ir::DoWhileStatement *self, CodeGen *etsg)
{
    auto *startLabel = etsg->AllocLabel();
    compiler::LabelTarget labelTarget(etsg);

    etsg->SetLabel(self, startLabel);

    {
        compiler::LocalRegScope regScope(etsg, self->Scope());
        compiler::LabelContext labelCtx(etsg, labelTarget);
        etsg->Compile(self->Body());
    }

    etsg->SetLabel(self, labelTarget.ContinueTarget());
    compiler::Condition::Compile(etsg, self->Test(), labelTarget.BreakTarget());

    etsg->Branch(self, startLabel);
    etsg->SetLabel(self, labelTarget.BreakTarget());
}

void AstCompiler::Compile(const ir::DoWhileStatement *st) const
{
    CodeGen *etsg = GetCodeGen();
    CompileImpl(st, etsg);
}

void AstCompiler::Compile([[maybe_unused]] const ir::EmptyStatement *st) const {}

void AstCompiler::Compile(const ir::ExpressionStatement *st) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->Compile(st->GetExpression());
}

void AstCompiler::Compile([[maybe_unused]] const ir::ForOfStatement *st) const
{
    ES2PANDA_UNREACHABLE();
}

void AstCompiler::Compile(const ir::ForUpdateStatement *st) const
{
    CodeGen *etsg = GetCodeGen();
    compiler::LocalRegScope declRegScope(etsg, st->Scope()->DeclScope()->InitScope());

    if (st->Init() != nullptr) {
        ES2PANDA_ASSERT(st->Init()->IsVariableDeclaration() || st->Init()->IsExpression());
        etsg->Compile(st->Init());
    }

    auto *startLabel = etsg->AllocLabel();
    compiler::LabelTarget labelTarget(etsg);
    auto labelCtx = compiler::LabelContext(etsg, labelTarget);
    etsg->SetLabel(st, startLabel);

    {
        compiler::LocalRegScope regScope(etsg, st->Scope());

        if (st->Test() != nullptr) {
            compiler::Condition::Compile(etsg, st->Test(), labelTarget.BreakTarget());
        }

        etsg->Compile(st->Body());
        etsg->SetLabel(st, labelTarget.ContinueTarget());
    }

    if (st->Update() != nullptr) {
        etsg->Compile(st->Update());
    }

    etsg->Branch(st, startLabel);
    etsg->SetLabel(st, labelTarget.BreakTarget());
}

void AstCompiler::Compile(const ir::IfStatement *st) const
{
    CodeGen *etsg = GetCodeGen();

    auto *consequentEnd = etsg->AllocLabel();
    compiler::Label *statementEnd = consequentEnd;

    compiler::Condition::Compile(etsg, st->Test(), consequentEnd);

    etsg->Compile(st->Consequent());

    if (st->Alternate() != nullptr) {
        statementEnd = etsg->AllocLabel();
        etsg->Branch(etsg->Insns().back()->Node(), statementEnd);

        etsg->SetLabel(st, consequentEnd);
        etsg->Compile(st->Alternate());
    }

    etsg->SetLabel(st, statementEnd);
}

static void CompileImpl(const ir::LabelledStatement *self, CodeGen *cg)
{
    compiler::LabelContext labelCtx(cg, self);
    cg->Compile(self->Body());
}

void AstCompiler::Compile(const ir::LabelledStatement *st) const
{
    CodeGen *etsg = GetCodeGen();
    CompileImpl(st, etsg);
}

static bool HasNonReturningResult(CodeGen *codegen)
{
    auto *type = codegen->ReturnType();
    return checker::RuntimeTypeQuery(type->Domain()).Get(type, checker::RuntimeTypeUse::RETURN).kind ==
           checker::RuntimeType::Kind::NON_RETURNING;
}

static void EmitDefaultValueOrVoidReturn(CodeGen *etsg, const ir::ReturnStatement *st)
{
    if (HasNonReturningResult(etsg)) {
        // Never has a void runtime result slot, but cannot execute a return.
        etsg->EmitNeverError(st);
        return;
    }
    if (!etsg->Context()->config->options->IsStacklessCoros() && etsg->IsAsync()) {
        etsg->LoadAccumulatorUndefined(st);
        etsg->ReturnAcc(st);
        return;
    }

    if (etsg->ReturnType()->IsVoidType()) {
        etsg->EmitReturnVoid(st);
        return;
    }

    etsg->LoadDefaultValue(st, etsg->ReturnType());
    etsg->ReturnAcc(st);
}

static void HandleControlFlowChangeOnReturn(CodeGen *etsg)
{
    if (etsg->CheckControlFlowChange()) {
        etsg->ControlFlowChangeBreak();
    }
}

static void CompileReturnWithoutArgument(CodeGen *etsg, const ir::ReturnStatement *st)
{
    if (etsg->ExtendWithFinalizer(st->Parent(), st)) {
        return;
    }

    HandleControlFlowChangeOnReturn(etsg);
    EmitDefaultValueOrVoidReturn(etsg, st);
}

static bool TryCompileVoidCallReturn(CodeGen *etsg, const ir::ReturnStatement *st, const ir::Expression *argument)
{
    if (!argument->IsCallExpression() || !argument->AsCallExpression()->Signature()->ReturnType()->IsVoidType()) {
        return false;
    }

    etsg->Compile(argument);
    CompileReturnWithoutArgument(etsg, st);
    return true;
}

void AstCompiler::Compile(const ir::ReturnStatement *st) const
{
    CodeGen *etsg = GetCodeGen();
    auto *const argument = st->Argument();
    if (argument == nullptr) {
        CompileReturnWithoutArgument(etsg, st);
        return;
    }

    if (TryCompileVoidCallReturn(etsg, st, argument)) {
        return;
    }
    auto ttctx = compiler::TargetTypeContext(etsg, st->ReturnType());
    etsg->Compile(argument);
    if (argument->TsType()->IsNeverType()) {
        // An empty source result supplies no value to convert or return. Its
        // reference N carrier is not the enclosing method's result convention;
        // emitting return.obj here is invalid for a scalar result slot. Preserve
        // the operand's effects and terminate even if its guard returns. A throw
        // crosses finalizers through their ordinary exception paths.
        etsg->EmitNeverError(st);
        return;
    }
    etsg->ApplyConversion(argument, st->ReturnType());
    if (etsg->ExtendWithFinalizer(st->Parent(), st)) {
        return;
    }
    if (etsg->CheckControlFlowChange()) {
        compiler::RegScope rs(etsg);
        compiler::VReg res = etsg->AllocReg();

        etsg->StoreAccumulator(st, res);
        etsg->ControlFlowChangeBreak();
        etsg->LoadAccumulator(st, res);
    }
    if (etsg->ReturnType()->IsVoidType()) {
        etsg->EmitReturnVoid(st);
        return;
    }
    if (HasNonReturningResult(etsg)) {
        etsg->EmitNeverError(st);
        return;
    }
    etsg->ReturnAcc(st);
}

static void CompileImpl(const ir::SwitchStatement *self, CodeGen *etsg)
{
    compiler::LocalRegScope lrs(etsg, self->Scope());
    compiler::SwitchBuilder builder(etsg, self);
    compiler::VReg tag = etsg->AllocReg();

    builder.CompileTagOfSwitch(tag);
    int32_t defaultIndex = -1;

    for (size_t i = 0; i < self->Cases().size(); i++) {
        const auto *clause = self->Cases()[i];

        if (clause->Test() == nullptr) {
            defaultIndex = i;
            continue;
        }

        builder.JumpIfCase(tag, i);
    }

    if (defaultIndex >= 0) {
        builder.JumpToDefault(defaultIndex);
    } else {
        builder.Break();
    }

    for (size_t i = 0; i < self->Cases().size(); i++) {
        builder.SetCaseTarget(i);
        builder.CompileCaseStatements(i);
    }
}

void AstCompiler::Compile(const ir::SwitchStatement *st) const
{
    CodeGen *etsg = GetCodeGen();
    CompileImpl(st, etsg);
}

void AstCompiler::Compile(const ir::ThrowStatement *st) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->ThrowException(st->Argument());
}

void AstCompiler::Compile(const ir::TryStatement *st) const
{
    CodeGen *etsg = GetCodeGen();

    compiler::TryContext tryCtx(etsg, etsg->Allocator(), st);

    compiler::LabelPair tryLabelPair(etsg->AllocLabel(), etsg->AllocLabel());

    for (ir::CatchClause *clause : st->CatchClauses()) {
        tryCtx.AddNewCathTable(checker::RuntimeTypeQuery(clause->TsType()->AsObjectType()->Domain())
                                   .Get(clause->TsType()->AsObjectType())
                                   .name,
                               tryLabelPair);
    }

    compiler::Label *statementEnd = etsg->AllocLabel();
    auto catchTables = tryCtx.GetCatchTable();

    etsg->SetLabel(st, tryLabelPair.Begin());
    etsg->Compile(st->Block());
    etsg->Branch(st, statementEnd);
    etsg->SetLabel(st, tryLabelPair.End());

    ES2PANDA_ASSERT(st->CatchClauses().size() == catchTables.size());

    for (uint32_t i = 0; i < st->CatchClauses().size(); i++) {
        etsg->SetLabel(st, catchTables.at(i)->LabelSet().CatchBegin());

        etsg->Compile(st->CatchClauses().at(i));

        etsg->Branch(st, statementEnd);
    }

    etsg->SetLabel(st, statementEnd);

    auto trycatchLabelPair = compiler::LabelPair(tryLabelPair.Begin(), statementEnd);

    tryCtx.EmitFinalizer(trycatchLabelPair);
}

void AstCompiler::Compile(const ir::VariableDeclarator *st) const
{
    CodeGen *etsg = GetCodeGen();
    auto lref = compiler::LReference::Create(etsg, st->Id(), true);
    auto ttctx = compiler::TargetTypeContext(etsg, st->TsType());

    if (st->Init() != nullptr) {
        etsg->Compile(st->Init());
        etsg->ApplyConversion(st->Init(), st->Id()->AsIdentifier()->Variable()->TsType());
    } else {
        etsg->LoadDefaultValue(st, st->Id()->AsIdentifier()->Variable()->TsType());
    }

    // ????????????????????????????????????? is this meaningfull????
    etsg->ApplyConversion(st, st->TsType());
    lref.SetValue();
}

void AstCompiler::Compile(const ir::VariableDeclaration *st) const
{
    CodeGen *etsg = GetCodeGen();
    for (const auto *it : st->Declarators()) {
        etsg->Compile(it);
    }
}

template <typename CodeGen>
static void CompileImpl(const ir::WhileStatement *whileStmt, [[maybe_unused]] CodeGen *cg)
{
    compiler::LabelTarget labelTarget(cg);

    cg->SetLabel(whileStmt, labelTarget.ContinueTarget());
    compiler::Condition::Compile(cg, whileStmt->Test(), labelTarget.BreakTarget());

    {
        compiler::LocalRegScope regScope(cg, whileStmt->Scope());
        compiler::LabelContext labelCtx(cg, labelTarget);
        cg->Compile(whileStmt->Body());
    }

    cg->Branch(whileStmt, labelTarget.ContinueTarget());
    cg->SetLabel(whileStmt, labelTarget.BreakTarget());
}

void AstCompiler::Compile(const ir::WhileStatement *st) const
{
    CodeGen *etsg = GetCodeGen();
    CompileImpl(st, etsg);
}

void AstCompiler::Compile(const ir::TSArrayType *node) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->LoadAccumulatorPoison(node, node->TsType());
}

void AstCompiler::CompileCastPrimitives(const ir::Expression *expr, checker::Type const *targetType) const
{
    CodeGen *etsg = GetCodeGen();

    switch (checker::Checker::TypeKind(targetType)) {
        case checker::TypeFlag::BOOLEAN: {
            etsg->CastToBoolean(expr);
            break;
        }
        case checker::TypeFlag::CHAR: {
            etsg->CastToChar(expr);
            break;
        }
        case checker::TypeFlag::BYTE: {
            etsg->CastToByte(expr);
            break;
        }
        case checker::TypeFlag::SHORT: {
            etsg->CastToShort(expr);
            break;
        }
        case checker::TypeFlag::INT: {
            etsg->CastToInt(expr);
            break;
        }
        case checker::TypeFlag::LONG: {
            etsg->CastToLong(expr);
            break;
        }
        case checker::TypeFlag::FLOAT: {
            etsg->CastToFloat(expr);
            break;
        }
        case checker::TypeFlag::DOUBLE: {
            etsg->CastToDouble(expr);
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
    etsg->SetAccumulatorType(targetType);
}

void AstCompiler::CompileCast(const ir::TSAsExpression *expr, checker::Type const *targetType) const
{
    CodeGen *etsg = GetCodeGen();

    if (expr->Expr()->TsType()->IsVoidType()) {
        etsg->LoadAccumulatorUndefined(expr);
        etsg->SetAccumulatorType(etsg->Checker()->GlobalUndefinedType());
    }

    if (etsg->Checker()->Relation()->IsSubtypeOf(expr->Expr()->TsType(), etsg->Checker()->GlobalNeverType())) {
        etsg->LoadAccumulatorUndefined(expr);
        etsg->SetAccumulatorType(targetType);
        return;
    }

    if (targetType->IsReferenceType() || targetType->IsVoidType()) {
        etsg->CheckedReferenceNarrowing(expr, targetType);
    } else {
        CompileCastPrimitives(expr, targetType);
    }
}

void AstCompiler::Compile(const ir::TSAsExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();
    etsg->Compile(expr->Expr());

    const auto *const targetType = expr->TsType();

    if (!etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), targetType)) {
        auto ttctx = compiler::TargetTypeContext(etsg, nullptr);
        CompileCast(expr, targetType);
        ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), targetType));
    }
}

void AstCompiler::Compile([[maybe_unused]] const ir::TSInterfaceDeclaration *st) const {}

void AstCompiler::Compile(const ir::TSNonNullExpression *expr) const
{
    CodeGen *etsg = GetCodeGen();
    compiler::RegScope rs(etsg);

    etsg->CompileAndCheck(expr->Expr());
    if (etsg->GetAccumulatorType()->IsVoidType()) {
        etsg->ApplyConversion(expr->Expr(), etsg->Checker()->GlobalUndefinedType());
    }

    // The result retains the operand's symbolic membership. A lookup view can
    // erase T to its upper bound and cannot replace the checked expression type.
    auto const *resultType = expr->TsType();

    if (!etsg->Checker()->Relation()->IsDisjointFromNullish(etsg->GetAccumulatorType())) {
        if (etsg->Checker()->Relation()->IsDisjointFromNull(etsg->GetAccumulatorType())) {
            etsg->EmitNullcheck(expr);
            etsg->SetAccumulatorType(resultType);
        } else {
            auto arg = etsg->AllocReg();
            etsg->StoreAccumulator(expr, arg);

            auto endLabel = etsg->AllocLabel();

            etsg->BranchIfNotNullish(expr, endLabel);
            etsg->EmitNullishException(expr);

            etsg->SetLabel(expr, endLabel);
            etsg->LoadAccumulator(expr, arg);
            etsg->AssumeNonNullish(expr, resultType);
        }
    }

    // A null check can still appear to fall through in bytecode analysis.
    // Terminate that edge after the actual assertion so it cannot contribute
    // a reference accumulator to a join that accepts only scalar values.
    if (!checker::CanCompleteNormally(etsg->Checker(), expr, resultType)) {
        etsg->EmitNeverError(expr);
    }
    ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsSubtypeOf(resultType, expr->Expr()->TsType()));
    etsg->SetAccumulatorType(resultType);
}

void AstCompiler::Compile([[maybe_unused]] const ir::TSTypeAliasDeclaration *st) const {}

void AstCompiler::Compile([[maybe_unused]] const ir::TSQualifiedName *expr) const
{
    ES2PANDA_UNREACHABLE();
}

}  // namespace ark::es2panda::compiler

namespace ark::es2panda::compiler {
void AstCompiler::Compile(const ir::AstNode *node) const
{
    switch (node->Type()) {
#define DISPATCH_NODE(Tag, Node)                                                                                    \
    case ir::AstNodeType::Tag:                                                                                      \
        if constexpr (std::is_same_v<ir::Node, ir::OverloadDeclaration> ||                                          \
                      std::is_same_v<ir::Node, ir::NonNullishTypeNode> || std::is_same_v<ir::Node, ir::NullType> || \
                      std::is_same_v<ir::Node, ir::UndefinedType> ||                                                \
                      std::is_same_v<ir::Node, ir::StringLiteralType> || std::is_same_v<ir::Node, ir::UnionType> || \
                      std::is_same_v<ir::Node, ir::KeyofType>) {                                                    \
            return;                                                                                                 \
        } else if constexpr (std::is_same_v<ir::Node, ir::ResolvedImportDeclaration>) {                             \
            return Compile(static_cast<const ir::ImportDeclaration *>(node));                                       \
        } else if constexpr (std::is_same_v<ir::Node, ir::Module>) {                                                \
            return Compile(static_cast<const ir::BlockStatement *>(node));                                          \
        } else if constexpr (std::is_same_v<ir::Node, ir::StructDeclaration>) {                                     \
            return Compile(static_cast<const ir::ClassDeclaration *>(node));                                        \
        } else {                                                                                                    \
            return Compile(node->As##Node());                                                                       \
        }
        ACTIVE_AST_NODE_MAPPING(DISPATCH_NODE)
#undef DISPATCH_NODE
#define DISPATCH_PATTERN(ExprTag, PatternTag, Node, Pattern) \
    case ir::AstNodeType::ExprTag:                           \
        return Compile(node->As##Node());                   \
    case ir::AstNodeType::PatternTag:                        \
        return Compile(node->As##Pattern());
        AST_NODE_REINTERPRET_MAPPING(DISPATCH_PATTERN)
#undef DISPATCH_PATTERN
        default:
            ES2PANDA_UNREACHABLE();
    }
}
}  // namespace ark::es2panda::compiler

namespace ark::es2panda::compiler {
void AstCompiler::Compile([[maybe_unused]] const ir::UndefinedLiteral *node) const
{
    GetCodeGen()->LoadAccumulatorUndefined(node);
}
}  // namespace ark::es2panda::compiler

namespace ark::es2panda::compiler {
void AstCompiler::Compile([[maybe_unused]] const ir::Tuple *node) const
{
    // Tuple type nodes emit no bytecode.
}
}  // namespace ark::es2panda::compiler

namespace ark::es2panda::compiler {
void AstCompiler::Compile([[maybe_unused]] const ir::ReExportDeclaration *node) const {}
}  // namespace ark::es2panda::compiler
