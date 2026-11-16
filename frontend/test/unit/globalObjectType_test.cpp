/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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
#include "checker/typeCreation.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/memberExpression.h"
#include "compiler/lowering/ets/destructuringPhase.h"
#include "compiler/lowering/ets/spreadLowering.h"
#include "compiler/lowering/ets/restArgsLowering.h"
#include <gtest/gtest.h>
#include <array>
#include <thread>

#include "checker/semanticAnalyzer.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/statements/variableDeclarator.h"
#include "checker/checker.h"
#include "checker/ets/warningAnalyzer.h"
#include "checker/declarations.h"
#include "compiler/core/compilerImpl.h"
#include "compiler/core/astCompiler.h"
#include "compiler/core/emitter.h"
#include "compiler/core/codeGen.h"
#include "compiler/core/regSpiller.h"
#include "compiler/core/programElement.h"
#include "compiler/lowering/phase.h"
#include "compiler/lowering/util.h"
#include "es2panda.h"
#include "util/eheap.h"
#include "public/public.h"
#include "util/arktsconfig.h"
#include "util/generateBin.h"
#include "varbinder/binder.h"
#include "test/utils/panda_executable_path_getter.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeAliasType.h"
#include "test/utils/checker_test.h"

using GlobalObjectTypeTest = test::utils::CheckerTest;

