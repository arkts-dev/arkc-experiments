/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
#include "checker/typeErasure.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/memberExpression.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "typeFromLowering.h"

namespace ark::es2panda::compiler {

static std::string TypeResolveExpression(const std::string &name)
{
    std::string src {"Type.resolve"};
    src += "(\"";
    src += name;
    src += "\") as Type";
    return src;
}

static std::string PrimitiveReflectionExpression(const checker::Type *type, checker::Checker *checker)
{
    switch (checker->TypeKind(type)) {
        case checker::TypeFlag::BOOLEAN:
            return std::string(compiler::Signatures::BOOLEANTYPE_VAL);
        case checker::TypeFlag::BYTE:
            return std::string(compiler::Signatures::BYTETYPE_VAL);
        case checker::TypeFlag::CHAR:
            return std::string(compiler::Signatures::CHARTYPE_VAL);
        case checker::TypeFlag::SHORT:
            return std::string(compiler::Signatures::SHORTTYPE_VAL);
        case checker::TypeFlag::INT:
            return std::string(compiler::Signatures::INTTYPE_VAL);
        case checker::TypeFlag::LONG:
            return std::string(compiler::Signatures::LONGTYPE_VAL);
        case checker::TypeFlag::FLOAT:
            return std::string(compiler::Signatures::FLOATTYPE_VAL);
        case checker::TypeFlag::DOUBLE:
            return std::string(compiler::Signatures::DOUBLETYPE_VAL);
        case checker::TypeFlag::VOID:
            return std::string(compiler::Signatures::VOIDTYPE_VAL);
        default:
            ES2PANDA_UNREACHABLE();
    }
}

static std::string SpecialReflectionExpression(checker::Type *type)
{
    if (type->IsUndefinedType()) {
        return std::string(compiler::Signatures::UNDEFINEDTYPE_REF);
    }

    if (type->IsNullType()) {
        return std::string(compiler::Signatures::NULLTYPE_REF);
    }

    return "";
}

static bool IsTypeFrom(ir::Expression *callee)
{
    if (!callee->IsMemberExpression()) {
        return false;
    }

    auto *memberExpr = callee->AsMemberExpression();
    return memberExpr->HasMemberKind(ir::MemberExpressionKind::PROPERTY_ACCESS) &&
           memberExpr->Object()->IsIdentifier() &&
           memberExpr->Object()->AsIdentifier()->Name() == compiler::Signatures::TYPE &&
           memberExpr->Property()->IsIdentifier() &&
           memberExpr->Property()->AsIdentifier()->Name() == compiler::Signatures::FROM;
}

static std::string ReflectionExpression(ir::Expression *param, checker::Checker *checker)
{
    auto *source = param->TsType();
    auto *primitive = checker->MaybeUnboxType(source);
    if (primitive->IsPrimitiveType())
        return PrimitiveReflectionExpression(primitive, checker);
    checker::RuntimeTypeQuery query(checker->Types());
    if (source->IsObjectType()) {
        return TypeResolveExpression(query.Get(source).name.Mutf8());
    }

    if (source->IsArrayType()) {
        return TypeResolveExpression(query.Get(checker->GlobalBuiltinResizableArrayType()).name.Mutf8());
    }

    return SpecialReflectionExpression(source);
}

static ir::Expression *ReplaceTypeFrom(public_lib::Context *ctx, ir::CallExpression *ast)
{
    auto parser = ctx->parser;
    auto checker = ctx->GetChecker();
    auto *typeParams = ast->AsCallExpression()->TypeParams();

    ES2PANDA_ASSERT(typeParams != nullptr && typeParams->Params().size() == 1);

    auto *param = typeParams->Params().front();
    if (param->IsUnionType()) {
        checker->LogError(diagnostic::TYPE_FROM_UNION_TYPE_UNSUPPORTED, {}, ast->Start());
        return ast;
    }

    if (param->IsTuple()) {
        checker->LogError(diagnostic::TYPE_FROM_TUPLE_TYPE_UNSUPPORTED, {}, ast->Start());
        return ast;
    }

    if (param->IsStringLiteralType()) {
        checker->LogError(diagnostic::TYPE_FROM_STRING_LITERAL_TYPE_UNSUPPORTED, {}, ast->Start());
        return ast;
    }

    std::string src = ReflectionExpression(param, checker);
    if (src.empty()) {
        checker->LogError(diagnostic::TYPE_FROM_UNRESOLVABLE_TYPE, {}, ast->Start());
        return ast;
    }

    auto loweringResult = parser->CreateExpression(src);
    loweringResult->SetParent(ast->Parent());

    ScopesInitPhase::RunExternalNode(loweringResult, checker->Binder());
    checker->Binder()->ResolveReferencesForScope(loweringResult, NearestScope(loweringResult));
    checker->Analyzer().CheckNode(loweringResult);
    return loweringResult;
}

bool TypeFromLowering::PerformForProgram(parser::Program *program)
{
    using AstNodePtr = ir::AstNode *;
    program->Ast()->TransformChildrenRecursively(
        // CC-OFFNXT(G.FMT.14-CPP) project code style
        [ctx = Context()](ir::AstNode *ast) -> AstNodePtr {
            if (ast->IsCallExpression() && IsTypeFrom(ast->AsCallExpression()->Callee())) {
                return ReplaceTypeFrom(ctx, ast->AsCallExpression());
            }
            return ast;
        });

    return true;
}
}  // namespace ark::es2panda::compiler
