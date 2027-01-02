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

#include "assembler/assembly-program.h"
#include "ast_verifier/ASTVerifier.h"
#include "ast_verifier/invariants/modifierAccessValid.h"
#include "checker/checker.h"
#include "checker/signatureMatch.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typePrinter.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/awaitedType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/ets/wildcardType.h"
#include "checker/types/typeRelation.h"
#include "compiler/core/runtimeTypeEncoding.h"
#include "compiler/lowering/phase.h"
#include "compiler/lowering/util.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "parser/program/program.h"
#include "test/utils/checker_test.h"

#include <algorithm>
#include <gtest/gtest.h>
#include <limits>
#include <sstream>
#include <tuple>
#include <type_traits>
#include <utility>
#include <vector>

using GlobalObjectTypeTest = test::utils::CheckerTest;

namespace ark::es2panda {

TEST_F(GlobalObjectTypeTest, AstSourceRangePreservesCoordinatesAcrossRepresentationChanges)
{
    auto check = [&](size_t index, size_t line, size_t length, size_t lines) {
        lexer::SourceRange exact {lexer::SourcePosition {index, line, nullptr},
                                  lexer::SourcePosition {index + length, line + lines, nullptr}};
        ir::Identifier node(Allocator());
        node.SetRange(exact);
        EXPECT_FALSE(node.Range() != exact);
        auto *copy = node.Clone(Allocator(), nullptr);
        node.SetStart(exact.end);
        EXPECT_FALSE(node.Start() != exact.end);
        EXPECT_FALSE(copy->Range() != exact);
        node.SetEnd(exact.start);
        EXPECT_FALSE(node.End() != exact.start);
    };
    check(1234, 65534, 2047, 31);
    check(1234, 65535, 2048, 32);
    check(70000, 69999, 2, 0);
    if constexpr (sizeof(size_t) > sizeof(uint32_t)) {
        check(static_cast<size_t>(std::numeric_limits<uint32_t>::max()) + 1U, 15, 20, 1);
    }
    check(1, 0, 0, 0);
}

TEST_F(GlobalObjectTypeTest, SourceOffsetsCrossPagesAndSurviveCloning)
{
    std::string source = "module spans\n";
    source.resize(131072, ' ');
    ASSERT_TRUE(CheckSource("spans.ets", source));
    lexer::SourceMap map;
    EXPECT_EQ(map.Register(Program(), std::numeric_limits<uint32_t>::max()), 0U);
    auto base = map.Register(Program(), source.size());
    ASSERT_NE(base, 0U);
    auto eof = map.Position(base + static_cast<uint32_t>(source.size()));
    EXPECT_EQ(eof.index, source.size());
    EXPECT_EQ(eof.Program(), Program());
    auto *node = Allocator()->New<ir::Identifier>(Allocator());
    node->SetParent(Program()->Ast());
    EXPECT_EQ(ir::EnclosingModule(node), Program());
    EXPECT_EQ(node->Start().Program(), nullptr);
    EXPECT_EQ(ir::DiagnosticPosition(node).Program(), Program());
    for (auto length : {0U, 1U, 65534U, 65535U, 65536U, 126977U}) {
        auto start = lexer::SourcePosition::AtOffset(4095, Program());
        auto end = lexer::SourcePosition::AtOffset(4095 + length, Program());
        node->SetRange({start, end});
        auto *copy = node->Clone(Allocator(), nullptr);
        node->SetRange(lexer::SourceRange {});
        EXPECT_EQ(ir::EnclosingModule(copy), nullptr);
        EXPECT_EQ(copy->Start().Program(), Program());
        EXPECT_EQ(copy->Start().Line(), 1U);
        EXPECT_FALSE(copy->Start() != start);
        EXPECT_FALSE(copy->End() != end);
        EXPECT_FALSE(copy->Range() != lexer::SourceRange(start, end));
    }
}

TEST_F(GlobalObjectTypeTest, ReparentingRetainsTheWrittenLocation)
{
    bool checked = false;
    InitializeChecker("owner.ets", "module owner\nclass Owner {}", [&](auto *ctx) {
        for (auto const &input : ctx->programs) {
            if (input.get() == Program() || input->Ast() == nullptr || input->SourceCode().empty()) {
                continue;
            }
            auto *node = Allocator()->New<ir::Identifier>(Allocator());
            auto written = lexer::SourcePosition::AtOffset(1, input.get());
            node->SetRange({written, written});
            node->SetParent(Program()->Ast());
            EXPECT_EQ(ir::EnclosingModule(node), Program());
            EXPECT_EQ(ir::DiagnosticPosition(node).Program(), input.get());
            EXPECT_FALSE(node->Start() != written);
            node->SetParent(nullptr);
            EXPECT_EQ(ir::EnclosingModule(node), nullptr);
            EXPECT_FALSE(node->End() != written);
            auto other = lexer::SourcePosition::AtOffset(2, Program());
            node->SetEnd(other);
            EXPECT_FALSE(node->Range() != lexer::SourceRange(written, other));
            checked = true;
            break;
        }
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, ParameterExtrasSurviveIndependentEdits)
{
    using Parameter = ir::ParameterExpression;
    auto name = [this] { return Allocator()->New<ir::Identifier>(Allocator()); };
    auto *param = Allocator()->New<Parameter>(name(), nullptr, Parameter::Kind::OPTIONAL, Allocator(), name());
    auto *marker = Allocator()->New<ir::AnnotationUsage>(name(), Allocator());
    param->EmplaceAnnotation(marker);
    auto *copy = param->Clone(Allocator(), nullptr);
    ASSERT_TRUE(copy->IsOptional());
    ASSERT_NE(copy->Initializer(), nullptr);
    EXPECT_NE(copy->Initializer(), param->Initializer());
    EXPECT_EQ(copy->Initializer()->Parent(), copy);
    ASSERT_EQ(copy->Annotations().size(), 1U);
    EXPECT_NE(copy->Annotations().front(), marker);
    EXPECT_EQ(copy->Annotations().front()->Parent(), copy);
    copy->ClearAnnotations();
    EXPECT_NE(copy->Initializer(), nullptr);
    param->SetInitializer(nullptr);
    EXPECT_TRUE(param->HasAnnotations());
    EXPECT_EQ(param->Initializer(), nullptr);
}

TEST_F(GlobalObjectTypeTest, FunctionCopyOwnsItsDefaultBindings)
{
    ASSERT_TRUE(CheckSource("defaults.ets", R"(
        function pick(a: int, b: int = a, c: int = b): int { return c; }
    )"));
    auto *node = Program()->Ast()->FindChild([](auto *n) {
        return n->IsScriptFunction() && n->AsScriptFunction()->Params().size() == 3;
    });
    ASSERT_NE(node, nullptr);
    auto *source = node->AsScriptFunction();
    auto *copy = source->Clone(Allocator(), nullptr);
    auto const &steps = copy->Body()->AsBlockStatement()->Statements();
    ASSERT_EQ(steps.size(), 3U);
    EXPECT_EQ(copy->Params()[0]->AsParameterExpression()->DefaultDeclaration(), nullptr);
    for (size_t i = 1; i < copy->Params().size(); ++i) {
        auto *param = copy->Params()[i]->AsParameterExpression();
        auto *original = source->Params()[i]->AsParameterExpression();
        auto *binding = param->DefaultDeclaration();
        ASSERT_NE(binding, nullptr);
        EXPECT_EQ(binding, steps[i - 1]);
        EXPECT_EQ(binding->InitializedParameter(), param);
        EXPECT_NE(binding, original->DefaultDeclaration());
        EXPECT_NE(param->DeclaredIdent(), original->DeclaredIdent());
        EXPECT_EQ(param->DeclaredIdent()->Name(), original->DeclaredIdent()->Name());
    }
}

TEST_F(GlobalObjectTypeTest, TypeReferenceReplacesArgumentsInBothForms)
{
    auto name = [this] { return Allocator()->New<ir::Identifier>(Allocator()); };
    auto arguments = [this] {
        return Allocator()->New<ir::TSTypeParameterInstantiation>(ir::TypeArgumentView {});
    };
    for (bool qualified : {false, true}) {
        ir::Identifier *prefix[] {name()};
        using Qualifiers = ir::TypeReference::QualifierList;
        auto qualifiers = qualified ? Qualifiers {prefix, 1U} : Qualifiers {};
        auto *ref = Allocator()->New<ir::TypeReference>(name(), arguments(), Allocator(), qualifiers);
        auto *copy = ref->Clone(Allocator(), nullptr);
        EXPECT_EQ(copy->IsQualified(), qualified);
        EXPECT_NE(copy->BaseName(), ref->BaseName());
        EXPECT_EQ(copy->BaseName()->Parent(), copy);
        auto *original = copy->TypeArguments();
        ASSERT_NE(original, nullptr);
        EXPECT_NE(original, ref->TypeArguments());
        auto *replacement = arguments();
        copy->RewriteChildren([&](ir::AstNode *child) { return child == original ? replacement : child; });
        EXPECT_EQ(copy->TypeArguments(), replacement);
        EXPECT_EQ(replacement->Parent(), copy);
        EXPECT_EQ(original->Parent(), nullptr);
    }
}

TEST_F(GlobalObjectTypeTest, MethodNamesBindToTheirDeclarationDuringScopeInitialization)
{
    bool checked = false;
    ASSERT_TRUE(CheckSource("method_names.ets", R"(
        function shared(): int { return 1; }
        class A { static shared(): int { return 2; } }
        enum Color { Red, Blue }
    )", [&](auto *) {
        size_t matches = 0;
        Program()->Ast()->IterateRecursively([&](ir::AstNode *node) {
            if (!node->IsMethodDefinition()) {
                return;
            }
            auto *method = node->AsMethodDefinition();
            if (!method->Id()->Name().Is("shared") && !method->Id()->Name().Is("values")) {
                return;
            }
            ASSERT_NE(method->Id()->Variable(), nullptr);
            EXPECT_EQ(method->Id()->Variable()->Declaration()->Node(), method);
            EXPECT_EQ(method->Function()->Id()->Variable(), method->Id()->Variable());
            ++matches;
        });
        EXPECT_EQ(matches, 3U);
        checked = true;
    }));
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, SourceColumnsCountCodePointsWithinUtf8Runs)
{
    lexer::LineIndex index(util::StringView(u8"αβγX\r\n\n甲乙丙\U0001F600\U0001F600\u2028z\r\n\r\n\u2028\u2028"));
    auto check = [&](size_t offset, size_t line, size_t column) {
        auto location = index.GetLocation(lexer::SourcePosition {offset, line - 1U, nullptr});
        EXPECT_EQ(location.line, line);
        EXPECT_EQ(location.col, column);
        EXPECT_EQ(index.LineNumber(offset), line);
    };
    check(0, 1, 1);
    check(2, 1, 2);
    check(4, 1, 3);
    check(5, 1, 3);
    check(6, 1, 4);
    check(7, 1, 5);
    check(8, 1, 5);
    check(9, 2, 1);
    check(10, 3, 1);
    check(13, 3, 2);
    check(19, 3, 4);
    check(23, 3, 5);
    check(26, 3, 5);
    check(29, 3, 6);
    check(30, 4, 1);
    check(31, 4, 2);
    check(32, 4, 2);
    check(34, 5, 1);
    check(36, 6, 1);
    check(40, 7, 1);
    check(41, 8, 1);
}

TEST_F(GlobalObjectTypeTest, AstSourceRangeRetainsLongFileDiagnosticLocation)
{
    std::string source = "module large";
    source.append(69999, '\n');
    source += R"(function main(): void { let x:int = "bad" })";
    ASSERT_FALSE(CheckSource("large.ets", source));
    ASSERT_TRUE(Checker()->IsAnyError());
    auto const &error = GetAnyError();
    auto location = error.HasPosition() ? error.Position()->ToLocation() : *error.Location();
    EXPECT_EQ(location.line, 70000U);
    EXPECT_EQ(location.col, 37U);
}

TEST_F(GlobalObjectTypeTest, LongFileInstructionsRetainOriginLine)
{
    std::string source = "module large";
    source.append(65536, '\n');
    source += "export function sample(): int { return 73 }";
    auto output = RunCheckerWithCustomFunc("large.ets", source, [](ir::AstNode *) {});
    ASSERT_NE(output, nullptr);
    bool found = false;
    for (auto const &[name, function] : output->functionStaticTable) {
        if (name.find("large.sample:") == std::string::npos) {
            continue;
        }
        ASSERT_FALSE(function.ins.empty());
        for (auto const &ins : function.ins) {
            EXPECT_EQ(ins.insDebug.LineNumber(), 65537U);
        }
        found = true;
    }
    EXPECT_TRUE(found);
}

TEST_F(GlobalObjectTypeTest, ArenaOwnerDestroysResourcesBeforeHeapRelease)
{
    struct Resource {
        explicit Resource(bool &done) : destroyed(done) {}
        ~Resource()
        {
            destroyed = true;
        }
        bool &destroyed;
    };

    bool destroyed = false;
    auto owner = ArenaAllocator::NewOwned<Resource>(destroyed);
    auto before = EHeap::AllocatedSize();
    EXPECT_FALSE(destroyed);
    owner.reset();
    EXPECT_TRUE(destroyed);
    EXPECT_EQ(EHeap::AllocatedSize(), before);
}

TEST_F(GlobalObjectTypeTest, ExpectedTypesBelongToCheckingOnly)
{
    ASSERT_TRUE(CheckSource("expectations.ets", R"(
        function values(): int[] {
            let result: int[] = [1, 2];
            return result;
        }
    )"));
    auto *node = Program()->Ast()->FindChild([](auto *candidate) { return candidate->IsArrayExpression(); });
    ASSERT_NE(node, nullptr);
    auto *array = node->AsArrayExpression();
    ASSERT_NE(array->TsType(), nullptr);
    EXPECT_EQ(Checker()->ExpectedType(array), nullptr);
    Checker()->Expect(array, array->TsType());
    auto *copy = array->Clone(Allocator(), nullptr);
    EXPECT_FALSE(copy->IsProgram());
    EXPECT_EQ(Checker()->ExpectedType(copy), nullptr);
    EXPECT_EQ(Checker()->ExpectedType(array), array->TsType());
    Checker()->Expect(array, nullptr);
    EXPECT_EQ(Checker()->ExpectedType(array), nullptr);
}

TEST_F(GlobalObjectTypeTest, TypeArgumentsOutliveTheirBuilderAndCloneIndependently)
{
    ASSERT_TRUE(CheckSource("type_arguments.ets", R"(
        class Many<A, B, C, D, E> {}
        function f(x: Many<int, string, int, string, int>): void {}
    )"));
    auto *node = Program()->Ast()->FindChild([](auto *n) {
        return n->IsTSTypeParameterInstantiation() && n->AsTSTypeParameterInstantiation()->Params().size() == 5U;
    });
    ASSERT_NE(node, nullptr);
    auto *arguments = node->AsTSTypeParameterInstantiation();
    auto *copy = arguments->Clone(Allocator(), nullptr);
    auto view = copy->Params();
    static_assert(!std::is_assignable_v<decltype(view[0]), ir::TypeNode *>);
    ASSERT_EQ(view.size(), 5U);
    for (size_t i = 0; i < view.size(); ++i) {
        EXPECT_NE(view[i], arguments->Params()[i]);
        EXPECT_EQ(view[i]->Parent(), copy);
        EXPECT_EQ(arguments->Params()[i]->Parent(), arguments);
    }
    auto *previous = view[2];
    auto *next = previous->Clone(Allocator(), nullptr);
    copy->RewriteChildren([&](ir::AstNode *child) { return child == previous ? next : child; });
    EXPECT_EQ(view[2], next);
    EXPECT_EQ(previous->Parent(), nullptr);
    EXPECT_EQ(next->Parent(), copy);
    EXPECT_FALSE(next->Range() != previous->Range());
}

TEST_F(GlobalObjectTypeTest, TypeParameterSlotsRetainOrderAndProvenance)
{
    ASSERT_TRUE(CheckSource("parameter_slots.ets", "class Pair<A, B> {}"));
    auto *node = Program()->Ast()->FindChild([](auto *n) { return n->IsTSTypeParameterDeclaration(); });
    ASSERT_NE(node, nullptr);
    auto *original = node->AsTSTypeParameterDeclaration();
    auto *copy = original->Clone(Allocator(), nullptr);
    ASSERT_EQ(copy->Params().size(), 2U);
    EXPECT_TRUE(Program()->Ast()->IsProgram());
    EXPECT_FALSE(copy->IsProgram());
    auto *first = copy->Params().front();
    auto *second = copy->Params().back();
    auto *replacement = first->Clone(Allocator(), nullptr);
    size_t visited = 0;
    copy->RewriteChildren([&](ir::AstNode *child) -> ir::AstNode * {
        EXPECT_EQ(child, visited == 0 ? first : second);
        ++visited;
        return child == first ? replacement : child;
    });
    EXPECT_EQ(visited, 2U);
    EXPECT_EQ(copy->Params().front(), replacement);
    EXPECT_EQ(copy->Params().back(), second);
    EXPECT_FALSE(replacement->Range() != first->Range());
    EXPECT_EQ(replacement->Parent(), copy);
    EXPECT_EQ(first->Parent(), nullptr);
    EXPECT_FALSE(first->IsProgram());
    EXPECT_EQ(original->Params().front()->Parent(), original);
    EXPECT_NE(first, original->Params().front());
    auto before = EHeap::AllocatedSize();
    copy->RewriteChildren([](ir::AstNode *child) { return child; });
    EXPECT_EQ(EHeap::AllocatedSize(), before);
}

TEST_F(GlobalObjectTypeTest, PreorderVisitsReplacementOperandsAndLeavesInPostorder)
{
    ASSERT_TRUE(CheckSource("chain.ets", "function f(x: int): int { return x + x + x + x; }"));
    auto *root = Program()->Ast()->FindChild([](auto *n) { return n->IsBinaryExpression(); });
    ASSERT_NE(root, nullptr);
    auto *outer = root->AsBinaryExpression();
    auto *middle = outer->Left()->AsBinaryExpression();
    auto *inner = middle->Left()->AsBinaryExpression();
    auto *copy = inner->Clone(Allocator(), nullptr)->AsBinaryExpression();
    std::vector<ir::AstNode *> entered;
    std::vector<ir::AstNode *> left;
    root->PreTransformChildrenRecursively(
        [&](ir::AstNode *node) {
            entered.push_back(node);
            return node == inner ? copy : node;
        },
        [&](ir::AstNode *node) { left.push_back(node); });
    EXPECT_EQ(entered, (std::vector<ir::AstNode *> {middle, inner, copy->Left(), copy->Right(), middle->Right(),
                                                    outer->Right()}));
    EXPECT_EQ(left, (std::vector<ir::AstNode *> {copy->Left(), copy->Right(), copy, middle->Right(), middle,
                                                 outer->Right()}));
    EXPECT_EQ(middle->Left(), copy);
    EXPECT_EQ(copy->Parent(), middle);
    EXPECT_FALSE(copy->Range() != inner->Range());
    EXPECT_EQ(inner->Parent(), nullptr);
}

TEST_F(GlobalObjectTypeTest, PostorderRewritesBinaryChainsInEvaluationOrder)
{
    ASSERT_TRUE(CheckSource("chain.ets", "function f(x: int): int { return x + x + x + x; }"));
    auto *root = Program()->Ast()->FindChild([](auto *n) { return n->IsBinaryExpression(); });
    ASSERT_NE(root, nullptr);
    auto *outer = root->AsBinaryExpression();
    auto *middle = outer->Left()->AsBinaryExpression();
    auto *inner = middle->Left()->AsBinaryExpression();
    auto *replacement = inner->Left()->Clone(Allocator(), nullptr);
    std::vector<ir::AstNode *> expected {inner->Left(), inner->Right(), inner, middle->Right(), middle, outer->Right()};
    std::vector<ir::AstNode *> visited;
    root->TransformChildrenRecursivelyPostorder([&](ir::AstNode *node) -> ir::AstNode * {
        visited.push_back(node);
        if (node == inner) {
            return replacement;
        }
        if (node == middle->Right()) {
            EXPECT_EQ(middle->Left(), replacement);
            EXPECT_EQ(replacement->Parent(), middle);
        }
        return node;
    });
    EXPECT_EQ(visited, expected);
    EXPECT_FALSE(replacement->Range() != inner->Left()->Range());
    EXPECT_LT(replacement->End().index, inner->End().index);
    EXPECT_EQ(inner->Parent(), nullptr);
}

TEST_F(GlobalObjectTypeTest, DirectAndRecursiveReplacementsAdoptBeforeDescent)
{
    ASSERT_TRUE(CheckSource("slots.ets", "function f(): void { f(); }"));
    auto *node = Program()->Ast()->FindChild([](auto *n) {
        return n->IsExpressionStatement() && n->AsExpressionStatement()->GetExpression()->IsCallExpression();
    });
    ASSERT_NE(node, nullptr);
    auto *stmt = node->AsExpressionStatement()->Clone(Allocator(), nullptr);
    auto *old = stmt->GetExpression();
    auto *found = std::as_const(*stmt).FindChild([](auto *child) {
        static_assert(std::is_const_v<std::remove_pointer_t<decltype(child)>>);
        return child->IsCallExpression();
    });
    static_assert(std::is_same_v<decltype(found), const ir::AstNode *>);
    EXPECT_EQ(found, old);
    auto *call = old->Clone(Allocator(), nullptr)->AsCallExpression();
    stmt->RewriteChildren([&](ir::AstNode *child) {
        EXPECT_EQ(child, old);
        return call;
    });
    EXPECT_EQ(stmt->GetExpression(), call);
    EXPECT_EQ(old->Parent(), nullptr);
    EXPECT_EQ(call->Parent(), stmt);
    EXPECT_FALSE(call->Range() != old->Range());

    auto *next = call->Clone(Allocator(), nullptr);
    bool descended = false;
    stmt->TransformChildrenRecursivelyPreorder([&](ir::AstNode *child) -> ir::AstNode * {
        if (child == call) {
            return next;
        }
        if (child == next->Callee()) {
            EXPECT_EQ(next->Parent(), stmt);
            EXPECT_EQ(call->Parent(), nullptr);
            EXPECT_FALSE(next->Range() != call->Range());
            descended = true;
        }
        return child;
    });
    EXPECT_TRUE(descended);
    EXPECT_EQ(call->Parent(), nullptr);

    ArenaVector<ir::Statement *> statements(Allocator()->Adapter());
    auto *block = Allocator()->New<ir::BlockStatement>(Allocator(), std::move(statements));
    block->AddStatement(stmt);
    auto *extra = stmt->Clone(Allocator(), nullptr);
    std::vector<ir::AstNode *> visits;
    block->RewriteChildren([&](ir::AstNode *child) {
        visits.push_back(child);
        if (child == stmt) {
            block->AddStatement(extra);
        }
        return child;
    });
    EXPECT_EQ(visits, (std::vector<ir::AstNode *> {stmt, extra}));
    EXPECT_EQ(extra->Parent(), block);
}

TEST_F(GlobalObjectTypeTest, EmptyAnnotationReadsDoNotAllocate)
{
    ASSERT_TRUE(CheckSource("annotation_reads.ets", "class Empty {}"));
    auto *owner = FindClassType(Checker()->Binder(), "Empty")->AsObjectType()->GetDeclNode()->AsClassDefinition();
    ASSERT_FALSE(owner->HasAnnotations());
    auto before = EHeap::AllocatedSize();
    EXPECT_TRUE(owner->Annotations().empty());
    EXPECT_TRUE(std::as_const(*owner).Annotations().empty());
    EXPECT_EQ(EHeap::AllocatedSize(), before);
}

#ifndef NDEBUG
TEST_F(GlobalObjectTypeTest, ArenaDeallocationCountsBytes)
{
    auto adapter = EAllocatorAdapter<uint64_t> {};
    constexpr size_t COUNT = 9;
    auto *entries = adapter.allocate(COUNT);
    auto before = EHeap::FreedSize();
    adapter.deallocate(entries, COUNT);
    EXPECT_EQ(EHeap::FreedSize() - before, COUNT * sizeof(uint64_t));
}
#endif

TEST_F(GlobalObjectTypeTest, OverloadReferencesAreNotOwnedChildren)
{
    ASSERT_TRUE(CheckSource("overload_ownership.ets", "class Methods { run(): void {} }"));
    auto *node = Program()->Ast()->FindChild([](auto *n) {
        return n->IsMethodDefinition() && n->AsMethodDefinition()->Id() != nullptr &&
               n->AsMethodDefinition()->Id()->Name() == "run";
    });
    ASSERT_NE(node, nullptr);
    auto *prototype = node->AsMethodDefinition();
    auto before = EHeap::AllocatedSize();
    EXPECT_TRUE(prototype->Overloads().empty());
    EXPECT_EQ(EHeap::AllocatedSize(), before);

    // Merging two groups adopts each method before the old group is cleared.
    auto *group = prototype->Clone(Allocator(), nullptr);
    auto *owner = prototype->Clone(Allocator(), nullptr);
    auto *method = prototype->Clone(Allocator(), nullptr);
    group->AddOverload(method);
    owner->AddOverload(method);
    auto *owned = prototype->Clone(Allocator(), nullptr);
    group->AddOverload(owned);

    std::vector<ir::AstNode *> read;
    group->Iterate([&](auto *child) { read.push_back(child); });
    std::vector<ir::AstNode *> visited;
    group->RewriteChildren([&](auto *child) {
        visited.push_back(child);
        return child;
    });
    EXPECT_EQ(read, visited);
    ASSERT_EQ(visited.size(), 3U);
    EXPECT_EQ(visited.back(), owned);

    auto *copy = group->Clone(Allocator(), nullptr);
    ASSERT_EQ(copy->Overloads().size(), 2U);
    EXPECT_EQ(copy->Overloads().front(), method);
    EXPECT_EQ(method->Parent(), owner);
    EXPECT_NE(copy->Overloads().back(), owned);
    EXPECT_EQ(copy->Overloads().back()->Parent(), copy);
    EXPECT_EQ(copy->Overloads().back()->BaseOverloadMethod(), copy);

    auto *replacement = prototype->Clone(Allocator(), nullptr);
    group->RewriteChildren([&](ir::AstNode *child) { return child == owned ? replacement : child; });
    EXPECT_EQ(owned->Parent(), nullptr);
    EXPECT_EQ(owned->BaseOverloadMethod(), nullptr);
    EXPECT_FALSE(owned->Function()->IsOverload());
    EXPECT_EQ(replacement->Parent(), group);
    EXPECT_EQ(replacement->BaseOverloadMethod(), group);
    EXPECT_TRUE(replacement->Function()->IsOverload());
    group->ClearOverloads();
    EXPECT_EQ(method->Parent(), owner);
    EXPECT_EQ(method->BaseOverloadMethod(), owner);
    EXPECT_TRUE(method->Function()->IsOverload());
    EXPECT_EQ(replacement->Parent(), nullptr);
    EXPECT_FALSE(replacement->Function()->IsOverload());
}

TEST_F(GlobalObjectTypeTest, CheckingFieldsPreservesSyntaxUntilAccessorLowering)
{
    using Tree = std::vector<std::tuple<const ir::AstNode *, const ir::AstNode *, ir::ModifierFlags>>;
    auto snapshot = [](const ir::AstNode *root) {
        Tree result;
        root->IterateRecursively([&](const ir::AstNode *node) {
            result.emplace_back(node, node->Parent(), node->Modifiers());
        });
        return result;
    };
    public_lib::Context *context = nullptr;
    Tree bound;
    auto before = [&](public_lib::Context *ctx) {
        context = ctx;
        bound = snapshot(ctx->parserProgram->Ast());
    };
    ASSERT_TRUE(CheckSource("interface_field_ownership.ets", R"(
        interface Contract { value: int }
        class Own implements Contract { value: int = 1 }
        class Storage<T> {
            value: T;
            constructor(v: T) { this.value = v; }
        }
        class Inherited extends Storage<int> implements Contract {
            constructor() { super(2); }
        }
        class Base { protected id: int = 0 }
        class Derived extends Base { protected override id: int = 3 }
    )", before));
    ASSERT_FALSE(bound.empty());
    EXPECT_EQ(bound, snapshot(Program()->Ast()));

    auto phase = context->phaseManager->NextPhase();
    ASSERT_NE(phase, nullptr);
    ASSERT_EQ(phase->Name(), "FieldAccessorPhase");
    ASSERT_TRUE(phase->Apply(context));
    for (auto name : {"Own", "Inherited"}) {
        auto *owner = FindClassType(Checker()->Binder(), name)->AsObjectType();
        auto *definition = owner->GetDeclNode()->AsClassDefinition();
        size_t groups = 0;
        for (auto *member : definition->Body()) {
            if (!member->IsMethodDefinition() || !member->AsMethodDefinition()->IsGetter()) {
                continue;
            }
            ++groups;
            auto *getter = member->AsMethodDefinition();
            EXPECT_EQ(getter->Parent(), definition);
            ASSERT_EQ(getter->Overloads().size(), 1U);
            auto *setter = getter->Overloads().front();
            EXPECT_TRUE(setter->IsSetter());
            EXPECT_EQ(setter->Parent(), getter);
            auto *field = getter->Function()->BackingField();
            ASSERT_NE(field, nullptr);
            EXPECT_EQ(setter->Function()->BackingField(), field);
            EXPECT_EQ(field->Parent() == definition, std::string_view(name) == "Own");
            EXPECT_EQ(getter->Function()->InterfaceProperty(), nullptr);
            ASSERT_NE(getter->TsType(), nullptr);
            EXPECT_TRUE(getter->TsType()->AsMethodType()->HasSetter());
        }
        EXPECT_EQ(groups, 1U) << name;
    }
}

TEST_F(GlobalObjectTypeTest, SourceJudgmentsObeyEquivalenceAndPreorderLaws)
{
    InitializeChecker("source_judgment_laws.ets", R"(
        import { Tuple1, Tuple2, Function0, Function1, Function2, FunctionN } from "arkruntime";
        class Base {}
        class Derived extends Base {}
        class Invariant<T> {}
        class Bounded<T extends Base> {}
        class Scalar<T extends Int> {}
        class Chained<T extends Int, U extends T> {}
        enum NumericEnum { FIRST, SECOND }
        enum StringEnum { FIRST = "first", SECOND = "second" }
        class Producer<out T> {}
        class Consumer<in T> {}
        type BaseAlias = Base;
        type DerivedAlias = Derived;
        type ReadBase = readonly Base[];
        type ReadDerived = readonly Derived[];
        type MaybeBase = Base | undefined;
        type MaybeDerived = Derived | undefined;
        type Text = string;
        type One = [Base];
        type Two = [Base, Base];
        type OneCarrier = Tuple1<Base>;
        type TwoCarrier = Tuple2<Base, Base>;
        type Fixed = FixedArray<Base>;
        type FixedDerived = FixedArray<Derived>;
        type ArrayBase = Array<Base>;
        type ArrayDerived = Array<Derived>;
        type InvariantBase = Invariant<Base>;
        type InvariantDerived = Invariant<Derived>;
        type ProducerBase = Producer<Base>;
        type ProducerDerived = Producer<Derived>;
        type ConsumerBase = Consumer<Base>;
        type ConsumerDerived = Consumer<Derived>;
        type ArrowBase = (value: Base) => Base;
        type ArrowDerived = (value: Base) => Derived;
        type Callback = () => Base;
        type RestCallback = (...values: [Base]) => Base;
        type RestDerived = (...values: [Derived]) => Base;
        type RestPair = (...values: [Base, Base]) => Base;
        type SplitPair = (first: Base, ...values: [Base]) => Base;
        type FixedPair = (first: Base, second: Base) => Base;
        type Optional = (first?: Base) => Base;
        type OptionalEmpty = (first?: Base, ...values: []) => Base;
        type OptionalAny = (first?: Any) => Base;
        type OptionalAnyEmpty = (first?: Any, ...values: []) => Base;
        type ArrayRest = (...values: Base[]) => Base;
        type PrefixRest = (first: Base, ...values: Base[]) => Base;
        type UnionArgument = Invariant<Base | Derived>;
        type OptionalDerived = (value?: Derived) => Base;
        type DerivedRest = (...values: Derived[]) => Base;
        type Recursive = string | Array<Recursive>;
        type RecursiveSame = string | Array<RecursiveSame>;
        type RecursiveOther = Base | Array<RecursiveOther>;
        type FunctionZero = Function0<Base>;
        type FunctionOne = Function1<Base, Base>;
        type PackedOne = Function1<FixedArray<Base>, Base>;
        type PackedTwo = Function2<Base, FixedArray<Base>, Base>;
        type ErasedFunctionOne = Function1<Any, Any>;
        type ErasedPackedTwo = Function2<Any, Any, Any>;
        type NumericEnumAlias = NumericEnum;
        type StringEnumAlias = StringEnum;
        type GenericInvoke = FunctionN<Base>;
        type NumericChoices = Long | Double;
        type ConvertedUnion = Int | Boolean;
        type Many = (p0: Base, p1: Base, p2: Base, p3: Base, p4: Base, p5: Base, p6: Base, p7: Base, p8: Base, p9: Base, p10: Base, p11: Base, p12: Base, p13: Base, p14: Base, p15: Base, p16: Base) => Base;
    )");
    auto *checker = Checker();
    ASSERT_FALSE(checker->IsAnyError());
    std::vector<checker::Type *> types {
        checker->GlobalIntType(),           checker->GlobalLongType(),        checker->GlobalIntBuiltinType(),
        checker->GlobalLongBuiltinType(),   checker->GlobalBooleanType(),     checker->GlobalBooleanBuiltinType(),
        checker->GlobalVoidType(),          checker->GlobalUndefinedType(),   checker->GlobalNullType(),
        checker->GlobalByteType(),          checker->GlobalShortType(),       checker->GlobalCharType(),
        checker->GlobalFloatType(),         checker->GlobalDoubleType(),      checker->GlobalByteBuiltinType(),
        checker->GlobalShortBuiltinType(),  checker->GlobalCharBuiltinType(), checker->GlobalFloatBuiltinType(),
        checker->GlobalDoubleBuiltinType(), checker->GlobalBigIntType(),      checker->GlobalNeverType(),
        checker->GlobalAnyType(),           checker->GlobalObjectType()};
    for (auto name : {"BaseAlias",
                      "DerivedAlias",
                      "ReadBase",
                      "ReadDerived",
                      "MaybeBase",
                      "MaybeDerived",
                      "Text",
                      "One",
                      "Two",
                      "OneCarrier",
                      "TwoCarrier",
                      "Fixed",
                      "FixedDerived",
                      "ArrayBase",
                      "ArrayDerived",
                      "InvariantBase",
                      "InvariantDerived",
                      "ProducerBase",
                      "ProducerDerived",
                      "ConsumerBase",
                      "ConsumerDerived",
                      "ArrowBase",
                      "ArrowDerived",
                      "Callback",
                      "RestCallback",
                      "RestDerived",
                      "RestPair",
                      "SplitPair",
                      "FixedPair",
                      "Optional",
                      "OptionalEmpty",
                      "OptionalAny",
                      "OptionalAnyEmpty",
                      "ArrayRest",
                      "PrefixRest",
                      "UnionArgument",
                      "OptionalDerived",
                      "DerivedRest",
                      "Recursive",
                      "RecursiveSame",
                      "RecursiveOther",
                      "FunctionZero",
                      "FunctionOne",
                      "PackedOne",
                      "PackedTwo",
                      "ErasedFunctionOne",
                      "ErasedPackedTwo",
                      "NumericEnumAlias",
                      "StringEnumAlias",
                      "GenericInvoke",
                      "Many",
                      "NumericChoices",
                      "ConvertedUnion"}) {
        auto *type = FindTypeAlias(checker, name);
        ASSERT_NE(type, nullptr) << name;
        types.push_back(type);
    }
    types.push_back(checker->GetReadonlyCollectionType(FindTypeAlias(checker, "Fixed")));
    for (auto name : {"Invariant", "Bounded"}) {
        auto *parameter = FindClassType(checker->Binder(), name)->AsObjectType()->TypeArguments().front();
        types.push_back(parameter);
        types.push_back(checker->GetNonNullishType(parameter));
    }
    auto *chained = FindClassType(checker->Binder(), "Chained")->AsObjectType()->TypeArguments().back();
    types.push_back(chained);
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(chained, checker->GlobalLongBuiltinType()));
    auto *scalar = FindClassType(checker->Binder(), "Scalar")->AsObjectType()->TypeArguments().front();
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(scalar, checker->GlobalLongBuiltinType()));
    EXPECT_FALSE(checker->Relation()->IsAssignableTo(checker->GlobalIntBuiltinType(), scalar));
    types.push_back(scalar);
    checker::Type *scalarMembers[] {scalar, checker->GlobalIntBuiltinType()};
    types.push_back(checker::CreateUnionType(checker, Span<checker::Type *const>(scalarMembers)));
    auto *relation = checker->Relation();
    EXPECT_TRUE(
        relation->IsIdenticalTo(FindTypeAlias(checker, "UnionArgument"), FindTypeAlias(checker, "InvariantBase")));
    for (auto *one : {FindTypeAlias(checker, "One"), FindTypeAlias(checker, "OneCarrier")}) {
        for (auto *two : {FindTypeAlias(checker, "Two"), FindTypeAlias(checker, "TwoCarrier")}) {
            EXPECT_FALSE(relation->IsSubtypeOf(two, one));
            EXPECT_FALSE(relation->IsSubtypeOf(one, two));
            EXPECT_FALSE(relation->IsAssignableTo(two, one));
            EXPECT_FALSE(relation->IsSubtypeOf(two, checker->GetReadonlyCollectionType(FindTypeAlias(checker, "One"))));
        }
    }
    for (auto pair : {std::pair {"RestPair", "SplitPair"},
                      {"Callback", "ArrowBase"},
                      {"Callback", "Optional"},
                      {"FixedPair", "RestPair"},
                      {"ArrayRest", "PrefixRest"},
                      {"ArrowBase", "RestCallback"},
                      {"ArrayRest", "RestCallback"},
                      {"OptionalEmpty", "Optional"},
                      {"FunctionZero", "FunctionOne"},
                      {"FunctionOne", "GenericInvoke"}}) {
        auto *left = FindTypeAlias(checker, pair.first);
        auto *right = FindTypeAlias(checker, pair.second);
        EXPECT_FALSE(relation->IsSubtypeOf(left, right));
        EXPECT_FALSE(relation->IsSubtypeOf(right, left));
        EXPECT_FALSE(relation->IsAssignableTo(left, right));
        EXPECT_FALSE(relation->IsAssignableTo(right, left));
    }
    EXPECT_TRUE(relation->IsSubtypeOf(FindTypeAlias(checker, "Optional"), FindTypeAlias(checker, "ArrowBase")));
    EXPECT_TRUE(relation->IsSubtypeOf(FindTypeAlias(checker, "ArrayRest"), FindTypeAlias(checker, "DerivedRest")));
    EXPECT_TRUE(relation->IsSubtypeOf(FindTypeAlias(checker, "RestCallback"), FindTypeAlias(checker, "RestDerived")));
    EXPECT_FALSE(relation->IsSubtypeOf(FindTypeAlias(checker, "RestPair"), FindTypeAlias(checker, "FixedPair")));
    EXPECT_FALSE(relation->IsSubtypeOf(FindTypeAlias(checker, "OptionalEmpty"), FindTypeAlias(checker, "Optional")));
    EXPECT_FALSE(
        relation->IsSubtypeOf(FindTypeAlias(checker, "OptionalAnyEmpty"), FindTypeAlias(checker, "OptionalAny")));
    EXPECT_FALSE(relation->IsSubtypeOf(FindTypeAlias(checker, "ArrayRest"), FindTypeAlias(checker, "Callback")));
    EXPECT_FALSE(relation->IsSubtypeOf(FindTypeAlias(checker, "Optional"), FindTypeAlias(checker, "Callback")));
    EXPECT_FALSE(relation->IsSubtypeOf(FindTypeAlias(checker, "PackedOne"), FindTypeAlias(checker, "FunctionZero")));
    EXPECT_FALSE(relation->IsSubtypeOf(FindTypeAlias(checker, "FunctionZero"), FindTypeAlias(checker, "Callback")));
    EXPECT_FALSE(relation->IsSubtypeOf(FindTypeAlias(checker, "Callback"), FindTypeAlias(checker, "FunctionZero")));
    EXPECT_FALSE(relation->IsSubtypeOf(checker->GlobalIntBuiltinType(), checker->GlobalLongBuiltinType()));
    EXPECT_TRUE(relation->IsAssignableTo(checker->GlobalIntBuiltinType(), checker->GlobalLongBuiltinType()));
    EXPECT_EQ(relation->GetCastResult(checker->GlobalIntBuiltinType(), checker->GlobalLongBuiltinType()),
              checker::TypeRelation::CastResult::REJECTED);
    EXPECT_EQ(relation->GetAssignmentResult(checker->GlobalIntBuiltinType(), FindTypeAlias(checker, "NumericChoices")),
              checker::AssignmentResult::AMBIGUOUS);
    EXPECT_EQ(relation->GetAssignmentResult(FindTypeAlias(checker, "ConvertedUnion"),
                                            FindTypeAlias(checker, "NumericChoices")),
              checker::AssignmentResult::REJECTED);
    EXPECT_EQ(
        relation->GetCastResult(FindTypeAlias(checker, "ConvertedUnion"), FindTypeAlias(checker, "NumericChoices")),
        checker::TypeRelation::CastResult::ACCEPTED);
    std::vector<std::vector<bool>> identical(types.size(), std::vector<bool>(types.size()));
    auto subtype = identical;
    std::vector<std::vector<checker::AssignmentResult>> assignable(
        types.size(), std::vector<checker::AssignmentResult>(types.size()));
    auto assertion = identical;
    for (size_t a = 0; a < types.size(); ++a) {
        for (size_t b = 0; b < types.size(); ++b) {
            identical[a][b] = relation->IsIdenticalTo(types[a], types[b]);
            subtype[a][b] = relation->IsSubtypeOf(types[a], types[b]);
            assignable[a][b] = relation->GetAssignmentResult(types[a], types[b]);
            assertion[a][b] =
                relation->GetCastResult(types[a], types[b]) == checker::TypeRelation::CastResult::ACCEPTED;
            if (subtype[a][b]) {
                EXPECT_TRUE(relation->IsAssignableTo(types[a], types[b]));
                EXPECT_EQ(relation->GetCastResult(types[a], types[b]), checker::TypeRelation::CastResult::ACCEPTED);
            }
        }
    }
    checker::TypeRelation fresh(checker);
    for (size_t a = types.size(); a-- > 0;) {
        EXPECT_TRUE(identical[a][a]);
        EXPECT_TRUE(subtype[a][a]);
        for (size_t b = types.size(); b-- > 0;) {
            auto pair = checker::TypePrinter::ToString(types[a]) + " -> " + checker::TypePrinter::ToString(types[b]);
            SCOPED_TRACE(pair);
            EXPECT_EQ(identical[a][b], identical[b][a]);
            EXPECT_EQ(fresh.IsIdenticalTo(types[a], types[b]), identical[a][b]);
            EXPECT_EQ(fresh.IsSubtypeOf(types[a], types[b]), subtype[a][b]);
            EXPECT_EQ(fresh.GetAssignmentResult(types[a], types[b]), assignable[a][b]);
            EXPECT_EQ(fresh.GetCastResult(types[a], types[b]) == checker::TypeRelation::CastResult::ACCEPTED,
                      assertion[a][b]);
            if (identical[a][b]) {
                EXPECT_TRUE(subtype[a][b]);
            }
            for (size_t c = 0; c < types.size(); ++c) {
                if (identical[a][b]) {
                    EXPECT_EQ(assignable[a][c], assignable[b][c])
                        << "assignment to " << checker::TypePrinter::ToString(types[c]);
                    EXPECT_EQ(assertion[a][c], assertion[b][c])
                        << "assertion to " << checker::TypePrinter::ToString(types[c]);
                    EXPECT_EQ(assignable[c][a], assignable[c][b])
                        << "assignment from " << checker::TypePrinter::ToString(types[c]);
                    EXPECT_EQ(assertion[c][a], assertion[c][b])
                        << "assertion from " << checker::TypePrinter::ToString(types[c]);
                }
                if (identical[a][b] && identical[b][c]) {
                    EXPECT_TRUE(identical[a][c]) << "identity via " << checker::TypePrinter::ToString(types[b])
                                                 << " to " << checker::TypePrinter::ToString(types[c]);
                }
                if (subtype[a][b] && subtype[b][c]) {
                    EXPECT_TRUE(subtype[a][c]) << "subtype via " << checker::TypePrinter::ToString(types[b]) << " to "
                                               << checker::TypePrinter::ToString(types[c]);
                }
            }
        }
    }
}

TEST_F(GlobalObjectTypeTest, RecursiveAliasIdentityDoesNotUseAnEditableDeclarationAddress)
{
    InitializeChecker("alias_revision_identity.ets", "type Edited = string | Array<Edited>;");
    auto *checker = Checker();
    auto *declaration = Program()->Ast()->FindChild([](ir::AstNode *node) { return node->IsTSTypeAliasDeclaration(); });
    ASSERT_NE(declaration, nullptr);
    auto build = [&](checker::Type *element) {
        // Public edits can reuse this declaration AST while publishing a new
        // immutable alias graph. An old graph must keep its original meaning.
        auto *alias = checker->CreateTypeAliasType("Edited", declaration, true);
        checker::Type *members[] {element, checker->CreateArrayType(alias, false)};
        alias->SetTargetType(checker::CreateUnionType(checker, Span<checker::Type *const>(members)));
        return alias;
    };
    auto *before = build(checker->GlobalIntBuiltinType());
    auto *after = build(checker->GlobalBuiltinStringType());
    auto *equivalent = build(checker->GlobalBuiltinStringType());
    auto *relation = checker->Relation();
    EXPECT_FALSE(relation->IsIdenticalTo(before, after));
    EXPECT_FALSE(relation->IsIdenticalTo(after, before));
    EXPECT_FALSE(relation->IsSubtypeOf(before, after));
    EXPECT_FALSE(relation->IsAssignableTo(before, after));
    EXPECT_TRUE(relation->IsIdenticalTo(after, equivalent));
    EXPECT_FALSE(relation->IsIdenticalTo(before, equivalent));
}

TEST_F(GlobalObjectTypeTest, DeclaredBoundReadsDoNotCacheUnfinishedConstruction)
{
    InitializeChecker("bound_publication.ets", "");
    auto *checker = Checker();
    auto create = [&]() { return Allocator()->New<checker::TypeParameter>(checker->Types()); };
    auto *first = create();
    auto *second = create();
    first->SetConstraintType(second);
    auto const *borrowed = first;
    static_assert(std::is_same_v<decltype(checker->Relation()->GetConversionBound(borrowed)), checker::Type const *>);
    EXPECT_EQ(checker->Relation()->GetConversionBound(borrowed), nullptr);
    // Reference-to-primitive subtyping is already a stable negative result.
    // Assignment must still record its dependency on the unfinished bound.
    EXPECT_EQ(checker->Relation()->GetAssignmentResult(first, checker->GlobalLongType()),
              checker::AssignmentResult::REJECTED);
    second->SetConstraintType(checker->GlobalIntBuiltinType());
    EXPECT_EQ(checker->Relation()->GetConversionBound(borrowed), checker->GlobalIntBuiltinType());
    EXPECT_EQ(checker->Relation()->GetAssignmentResult(first, checker->GlobalLongType()),
              checker::AssignmentResult::ACCEPTED);
    auto *cycle = create();
    auto *other = create();
    cycle->SetConstraintType(other);
    other->SetConstraintType(cycle);
    EXPECT_EQ(checker->Relation()->GetConversionBound(cycle), nullptr);
}

TEST_F(GlobalObjectTypeTest, UnionNormalizationObservesPublishedBounds)
{
    InitializeChecker("union_bound_publication.ets", "");
    auto *checker = Checker();
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    auto *integer = checker->GlobalIntBuiltinType();
    checker::Type *members[] {parameter, integer};
    auto *before = checker::CreateUnionType(checker, Span<checker::Type *const>(members));
    EXPECT_FALSE(checker->Relation()->IsIdenticalTo(before, integer));
    EXPECT_EQ(checker->Relation()->GetAssignmentResult(before, checker->GlobalLongType()),
              checker::AssignmentResult::REJECTED);
    parameter->SetConstraintType(integer);
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(before, integer));
    auto *after = checker::CreateUnionType(checker, Span<checker::Type *const>(members));
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(after, integer));
    EXPECT_EQ(checker->Relation()->GetAssignmentResult(before, checker->GlobalLongType()),
              checker::AssignmentResult::ACCEPTED);

    auto *alias = checker->CreateTypeAliasType("Pending", nullptr, false);
    checker::Type *aliasMembers[] {alias, integer};
    auto *aliasUnion = checker::CreateUnionType(checker, Span<checker::Type *const>(aliasMembers));
    auto *array = checker->CreateArrayType(aliasUnion, false);
    auto *integerArray = checker->CreateArrayType(integer, false);
    EXPECT_FALSE(checker->Relation()->IsIdenticalTo(array, integerArray));
    alias->SetTargetType(integer);
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(array, integerArray));
    EXPECT_EQ(checker->GetNormalizedType(aliasUnion), integer);