namespace ark::es2panda {
static void ExpectValidParents(ir::AstNode *root)
{
    root->IterateRecursively([](ir::AstNode *parent) {
        parent->Iterate([parent](ir::AstNode *child) { EXPECT_EQ(child->Parent(), parent); });
    });
}

TEST_F(GlobalObjectTypeTest, DestructuringKeepsCheckedInitializer)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function main() {
            let [callback] = [() => 42];
            callback();
        }
    )", [&](public_lib::Context *context) {
        auto *node = context->parserProgram->Ast()->FindChild([](ir::AstNode *candidate) {
            return candidate->IsVariableDeclarator() && candidate->AsVariableDeclarator()->Id()->IsDestructuring();
        });
        ASSERT_NE(node, nullptr);
        auto *initializer = node->AsVariableDeclarator()->Init();
        auto *type = initializer->TsType();
        auto *functionNode = initializer->FindChild([](ir::AstNode *candidate) {
            return candidate->IsScriptFunction();
        });
        ASSERT_NE(functionNode, nullptr);
        auto *function = functionNode->AsScriptFunction();
        auto *scope = function->Scope();
        auto *signature = function->Signature();
        ASSERT_NE(scope, nullptr);
        ASSERT_NE(signature, nullptr);
        compiler::DestructuringPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(initializer->TsType(), type);
        EXPECT_EQ(function->Scope(), scope);
        EXPECT_EQ(function->Signature(), signature);
        auto *temporary = initializer->Parent()->AsVariableDeclarator();
        EXPECT_EQ(temporary->Init(), initializer);
        EXPECT_EQ(temporary->TsType(), type);
        EXPECT_EQ(temporary->Id()->AsIdentifier()->Variable()->TsType(), type);
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, DestructuringAssignmentKeepsCheckedInitializer)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function main() {
            let callback = () => 0;
            [callback] = [() => 42];
            callback();
        }
    )", [&](public_lib::Context *context) {
        auto *node = context->parserProgram->Ast()->FindChild([](ir::AstNode *candidate) {
            return candidate->IsAssignmentExpression() && candidate->AsAssignmentExpression()->Left()->IsDestructuring();
        });
        ASSERT_NE(node, nullptr);
        auto *initializer = node->AsAssignmentExpression()->Right();
        auto *type = initializer->TsType();
        auto *functionNode = initializer->FindChild([](ir::AstNode *candidate) {
            return candidate->IsScriptFunction();
        });
        ASSERT_NE(functionNode, nullptr);
        auto *function = functionNode->AsScriptFunction();
        auto *scope = function->Scope();
        auto *signature = function->Signature();
        ASSERT_NE(scope, nullptr);
        ASSERT_NE(signature, nullptr);
        compiler::DestructuringPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(initializer->TsType(), type);
        EXPECT_EQ(function->Scope(), scope);
        EXPECT_EQ(function->Signature(), signature);
        auto *temporary = initializer->Parent()->AsVariableDeclarator();
        EXPECT_EQ(temporary->Init(), initializer);
        EXPECT_EQ(temporary->TsType(), type);
        EXPECT_EQ(temporary->Id()->AsIdentifier()->Variable()->TsType(), type);
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, TupleSpreadKeepsCheckedInitializer)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function main() {
            let tail: [int] = [1];
            let tuple: [() => int, int] = [() => 42, ...tail];
            tuple[0]();
        }
    )", [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        auto *node = root->FindChild([](ir::AstNode *candidate) {
            return candidate->IsArrowFunctionExpression();
        });
        ASSERT_NE(node, nullptr);
        auto *initializer = node->AsArrowFunctionExpression();
        auto *function = initializer->Function();
        auto *scope = function->Scope();
        auto *signature = function->Signature();
        auto *type = initializer->TsType();
        ASSERT_NE(scope, nullptr);
        ASSERT_NE(signature, nullptr);
        compiler::SpreadConstructionPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(root->FindChild([&](ir::AstNode *candidate) { return candidate == initializer; }), initializer);
        EXPECT_EQ(initializer->TsType(), type);
        EXPECT_EQ(function->Scope(), scope);
        EXPECT_EQ(function->Signature(), signature);
        EXPECT_TRUE(initializer->Parent()->IsVariableDeclarator());
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ArraySpreadKeepsCheckedInitializer)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function main() {
            let tail = new Array<() => int>();
            let tuple: Array<() => int> = [() => 42, ...tail];
            tuple[0]();
        }
    )", [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        auto *node = root->FindChild([](ir::AstNode *candidate) {
            return candidate->IsArrowFunctionExpression();
        });
        ASSERT_NE(node, nullptr);
        auto *initializer = node->AsArrowFunctionExpression();
        auto *function = initializer->Function();
        auto *scope = function->Scope();
        auto *signature = function->Signature();
        auto *type = initializer->TsType();
        ASSERT_NE(scope, nullptr);
        ASSERT_NE(signature, nullptr);
        compiler::SpreadConstructionPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(root->FindChild([&](ir::AstNode *candidate) { return candidate == initializer; }), initializer);
        EXPECT_EQ(initializer->TsType(), type);
        EXPECT_EQ(function->Scope(), scope);
        EXPECT_EQ(function->Signature(), signature);
        EXPECT_TRUE(initializer->Parent()->IsVariableDeclarator());
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, IterableSpreadKeepsCheckedInitializer)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function tail(): Iterable<() => int> { return new Array<() => int>(); }
        function main() {
            let tuple: Array<() => int> = [() => 42, ...tail()];
            tuple[0]();
        }
    )", [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        auto *node = root->FindChild([](ir::AstNode *candidate) {
            return candidate->IsArrowFunctionExpression();
        });
        ASSERT_NE(node, nullptr);
        auto *initializer = node->AsArrowFunctionExpression();
        auto *function = initializer->Function();
        auto *scope = function->Scope();
        auto *signature = function->Signature();
        auto *type = initializer->TsType();
        ASSERT_NE(scope, nullptr);
        ASSERT_NE(signature, nullptr);
        compiler::SpreadConstructionPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(root->FindChild([&](ir::AstNode *candidate) { return candidate == initializer; }), initializer);
        EXPECT_EQ(initializer->TsType(), type);
        EXPECT_EQ(function->Scope(), scope);
        EXPECT_EQ(function->Signature(), signature);
        EXPECT_TRUE(initializer->Parent()->IsVariableDeclarator());
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, RestArgumentsKeepCheckedInitializer)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function tail(): Iterable<() => int> { return new Array<() => int>(); }
        function accept(...items: Array<() => int>): void {}
        function main() { accept(() => 42, ...tail()); }
    )", [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        auto *node = root->FindChild([](ir::AstNode *candidate) {
            return candidate->IsArrowFunctionExpression();
        });
        ASSERT_NE(node, nullptr);
        auto *initializer = node->AsArrowFunctionExpression();
        auto *function = initializer->Function();
        auto *scope = function->Scope();
        auto *signature = function->Signature();
        auto *type = initializer->TsType();
        ASSERT_NE(scope, nullptr);
        ASSERT_NE(signature, nullptr);
        compiler::RestArgsLowering phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(root->FindChild([&](ir::AstNode *candidate) { return candidate == initializer; }), initializer);
        EXPECT_EQ(initializer->TsType(), type);
        EXPECT_EQ(function->Scope(), scope);
        EXPECT_EQ(function->Signature(), signature);
        EXPECT_TRUE(initializer->Parent()->IsVariableDeclarator());
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ConstructorRestArgumentsKeepCheckedInitializer)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function tail(): Iterable<() => int> { return new Array<() => int>(); }
        class Receiver { constructor(...items: Array<() => int>) {} }
        function main() { new Receiver(() => 42, ...tail()); }
    )", [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        auto *node = root->FindChild([](ir::AstNode *candidate) {
            return candidate->IsArrowFunctionExpression();
        });
        ASSERT_NE(node, nullptr);
        auto *initializer = node->AsArrowFunctionExpression();
        auto *function = initializer->Function();
        auto *scope = function->Scope();
        auto *signature = function->Signature();
        auto *type = initializer->TsType();
        ASSERT_NE(scope, nullptr);
        ASSERT_NE(signature, nullptr);
        compiler::RestArgsLowering phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(root->FindChild([&](ir::AstNode *candidate) { return candidate == initializer; }), initializer);
        EXPECT_EQ(initializer->TsType(), type);
        EXPECT_EQ(function->Scope(), scope);
        EXPECT_EQ(function->Signature(), signature);
        EXPECT_TRUE(initializer->Parent()->IsVariableDeclarator());
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, SpreadGeneratedLoopUsesBindingType)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function source(flag: boolean): FixedArray<string> | FixedArray<number> {
            let words: FixedArray<string> = ["a"];
            let numbers: FixedArray<number> = [1.0];
            return flag ? words : numbers;
        }
        function main() { let values: (string | number)[] = [...source(true)]; }
    )", [&](public_lib::Context *context) {
        compiler::SpreadConstructionPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, TypeDeclNodeTest)
{
    // The DeclNode of GlobalObjectType will be modified accidentally
    // when we don't use explicit type declaration in for-statments (issue20054)
    // Test case added to check the DeclNode of GlobalObjectType
    std::stringstream src;
    src << "class A {\n"
        << "    testObj: Object = {};\n"
        << "    testBool: boolean = false;\n"
        << "    prop: int = 1;\n}\n"
        << "function main() {" << "     let arr = new A[10](new A)\n;" << "     for (let a of arr) {\n"
        << "         if (a.testBool) {\n"
        << "}\n}\n}" << std::endl;

    InitializeChecker("_.ets", src.str());
    auto *checker = Checker();
    auto *globalObjectType = checker->GlobalObjectType();
    [[maybe_unused]] auto *declNode = globalObjectType->Variable()->Declaration()->Node();
    ASSERT(declNode->IsClassDefinition());
}

