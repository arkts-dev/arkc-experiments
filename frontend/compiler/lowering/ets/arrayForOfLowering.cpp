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

#include "checker/checker.h"
#include "checker/scopeContext.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/typeCreation.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/unionType.h"
#include "compiler/lowering/ets/arrayForOfLowering.h"
#include "compiler/lowering/ets/setJumpTarget.h"
#include "compiler/lowering/loopBody.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/expressions/identifier.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/whileStatement.h"
#include "parser/parser.h"

#include <string>
#include <string_view>
#include <vector>

namespace ark::es2panda::compiler {

std::string_view ArrayForOfLowering::Name() const
{
    return "ArrayForOfLowering";
}

static std::string GetDeclarationPrefix(ir::ForOfStatement *forOfStatement)
{
    if (auto *const left = forOfStatement->Left(); left->IsVariableDeclaration()) {
        return left->AsVariableDeclaration()->Kind() != ir::VariableDeclaration::VariableDeclarationKind::CONST
                   ? "let "
                   : "const ";
    }
    return "";
}

// A reference-array load has one VM instruction regardless of the component
// descriptor. Value arrays require a separate load for each primitive layout.
static ir::Expression *IndexedElement(public_lib::Context *ctx, ir::Identifier *receiver, ir::Identifier *index,
                                      const std::vector<checker::Type *> &layouts)
{
    auto ref = [ctx](ir::Identifier *id) { return id->Clone(ctx->Allocator(), nullptr); };
    ir::Expression *result = nullptr;
    for (auto *layout : layouts) {
        auto *load = ctx->parser->CreateFormattedExpression("(@@I1 as @@T2)[@@I3]", ref(receiver), layout, ref(index));
        result = result == nullptr ? load
                                   : ctx->parser->CreateFormattedExpression("@@I1 instanceof @@T2 ? @@E3 : @@E4",
                                                                            ref(receiver), layout, load, result);
    }
    return result;
}

static ir::Statement *LowerArrayLoop(public_lib::Context *ctx, ir::ForOfStatement *loop, checker::Type *sourceType,
                                     ir::Identifier *variable, checker::Type *bindingType)
{
    auto *checker = ctx->GetChecker();
    auto *source = Gensym(ctx);
    auto *index = Gensym(ctx);
    auto ref = [ctx](ir::Identifier *id) { return id->Clone(ctx->Allocator(), nullptr); };
    auto *parser = ctx->parser;
    std::vector<checker::Type *> arrays;
    std::vector<checker::Type *> objects;
    if (sourceType->IsUnionType()) {
        for (auto *member : sourceType->AsUnionType()->ConstituentTypes()) {
            if (member->IsArrayType()) {
                arrays.push_back(member);
            } else {
                objects.push_back(member->IsTupleType() ? member->AsTupleType()->GetWrapperType() : member);
            }
        }
    } else {
        arrays.push_back(sourceType);
    }
    ES2PANDA_ASSERT(!arrays.empty());
    std::vector<checker::Type *> layouts;
    std::vector<checker::Type *> referenceElements;
    for (auto *array : arrays) {
        if (array->AsArrayType()->IsValueArray()) {
            layouts.push_back(array);
        } else {
            referenceElements.push_back(array->AsArrayType()->ElementType());
        }
    }
    const bool hasReferences = !referenceElements.empty();
    if (hasReferences) {
        auto *element = checker::CreateUnionType(checker, std::move(referenceElements));
        layouts.insert(layouts.begin(), checker->CreateArrayType(element, false));
    }
    auto declaration = GetDeclarationPrefix(loop);
    auto bind = [&](ir::Expression *value) {
        return declaration.empty()
                   ? parser->CreateFormattedStatement("@@I1 = @@E2;", variable, value)
                   : parser->CreateFormattedStatement(declaration + "@@I1: @@T2 = @@E3;", variable, bindingType, value);
    };
    if (objects.empty()) {
        auto *length = Gensym(ctx);
        auto *value =
            !sourceType->IsUnionType()
                ? parser->CreateFormattedExpression("@@I1[@@I2]", ref(source), ref(index))
                : parser->CreateFormattedExpression("(@@E1 as @@T2)", IndexedElement(ctx, source, index, layouts),
                                                    checker::GetForOfElementType(checker, sourceType, loop->Right()));
        return parser->CreateFormattedStatement(
            "const @@I1 = @@E2; const @@I3 = @@I4.length; for (let @@I5: int = 0; @@I6 < @@I7; @@I8 = @@I9 + 1) { "
            "@@S10 }",
            source, loop->Right(), length, ref(source), index, ref(index), ref(length), ref(index), ref(index),
            bind(value));
    }

    auto *arrayType = checker::CreateUnionType(checker, std::move(arrays));
    auto *read = IndexedElement(ctx, source, index, layouts);
    if (hasReferences) {
        // The VM can distinguish reference arrays from iterator objects. Their
        // source element type above determines whether the load must check for undefined.
        layouts.front() = checker->CreateArrayType(checker->GlobalAnyType(), false);
    }
    auto *arrayTest = checker::CreateUnionType(checker, std::move(layouts));
    auto *elementType = checker::GetForOfElementType(checker, sourceType, loop->Right());
    auto *objectType = checker::CreateUnionType(checker, std::move(objects));
    ArenaVector<checker::Type *> arguments({elementType}, ctx->Allocator()->Adapter());
    auto *iteratorType = checker->GlobalBuiltinIteratorType()->SubstituteArguments(checker->Relation(), arguments);
    auto *iterator = Gensym(ctx);
    auto *step = Gensym(ctx);
    auto *item = Gensym(ctx);
    auto *open = parser->CreateFormattedExpression("@@I1 instanceof @@T2 ? undefined : ((@@I3 as @@T4)." +
                                                       std::string(Signatures::ITERATOR_METHOD) + "() as @@T5)",
                                                   ref(source), arrayTest, ref(source), objectType, iteratorType);
    return parser->CreateFormattedStatement(
        "const @@I1 = @@E2; const @@I3 = @@E4; let @@I5: int = 0;"
        " while (true) { let @@I6: @@T7;"
        " if (@@I8 === undefined) { if (@@I9 >= (@@I10 as @@T11).length) break;"
        " @@I12 = @@E13 as @@T14; @@I15 = @@I16 + 1; } else { const @@I17 = @@I18.next();"
        " if (@@I19.done) break; @@I20 = @@I21.value as @@T22; } @@S23 }",
        source, loop->Right(), iterator, open, index, item, elementType, ref(iterator), ref(index), ref(source),
        arrayType, ref(item), read, elementType, ref(index), ref(index), step, ref(iterator), ref(step), ref(item),
        ref(step), elementType, bind(ref(item)));
}

static ir::Statement *ProcessArrayForOf(public_lib::Context *ctx, ir::ForOfStatement *loop, checker::Type *sourceType)
{
    auto *checker = ctx->GetChecker();
    auto *binder = checker->Binder();
    auto scope = varbinder::LexicalScope<varbinder::Scope>::Enter(binder, NearestScope(loop));
    auto *left = loop->Left();
    auto *id = left->IsVariableDeclaration()
                   ? left->AsVariableDeclaration()->Declarators().front()->Id()->AsIdentifier()
                   : left->AsIdentifier();
    auto *variable = ctx->AllocNode<ir::Identifier>(id->Name(), ctx->Allocator());
    auto *block = LowerArrayLoop(ctx, loop, sourceType, variable, id->Variable()->TsType())->AsBlockStatement();
    block->SetParent(loop->Parent());
    block->SetRange(loop->Range());
    RefineSourceRanges(block);
    CheckLoweredNode(binder, checker, block);
    auto *statement = block->Statements().back();
    ES2PANDA_ASSERT(statement->IsWhileStatement() || statement->IsForUpdateStatement());
    auto *replacement = static_cast<ir::LoopStatement *>(statement);
    auto *body = (statement->IsWhileStatement() ? statement->AsWhileStatement()->Body()
                                                : statement->AsForUpdateStatement()->Body())
                     ->AsBlockStatement();
    body->AddStatement(loop->Body());
    RetargetLoopJumps(loop, replacement, body);
    BindTransferredLoopBody(binder, loop->Body(), body->Scope(),
                            left->IsVariableDeclaration() ? id->Variable() : nullptr);
    return block;
}

bool ArrayForOfLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively([ctx = Context()](ir::AstNode *node) -> ir::AstNode * {
        if (node->IsForOfStatement()) {
            auto *loop = node->AsForOfStatement();
            auto *type = ctx->GetChecker()->GetMemberLookupType(loop->Right()->TsType());
            if (type->IsArrayType() ||
                (type->IsUnionType() && type->AsUnionType()->AnyOfConstituentTypes(
                                            [](const checker::Type *member) { return member->IsArrayType(); }))) {
                return ProcessArrayForOf(ctx, loop, type);
            }
        }
        return node;
    });
    return true;
}

bool ArrayForOfLowering::PostconditionForProgram(const parser::Program *program)
{
    return !program->Ast()->IsAnyChild([](const ir::AstNode *ast) -> bool { return ast->IsForOfStatement(); });
}

}  // namespace ark::es2panda::compiler