    auto *pending = checker->CreateTypeAliasType("PendingAfterBottom", nullptr, false);
    auto *bottomAlias = checker->CreateTypeAliasType("Bottom", nullptr, false);
    bottomAlias->SetTargetType(checker->GlobalNeverType());
    auto *pendingUnion = checker::CreateUnionType(checker, {pending, bottomAlias})->AsUnionType();
    EXPECT_EQ(checker->Relation()->GetUnionMembers(pendingUnion), (std::vector<checker::Type const *> {pending}));
    pending->SetTargetType(integer);
    EXPECT_EQ(checker->Relation()->GetUnionMembers(pendingUnion), (std::vector<checker::Type const *> {integer}));

    EXPECT_EQ(checker::CreateUnionType(checker, Span<checker::Type *const> {}), checker->GlobalNeverType());
}

TEST_F(GlobalObjectTypeTest, ReadonlyUnionNormalFormPreservesAccessView)
{
    InitializeChecker("readonly_union_view.ets", R"(
        type MutableDynamic = Array<Number>;
        type ReadDynamic = readonly Array<Number>;
        type MaybeReadDynamic = ReadDynamic | MutableDynamic;
    )");
    auto *checker = Checker();
    auto *writable = FindTypeAlias(checker, "MutableDynamic");
    auto *readonly = FindTypeAlias(checker, "ReadDynamic");
    auto *either = FindTypeAlias(checker, "MaybeReadDynamic");
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(writable, readonly));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(readonly, writable));
    EXPECT_EQ(checker->GetNormalizedType(either), readonly);
}