TEST_F(GlobalObjectTypeTest, ObjectPartialGenTest)
{
    std::stringstream src;
    src << "class A<T> {\n"
        << "    constructor(obj: Object) {this.testObj = obj;}" << "    testObj: Object;\n}\n"
        << "let a = new A<int>({})\n;" << std::endl;

    InitializeChecker("_.ets", src.str());
    auto checker = Checker();
    ASSERT(checker);
    auto *globalObjectType = checker->GlobalObjectType();
    [[maybe_unused]] auto *declNode = globalObjectType->Variable()->Declaration()->Node();
    ASSERT(declNode->IsClassDefinition());
}

TEST_F(GlobalObjectTypeTest, ArrayContainGlobalObject)
{
    // The Array which contains GlobalObject, its type is cached in the checker's ArrayTypes map
    // We should ensure that it is not polluted by certain modifiers, such as "TypeFlag::READONLY"
    std::stringstream src;
    src << "class A<K> {\n"
        << "    private readonly prop: number;\n"
        << "    constructor() {\n"
        << "        this.prop = 0.0;}\n"
        << "    constructor(a: FixedArray<K>) {\n"
        << "        this.prop = 1.0;}\n}" << "class B<K> {\n"
        << "    private readonly prop: number;\n"
        << "    constructor() {\n"
        << "        this.prop = 0.0;}\n"
        << "    constructor(a: readonly FixedArray<K>) {\n"
        << "        this.prop = 1.0;}\n}" << "let a = new A<Object>();\n let b = new B<Object>();";

    InitializeChecker("_.ets", src.str());
    auto checker = Checker();
    ASSERT(checker);
    auto *globalObjectType = checker->GlobalObjectType();
    [[maybe_unused]] auto arrayType = checker->CreateArrayType(globalObjectType, false);
}

TEST_F(GlobalObjectTypeTest, CompilationPhaseIsolation)
{
    util::DiagnosticEngine diagnostics;
    checker::Checker laterChecker(Allocator(), diagnostics);
    checker::Checker otherChecker(Allocator(), diagnostics);
    public_lib::Context first;
    public_lib::Context second;
    compiler::PhaseManager firstPhases(&first, Allocator());
    compiler::PhaseManager secondPhases(&second, Allocator());
    first.phaseManager = &firstPhases;
    second.phaseManager = &secondPhases;
    first.PushChecker(Checker());
    first.PushChecker(&laterChecker);
    second.PushChecker(&otherChecker);

    firstPhases.SetCurrentPhaseId(1);
    firstPhases.SetCurrentPhaseId(0);
    ASSERT_EQ(firstPhases.GetCurrentMajor(), 1);
    ASSERT_EQ(secondPhases.GetCurrentMajor(), 0);
    EXPECT_EQ(first.GetChecker(), &laterChecker);
    EXPECT_EQ(second.GetChecker(), &otherChecker);
}

TEST_F(GlobalObjectTypeTest, ArrayAssemblyWithoutActivePhase)
{
    auto *element = Checker()->GlobalIntType();
    checker::ArrayType array(element, true, element);
    std::stringstream assembly;
    array.ToAssemblerTypeWithRank(assembly);
    EXPECT_EQ(assembly.str(), "i32[]");
}

TEST_F(GlobalObjectTypeTest, TypeStorageOutlivesCheckingOperation)
{
    checker::GlobalTypeContext types(Allocator());
    checker::ArrayType *array = nullptr;
    {
        util::DiagnosticEngine diagnostics;
        checker::Checker operation(types, diagnostics);
        auto *element = operation.GlobalIntType();
        auto [created, inserted] = types.InternArray(element, true, element);
        ASSERT_TRUE(inserted);
        array = created;
    }
    auto *element = types.GlobalTypes()->GlobalIntType();
    auto [reused, inserted] = types.InternArray(element, true, element);
    EXPECT_FALSE(inserted);
    EXPECT_EQ(reused, array);
    std::stringstream assembly;
    array->ToAssemblerTypeWithRank(assembly);
    EXPECT_EQ(assembly.str(), "i32[]");
}

TEST_F(GlobalObjectTypeTest, PreparedTypesNeedOnlySemanticValues)
{
    auto *allocator = Allocator();
    checker::GlobalTypeContext types(allocator);
    auto *element = types.GlobalTypes()->GlobalIntType();
    auto *info = allocator->New<checker::SignatureInfo>(allocator);
    auto *source = allocator->New<checker::Signature>(info, element);
    source->AddSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE);
    auto *signature = source->ToArrowSignature(allocator);
    EXPECT_FALSE(signature->HasSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE));
    EXPECT_TRUE(source->HasSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE));

    checker::FunctionType function(allocator, signature, util::StringView("prepared.Function"));
    EXPECT_EQ(function.ArrowSignature(), signature);
    std::stringstream functionAssembly;
    function.ToAssemblerType(functionAssembly);
    EXPECT_EQ(functionAssembly.str(), "prepared.Function");

    checker::ObjectType wrapper(allocator, util::StringView("Tuple"), util::StringView("prepared.Tuple"), nullptr,
                                checker::ObjectFlags::NO_OPTS);
    ArenaVector<checker::Type *> elements(allocator->Adapter());
    elements.push_back(element);
    checker::TupleType tuple(std::move(elements), &wrapper);
    EXPECT_EQ(tuple.GetTypeAtIndex(0), element);
    EXPECT_EQ(tuple.GetWrapperType(), &wrapper);
    std::stringstream tupleAssembly;
    tuple.ToAssemblerType(tupleAssembly);
    EXPECT_EQ(tupleAssembly.str(), "prepared.Tuple");

    checker::TypeAliasType alias(allocator, util::StringView("Alias"), nullptr);
    alias.SetTargetType(element);
    EXPECT_EQ(alias.GetTargetType(), element);
}

TEST_F(GlobalObjectTypeTest, TypeViewsKeepIndependentInterners)
{
    public_lib::Context compilation;
    compilation.allocator = Allocator();
    auto &first = compilation.CreateTypeContext();
    auto &second = compilation.CreateTypeContext();
    auto *element = first.GlobalTypes()->GlobalIntType();
    auto [firstArray, firstInserted] = first.InternArray(element, true, element);
    auto [secondArray, secondInserted] = second.InternArray(element, true, element);
    EXPECT_TRUE(firstInserted);
    EXPECT_TRUE(secondInserted);
    EXPECT_NE(firstArray, secondArray);
    first.ClearArrayInterning();
    auto [stillSecond, inserted] = second.InternArray(element, true, element);
    EXPECT_FALSE(inserted);
    EXPECT_EQ(stillSecond, secondArray);
}

TEST_F(GlobalObjectTypeTest, QueryStorageBelongsToInputView)
{
    InitializeChecker("_.ets", "class A {}\n");
    auto *object = Checker()->GlobalObjectType();
    checker::GlobalTypeContext first(Allocator());
    checker::GlobalTypeContext second(Allocator());
    util::DiagnosticEngine diagnostics;
    {
        checker::Checker producer(first, diagnostics);
        producer.GetObjectInstantiationMap()[object].emplace("retained", object);
    }
    checker::Checker consumer(first, diagnostics);
    checker::Checker otherView(second, diagnostics);
    auto &results = consumer.GetObjectInstantiationMap();
    ASSERT_EQ(results.count(object), 1U);
    EXPECT_EQ(results.at(object).at("retained"), object);
    EXPECT_TRUE(otherView.GetObjectInstantiationMap().empty());
}

TEST_F(GlobalObjectTypeTest, SharedTypeViewHasIndependentCheckingRoots)
{
    static_assert(!std::is_move_constructible_v<checker::TypeCheckRootContext>);
    static_assert(!std::is_copy_constructible_v<checker::TypeCheckRootContext>);
    checker::GlobalTypeContext types(Allocator());
    util::DiagnosticEngine diagnostics;
    checker::Checker first(types, diagnostics);
    checker::Checker second(types, diagnostics);
    EXPECT_EQ(first.GlobalIntType(), second.GlobalIntType());
    EXPECT_NE(first.Relation(), second.Relation());
    first.Relation()->Result(checker::RelationResult::TRUE);
    EXPECT_FALSE(second.Relation()->IsTrue());
    first.Analyzer().AddStatus(checker::CheckerStatus::IN_CLASS);
    EXPECT_FALSE(second.Analyzer().HasStatus(checker::CheckerStatus::IN_CLASS));
    {
        checker::SavedCheckerContext nested(&first, checker::CheckerStatus::IN_INTERFACE);
        EXPECT_TRUE(first.Analyzer().HasStatus(checker::CheckerStatus::IN_INTERFACE));
        EXPECT_FALSE(second.Analyzer().HasStatus(checker::CheckerStatus::IN_INTERFACE));
    }
    EXPECT_TRUE(first.Analyzer().HasStatus(checker::CheckerStatus::IN_CLASS));
    EXPECT_FALSE(first.Analyzer().HasStatus(checker::CheckerStatus::IN_INTERFACE));
    first.TypeStack().emplace(&first, first.GlobalIntType());
    EXPECT_TRUE(second.TypeStack().empty());
    first.ConstraintCheckScopesCount() = 1;
    EXPECT_EQ(second.ConstraintCheckScopesCount(), 0U);
}