TEST_F(GlobalObjectTypeTest, VerifyVisibilityOfBoundUnionMembers)
{
    InitializeChecker(
        "union_visibility.ets", R"(
        class First {
            field: int = 1;
            private hidden: int = 2;
            get value(): int { return 3; }
            next(): int { return 4; }
            private hiddenNext(): int { return 5; }
        }
        class Second { field: int = 6; get value(): int { return 7; } next(): int { return 8; } }
        type FirstAccess = First;
        function read(value: First | Second): int { return value.field + value.value + value.next(); }
    )",
        [this](auto *) {
            namespace verifier = compiler::ast_verifier;
            verifier::InvariantsRegistry registry;
            auto *access = registry.Get<verifier::ModifierAccessValid>();
            auto verify = [&](ir::AstNode *node) { return std::get<0>((*access)(Checker(), node)); };
            auto findMember = [this](std::string_view name) {
                auto *node = Program()->Ast()->FindChild([name](ir::AstNode *candidate) {
                    return candidate->IsMemberExpression() && candidate->AsMemberExpression()->Property()->IsIdentifier() &&
                           candidate->AsMemberExpression()->Property()->AsIdentifier()->Name().Is(name);
                });
                return node == nullptr ? nullptr : node->AsMemberExpression();
            };
            auto *field = findMember("field");
            auto *getter = findMember("value");
            auto *method = findMember("next");
            ASSERT_NE(field, nullptr);
            ASSERT_NE(getter, nullptr);
            ASSERT_NE(method, nullptr);
            ASSERT_EQ(field->GetComponentTypeMemberAccessors().size(), 2);
            auto *sourceType = field->Object()->TsType();
            auto *receiverType = field->ReceiverType();
            EXPECT_TRUE(receiverType->IsUnionType());
            EXPECT_EQ(field->ObjType(), nullptr);
            EXPECT_EQ(verify(field), verifier::CheckDecision::CORRECT);
            EXPECT_EQ(verify(getter), verifier::CheckDecision::CORRECT);
            ASSERT_TRUE(method->Parent()->IsCallExpression());
            EXPECT_EQ(verify(method->Parent()), verifier::CheckDecision::CORRECT);

            auto *checker = Checker();
            auto *allocator = checker->Allocator();
            auto *first = FindTypeAlias(checker, "FirstAccess")->AsObjectType();
            constexpr auto search = checker::PropertySearchFlags::SEARCH_ALL;
            EXPECT_EQ(first->GetProperty(checker, "hidden", search, field), nullptr);
            EXPECT_EQ(first->GetProperty(checker, "hiddenNext", search, method), nullptr);

            // Deliberately forge bindings that source lookup cannot produce.
            auto *hidden = first->GetOwnProperty(checker, checker::PropertyType::INSTANCE_FIELD, "hidden");
            ASSERT_NE(hidden, nullptr);
            auto *badField = field->Clone(allocator, field->Parent());
            badField->AddComponentTypeMemberAccessor(allocator, first, hidden->AsLocalVariable());
            EXPECT_EQ(verify(badField), verifier::CheckDecision::INCORRECT);

            auto *hiddenMethod = first->GetOwnProperty(checker, checker::PropertyType::INSTANCE_METHOD, "hiddenNext");
            ASSERT_NE(hiddenMethod, nullptr);
            auto *signature = hiddenMethod->TsType()->AsMethodType()->CallSignatures().front();
            auto *badCall = method->Parent()->AsCallExpression()->Clone(allocator, method->Parent()->Parent());
            badCall->Callee()->AsMemberExpression()->AddComponentTypeMemberAccessor(
                allocator, first, allocator->New<checker::SignatureMatch>(checker::SignatureMatch {signature, signature}));
            EXPECT_EQ(verify(badCall), verifier::CheckDecision::INCORRECT);
            EXPECT_EQ(field->Object()->TsType(), sourceType);
            EXPECT_EQ(field->ReceiverType(), receiverType);
        });
}

TEST_F(GlobalObjectTypeTest, ClonedUnionBindingsHaveIndependentStorage)
{
    InitializeChecker("cloned_union_bindings.ets", R"(
        class CloneFirst { get item(): int { return 1; } }
        class CloneSecond { get item(): int { return 2; } }
        function read(value: CloneFirst | CloneSecond): int { return value.item; }
    )",
                      [this](auto *) {
                          auto *node = Program()->Ast()->FindChild(
                              [](ir::AstNode *candidate) { return candidate->IsMemberExpression(); });
                          ASSERT_NE(node, nullptr);
                          auto *original = node->AsMemberExpression();
                          auto bindings = original->GetComponentTypeMemberAccessors();
                          ASSERT_EQ(bindings.size(), 2);
                          auto first = bindings[0];
                          auto second = bindings[1];
                          auto *copy = original->Clone(Allocator(), nullptr);
                          auto copied = copy->GetComponentTypeMemberAccessors();
                          ASSERT_EQ(copied.size(), 2);
                          EXPECT_EQ(copied[0], first);
                          EXPECT_EQ(copied[1], second);
                          EXPECT_NE(copied.data(), bindings.data());
                          copy->AddComponentTypeMemberAccessor(Allocator(), first.first, first.second);
                          EXPECT_EQ(copy->GetComponentTypeMemberAccessors().size(), 3);
                          EXPECT_EQ(original->GetComponentTypeMemberAccessors()[0], first);
                          EXPECT_EQ(original->GetComponentTypeMemberAccessors()[1], second);
                          auto *otherCopy = original->Clone(Allocator(), nullptr);
                          EXPECT_EQ(otherCopy->GetComponentTypeMemberAccessors().size(), 2);
                          EXPECT_NE(otherCopy->GetComponentTypeMemberAccessors().data(), bindings.data());
                          compiler::ClearTypesVariablesAndScopes(otherCopy);
                          EXPECT_EQ(otherCopy->GetComponentTypeMemberAccessors().size(), 0);
                          EXPECT_EQ(otherCopy->ReceiverType(), nullptr);
                          EXPECT_EQ(otherCopy->Accessors(), nullptr);
                          EXPECT_EQ(otherCopy->Property()->Variable(), nullptr);
                          EXPECT_EQ(original->GetComponentTypeMemberAccessors().size(), 2);
                      });
}

TEST_F(GlobalObjectTypeTest, CallClonesRetainCheckedInvocationMetadata)
{
    InitializeChecker("call_clone_metadata.ets", R"(
        function apply(value: (input: string) => string): string { return value("input",); }
    )",
                      [this](auto *) {
                          auto *node = Program()->Ast()->FindChild([](ir::AstNode *candidate) {
                              return candidate->IsCallExpression() &&
                                     candidate->AsCallExpression()->ArrowView() != nullptr;
                          });
                          ASSERT_NE(node, nullptr);
                          auto *original = node->AsCallExpression();
                          auto *copy = original->Clone(Allocator(), nullptr);
                          EXPECT_EQ(copy->ArrowView(), original->ArrowView());
                          EXPECT_EQ(copy->Signature(), original->Signature());
                          auto source = [](const ir::CallExpression *call) {
                              auto start = call->Start();
                              return start.Program()->SourceCode().substr(start.index, call->End().index - start.index);
                          };
                          ASSERT_EQ(ir::EnclosingModule(copy), nullptr);
                          ASSERT_EQ(ir::DiagnosticPosition(copy).Program(), Program());
                          EXPECT_EQ(source(copy), R"(value("input",))");
                          compiler::ClearTypesVariablesAndScopes(copy);
                          EXPECT_EQ(copy->Callee()->Variable(), nullptr);
                          ASSERT_EQ(copy->Start().Program(), Program());
                          EXPECT_EQ(source(copy), R"(value("input",))");
                          EXPECT_NE(original->Callee()->Variable(), nullptr);
                          EXPECT_EQ(copy->ArrowView(), nullptr);
                          EXPECT_EQ(copy->Signature(), nullptr);
                          EXPECT_NE(original->ArrowView(), nullptr);
                      });
}

TEST_F(GlobalObjectTypeTest, CallMatchRetainsSelectedGenericSource)
{
    InitializeChecker("selected_generic_signature.ets", R"(
        function choose<T>(value: T): T { return value; }
        function use(): string { return choose<string>("input"); }
    )",
                      [this](auto *) {
                          auto *node = Program()->Ast()->FindChild([](ir::AstNode *candidate) {
                              return candidate->IsCallExpression() &&
                                     candidate->AsCallExpression()->TypeParams() != nullptr;
                          });
                          ASSERT_NE(node, nullptr);
                          auto *call = node->AsCallExpression();
                          auto const &signatures = call->Callee()->TsType()->AsMethodType()->CallSignatures();
                          ASSERT_EQ(signatures.size(), 1U);
                          auto *source = signatures.front();
                          auto match = Checker()->FirstMatchSignatures(
                              Span<checker::Signature const *const>(signatures), call->Arguments(), call);
                          ASSERT_TRUE(match.has_value());
                          EXPECT_EQ(match->source, source);
                          EXPECT_EQ(source->TypeParams().size(), 1U);
                          EXPECT_TRUE(match->applied->TypeParams().empty());
                          EXPECT_TRUE(Checker()->Relation()->IsIdenticalTo(match->applied->ReturnType(),
                                                                           Checker()->GlobalBuiltinStringType()));
                      });
}