TEST_F(GlobalObjectTypeTest, ContextReleasesOwnedCheckingRoots)
{
    util::DiagnosticEngine diagnostics;
    public_lib::Context compilation;
    compilation.allocator = Allocator();
    compilation.diagnosticEngine = &diagnostics;
    auto *operation = compilation.CreateChecker();
    compilation.PushChecker(operation);
    operation->IdenticalResults().Insert(
        checker::RelationHolder::RelationKey {checker::RelationHolder::MakeTypePair(1U, 2U),
                                              checker::TypeRelationFlag::NONE, 0U},
        {checker::RelationResult::FALSE});
    auto freedBefore = EHeap::FreedSize();
    compilation.ClearCheckers();
    // The root's arena-backed cache must run its destructor before heap release.
    EXPECT_GT(EHeap::FreedSize(), freedBefore);
    compilation.ClearCheckers();
    auto *nextOperation = compilation.CreateChecker();
    EXPECT_EQ(nextOperation->IdenticalResults().Find(checker::RelationHolder::RelationKey {checker::RelationHolder::MakeTypePair(1U, 2U),
                                              checker::TypeRelationFlag::NONE, 0U}), nullptr);
}

TEST_F(GlobalObjectTypeTest, ExplicitDeclarationQueryNeedsNoRetainedRelation)
{
    InitializeChecker("_.ets", "class A { value: int = 1; }\n");
    auto *source = FindClassType(Checker()->Binder(), "A")->AsObjectType();
    checker::ObjectType representation(Allocator(), source->Name(), source->AssemblerName(),
                                       source->GetDeclNode(), source->GetObjectFlags());
    ASSERT_FALSE(representation.IsPropertiesInstantiated());
    checker::ResolveMembers(Checker(), &representation);
    ASSERT_TRUE(representation.IsPropertiesInstantiated());
    auto *field = representation.GetOwnProperty<checker::PropertyType::INSTANCE_FIELD>(Checker(), util::StringView("value"));
    ASSERT_NE(field, nullptr);
    EXPECT_TRUE(field->TsType()->IsIntType());
}

TEST_F(GlobalObjectTypeTest, LazyObjectConstructionNeedsOnlyStorage)
{
    InitializeChecker("_.ets", "class A { value: int = 1; }\n");
    auto *source = FindClassType(Checker()->Binder(), "A")->AsObjectType();
    checker::GlobalTypeContext types(Allocator());
    util::DiagnosticEngine diagnostics;
    auto *representation = Allocator()->New<checker::ObjectType>(
        Allocator(), source->Name(), source->AssemblerName(),
        std::make_tuple(source->GetDeclNode(), source->GetObjectFlags(), &types));
    checker::Checker consumer(types, diagnostics);
    consumer.Initialize(Checker()->Binder());
    ASSERT_FALSE(representation->IsPropertiesInstantiated());
    auto *field = representation->GetOwnProperty<checker::PropertyType::INSTANCE_FIELD>(
        &consumer, util::StringView("value"));
    ASSERT_NE(field, nullptr);
    EXPECT_TRUE(field->TsType()->IsIntType());
    EXPECT_TRUE(representation->IsPropertiesInstantiated());
}

TEST_F(GlobalObjectTypeTest, CompilationNamesAreIsolated)
{
    static_assert(!std::is_move_constructible_v<public_lib::Context>);
    static_assert(!std::is_copy_constructible_v<public_lib::Context>);
    public_lib::Context first;
    public_lib::Context second;
    first.allocator = Allocator();
    second.allocator = Allocator();
    auto firstName = compiler::GenNameString(&first);
    EXPECT_NE(compiler::GenNameString(&first), firstName);
    EXPECT_EQ(compiler::GenNameString(&second), firstName);
    EXPECT_EQ(first.Names().NextLambda(), second.Names().NextLambda());
    first.Names().ResetLambda();
    EXPECT_EQ(first.Names().NextLambda(), 0U);
    EXPECT_EQ(second.Names().NextLambda(), 1U);
    auto *firstIdent = compiler::Gensym(&first);
    auto *secondIdent = compiler::Gensym(&second);
    EXPECT_NE(firstIdent->Name(), secondIdent->Name());
}