TEST_F(GlobalObjectTypeTest, UnionCallsRetainEachCheckedGenericApplication)
{
    InitializeChecker(
        "union_generic_applications.ets", R"(
        class Generic<T> { choose<U>(value: T, witness: U): T { return value; } }
        class Concrete { choose<V>(value: Int, witness: V): Int { return value; } }
        function read(value: Generic<Int> | Concrete): Int { return value.choose(1, "tag"); }
    )",
        [this](auto *) {
            auto *node = Program()->Ast()->FindChild([](ir::AstNode *candidate) {
                return candidate->IsCallExpression() && candidate->AsCallExpression()->Callee()->IsMemberExpression();
            });
            ASSERT_NE(node, nullptr);
            auto *call = node->AsCallExpression();
            auto *member = call->Callee()->AsMemberExpression();
            auto bindings = member->GetComponentTypeMemberAccessors();
            ASSERT_EQ(bindings.size(), 2);
            for (auto const &[receiver, operation] : bindings) {
                ASSERT_NE(receiver, nullptr);
                auto *match = std::get<checker::SignatureMatch const *>(operation);
                ASSERT_NE(match, nullptr);
                ASSERT_EQ(match->source->TypeParams().size(), 1);
                ASSERT_EQ(match->typeArguments.Size(), 1);
                EXPECT_TRUE(match->applied->TypeParams().empty());
                EXPECT_TRUE(Checker()->Relation()->IsIdenticalTo(match->typeArguments[0],
                                                                 match->applied->Params()[1]->TsType()));
                EXPECT_TRUE(Checker()->Relation()->IsIdenticalTo(call->TsType(), match->applied->ReturnType()));
            }
            auto *copy = member->Clone(Allocator(), nullptr);
            auto copied = copy->GetComponentTypeMemberAccessors();
            EXPECT_EQ(copied[0], bindings[0]);
            EXPECT_EQ(copied[1], bindings[1]);
            EXPECT_NE(copied.data(), bindings.data());
            EXPECT_EQ(member->GetComponentTypeMemberAccessors().size(), 2);
        });
}

TEST_F(GlobalObjectTypeTest, NullishExclusionDoesNotGrantObjectMembership)
{
    InitializeChecker("nullish_exclusion_membership.ets", "");
    auto *checker = Checker();
    auto *nonNullAny = checker->GetNonNullishType(checker->GlobalAnyType());
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    parameter->SetConstraintType(checker->GlobalAnyType());
    auto *nonNullParameter = checker->GetNonNullishType(parameter);
    for (auto *type : {nonNullAny, nonNullParameter}) {
        EXPECT_TRUE(checker->Relation()->IsSubtypeOf(type, checker->GlobalAnyType()));
        EXPECT_FALSE(checker->Relation()->IsSubtypeOf(type, checker->GlobalObjectType()));
        EXPECT_FALSE(checker->Relation()->IsIdenticalTo(type, checker->GlobalObjectType()));
        EXPECT_FALSE(checker->Relation()->IsAssignableTo(type, checker->GlobalObjectType()));
        EXPECT_FALSE(checker->GetMemberLookupType(type)->IsObjectType());
    }
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(nonNullParameter, parameter));
}

TEST_F(GlobalObjectTypeTest, IntersectionDistributionPreservesGenericTypeIdentity)
{
    InitializeChecker("intersection_distribution.ets",
                      "interface A {} interface B {} interface C {} interface D {} class Box<T> {} type "
                      "AliasA = A; type AliasB = B; type AliasC = C; type AliasD = D;");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *a = FindTypeAlias(checker, "AliasA");
    auto *b = FindTypeAlias(checker, "AliasB");
    auto *c = FindTypeAlias(checker, "AliasC");
    auto *d = FindTypeAlias(checker, "AliasD");
    auto *left = checker::CreateIntersectionType(checker, {a, checker::CreateUnionType(checker, {b, c})});
    auto *right = checker::CreateUnionType(
        checker, {checker::CreateIntersectionType(checker, {a, b}), checker::CreateIntersectionType(checker, {a, c})});
    EXPECT_TRUE(relation->IsIdenticalTo(left, right));
    EXPECT_TRUE(relation->IsIdenticalTo(right, left));
    EXPECT_TRUE(relation->IsSubtypeOf(left, right));
    EXPECT_TRUE(relation->IsAssignableTo(left, right));
    EXPECT_TRUE(relation->IsIdenticalTo(checker::CreateUnionType(checker, {left, d}),
                                        checker::CreateUnionType(checker, {right, d})));
    auto *box = FindClassType(checker->Binder(), "Box")->AsObjectType();
    auto *parameter = box->TypeArguments()[0]->AsTypeParameter();
    checker::Substitution first {{parameter, left}};
    checker::Substitution second {{parameter, right}};
    EXPECT_TRUE(relation->IsIdenticalTo(box->Substitute(relation, &first), box->Substitute(relation, &second)));
    EXPECT_TRUE(relation->IsIdenticalTo(
        checker::CreateUnionType(checker, {a, checker::CreateIntersectionType(checker, {a, b})}), a));
    EXPECT_TRUE(relation->IsIdenticalTo(
        checker::CreateIntersectionType(checker, {a, checker::CreateUnionType(checker, {a, b})}), a));
}

TEST_F(GlobalObjectTypeTest, ExclusionsDoNotConflictWithEachOther)
{
    InitializeChecker("exclusions.ets", "class Base {} final class A extends Base {} final class B {}");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *base = FindClassType(checker->Binder(), "Base");
    auto *a = FindClassType(checker->Binder(), "A");
    auto *b = FindClassType(checker->Binder(), "B");
    auto *remaining = checker::CreateDifferenceType(checker, checker->GlobalObjectType(),
                                                     checker::CreateUnionType(checker, {a, b}));
    EXPECT_TRUE(relation->IsSubtypeOf(checker->GlobalBuiltinStringType(), remaining));
    EXPECT_FALSE(relation->IsSubtypeOf(a, remaining));
    EXPECT_FALSE(relation->IsSubtypeOf(b, remaining));

    // The conflict with B must also be found when a bound implies Base.
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    // The negative answer before the bound is available must not survive
    // publication, even when the caller reverses the two operands.
    EXPECT_FALSE(relation->IsIntersectionSubtypeOf(b, parameter, checker->GlobalNeverType()));
    parameter->SetConstraintType(base);
    EXPECT_TRUE(relation->IsIntersectionSubtypeOf(parameter, b, checker->GlobalNeverType()));
    EXPECT_TRUE(relation->IsIntersectionSubtypeOf(b, parameter, checker->GlobalNeverType()));
    EXPECT_FALSE(relation->IsIntersectionSubtypeOf(parameter, a, checker->GlobalNeverType()));
}

TEST_F(GlobalObjectTypeTest, CompoundIdentityDoesNotDistributeProductsEagerly)
{
    InitializeChecker("factored_product.ets", "");
    std::vector<checker::Type *> factors;
    std::vector<checker::Type *> allFirstArms;
    for (size_t i = 0; i < 28U; ++i) {
        auto *first = Allocator()->New<checker::TypeParameter>(Checker()->Types());
        auto *second = Allocator()->New<checker::TypeParameter>(Checker()->Types());
        first->SetConstraintType(Checker()->GlobalAnyType());
        second->SetConstraintType(Checker()->GlobalAnyType());
        allFirstArms.push_back(first);
        factors.push_back(checker::CreateUnionType(Checker(), {first, second}));
    }
    auto *left = checker::CreateIntersectionType(Checker(), Span<checker::Type *const>(factors));
    std::reverse(factors.begin(), factors.end());
    auto *right = checker::CreateIntersectionType(Checker(), Span<checker::Type *const>(factors));
    EXPECT_TRUE(Checker()->Relation()->IsIdenticalTo(left, right));
    auto *firstArms = checker::CreateUnionType(Checker(), std::move(allFirstArms));
    EXPECT_FALSE(Checker()->Relation()->IsIdenticalTo(firstArms, left));
    EXPECT_FALSE(Checker()->Relation()->IsSubtypeOf(firstArms, left));
    EXPECT_FALSE(Checker()->Relation()->IsSubtypeOf(left, firstArms));
    auto *alias = Allocator()->New<checker::TypeAliasType>(Checker()->Types(), Allocator(),
                                                         util::StringView("Product"), nullptr);
    alias->SetTargetType(left);
    checker::TypeRelation fresh(Checker());
    EXPECT_FALSE(fresh.IsSubtypeOf(firstArms, alias));
    EXPECT_FALSE(fresh.IsSubtypeOf(alias, firstArms));
    EXPECT_FALSE(fresh.IsIdenticalTo(firstArms, alias));
    EXPECT_TRUE(fresh.IsIntersectionSubtypeOf(firstArms, alias, left));
}

TEST_F(GlobalObjectTypeTest, NullishSubtractionRetainsBindersAndExactAtoms)
{
    InitializeChecker("nullish_difference_laws.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    auto *withoutNull = checker->RemoveNullType(parameter);
    auto *withoutUndefined = checker->RemoveUndefinedType(parameter);
    auto *withoutBoth = checker->GetNonNullishType(parameter);
    EXPECT_FALSE(relation->IsSubtypeOf(withoutBoth, checker->GlobalObjectType()));
    EXPECT_TRUE(relation->IsDisjointFromNull(withoutNull));
    EXPECT_FALSE(relation->IsDisjointFromUndefined(withoutNull));
    EXPECT_TRUE(relation->IsDisjointFromUndefined(withoutUndefined));
    EXPECT_FALSE(relation->IsDisjointFromNull(withoutUndefined));
    EXPECT_FALSE(relation->IsIdenticalTo(parameter, withoutBoth));
    parameter->SetConstraintType(checker->GlobalAnyType());
    EXPECT_TRUE(relation->IsSubtypeOf(withoutBoth, parameter));
    EXPECT_TRUE(relation->IsIdenticalTo(checker->RemoveUndefinedType(withoutNull), withoutBoth));
    EXPECT_TRUE(
        relation->IsIdenticalTo(checker::CreateIntersectionType(checker, {withoutNull, checker->GlobalNullType()}),
                                checker->GlobalNeverType()));
    EXPECT_FALSE(relation->IsSubtypeOf(checker->GlobalObjectType(), withoutBoth));
    EXPECT_FALSE(relation->IsIdenticalTo(withoutBoth, checker->GetNonNullishType(checker->GlobalAnyType())));
}

TEST_F(GlobalObjectTypeTest, ArrowSubtypingPreservesConsumedPositionsAndEmptyDifferences)
{
    InitializeChecker("arrow_difference_identity.ets", R"(
        class Result {}
        type Callback = () => Result;
        type OptionalCallback = (arg?: Any) => Result;
        type RequiredCallback = (arg: string) => Result;
        type RestCallback = (...args: Any[]) => Result;
    )");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *emptyArgs = FindTypeAlias(checker, "Callback");
    auto *first = FindTypeAlias(checker, "OptionalCallback");
    auto *second = FindTypeAlias(checker, "RequiredCallback");
    EXPECT_FALSE(relation->IsSubtypeOf(emptyArgs, first));
    EXPECT_FALSE(relation->IsSubtypeOf(first, emptyArgs));
    auto *never = checker->GlobalNeverType();
    auto *any = checker->GlobalAnyType();
    ASSERT_FALSE(relation->IsIdenticalTo(first, second));
    ASSERT_TRUE(relation->IsSubtypeOf(first, second));
    ASSERT_FALSE(relation->IsSubtypeOf(second, first));
    ASSERT_FALSE(relation->IsSubtypeOf(FindTypeAlias(checker, "RestCallback"), first));

    auto *difference = checker::CreateDifferenceType(checker, first, second);
    auto *complement = checker::CreateDifferenceType(checker, any, difference);
    EXPECT_TRUE(relation->IsIdenticalTo(complement, any));
    EXPECT_TRUE(relation->IsIdenticalTo(difference, never));
    EXPECT_EQ(relation->FindEquivalentType(difference), never);
    EXPECT_TRUE(relation->IsSubtypeOf(difference, never));
    EXPECT_TRUE(relation->IsSubtypeOf(difference, checker->GlobalIntType()));
    EXPECT_TRUE(relation->IsSubtypeOf(any, complement));
    EXPECT_TRUE(relation->IsIdenticalTo(any, complement));
    auto *intersection = checker::CreateIntersectionType(checker, {first, second});
    for (auto *sum : {checker::CreateUnionType(checker, {difference, intersection}),
                      checker::CreateUnionType(checker, {intersection, difference})}) {
        EXPECT_TRUE(relation->IsIdenticalTo(sum, first));
    }

    auto *empty = Allocator()->New<checker::TypeAliasType>(checker->Types(), Allocator(),
                                                         util::StringView("Empty"), nullptr);
    empty->SetTargetType(never);
    ASSERT_TRUE(relation->IsIdenticalTo(empty, never));
    EXPECT_TRUE(relation->IsSubtypeOf(empty, checker->GlobalIntType()));
}

TEST_F(GlobalObjectTypeTest, UnionNormalizationWaitsForDependentArgumentBounds)
{
    InitializeChecker("union_publication.ets", "class Box<T> {}");
    auto *checker = Checker();
    auto *box = FindClassType(checker->Binder(), "Box")->AsObjectType();
    auto *binder = box->TypeArguments()[0]->AsTypeParameter();
    auto *pending = Allocator()->New<checker::TypeParameter>(checker->Types());
    auto *filtered = checker->GetNonNullishType(pending);
    checker::Substitution first {{binder, pending}};
    checker::Substitution second {{binder, filtered}};
    auto *one = box->Substitute(checker->Relation(), &first);
    auto *two = box->Substitute(checker->Relation(), &second);
    auto *joined = checker::CreateUnionType(checker, {one, two});
    EXPECT_FALSE(checker->Relation()->IsIdenticalTo(one, two));
    EXPECT_TRUE(checker->GetNormalizedType(joined)->IsUnionType());
    pending->SetConstraintType(checker->GlobalBuiltinStringType());
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(one, two));
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(checker->GetNormalizedType(joined), one));
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(
        checker->GetNormalizedType(joined), checker->GetNormalizedType(checker::CreateUnionType(checker, {two, one}))));
}

TEST_F(GlobalObjectTypeTest, RuntimeRecordsBelongToEachOutput)
{
    InitializeChecker("output_records.ets", "");
    auto *object = Checker()->GlobalObjectType();
    auto *array = Checker()->CreateArrayType(object);
    auto const &semantic = checker::RuntimeTypeQuery(Checker()->Types()).Get(array);
    auto bytes = EHeap::AllocatedSize();
    {
        EHeap::ReadOnlyScope readOnly;
        compiler::TypeRecords first;
        compiler::TypeRecords second;
        EXPECT_TRUE(object->Interfaces().Empty());
        auto const &record = first.Use(array);
        EXPECT_EQ(record, semantic);
        EXPECT_NE(&record, &semantic);
        EXPECT_EQ(&first.Use(array), &record);
        EXPECT_EQ(first.Records().size(), 1U);
        EXPECT_EQ(second.Get(array), record);
        EXPECT_TRUE(second.Records().empty());
        EXPECT_NE(&second.Use(array), &record);
        EXPECT_EQ(second.Records().size(), 1U);
    }
    EXPECT_EQ(EHeap::AllocatedSize(), bytes);
}