TEST_F(GlobalObjectTypeTest, EmitterDependenciesBelongToCompilationAndProgram)
{
    InitializeChecker("_.ets", "class A {}\n");
    util::DiagnosticEngine diagnostics;
    util::Options options("es2panda", diagnostics);
    public_lib::ConfigImpl config;
    config.options = &options;
    public_lib::Context first;
    public_lib::Context second;
    first.config = &config;
    second.config = &config;
    compiler::Emitter firstEmitter(&first);
    compiler::Emitter secondEmitter(&second);
    auto *program = Checker()->Binder()->Program();
    auto *firstDependencies = firstEmitter.DependenciesForProgram(program);
    auto *secondDependencies = secondEmitter.DependenciesForProgram(program);
    EXPECT_NE(firstDependencies, secondDependencies);
    std::array<compiler::detail::EmitterDependencies *, 4> observed {};
    std::array<std::thread, 4> jobs;
    for (std::size_t i = 0; i < jobs.size(); ++i) {
        jobs[i] = std::thread([&, i]() {
            observed[i] = firstEmitter.DependenciesForProgram(program);
            for (std::size_t j = 0; j < 32; ++j) {
                firstEmitter.AddDependence(observed[i], std::to_string(i) + ":" + std::to_string(j));
            }
        });
    }
    for (auto &job : jobs) {
        job.join();
    }
    for (auto *dependencies : observed) {
        EXPECT_EQ(dependencies, firstDependencies);
    }
    EXPECT_EQ(secondEmitter.DependenciesForProgram(program), secondDependencies);
}


TEST_F(GlobalObjectTypeTest, ImportCachesAreIsolatedAndRetainBorrowedBuffers)
{
    struct ImportKey : parser::CacheReference<> {
        explicit ImportKey(std::string_view key) { SetKey(key); }
    };
    public_lib::Context first;
    public_lib::Context second;
    ImportKey key("module");
    auto &sources = first.Imports().Get<parser::CacheType::SOURCES>();
    auto original = sources.StoreContents<util::ModuleKind::MODULE, true>(key, "module.ets", "original");
    second.Imports().Get<parser::CacheType::SOURCES>().StoreContents<util::ModuleKind::MODULE, true>(
        key, "module.ets", "independent");
    ImportKey lookup("module");
    sources.GetFromCache(&lookup);
    EXPECT_EQ(lookup.DataFor<parser::CacheType::SOURCES>(), "original");
    ImportKey otherLookup("module");
    second.Imports().Get<parser::CacheType::SOURCES>().GetFromCache(&otherLookup);
    EXPECT_EQ(otherLookup.DataFor<parser::CacheType::SOURCES>(), "independent");
    auto promoted = sources.PromoteExistingEntryToLowdeclaration(key, "declaration");
    EXPECT_EQ(promoted, "declaration");
    sources.Clear();
    ImportKey cleared("module");
    sources.GetFromCache(&cleared);
    EXPECT_EQ(cleared.Kind(), util::ModuleKind::UNKNOWN);
    EXPECT_EQ(original.Data(), "original");
    EXPECT_EQ(promoted, "declaration");
    auto metadata = first.Imports().Get<parser::CacheType::METADATA>()
        .StoreContents<util::ModuleKind::METADATA_DECL, true>(key, "module.abc", {1, 2, 3});
    first.Imports().Get<parser::CacheType::METADATA>().Clear();
    EXPECT_EQ(*metadata.Data(), (std::vector<uint8_t> {1, 2, 3}));
}

TEST_F(GlobalObjectTypeTest, ImportBuffersOutliveSessionOwnerWhileContextRetainsThem)
{
    public_lib::Context consumer;
    std::weak_ptr<parser::ImportCaches> lifetime;
    std::string_view borrowed;
    {
        public_lib::ConfigImpl session;
        consumer.importCaches = session.importCaches;
        lifetime = session.importCaches;
        struct ImportKey : parser::CacheReference<> {
            ImportKey() { SetKey("module"); }
        } key;
        borrowed = session.importCaches->Get<parser::CacheType::SOURCES>()
            .StoreContents<util::ModuleKind::MODULE, true>(key, "module.ets", "source").Data();
    }
    EXPECT_FALSE(lifetime.expired());
    EXPECT_EQ(borrowed, "source");
    consumer.importCaches.reset();
    EXPECT_TRUE(lifetime.expired());
}


TEST_F(GlobalObjectTypeTest, WarningQueriesDoNotRetainPreviousClassPair)
{
    InitializeChecker("_.ets", R"(
        class A { f(): void {} }
        class B extends A { override f(): void {} }
        class E { f(): void {} }
    )");
    auto *program = Checker()->Binder()->Program();
    auto findClass = [&](std::string_view name) -> ir::ClassDeclaration * {
        for (auto *statement : program->Ast()->Statements()) {
            if (statement->IsClassDeclaration() &&
                statement->AsClassDeclaration()->Definition()->Ident()->Name().Utf8() == name) {
                return statement->AsClassDeclaration();
            }
        }
        return nullptr;
    };
    auto *base = findClass("A");
    auto *unrelated = findClass("E");
    ASSERT_NE(base, nullptr);
    ASSERT_NE(unrelated, nullptr);
    util::DiagnosticEngine diagnostics;
    checker::WarningAnalyzer(base, program, Warnings::SUGGEST_FINAL, diagnostics);
    auto methodWarnings = [&]() {
        const auto &warnings = diagnostics.GetDiagnosticStorage(util::DiagnosticType::WARNING);
        return std::count_if(warnings.begin(), warnings.end(), [](const auto &warning) {
            return warning->GetId() == diagnostic::SUGGEST_FINAL_MODIFIER_FOR_METHOD.Id();
        });
    };
    EXPECT_EQ(methodWarnings(), 0);
    diagnostics.ClearDiagnostics();
    checker::WarningAnalyzer(unrelated, program, Warnings::SUGGEST_FINAL, diagnostics);
    // B.f overrides A.f, not E.f: the second query must use its own class pair.
    EXPECT_EQ(methodWarnings(), 1);
}