TEST_F(GlobalObjectTypeTest, ReadOnlyHeapRejectsAllocationsAndWrites)
{
    InitializeChecker("readonly_heap.ets", "");
    auto *slot = Allocator()->New<int>(1);
    {
        EHeap::ReadOnlyScope readOnly;
        EXPECT_TRUE(EHeap::IsReadOnly());
        EXPECT_DEATH((void)Allocator()->New<int>(1), "read-only frontend heap");
        EXPECT_DEATH((void)ArenaVector<int>(1), "read-only frontend heap");
#ifndef NDEBUG
        EXPECT_DEATH((void)Checker()->Relation(), "");
        EXPECT_DEATH((void)checker::RuntimeTypeQuery(Checker()->Types()), "");
#endif
#if !defined(NDEBUG) || defined(PANDA_FAST_VERIFY)
        EXPECT_DEATH(*static_cast<volatile int *>(slot) = 2, "");
#endif
    }
    EXPECT_FALSE(EHeap::IsReadOnly());
    *slot = 3;
    EXPECT_EQ(*slot, 3);
}

TEST_F(GlobalObjectTypeTest, ProvisionalRuntimeDescriptorsAreNotRegisteredForEmission)
{
    InitializeChecker("runtime_publication.ets", "");
    auto *checker = Checker();
    compiler::TypeRecords query;
    auto *pending = Allocator()->New<checker::TypeParameter>(checker->Types());
    auto *array = checker->CreateArrayType(pending);
    auto const *provisional = &query.Use(array);
    EXPECT_TRUE(query.Records().empty());
    pending->SetConstraintType(checker->GlobalBuiltinStringType());
    auto const *completed = &query.Get(array);
    EXPECT_TRUE(query.Records().empty());
    EXPECT_NE(provisional, completed);
    EXPECT_EQ(&query.Use(array), completed);
    EXPECT_NE(std::find(query.Records().begin(), query.Records().end(), completed), query.Records().end());
    EXPECT_EQ(std::find(query.Records().begin(), query.Records().end(), provisional), query.Records().end());
}

TEST_F(GlobalObjectTypeTest, AwaitedPayloadNullishnessDoesNotInheritPromiseExclusion)
{
    InitializeChecker("awaited_source_payload.ets", "");
    auto *checker = Checker();
    auto *input = Allocator()->New<checker::TypeParameter>(checker->Types());
    input->SetConstraintType(checker->CreatePromiseOf(checker->GlobalNullType()));
    auto *outer = Allocator()->New<checker::TypeParameter>(checker->Types());
    outer->SetConstraintType(checker->GetNonNullishType(input));
    auto *awaited = checker->HandleAwaitedUtilityType(outer);
    auto *direct = checker->HandleAwaitedUtilityType(checker->GetNonNullishType(input));
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(direct, checker->GlobalNullType()));
    EXPECT_FALSE(checker->Relation()->IsDisjointFromNull(awaited));
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(awaited, checker->GlobalNullType()));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(awaited, checker->GlobalObjectType()));
}

TEST_F(GlobalObjectTypeTest, ErasedApplicationCanBeRetriedAfterRecursiveExpansion)
{
    InitializeChecker("recursive_erasure.ets", "class Box<T> {}");
    auto *checker = Checker();
    auto *box = FindClassType(checker->Binder(), "Box")->AsObjectType();
    auto *tuple = checker->CreateTupleType({box}, false);
    checker::EffectiveTypeQuery erasure(checker);
    constexpr auto PARAMETER = checker::RuntimeTypeUse::DECLARATION_PARAMETER;
    {
        auto &context = *checker->ExpansionContext();
        checker::TypeExpansionContext::Scope first(context, box);
        checker::TypeExpansionContext::Scope second(context, box);
        EXPECT_TRUE(erasure.GetErasedType(box)->IsTypeError());
        EXPECT_TRUE(erasure.GetRuntimeHeaderType(box, PARAMETER)->IsTypeError());
        EXPECT_TRUE(erasure.GetRuntimeHeaderType(tuple, PARAMETER)->IsTypeError());
    }
    auto *applied = erasure.GetRuntimeHeaderType(box, PARAMETER);
    ASSERT_TRUE(applied->IsObjectType());
    ASSERT_EQ(applied->AsObjectType()->TypeArguments().size(), 1U);
    EXPECT_TRUE(applied->AsObjectType()->TypeArguments().front()->IsWildcardType());
}

TEST_F(GlobalObjectTypeTest, ErasedApplicationRetriesItsSuperclassArguments)
{
    InitializeChecker("recursive_super_erasure.ets", R"(
        class Token {}
        class Parent<out T extends Token> {}
        interface Entry<out T extends Token> {}
        class Child<out T extends Token> extends Parent<T> implements Entry<T> {}
    )");
    auto *checker = Checker();
    auto *parent = FindClassType(checker->Binder(), "Parent")->AsObjectType();
    auto *child = FindClassType(checker->Binder(), "Child")->AsObjectType();
    auto *token = FindClassType(checker->Binder(), "Token");
    checker::EffectiveTypeQuery erasure(checker);
    checker::Substitution arguments {{child->TypeArguments()[0]->AsTypeParameter(), token}};
    checker::ObjectType *super;
    {
        auto &context = *checker->ExpansionContext();
        checker::TypeExpansionContext::Scope first(context, parent);
        checker::TypeExpansionContext::Scope second(context, parent);
        auto *applied = child->Substitute(checker->Relation(), &arguments);
        super = checker->GetSuperType(applied);
        ASSERT_NE(super, nullptr);
        ASSERT_EQ(super->TypeArguments().size(), 1U);
        EXPECT_TRUE(checker->Relation()->IsIdenticalTo(super->TypeArguments()[0], token));
        EXPECT_FALSE(super->IsHeaderComplete());
        EXPECT_EQ(checker->GetSuperType(super), nullptr);
    }
    auto *applied = erasure.GetRuntimeHeaderType(child, checker::RuntimeTypeUse::DECLARATION_PARAMETER);
    ASSERT_TRUE(applied->IsObjectType());
    EXPECT_EQ(checker->GetSuperType(applied->AsObjectType()), super);
    util::DiagnosticEngine diagnostics;
    checker::Checker reader(checker->Types(), diagnostics);
    ASSERT_EQ(ir::EnclosingModule(parent->GetDeclNode()), Program());
    EXPECT_EQ(reader.GetSuperType(super), checker->GlobalObjectType());
    EXPECT_TRUE(super->IsHeaderComplete());
    auto const &interfaces = checker->GetInterfaces(applied->AsObjectType());
    ASSERT_EQ(interfaces.size(), 1U);
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(interfaces[0]->TypeArguments()[0], token));
}

TEST_F(GlobalObjectTypeTest, TypeSearchVisitsCyclicBoundsOnceAndObservesNewDefaults)
{
    InitializeChecker("type_search.ets", "");
    auto *checker = Checker();
    auto *first = Allocator()->New<checker::TypeParameter>(checker->Types());
    auto *last = first;
    constexpr size_t LENGTH = 64;
    for (size_t i = 1; i < LENGTH; ++i) {
        auto *next = Allocator()->New<checker::TypeParameter>(checker->Types());
        last->SetConstraintType(next);
        last = next;
    }
    last->SetConstraintType(first);
    size_t visited = 0;
    EXPECT_FALSE(first->TypeExpressionContains([&](auto *) {
        ++visited;
        return false;
    }));
    EXPECT_EQ(visited, LENGTH);
    EXPECT_FALSE(checker::ContainsTypeError(first));
    last->SetDefaultType(checker->GlobalTypeError());
    EXPECT_TRUE(checker::ContainsTypeError(first));
}

TEST_F(GlobalObjectTypeTest, CyclicBoundsCannotInventSourceOrEffectiveFacts)
{
    InitializeChecker("cyclic_source_bounds.ets", "");
    auto *checker = Checker();
    auto *first = Allocator()->New<checker::TypeParameter>(checker->Types());
    auto *second = Allocator()->New<checker::TypeParameter>(checker->Types());
    first->SetConstraintType(second);
    second->SetConstraintType(first);
    EXPECT_FALSE(checker->Relation()->IsDisjointFromNullish(first));
    EXPECT_FALSE(checker->Relation()->IsNullishOnly(first));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(first, checker->GlobalObjectType()));
    EXPECT_FALSE(checker->GetMemberLookupType(first)->IsObjectType());
    EXPECT_TRUE(checker::EffectiveTypeQuery(checker).GetInstanceofUpperBound(first)->IsTypeError());
    auto *array = checker->CreateArrayType(first);
    EXPECT_EQ(checker::RuntimeTypeQuery(checker->Types()).GetArrayElement(array).kind, checker::RuntimeType::Kind::ANY);
    auto *awaited = checker->HandleAwaitedUtilityType(first);
    EXPECT_EQ(checker::RuntimeTypeQuery(checker->Types()).Get(awaited).kind, checker::RuntimeType::Kind::ANY);
    EXPECT_FALSE(checker->Relation()->IsNullishOnly(checker->GlobalNeverType()));
}

TEST_F(GlobalObjectTypeTest, DifferencePreservesScalarConversionWhenTheBoundExcludesUndefined)
{
    InitializeChecker("difference_scalar_judgments.ets",
                      "class Scalar<T extends Int> {} type MaybeInt = Int | undefined;");
    auto *checker = Checker();
    auto *parameter = FindClassType(checker->Binder(), "Scalar")->AsObjectType()->TypeArguments()[0];
    auto *filtered = checker->GetNonNullishType(parameter);
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(parameter, filtered));
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(filtered, checker->GlobalLongBuiltinType()));
    EXPECT_EQ(checker->Relation()->GetAssignmentResult(parameter, checker->GlobalLongBuiltinType()),
              checker->Relation()->GetAssignmentResult(filtered, checker->GlobalLongBuiltinType()));
    auto *aliasFiltered = checker->GetNonNullishType(FindTypeAlias(checker, "MaybeInt"));
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(aliasFiltered, checker->GlobalIntBuiltinType()));
    EXPECT_EQ(checker->Relation()->GetCastResult(aliasFiltered, checker->GlobalLongBuiltinType()),
              checker::TypeRelation::CastResult::REJECTED);
    auto *pending = Allocator()->New<checker::TypeParameter>(checker->Types());
    pending->SetConstraintType(
        checker::CreateUnionType(checker, {checker->GlobalIntBuiltinType(), checker->GlobalUndefinedType()}));
    EXPECT_TRUE(
        checker->Relation()->IsAssignableTo(checker->GetNonNullishType(pending), checker->GlobalLongBuiltinType()));
}

TEST_F(GlobalObjectTypeTest, CaptureSubtractionPreservesExcludedSingletons)
{
    InitializeChecker("capture_subtraction.ets", "");
    auto *checker = Checker();
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    parameter->SetConstraintType(checker->GlobalAnyType());
    auto *capture = Allocator()->New<checker::WildcardType>(checker->Types(), parameter);
    auto *filtered = checker->GetNonNullishType(capture);
    EXPECT_TRUE(checker->Relation()->IsDisjointFromNullish(filtered));
    EXPECT_FALSE(checker->Relation()->IsDisjointFromNullish(capture));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), filtered));
    auto *bounded = Allocator()->New<checker::TypeParameter>(checker->Types());
    auto *bound =
        checker::CreateUnionType(checker, {checker->GlobalBuiltinStringType(), checker->GlobalUndefinedType()});
    bounded->SetConstraintType(bound);
    auto *choice = Allocator()->New<checker::WildcardType>(checker->Types(), bounded);
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(choice, bounded));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(bounded, choice));
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(choice, bound));
    EXPECT_TRUE(
        checker->Relation()->IsSubtypeOf(checker->RemoveUndefinedType(choice), checker->GlobalBuiltinStringType()));
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(checker::CreateUnionType(checker, {choice, bounded}), bounded));
}

TEST_F(GlobalObjectTypeTest, DeferredAwaitedAliasReducesAfterPublication)
{
    InitializeChecker("deferred_awaited_alias.ets", "class Box<T> {}");
    auto *checker = Checker();
    auto *alias =
        Allocator()->New<checker::TypeAliasType>(checker->Types(), Allocator(), util::StringView("Pending"), nullptr);
    auto *early = checker->HandleAwaitedUtilityType(alias);
    EXPECT_FALSE(checker->Relation()->IsIdenticalTo(early, checker->GlobalBuiltinStringType()));
    alias->SetTargetType(checker->GlobalBuiltinStringType());
    auto *fresh = checker->HandleAwaitedUtilityType(alias);
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(early, fresh));
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(fresh, early));
    auto *sumAlias = Allocator()->New<checker::TypeAliasType>(checker->Types(), Allocator(),
                                                              util::StringView("PendingSum"), nullptr);
    auto *earlySum = checker->HandleAwaitedUtilityType(sumAlias);
    EXPECT_FALSE(checker->Relation()->IsIdenticalTo(earlySum, checker->GlobalIntBuiltinType()));
    sumAlias->SetTargetType(checker::CreateUnionType(
        checker, {checker->CreatePromiseOf(checker->GlobalBuiltinStringType()), checker->GlobalIntBuiltinType()}));
    auto *freshSum = checker->HandleAwaitedUtilityType(sumAlias);
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(earlySum, freshSum));
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(freshSum, earlySum));
    auto *box = FindClassType(checker->Binder(), "Box")->AsObjectType();
    auto *binder = box->TypeArguments()[0]->AsTypeParameter();
    checker::Substitution first {{binder, early}};
    checker::Substitution second {{binder, fresh}};
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(box->Substitute(checker->Relation(), &first),
                                                   box->Substitute(checker->Relation(), &second)));
}

TEST_F(GlobalObjectTypeTest, ResidualDifferenceUsesActualCarrierNullGuard)
{
    InitializeChecker("residual_erasure.ets", "class ErasureCell<T> {} ");
    auto *checker = Checker();
    auto *cell = FindClassType(checker->Binder(), "ErasureCell")->AsObjectType();
    auto *binder = cell->TypeArguments()[0]->AsTypeParameter();
    checker::Substitution first {{binder, checker->GlobalBuiltinStringType()}};
    checker::Substitution second {{binder, checker->GlobalIntBuiltinType()}};
    auto *a = cell->Substitute(checker->Relation(), &first);
    auto *b = cell->Substitute(checker->Relation(), &second);
    auto *both =
        checker::CreateIntersectionType(checker, {checker::CreateUnionType(checker, {a, checker->GlobalNullType()}),
                                                  checker::CreateUnionType(checker, {b, checker->GlobalNullType()})});
    auto *target = checker->RemoveNullType(both);
    EXPECT_TRUE(checker->Relation()->IsDisjointFromNull(target));
    auto const &carrier = checker::RuntimeTypeQuery(checker->Types()).Get(target);
    ASSERT_EQ(carrier.kind, checker::RuntimeType::Kind::UNION);
    EXPECT_TRUE(std::any_of(carrier.members.begin(), carrier.members.end(),
                            [](auto *member) { return member->kind == checker::RuntimeType::Kind::NULL_TYPE; }));
    auto *assertion = checker::EffectiveTypeQuery(checker).GetCastUpperBound(checker->GlobalAnyType(), target);
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(checker->GlobalNullType(), assertion));
    auto *predicate = checker::EffectiveTypeQuery(checker).GetInstanceofUpperBound(target);
    EXPECT_TRUE(checker->Relation()->IsDisjointFromNull(predicate));
}