TEST_F(GlobalObjectTypeTest, ExtensionAccessorMapKeepsSecondReceiver)
{
    InitializeChecker("_.ets", "");
    auto *checker = Checker();
    ASSERT_NE(checker, nullptr);
    auto *holder = checker->GetGlobalTypesHolder();
    auto *firstReceiver = checker->GlobalObjectType();
    auto *secondReceiver = checker->GlobalBuiltinStringType();
    ASSERT_NE(firstReceiver, secondReceiver);

    auto *allocator = checker->Allocator();
    auto *firstInfo = allocator->New<checker::SignatureInfo>(allocator);
    auto *secondInfo = allocator->New<checker::SignatureInfo>(allocator);
    auto *firstSignature = allocator->New<checker::Signature>(firstInfo, firstReceiver);
    auto *secondSignature = allocator->New<checker::Signature>(secondInfo, secondReceiver);
    const util::StringView name {"extensionCacheProbe"};
    holder->InsertExtensionSetterToMap(name, firstReceiver, firstSignature);
    holder->InsertExtensionSetterToMap(name, secondReceiver, secondSignature);
    EXPECT_EQ(holder->FindExtensionSetterInMap(name, firstReceiver), firstSignature);
    EXPECT_EQ(holder->FindExtensionSetterInMap(name, secondReceiver), secondSignature);
    EXPECT_EQ(holder->FindExtensionGetterInMap(name, secondReceiver), nullptr);

    const util::StringView otherName {"otherExtensionCacheProbe"};
    holder->InsertExtensionGetterToMap(otherName, secondReceiver, secondSignature);
    EXPECT_EQ(holder->FindExtensionGetterInMap(otherName, secondReceiver), secondSignature);
    EXPECT_EQ(holder->FindExtensionGetterInMap(name, secondReceiver), nullptr);
}

TEST_F(GlobalObjectTypeTest, AnalyzerSurvivesDriverStackAndKeepsRootState)
{
    InitializeChecker("_.ets", "");
    auto *checker = Checker();
    auto &analyzer = checker->Analyzer();
    analyzer.AddStatus(checker::CheckerStatus::IN_CLASS);
    auto *literal = Allocator()->New<ir::BooleanLiteral>(true);
    auto type = analyzer.CheckNode(literal);
    ASSERT_NE(*type, nullptr);
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(*type, checker->GlobalBooleanBuiltinType()));
    EXPECT_EQ(literal->TsType(), *type);
    EXPECT_TRUE(analyzer.HasStatus(checker::CheckerStatus::IN_CLASS));
    analyzer.RemoveStatus(checker::CheckerStatus::IN_CLASS);
}

TEST_F(GlobalObjectTypeTest, IncompleteAliasExpansionDoesNotPoisonAssignmentCache)
{
    InitializeChecker("_.ets", "");
    auto *checker = Checker();
    auto *source = checker->GlobalBuiltinStringType();
    auto *alias = checker->CreateTypeAliasType("ExpansionProbe", nullptr, true);
    alias->SetTargetType(checker::CreateUnionType(checker, {source, checker->GlobalUndefinedType()}));
    auto *expansion = checker->ExpansionContext();
    {
        checker::TypeExpansionContext::Scope first {*expansion, alias};
        checker::TypeExpansionContext::Scope second {*expansion, alias};
        EXPECT_FALSE(checker->Relation()->IsAssignableTo(source, alias));
        auto key = checker::RelationHolder::RelationKey {
            checker::RelationHolder::MakeTypePair(source->Id(), alias->Id()), checker::TypeRelationFlag::NONE,
            static_cast<uint32_t>(checker->Analyzer().State().Status())};
        EXPECT_EQ(checker->AssignableResults().Find(key), nullptr);
    }
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(source, alias));
    // Repeating the query must agree after the complete result is cached.
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(source, alias));
}

TEST_F(GlobalObjectTypeTest, ExpansionDepthBelongsToCheckingRoot)
{
    checker::GlobalTypeContext types(Allocator());
    util::DiagnosticEngine diagnostics;
    checker::Checker first(types, diagnostics);
    checker::Checker second(types, diagnostics);
    auto *type = first.GlobalIntType();
    {
        checker::TypeExpansionContext::Scope outer {*first.ExpansionContext(), type};
        checker::TypeExpansionContext::Scope inner {*first.ExpansionContext(), type};
        EXPECT_FALSE(first.ExpansionContext()->CanExpand(type));
        EXPECT_TRUE(second.ExpansionContext()->CanExpand(type));
    }
    EXPECT_TRUE(first.ExpansionContext()->CanExpand(type));
}