TEST_F(GlobalObjectTypeTest, RecursiveAwaitedUnionDoesNotReduceToNull)
{
    InitializeChecker("recursive_awaited_union.ets", "");
    auto *checker = Checker();
    auto *alias = Allocator()->New<checker::TypeAliasType>(checker->Types(), Allocator(),
                                                           util::StringView("PendingCycle"), nullptr);
    auto *awaited = checker->HandleAwaitedUtilityType(alias);
    alias->SetTargetType(
        checker::CreateUnionType(checker, {checker->CreatePromiseOf(alias), checker->GlobalNullType()}));
    EXPECT_FALSE(checker->Relation()->IsIdenticalTo(awaited, checker->GlobalNullType()));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(awaited, checker->GlobalObjectType()));
    EXPECT_FALSE(checker->Relation()->IsDisjointFromNullish(awaited));
}

TEST_F(GlobalObjectTypeTest, DifferenceObeysSetLawsForArbitraryOperands)
{
    InitializeChecker("general_difference_laws.ets",
                      "interface A {} interface B {} interface C {} "
                      "type DifferenceA = A; type DifferenceB = B; type DifferenceC = C;");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *a = FindTypeAlias(checker, "DifferenceA");
    auto *b = FindTypeAlias(checker, "DifferenceB");
    auto *c = FindTypeAlias(checker, "DifferenceC");
    auto difference = [&](checker::Type *left, checker::Type *right) {
        return checker::CreateDifferenceType(checker, left, right);
    };
    auto *aMinusB = difference(a, b);
    EXPECT_TRUE(relation->IsSubtypeOf(aMinusB, a));
    EXPECT_FALSE(relation->IsSubtypeOf(a, aMinusB));
    EXPECT_TRUE(relation->IsIdenticalTo(difference(a, a), checker->GlobalNeverType()));
    EXPECT_TRUE(relation->IsIdenticalTo(
        difference(checker->GlobalUndefinedType(),
                   checker::CreateUnionType(checker, {checker->GlobalVoidType(), checker->GlobalNullType()})),
        checker->GlobalNeverType()));
    EXPECT_TRUE(relation->IsIdenticalTo(difference(a, checker->GlobalNeverType()), a));
    EXPECT_TRUE(relation->IsIdenticalTo(difference(a, checker->GlobalAnyType()), checker->GlobalNeverType()));
    EXPECT_TRUE(
        relation->IsIdenticalTo(checker::CreateIntersectionType(checker, {aMinusB, b}), checker->GlobalNeverType()));
    EXPECT_TRUE(relation->IsIdenticalTo(difference(difference(a, b), c),
                                        difference(a, checker::CreateUnionType(checker, {b, c}))));
    EXPECT_TRUE(
        relation->IsIdenticalTo(difference(a, checker::CreateUnionType(checker, {b, c})),
                                checker::CreateIntersectionType(checker, {difference(a, b), difference(a, c)})));
    EXPECT_TRUE(relation->IsIdenticalTo(
        difference(a, difference(b, c)),
        checker::CreateUnionType(checker, {difference(a, b), checker::CreateIntersectionType(checker, {a, c})})));
    EXPECT_TRUE(relation->IsIdenticalTo(
        checker::CreateUnionType(checker, {aMinusB, checker::CreateIntersectionType(checker, {a, b})}), a));
    EXPECT_TRUE(relation->IsIdenticalTo(
        checker::CreateIntersectionType(checker, {a, difference(checker->GlobalAnyType(), b)}), aMinusB));
}

TEST_F(GlobalObjectTypeTest, DifferenceDomainsSubtractGuaranteedMembershipOnly)
{
    InitializeChecker("general_difference_domains.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    parameter->SetConstraintType(checker->GlobalAnyType());
    auto *notParameter = checker::CreateDifferenceType(checker, checker->GlobalAnyType(), parameter);
    // T <: Any does not license treating T as containing Any, null or undefined.
    EXPECT_FALSE(relation->IsDisjointFromNull(notParameter));
    EXPECT_FALSE(relation->IsDisjointFromUndefined(notParameter));
    EXPECT_FALSE(relation->IsSubtypeOf(notParameter, checker->GlobalNeverType()));
    auto *stringMinusInt =
        checker::CreateDifferenceType(checker, checker->GlobalBuiltinStringType(), checker->GlobalIntBuiltinType());
    EXPECT_FALSE(relation->IsSubtypeOf(stringMinusInt, checker->GlobalNeverType()));
    EXPECT_TRUE(relation->IsDisjointFromNullish(stringMinusInt));
    auto *nonNilUniverse = checker->GetNonNullishType(checker->GlobalAnyType());
    auto *nilUniverse = checker::CreateDifferenceType(checker, checker->GlobalAnyType(), nonNilUniverse);
    EXPECT_TRUE(relation->IsIdenticalTo(nilUniverse, checker->GlobalUnionUndefinedNull()));
    EXPECT_TRUE(relation->IsNullishOnly(nilUniverse));
    auto *integer = checker->GlobalIntBuiltinType();
    auto *reconstructedInteger = checker::CreateDifferenceType(
        checker, checker->GlobalAnyType(), checker::CreateDifferenceType(checker, checker->GlobalAnyType(), integer));
    EXPECT_TRUE(relation->IsIdenticalTo(reconstructedInteger, integer));
    EXPECT_EQ(relation->GetAssignmentResult(reconstructedInteger, checker->GlobalIntType()),
              relation->GetAssignmentResult(integer, checker->GlobalIntType()));
    EXPECT_EQ(relation->GetCastResult(reconstructedInteger, checker->GlobalIntType()),
              relation->GetCastResult(integer, checker->GlobalIntType()));
    auto *nilOrParameter = checker::CreateUnionType(checker, {checker->GlobalNullType(), parameter});
    auto *withoutNilOrParameter = checker::CreateDifferenceType(checker, checker->GlobalAnyType(), nilOrParameter);
    EXPECT_TRUE(relation->IsDisjointFromNull(withoutNilOrParameter));
    EXPECT_FALSE(relation->IsDisjointFromUndefined(withoutNilOrParameter));
}

TEST_F(GlobalObjectTypeTest, DifferenceSubstitutesBothOperandsAndPreservesErasure)
{
    InitializeChecker("general_difference_substitution.ets", "");
    auto *checker = Checker();
    auto *left = Allocator()->New<checker::TypeParameter>(checker->Types());
    auto *right = Allocator()->New<checker::TypeParameter>(checker->Types());
    left->SetConstraintType(checker->GlobalAnyType());
    right->SetConstraintType(checker->GlobalAnyType());
    auto *difference = checker::CreateDifferenceType(checker, left, right);
    checker::Substitution substitution {{left, checker->GlobalAnyType()}, {right, checker->GlobalNullType()}};
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(difference->Substitute(checker->Relation(), &substitution),
                                                   checker->RemoveNullType(checker->GlobalAnyType())));
    // An erased carrier cannot represent subtraction of arbitrary source sets.
    // It must cover the minuend; it must not discard another set's runtime class.
    checker::RuntimeTypeQuery runtime(checker->Types());
    auto *excluded = Allocator()->New<checker::TypeParameter>(checker->Types());
    excluded->SetConstraintType(checker->GlobalBuiltinStringType());
    auto *differenceOfStrings = checker::CreateDifferenceType(checker, checker->GlobalBuiltinStringType(), excluded);
    EXPECT_EQ(&runtime.Get(differenceOfStrings), &runtime.Get(checker->GlobalBuiltinStringType()));
}

TEST_F(GlobalObjectTypeTest, CyclicProjectedDifferenceRetainsPromisePayloadsInEitherQueryOrder)
{
    InitializeChecker("cyclic_projected_difference.ets", "");
    auto *checker = Checker();
    auto build = [&]() {
        auto alias = [&]() {
            return Allocator()->New<checker::TypeAliasType>(checker->Types(), Allocator(),
                                                            util::StringView("ProjectionCycle"), nullptr);
        };
        auto *x = alias();
        auto *y = alias();
        auto *z = alias();
        auto *input = checker::CreateUnionType(
            checker, {checker->GlobalNullType(), checker->CreatePromiseOf(checker->GlobalUndefinedType())});
        x->SetTargetType(
            Allocator()->New<checker::AwaitedType>(checker->Types(), checker::CreateDifferenceType(checker, input, y)));
        y->SetTargetType(checker::CreateUnionType(checker, {checker->GlobalNullType(), z}));
        z->SetTargetType(checker::CreateUnionType(checker, {checker->GlobalUndefinedType(), x}));
        return std::make_pair(x, y);
    };
    for (bool queryInputFirst : {false, true}) {
        auto [x, y] = build();
        if (queryInputFirst) {
            auto guaranteed = checker::GetExplicitNullishMembers(checker->Types(), y);
            EXPECT_NE(guaranteed & 1U, 0U);
            EXPECT_NE(guaranteed & 2U, 0U);
        }
        EXPECT_TRUE(checker->Relation()->IsDisjointFromNull(x));
        EXPECT_FALSE(checker->Relation()->IsDisjointFromUndefined(x));
        auto guaranteed = checker::GetExplicitNullishMembers(checker->Types(), y);
        EXPECT_NE(guaranteed & 1U, 0U);
        EXPECT_NE(guaranteed & 2U, 0U);
        EXPECT_TRUE(checker->Relation()->IsDisjointFromNull(x));
    }
}

TEST_F(GlobalObjectTypeTest, RecursiveIntersectionLayoutRegistersAStableNullableCarrier)
{
    InitializeChecker("recursive_intersection_layout.ets", "");
    auto *checker = Checker();
    auto *alias = Allocator()->New<checker::TypeAliasType>(checker->Types(), Allocator(),
                                                           util::StringView("IntersectionCycle"), nullptr);
    auto *array = checker->CreateArrayType(alias);
    auto *nullable = checker::CreateUnionType(checker, {array, checker->GlobalNullType()});
    auto *wider = checker::CreateUnionType(checker, {nullable, checker->GlobalBuiltinStringType()});
    alias->SetTargetType(checker::CreateIntersectionType(checker, {nullable, wider}));
    compiler::TypeRecords runtime;
    auto const &first = runtime.Use(array);
    ASSERT_EQ(first.kind, checker::RuntimeType::Kind::ARRAY);
    ASSERT_EQ(first.members.size(), 1U);
    auto const *element = first.members[0];
    ASSERT_EQ(element->kind, checker::RuntimeType::Kind::UNION);
    EXPECT_TRUE(std::any_of(element->members.begin(), element->members.end(),
                            [](auto *part) { return part->kind == checker::RuntimeType::Kind::NULL_TYPE; }));
    auto const &records = runtime.Records();
    EXPECT_NE(std::find(records.begin(), records.end(), &first), records.end());
    auto count = records.size();
    EXPECT_EQ(&runtime.Get(array), &first);
    auto *expandedArray = checker->CreateArrayType(alias->GetTargetType());
    EXPECT_EQ(&runtime.Get(expandedArray), &first);
    auto *effectiveAlias = checker::EffectiveTypeQuery(checker).GetInstanceofUpperBound(array);
    auto *effectiveExpanded = checker::EffectiveTypeQuery(checker).GetInstanceofUpperBound(expandedArray);
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(effectiveAlias, effectiveExpanded));
    EXPECT_EQ(runtime.Records().size(), count);
}

TEST_F(GlobalObjectTypeTest, UnionNormalizationRemovesRedundantUndefinedSubtraction)
{
    InitializeChecker("bounded_union_normalization.ets", "class Bounds<X extends short, Y extends short> {}");
    auto *checker = Checker();
    auto const &parameters = FindClassType(checker->Binder(), "Bounds")->AsObjectType()->TypeArguments();
    auto *x = parameters[0];
    auto *y = parameters[1];
    auto *filtered = checker->RemoveUndefinedType(x);
    EXPECT_EQ(checker->GetNormalizedType(filtered), x);
    for (auto *sum :
         {checker::CreateUnionType(checker, {filtered, x, y}), checker::CreateUnionType(checker, {x, filtered, y})}) {
        auto *normalized = checker->GetNormalizedType(sum);
        ASSERT_TRUE(normalized->IsUnionType());
        auto const &members = normalized->AsUnionType()->ConstituentTypes();
        ASSERT_EQ(members.size(), 2U);
        EXPECT_EQ(members[0], x);
        EXPECT_EQ(members[1], y);
        EXPECT_EQ(checker->GetNormalizedType(normalized), normalized);
    }
    auto *unconstrained = Allocator()->New<checker::TypeParameter>(checker->Types());
    unconstrained->SetConstraintType(checker->GlobalAnyType());
    auto *narrowed = checker->RemoveUndefinedType(unconstrained);
    // Absorption requires no bound: (T - undefined) is a subset of T.
    EXPECT_EQ(checker->GetNormalizedType(checker::CreateUnionType(checker, {narrowed, unconstrained})), unconstrained);
}

TEST_F(GlobalObjectTypeTest, PartitionPreservesNumericConversionRules)
{
    InitializeChecker("scalar_partition_conversion.ets", "class Numeric<P extends Int, Q> {}");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto const &parameters = FindClassType(checker->Binder(), "Numeric")->AsObjectType()->TypeArguments();
    auto *p = parameters[0];
    auto *q = parameters[1];
    auto *outside = checker::CreateDifferenceType(checker, p, q);
    auto *inside = checker::CreateIntersectionType(checker, {p, q});
    for (auto *part : {outside, inside}) {
        EXPECT_EQ(relation->GetAssignmentResult(part, checker->GlobalLongType()),
                  checker::AssignmentResult::ACCEPTED);
    }
    // Set partition, independent of any overlap between P and Q.
    for (auto *partition :
         {checker::CreateUnionType(checker, {outside, inside}), checker::CreateUnionType(checker, {inside, outside})}) {
        ASSERT_TRUE(relation->IsIdenticalTo(partition, p));
        EXPECT_EQ(checker->GetNormalizedType(partition), p);
        EXPECT_EQ(relation->GetAssignmentResult(partition, checker->GlobalLongBuiltinType()),
                  checker::AssignmentResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(partition, checker->GlobalLongBuiltinType()),
                  checker::TypeRelation::CastResult::REJECTED);
    }
    EXPECT_EQ(relation->GetAssignmentResult(p, checker->GlobalLongBuiltinType()), checker::AssignmentResult::ACCEPTED);
    EXPECT_EQ(relation->GetCastResult(p, checker->GlobalLongBuiltinType()),
              checker::TypeRelation::CastResult::REJECTED);
}