TEST_F(GlobalObjectTypeTest, PrimitiveIdentityReturnsItsJudgment)
{
    InitializeChecker("identity_result.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *integer = checker->GlobalIntType();
    auto *boolean = checker->GlobalBooleanType();

    relation->Result(false);
    EXPECT_TRUE(integer->Identical(relation, integer));
    EXPECT_FALSE(relation->IsTrue());
    relation->Result(true);
    EXPECT_FALSE(integer->Identical(relation, boolean));
    EXPECT_TRUE(relation->IsTrue());

    // The query boundary publishes the returned judgment for legacy conversion callers.
    EXPECT_FALSE(relation->IsIdenticalTo(integer, boolean));
    EXPECT_FALSE(relation->IsTrue());
}

TEST_F(GlobalObjectTypeTest, NestedIdentityPublishesTheReturnedJudgment)
{
    InitializeChecker("nested_identity_result.ets", "");
    auto *checker = Checker();
    auto *integer = checker->GlobalIntType();
    auto *boolean = checker->GlobalBooleanType();
    auto *left = Allocator()->New<checker::ArrayType>(integer, false, integer);
    auto *same = Allocator()->New<checker::ArrayType>(integer, false, integer);
    auto *different = Allocator()->New<checker::ArrayType>(boolean, false, boolean);
    auto *relation = checker->Relation();

    for (int attempt = 0; attempt < 2; ++attempt) {
        relation->Result(false);
        EXPECT_TRUE(relation->IsIdenticalTo(left, same));
        EXPECT_TRUE(relation->IsTrue());
        relation->Result(true);
        EXPECT_FALSE(relation->IsIdenticalTo(left, different));
        EXPECT_FALSE(relation->IsTrue());
    }
}

TEST_F(GlobalObjectTypeTest, BackendRegistersBelongToEachJob)
{
    bool exercised = false;
    auto output = RunCheckerWithCustomFunc("_.ets", "function f(x: int): int { return x + 1; }\n",
                                           [&](ir::AstNode *node) {
        if (!node->IsScriptFunction() || node->AsScriptFunction()->Id() == nullptr ||
            node->AsScriptFunction()->Id()->Name() != "f") {
            return;
        }
        auto *scope = node->AsScriptFunction()->Scope();
        auto *context = Program()->Binder()->GetContext();
        auto firstArena = ScopedAllocatorsManager::CreateAllocator();
        auto secondArena = ScopedAllocatorsManager::CreateAllocator();
        compiler::RegSpiller firstSpiller;
        compiler::RegSpiller secondSpiller;
        compiler::AstCompiler firstCompiler;
        compiler::AstCompiler secondCompiler;
        compiler::ProgramElement firstElement;
        compiler::ProgramElement secondElement;
        compiler::CodeGen first(&firstArena, &firstSpiller, context,
                                std::make_tuple(scope, &firstElement, &firstCompiler));
        compiler::CodeGen second(&secondArena, &secondSpiller, context,
                                 std::make_tuple(scope, &secondElement, &secondCompiler));
        ASSERT_FALSE(scope->ParamScope()->Params().empty());
        auto *parameter = scope->ParamScope()->Params().front();
        auto original = second.RegisterFor(parameter);
        compiler::LocalRegScope newRegisters(&first, scope->ParamScope());
        EXPECT_NE(first.RegisterFor(parameter).GetIndex(), original.GetIndex());
        EXPECT_EQ(second.RegisterFor(parameter).GetIndex(), original.GetIndex());
        exercised = true;
    });
    EXPECT_TRUE(exercised);
    ASSERT_NE(output, nullptr);
}

TEST_F(GlobalObjectTypeTest, CaptureWritesUseResolvedShadowedBindings)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
        function f(): void {
            let x: int | undefined = undefined;
            let outer = (): void => {
                let x: int | undefined = undefined;
                let inner = (): void => { x = 1; };
                inner();
            };
            outer();
        }
    )", [&](public_lib::Context *context) {
        std::vector<varbinder::Variable *> locals;
        context->parserProgram->Ast()->IterateRecursively([&](ir::AstNode *node) {
            if (node->IsVariableDeclarator() && node->AsVariableDeclarator()->Id()->IsIdentifier()) {
                auto *id = node->AsVariableDeclarator()->Id()->AsIdentifier();
                if (id->Name() == "x") {
                    locals.push_back(id->Variable());
                }
            }
        });
        ASSERT_EQ(locals.size(), 2U);
        ASSERT_NE(locals[0], nullptr);
        ASSERT_NE(locals[1], nullptr);
        EXPECT_FALSE(locals[0]->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED));
        EXPECT_TRUE(locals[1]->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED));
        checked = true;
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, LoopConditionNarrowsBeforeBodyAssignment)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
        class Link { next: Link | undefined = undefined; }
        function f(head: Link | undefined): void {
            while (head != undefined) {
                let current = head;
                head = head.next;
                current.next = undefined;
            }
        }
    )", [&](public_lib::Context *) { checked = true; });
    EXPECT_TRUE(checked);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, LoopAssignmentInvalidatesConditionNarrowing)
{
    InitializeChecker("_.ets", R"(
        class Link { next: Link | undefined = undefined; }
        function f(head: Link | undefined): void {
            while (head != undefined) {
                head = undefined;
                head.next = undefined;
            }
        }
    )");
    EXPECT_TRUE(Checker()->IsAnyError());
}

}  // namespace ark::es2panda