TEST_F(GlobalObjectTypeTest, CompoundRelationsAgreeWithBinderTruthTable)
{
    InitializeChecker("compound_membership_truth_table.ets", "");
    auto *checker = Checker();
    struct Model {
        checker::Type *type;
        unsigned values;
    };
    std::vector<Model> models;
    // Each bit is one of all eight valuations of three independent memberships.
    // This enumerated model does not use the frontend's proof or normalization.
    for (unsigned variable = 0; variable < 3U; ++variable) {
        auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
        parameter->SetConstraintType(checker->GlobalAnyType());
        unsigned values = 0U;
        for (unsigned valuation = 0; valuation < 8U; ++valuation)
            if ((valuation & (1U << variable)) != 0U)
                values |= 1U << valuation;
        models.push_back({parameter, values});
    }
    models.push_back({checker->GlobalAnyType(), 255U});
    models.push_back({checker->GlobalNeverType(), 0U});
    for (size_t first = 0; first < 5U; ++first) {
        auto left = models[first];
        auto right = models[(first + 1U) % 5U];
        models.push_back({checker::CreateUnionType(checker, {left.type, right.type}), left.values | right.values});
        models.push_back(
            {checker::CreateIntersectionType(checker, {left.type, right.type}), left.values & right.values});
        models.push_back({checker::CreateDifferenceType(checker, left.type, right.type), left.values & ~right.values});
        models.push_back(
            {checker::CreateDifferenceType(checker, checker->GlobalAnyType(), left.type), 255U & ~left.values});
    }
    auto initial = models.size();
    for (size_t index = 0; index < initial; ++index) {
        auto left = models[index];
        auto right = models[(index * 7U + 3U) % initial];
        models.push_back({checker::CreateUnionType(checker, {left.type, right.type}), left.values | right.values});
    }
    for (size_t first = 0; first < models.size(); ++first) {
        for (size_t second = 0; second < models.size(); ++second) {
            SCOPED_TRACE(::testing::Message() << "models " << first << ", " << second);
            auto left = models[first];
            auto right = models[second];
            EXPECT_EQ(checker->Relation()->IsIdenticalTo(left.type, right.type), left.values == right.values);
            EXPECT_EQ(checker->Relation()->IsSubtypeOf(left.type, right.type), (left.values & ~right.values) == 0U);
            EXPECT_EQ(checker->Relation()->IsAssignableTo(left.type, right.type), (left.values & ~right.values) == 0U);
        }
    }
}

TEST_F(GlobalObjectTypeTest, DifferenceRightOperandReversesVarianceThroughAlias)
{
    InitializeChecker("contravariant_difference_operand.ets",
                      R"(class Producer<out T> { readonly value: string = ""; })",
                      [&](auto *) {
                          auto *checker = Checker();
                          auto *owner = FindClassType(checker->Binder(), "Producer")->AsObjectType();
                          auto *declaration = owner->GetDeclNode()->AsClassDefinition();
                          auto *field =
                              declaration->FindChild([](ir::AstNode *node) { return node->IsClassProperty(); });
                          ASSERT_NE(field, nullptr);
                          auto *alias = Allocator()->New<checker::TypeAliasType>(checker->Types(), Allocator(),
                                                                                 util::StringView("Negative"), nullptr);
                          alias->SetTargetType(checker::CreateDifferenceType(checker, checker->GlobalAnyType(),
                                                                             owner->TypeArguments()[0]));
                          EXPECT_FALSE(checker->IsAnyError());
                          // No source syntax exposes general difference. Supply a checked semantic
                          // annotation to the existing variance entry point, not a new test API.
                          field->AsClassProperty()->SetTsType(alias);
                          checker->CheckTypeParameterVariance(declaration);
                          ASSERT_TRUE(checker->IsAnyError());
                          EXPECT_EQ(GetAnyError().GetId(), 333U);
                      });
}

TEST_F(GlobalObjectTypeTest, IntersectionRetainsVarianceObligationsThroughAlias)
{
    InitializeChecker("covariant_intersection_operand.ets",
                      R"(class Consumer<in T> { readonly value: string = ""; })",
                      [&](auto *) {
                          auto *checker = Checker();
                          auto *owner = FindClassType(checker->Binder(), "Consumer")->AsObjectType();
                          auto *declaration = owner->GetDeclNode()->AsClassDefinition();
                          auto *field =
                              declaration->FindChild([](ir::AstNode *node) { return node->IsClassProperty(); });
                          ASSERT_NE(field, nullptr);
                          auto *alias = Allocator()->New<checker::TypeAliasType>(checker->Types(), Allocator(),
                                                                                 util::StringView("Positive"), nullptr);
                          alias->SetTargetType(checker::CreateIntersectionType(
                              checker, {owner->TypeArguments()[0], checker->GlobalBuiltinStringType()}));
                          EXPECT_FALSE(checker->IsAnyError());
                          field->AsClassProperty()->SetTsType(alias);
                          checker->CheckTypeParameterVariance(declaration);
                          ASSERT_TRUE(checker->IsAnyError());
                          EXPECT_EQ(GetAnyError().GetId(), 332U);
                      });
}

TEST_F(GlobalObjectTypeTest, RuntimeTestCoverageIncludesNullishGuardsAndErasedArguments)
{
    InitializeChecker("runtime_test_coverage.ets", R"(
        class Item {}
        class Other {}
        class CoverageBox<T> {}
        class Bounded<T extends Item | undefined> {}
        type ItemBox = CoverageBox<Item>;
        type OtherBox = CoverageBox<Other>;
        type Row = Item[];
        type Matrix = Item[][];
        type FixedRow = FixedArray<Item>;
        type FixedMatrix = FixedArray<FixedArray<Item>>;
        type ReadRow = readonly Item[];
        type Maybe = Item | undefined | null;
        type Callback = () => Item;
    )");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *item = FindClassType(checker->Binder(), "Item");
    std::vector<checker::Type *> types {
        checker->GlobalAnyType(),
        checker->GlobalNeverType(),
        checker->GlobalNullType(),
        checker->GlobalUndefinedType(),
        item,
        FindTypeAlias(checker, "ItemBox"),
        FindTypeAlias(checker, "Row"),
        FindTypeAlias(checker, "Matrix"),
        FindTypeAlias(checker, "ReadRow"),
        FindTypeAlias(checker, "FixedRow"),
        FindTypeAlias(checker, "FixedMatrix"),
        FindTypeAlias(checker, "Maybe"),
        FindTypeAlias(checker, "Callback"),
        FindClassType(checker->Binder(), "Bounded")->AsObjectType()->TypeArguments().front()};
    for (auto *type : types) {
        auto check = checker::GetInstanceofCheck(checker, type);
        EXPECT_TRUE(relation->IsCoveredByInstanceof(type, check));
        EXPECT_TRUE(relation->IsCoveredByInstanceof(checker->GlobalNeverType(), check));
    }
    EXPECT_FALSE(relation->IsCoveredByInstanceof(checker->GlobalUndefinedType(),
                                                 checker::GetInstanceofCheck(checker, checker->GlobalNeverType())));
    EXPECT_FALSE(relation->IsCoveredByInstanceof(checker->GlobalNullType(),
                                                 checker::GetInstanceofCheck(checker, checker->GlobalUndefinedType())));
    EXPECT_FALSE(
        relation->IsCoveredByInstanceof(FindTypeAlias(checker, "Maybe"), checker::GetInstanceofCheck(checker, item)));
    // [] is the generic Array wrapper: nested element arguments are erased.
    // FixedArray retains its actual array dimensions in the emitted descriptor.
    EXPECT_TRUE(relation->IsCoveredByInstanceof(
        FindTypeAlias(checker, "Row"), checker::GetInstanceofCheck(checker, FindTypeAlias(checker, "Matrix"))));
    EXPECT_FALSE(
        relation->IsCoveredByInstanceof(FindTypeAlias(checker, "FixedRow"),
                                        checker::GetInstanceofCheck(checker, FindTypeAlias(checker, "FixedMatrix"))));
    auto *first = FindTypeAlias(checker, "ItemBox");
    auto *second = FindTypeAlias(checker, "OtherBox");
    EXPECT_FALSE(relation->IsSubtypeOf(first, second));
    EXPECT_TRUE(relation->IsCoveredByInstanceof(first, checker::GetInstanceofCheck(checker, second)));
}

TEST_F(GlobalObjectTypeTest, CommonNominalViewPreservesSharedArgumentsAndSourceMembership)
{
    InitializeChecker("common_nominal_view.ets", R"(
        class Item {}
        class Other {}
        class Keyed<K, V> { echo(key: K): K { return key; } }
        class Nested<T> {}
        class First extends Keyed<string, Item> {}
        class Second extends Keyed<string, Other> {}
        class Bound<T extends Keyed<string, Item> | Keyed<string, Other>> {}
        type NestedKey = Nested<Keyed<string, Item>>;
    )");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *owner = FindClassType(checker->Binder(), "Keyed")->AsObjectType();
    std::vector<checker::Type *> sources {FindClassType(checker->Binder(), "First"),
                                          FindClassType(checker->Binder(), "Second")};
    auto *view = checker::CreateCommonNominalSupertype(checker, Span<checker::Type *const>(sources), owner);
    ASSERT_NE(view, nullptr);
    EXPECT_TRUE(
        relation->IsIdenticalTo(view->AsObjectType()->TypeArguments().front(), checker->GlobalBuiltinStringType()));
    for (auto *source : sources) {
        EXPECT_TRUE(relation->IsSubtypeOf(source, view));
    }
    sources = {FindClassType(checker->Binder(), "Bound")->AsObjectType()->TypeArguments().front()};
    EXPECT_NE(checker::CreateCommonNominalSupertype(checker, Span<checker::Type *const>(sources), owner), nullptr);
    // Nested type arguments are not nominal ancestors. Finding an application
    // in one input alone must not certify that every input belongs to the view.
    sources = {FindClassType(checker->Binder(), "First"), FindTypeAlias(checker, "NestedKey")};
    EXPECT_EQ(checker::CreateCommonNominalSupertype(checker, Span<checker::Type *const>(sources), owner), nullptr);
}

TEST_F(GlobalObjectTypeTest, AppliedMethodsOwnDependentBoundsWithoutChangingTheirDeclarations)
{
    InitializeChecker("applied_method_scope.ets", R"(
        interface Tagged<K, V> {}
        class Applied<T> {
            choose<U extends T, V extends U = U>(value: V): V { return value; }
            recursive<U extends Tagged<T, U>>(value: U): U { return value; }
            independent<W>(value: W): W { return value; }
        }
    )");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *declaration = FindClassType(checker->Binder(), "Applied")->AsObjectType();
    auto signature = [&](checker::ObjectType *object, char const *name) {
        return object->InstanceMethods(checker).at(name)->TsType()->AsMethodType()->CallSignatures().front();
    };
    auto *original = signature(declaration, "choose");
    auto *originalU = original->TypeParams()[0]->AsTypeParameter();
    auto *originalV = original->TypeParams()[1]->AsTypeParameter();
    auto *classParameter = declaration->TypeArguments().front();
    EXPECT_TRUE(relation->IsIdenticalTo(originalU->GetConstraintType(), classParameter));
    std::vector<checker::Type *> outerArguments {checker->GlobalBuiltinStringType(), checker->GlobalIntBuiltinType()};
    for (auto *argument : outerArguments) {
        ArenaVector<checker::Type *> arguments(Allocator()->Adapter());
        arguments.push_back(argument);
        auto *application = declaration->SubstituteArguments(relation, arguments);
        auto *selected = signature(application, "choose");
        auto *u = selected->TypeParams()[0]->AsTypeParameter();
        auto *v = selected->TypeParams()[1]->AsTypeParameter();
        EXPECT_FALSE(relation->IsIdenticalTo(u, originalU));
        EXPECT_FALSE(relation->IsIdenticalTo(v, originalV));
        EXPECT_TRUE(relation->IsIdenticalTo(u->GetConstraintType(), argument));
        EXPECT_TRUE(relation->IsIdenticalTo(v->GetConstraintType(), u));
        EXPECT_TRUE(relation->IsIdenticalTo(v->GetDefaultType(), u));
        EXPECT_TRUE(relation->IsIdenticalTo(selected->Params().front()->TsType(), v));
        EXPECT_TRUE(relation->IsIdenticalTo(selected->ReturnType(), v));
        auto *recursive = signature(application, "recursive")->TypeParams().front()->AsTypeParameter();
        auto const &bound = recursive->GetConstraintType()->AsObjectType()->TypeArguments();
        EXPECT_TRUE(relation->IsIdenticalTo(bound[0], argument));
        EXPECT_TRUE(relation->IsIdenticalTo(bound[1], recursive));
        EXPECT_EQ(signature(application, "independent"), signature(declaration, "independent"));
    }
    EXPECT_TRUE(relation->IsIdenticalTo(originalU->GetConstraintType(), classParameter));
    EXPECT_TRUE(relation->IsIdenticalTo(originalV->GetConstraintType(), originalU));
    EXPECT_TRUE(relation->IsIdenticalTo(originalV->GetDefaultType(), originalU));
    EXPECT_EQ(signature(declaration, "choose"), original);
}

TEST_F(GlobalObjectTypeTest, LargeSwitchPublishesNormalizedObservedRefinements)
{
    std::ostringstream source;
    source << "function first(value: string): int { return 1; }\n"
              "function last(value: string): int { return 2; }\n"
              "function lookup(key: string | int): int { switch (key) {\n";
    for (size_t index = 0; index < 512U; ++index) {
        source << "case \"key" << index << "\": return ";
        if (index == 0U) {
            source << "first(key)";
        } else if (index == 511U) {
            source << "last(key)";
        } else {
            source << "0";
        }
        source << ";\n";
    }
    source << "default: return 0; } }\n";
    InitializeChecker("large_switch_observed_refinements.ets", source.str());
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ArrowMembershipQueriesRetainRefinementsAndWaitForPublishedBounds)
{
    InitializeChecker("refined_arrow_membership.ets", R"(
        class Alternative {}
        type Other = Alternative;
        type Callback = () => int;
    )");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *callback = FindTypeAlias(checker, "Callback");
    auto *other = FindTypeAlias(checker, "Other");
    auto *sum = checker::CreateUnionType(checker, {callback, other});
    EXPECT_TRUE(relation->GetArrowTypes(sum).empty());
    auto *refined = checker::CreateDifferenceType(checker, sum, other);
    auto views = relation->GetArrowTypes(refined);
    ASSERT_EQ(views.size(), 1U);
    EXPECT_TRUE(relation->IsIdenticalTo(views.front(), callback));
    EXPECT_TRUE(relation->IsSubtypeOf(refined, views.front()));

    auto *pending = Allocator()->New<checker::TypeParameter>(checker->Types());
    EXPECT_TRUE(relation->GetArrowTypes(pending).empty());
    pending->SetConstraintType(callback);
    views = relation->GetArrowTypes(pending);
    ASSERT_EQ(views.size(), 1U);
    EXPECT_TRUE(relation->IsIdenticalTo(views.front(), callback));

    auto *alias = Allocator()->New<checker::TypeAliasType>(checker->Types(), Allocator(),
                                                        util::StringView("PendingArrow"), nullptr);
    EXPECT_TRUE(relation->GetArrowTypes(alias).empty());
    alias->SetTargetType(callback);
    views = relation->GetArrowTypes(alias);
    ASSERT_EQ(views.size(), 1U);
    EXPECT_TRUE(relation->IsIdenticalTo(views.front(), callback));
}

}  // namespace ark::es2panda
