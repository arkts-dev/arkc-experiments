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

#include "assembler/assembly-program.h"
#include "assembler/assembly-type.h"
#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/objectMembers.h"
#include "checker/semanticAnalyzer.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureMatch.h"
#include "checker/signatureRelations.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typePrinter.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/extensionFuncHelperType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/typeRelation.h"
#include "compiler/core/codeGen.h"
#include "compiler/core/functionCompiler.h"
#include "compiler/core/compileJob.h"
#include "compiler/core/emitter.h"
#include "compiler/core/programElement.h"
#include "compiler/core/regSpiller.h"
#include "compiler/core/runtimeTypeEncoding.h"
#include "compiler/lowering/ets/lambdaLowering.h"
#include "compiler/lowering/ets/methodBridgesLowering.h"
#include "compiler/lowering/ets/unboxLowering.h"
#include "compiler/lowering/phase.h"
#include "compiler/lowering/util.h"
#include "compiler/tir/build.h"
#include "compiler/tir/call.h"
#include "compiler/tir/transform.h"
#include "compiler/tir/value.h"
#include "es2panda.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/unionType.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/breakStatement.h"
#include "ir/statements/continueStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "parser/parser.h"
#include "parser/program/ImportCache.h"
#include "public/public.h"
#include "test/utils/checker_test.h"
#include "test/utils/metadata_test.h"
#include "util/eheap.h"
#include "util/helpers.h"
#include "util/importPathManager.h"
#include "util/path.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"

#include <array>
#include <atomic>
#include <gtest/gtest.h>
#include <sstream>
#include <thread>
#include <type_traits>
#include <variant>
#include <vector>

using GlobalObjectTypeTest = test::utils::CheckerTest;

namespace ark::es2panda {
static void ExpectValidParents(ir::AstNode *root)
{
    root->IterateRecursively([](ir::AstNode *parent) {
        parent->Iterate([parent](ir::AstNode *child) { EXPECT_EQ(child->Parent(), parent); });
    });
}

TEST_F(GlobalObjectTypeTest, BridgeDeclarationsDoNotEnterSourceOverloadGroups)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
        interface Entry<T> { read(value: T): T }
        class Reader implements Entry<int> {
            read(value: int): int { return value; }
        }
    )", [&](public_lib::Context *context) {
        auto *checker = context->GetChecker();
        auto *type = FindClassType(checker->Binder(), "Reader")->AsObjectType();
        auto *definition = type->GetDeclNode()->AsClassDefinition();
        varbinder::LocalVariable *source = type->InstanceMethods(checker).at("read");
        auto *method = source->Declaration()->Node()->AsMethodDefinition();
        auto *group = source->TsType();
        auto *signature = method->Function()->Signature();
        auto overloads = method->Overloads().size();

        compiler::MethodBridgesPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(definition);
        EXPECT_EQ(type->InstanceMethods(checker).at("read"), source);
        EXPECT_EQ(source->TsType(), group);
        EXPECT_EQ(method->Function()->Signature(), signature);
        EXPECT_EQ(method->Overloads().size(), overloads);

        size_t adapters = 0;
        for (auto *member : definition->Body()) {
            if (!member->IsMethodDefinition() || member->AsMethodDefinition()->BridgeDeclaration() == nullptr) {
                continue;
            }
            auto *bridge = member->AsMethodDefinition();
            ASSERT_NE(bridge->TsType(), nullptr);
            ASSERT_NE(bridge->Function()->Signature(), nullptr);
            EXPECT_NE(bridge->Id()->Variable(), source);
            EXPECT_EQ(bridge->Id()->Variable()->Declaration()->Node(), bridge);
            EXPECT_EQ(bridge->Parent(), definition);
            EXPECT_TRUE(bridge->Function()->Signature()->HasSignatureFlag(checker::SignatureFlags::BRIDGE));
            EXPECT_TRUE(
                checker::RuntimeSignatureIsIdenticalTo(bridge->BridgeDeclaration(), bridge->Function()->Signature()));
            EXPECT_FALSE(checker::RuntimeSignatureIsIdenticalTo(bridge->BridgeDeclaration(), signature));
            ++adapters;
        }
        EXPECT_EQ(adapters, 1);
        checked = true;
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, VirtualSourceKeepsItsNameWithoutResolvingADiskFile)
{
    std::string file = __FILE__;
    util::Path disk(file, Allocator());
    auto source = util::Path::Virtual(file, Allocator());
    ASSERT_FALSE(disk.GetAbsolutePath().Empty());
    EXPECT_TRUE(source.GetAbsolutePath().Empty());
    EXPECT_TRUE(source.GetAbsoluteParentFolder().Empty());
    EXPECT_EQ(source.GetPath(), disk.GetPath());
    EXPECT_EQ(source.GetFileName(), disk.GetFileName());
    EXPECT_EQ(source.GetExtension(), disk.GetExtension());
    EXPECT_EQ(source.GetParentFolder(), disk.GetParentFolder());
}

TEST_F(GlobalObjectTypeTest, DeclarationModulesDoNotGenerateBridges)
{
    bool checked = false;
    InitializeChecker("reader.d.ets", R"(
        interface Entry<T> { read(value: T): T }
        class AmbientReader implements Entry<int> { read(value: int): int; }
    )", [&](public_lib::Context *context) {
        ASSERT_TRUE(context->parserProgram->IsDeclarationModule());
        EXPECT_TRUE(context->parserProgram->Ast()->HasAnyModifier(ir::ModifierFlags::DECLARE));
        compiler::MethodBridgesPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        auto *ambient = FindClassType(context->GetChecker()->Binder(), "AmbientReader")->AsObjectType()->GetDeclNode();
        EXPECT_FALSE(ambient->IsAnyChild([](ir::AstNode const *node) {
            return node->IsMethodDefinition() && node->AsMethodDefinition()->BridgeDeclaration() != nullptr;
        }));
        checked = true;
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, AbstractMethodImplementsInterfaceWithAbstractBridge)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
        interface Entry<T extends Object> { read(value: T): int { return 1; } }
        abstract class Reader implements Entry<int> {
            abstract read(value: int): int;
        }
    )", [&](public_lib::Context *context) {
        auto *definition = FindClassType(context->GetChecker()->Binder(), "Reader")->AsObjectType()->GetDeclNode();
        compiler::MethodBridgesPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(definition);
        size_t adapters = 0;
        for (auto *member : definition->AsClassDefinition()->Body()) {
            if (!member->IsMethodDefinition() || member->AsMethodDefinition()->BridgeDeclaration() == nullptr) {
                continue;
            }
            auto *method = member->AsMethodDefinition();
            EXPECT_FALSE(method->Function()->HasBody());
            EXPECT_TRUE(method->Function()->Signature()->HasSignatureFlag(checker::SignatureFlags::ABSTRACT));
            EXPECT_TRUE(method->Function()->Signature()->HasSignatureFlag(checker::SignatureFlags::BRIDGE));
            ++adapters;
        }
        EXPECT_EQ(adapters, 1);
        checked = true;
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, TypedArrayOperationsKeepCheckedArrowInitializers)
{
    struct Initializer {
        ir::ArrowFunctionExpression *node;
        ir::AstNode *parent;
        checker::Type const *type;
        varbinder::FunctionScope const *scope;
        checker::Signature const *signature;
    };
    public_lib::Context *context = nullptr;
    std::vector<Initializer> initializers;
    InitializeChecker("spread_initializers.ets", R"(
        function tail(): Iterable<() => int> { return new Array<() => int>(); }
        function accept(...items: Array<() => int>): void {}
        class Receiver { constructor(...items: Array<() => int>) {} }
        function tuple() {
            let tail: [int] = [1];
            let items: [() => int, int] = [() => 42, ...tail];
            items[0]();
        }
        function array() {
            let tail = new Array<() => int>();
            let items: Array<() => int> = [() => 42, ...tail];
            items[0]();
        }
        function iterable() {
            let items: Array<() => int> = [() => 42, ...tail()];
            items[0]();
        }
        function call() { accept(() => 42, ...tail()); }
        function construct() { new Receiver(() => 42, ...tail()); }
        function destructureDeclaration() {
            let [callback] = [() => 42];
            callback();
        }
        function destructureAssignment() {
            let callback = () => 0;
            [callback] = [() => 42];
            callback();
        }
    )",
                      [&](public_lib::Context *ctx) {
                          context = ctx;
                          ctx->parserProgram->Ast()->IterateRecursively([&](ir::AstNode *node) {
                              if (node->IsArrowFunctionExpression()) {
                                  auto *arrow = node->AsArrowFunctionExpression();
                                  initializers.push_back({arrow, arrow->Parent(), arrow->TsType(),
                                                          arrow->Function()->Scope(), arrow->Function()->Signature()});
                              }
                          });
                      });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    ASSERT_EQ(initializers.size(), 8U);
    for (auto const &input : initializers) {
        ASSERT_NE(input.signature, nullptr);
        ASSERT_NE(input.scope, nullptr);
        EXPECT_EQ(input.node->Parent(), input.parent);
        EXPECT_EQ(input.node->TsType(), input.type);
        EXPECT_EQ(input.node->Function()->Scope(), input.scope);
        EXPECT_EQ(input.node->Function()->Signature(), input.signature);
    }
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto name = function->Id()->Name();
        if (name == "tuple" || name == "array" || name == "iterable" || name == "call" || name == "construct" ||
            name == "destructureDeclaration" || name == "destructureAssignment") {
            EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
            ++seen;
        }
    }
    EXPECT_EQ(seen, 7U);
}

TEST_F(GlobalObjectTypeTest, RuntimeTupleErasureDoesNotChangeSourceVariance)
{
    InitializeChecker("tuple_erasure.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *base = checker->CreateTupleType({checker->GlobalObjectType()}, false);
    auto *derived = checker->CreateTupleType({checker->GlobalBuiltinStringType()}, false);
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_FALSE(relation->IsSubtypeOf(derived, base));
        EXPECT_FALSE(relation->IsIdenticalTo(base, derived));
        EXPECT_TRUE(relation->IsRuntimeIdenticalTo(base, derived));
        EXPECT_TRUE(relation->IsRuntimeSubtypeOf(derived, base));
        EXPECT_TRUE(relation->IsRuntimeSubtypeOf(base, derived));
        EXPECT_FALSE(relation->IsRuntimeSubtypeOf(checker->GlobalIntType(), checker->GlobalLongType()));
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, RuntimeCompatibilityUsesEmittedUnionAndArrayTypes)
{
    InitializeChecker("runtime_shapes.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *object = checker->GlobalObjectType();
    checker::Type *members[] {object, checker->GlobalBuiltinStringType()};
    auto *sum = checker::CreateUnionType(checker, Span<checker::Type *const>(members));
    ASSERT_TRUE(sum->IsUnionType());
    EXPECT_TRUE(relation->IsIdenticalTo(object, sum));
    EXPECT_FALSE(relation->IsRuntimeIdenticalTo(object, sum));
    EXPECT_TRUE(relation->IsRuntimeSubtypeOf(object, sum));
    EXPECT_TRUE(relation->IsRuntimeSubtypeOf(sum, object));
    EXPECT_FALSE(relation->IsRuntimeSubtypeOf(sum, checker->GlobalBooleanBuiltinType()));
    auto *any = checker->GlobalAnyType();
    EXPECT_TRUE(relation->IsRuntimeIdenticalTo(checker::CreateUnionType(checker, {sum, any}), any));
    auto *referenceArray = checker->CreateArrayType(checker->GlobalIntBuiltinType(), false);
    auto *valueArray = checker->CreateArrayType(checker->GlobalIntBuiltinType(), true);
    EXPECT_FALSE(relation->IsRuntimeIdenticalTo(referenceArray, valueArray));
    EXPECT_FALSE(relation->IsRuntimeSubtypeOf(valueArray, referenceArray));
    EXPECT_FALSE(relation->IsRuntimeSubtypeOf(referenceArray, valueArray));
    EXPECT_TRUE(relation->IsRuntimeIdenticalTo(checker->GlobalUndefinedType(), checker->GlobalNeverType()));
    EXPECT_TRUE(relation->IsRuntimeSubtypeOf(checker->GlobalUndefinedType(), object));
    EXPECT_FALSE(relation->IsRuntimeSubtypeOf(object, checker->GlobalUndefinedType()));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ErasedUnionAndRecursiveAliasPreserveArrayRank)
{
    InitializeChecker("erased_arrays.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *base = checker->CreateArrayType(checker->GlobalObjectType(), false);
    auto *derived = checker->CreateArrayType(checker->GlobalBuiltinStringType(), false);
    checker::Type *members[] {base, derived};
    auto *unionType = checker::CreateUnionType(checker, Span<checker::Type *const>(members));
    ASSERT_TRUE(unionType->IsUnionType());
    EXPECT_TRUE(relation->IsIdenticalTo(unionType, base));
    EXPECT_TRUE(relation->IsRuntimeSubtypeOf(unionType, base));
    EXPECT_TRUE(relation->IsRuntimeSubtypeOf(base, unionType));
    EXPECT_FALSE(relation->IsRuntimeIdenticalTo(unionType, base));
    auto const &descriptor = checker::RuntimeTypeQuery(unionType->Domain()).Get(unionType);
    ASSERT_EQ(descriptor.kind, checker::RuntimeType::Kind::UNION);
    ASSERT_EQ(descriptor.members.size(), 2U);
    EXPECT_EQ(descriptor.members[0]->rank, 1U);
    EXPECT_EQ(descriptor.members[1]->rank, 1U);
    auto *alias = checker->CreateTypeAliasType("RecursiveArray", nullptr, true);
    alias->SetTargetType(checker->CreateArrayType(alias, false));
    auto *erased = checker->CreateArrayType(checker->GlobalObjectType(), false);
    EXPECT_EQ(checker::RuntimeTypeQuery(alias->Domain()).Get(alias).name.Mutf8(),
              checker::RuntimeTypeQuery(erased->Domain()).Get(erased).name.Mutf8());
    EXPECT_TRUE(relation->IsRuntimeIdenticalTo(alias, erased));
    EXPECT_TRUE(relation->IsRuntimeSubtypeOf(alias, erased));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, IdentitySubtypeAndAssignmentImplications)
{
    InitializeChecker("relation_laws.ets", "class Base {} class Derived extends Base {} class Generic<T> {}");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *parameter = FindClassType(checker->Binder(), "Generic")->AsObjectType()->TypeArguments()[0];
    auto *array = checker->CreateResizableArrayType(checker->GlobalBuiltinStringType());
    auto *readonly = checker->GetReadonlyCollectionType(array);
    std::vector<checker::Type *> types {checker->GlobalBooleanType(), checker->GlobalIntType(),
        checker->GlobalLongType(), checker->GlobalBooleanBuiltinType(), checker->GlobalIntBuiltinType(),
        checker->GlobalLongBuiltinType(), checker->GlobalObjectType(), checker->GlobalBuiltinStringType(),
        checker->GlobalNeverType(), checker->GlobalNullType(), checker->GlobalUndefinedType(),
        FindClassType(checker->Binder(), "Base"), FindClassType(checker->Binder(), "Derived"), parameter, array, readonly};
    for (auto *source : types) {
        for (auto *target : types) {
            SCOPED_TRACE(::testing::Message()
                         << checker::TypePrinter::ToString(source) << " -> " << checker::TypePrinter::ToString(target));
            if (relation->IsIdenticalTo(source, target)) {
                EXPECT_TRUE(relation->IsSubtypeOf(source, target));
                EXPECT_TRUE(relation->IsSubtypeOf(target, source));
            }
            if (relation->IsSubtypeOf(source, target)) {
                EXPECT_EQ(relation->GetAssignmentResult(source, target), checker::AssignmentResult::ACCEPTED);
            }
        }
    }
    EXPECT_FALSE(relation->IsIdenticalTo(array, readonly));
    EXPECT_TRUE(relation->IsRuntimeIdenticalTo(array, readonly));
    EXPECT_TRUE(relation->IsSubtypeOf(array, readonly));
    EXPECT_FALSE(relation->IsSubtypeOf(readonly, array));
    EXPECT_FALSE(relation->IsSubtypeOf(checker->GlobalIntType(), checker->GlobalLongType()));
    EXPECT_TRUE(relation->IsAssignableTo(checker->GlobalIntType(), checker->GlobalLongType()));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ReadonlyArraysKeepDeclaredInterfaces)
{
    InitializeChecker("readonly_inheritance.ets", R"(
        type ReadNestedArray = readonly Array<Array<string>>;
        type NestedView = ReadonlyArray<ReadonlyArray<string>>;
        type WriteNestedArray = Array<Array<string>>;
    )");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *array = FindTypeAlias(checker, "ReadNestedArray");
    EXPECT_TRUE(relation->IsSubtypeOf(array, FindTypeAlias(checker, "NestedView")));
    EXPECT_FALSE(relation->IsAssignableTo(array, FindTypeAlias(checker, "WriteNestedArray")));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ReferenceAssertionsDoNotPredictPossibleSuccess)
{
    InitializeChecker("nullish_casts.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    for (auto *absent : {checker->GlobalNullType(), checker->GlobalUndefinedType()}) {
        EXPECT_EQ(relation->GetCastResult(checker->GlobalIntBuiltinType(), absent),
                  checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(checker->GlobalAnyType(), absent),
                  checker::TypeRelation::CastResult::ACCEPTED);
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, IdentifierLookupSurvivesConditionChanges)
{
    InitializeChecker("lookup.ets", "");
    using Lookup = ir::Identifier::Lookup;
    for (auto lookup : {Lookup::LEXICAL, Lookup::PRELUDE}) {
        auto *id = Allocator()->New<ir::Identifier>("Boolean", Allocator(), lookup);
        auto *type = Checker()->GlobalBooleanBuiltinType();
        id->SetTsType(type);
        EXPECT_FALSE(id->ConditionValue().has_value());
        for (bool value : {true, false}) {
            id->SetConditionValue(value);
            EXPECT_EQ(id->ConditionValue(), value);
            EXPECT_EQ(id->LookupOrigin(), lookup);
            auto *clone = id->Clone(Allocator(), nullptr);
            EXPECT_EQ(clone->TsType(), type);
            EXPECT_EQ(clone->LookupOrigin(), lookup);
            EXPECT_FALSE(clone->ConditionValue().has_value());
        }
        id->SetTsType(nullptr);
        id->SetTsType(type);
        EXPECT_FALSE(id->ConditionValue().has_value());
        EXPECT_EQ(id->LookupOrigin(), lookup);
    }
}

TEST_F(GlobalObjectTypeTest, BindingOwnsTheTypeAndIdentifierIsALeaf)
{
    const auto source = R"(
        class Box {}
        function read(this: Box, value: int = 1): int { return value }
        function first(...values: int[]): int {
            let item: int = values[0]
            return item
        }
    )";
    InitializeChecker("bindings.ets", source, [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        ExpectValidParents(root);
        size_t parameters = 0;
        bool local = false;
        root->IterateRecursively([&](ir::AstNode *node) {
            if (node->IsIdentifier()) {
                node->Iterate([](ir::AstNode *) { ADD_FAILURE() << "Identifier has a child"; });
            } else if (node->IsParameterExpression()) {
                auto *parameter = node->AsParameterExpression();
                ASSERT_NE(parameter->TypeAnnotation(), nullptr);
                EXPECT_EQ(parameter->TypeAnnotation()->Parent(), parameter);
                auto *id = parameter->Ident();
                EXPECT_EQ(id->Parent(), parameter);
                EXPECT_LT(id->End().index, parameter->TypeAnnotation()->Start().index);
                if (parameter->IsRestParameter()) {
                    EXPECT_TRUE(id->Name().Is("values"));
                    EXPECT_LT(parameter->Start().index, id->Start().index);
                } else if (parameter->IsOptional()) {
                    auto *binding = parameter->DefaultDeclaration();
                    ASSERT_NE(binding, nullptr);
                    EXPECT_EQ(binding->InitializedParameter(), parameter);
                    EXPECT_TRUE(parameter->DeclaredIdent()->Name().Is("value"));
                    EXPECT_NE(id, parameter->DeclaredIdent());
                    EXPECT_EQ(parameter->DeclaredIdent()->Parent(), binding->Declarators().front());
                } else {
                    EXPECT_TRUE(id->IsReceiver());
                }
                ++parameters;
            } else if (node->IsVariableDeclarator()) {
                auto *declarator = node->AsVariableDeclarator();
                if (declarator->Id()->AsIdentifier()->Name().Is("item")) {
                    ASSERT_NE(declarator->TypeAnnotation(), nullptr);
                    EXPECT_EQ(declarator->TypeAnnotation()->Parent(), declarator);
                    local = true;
                }
            }
        });
        EXPECT_EQ(parameters, 3U);
        EXPECT_TRUE(local);
    });
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, TypedBodyKeepsSourceArrowShapeConsistent)
{
    bool checked = false;
    InitializeChecker("arrow_annotation_projection.ets", R"(
        function keep(callback: (value: int) => int): (value: int) => int {
            return callback;
        }
    )", [&](public_lib::Context *context) {
        auto *node = context->parserProgram->Ast()->FindChild([](ir::AstNode *candidate) {
            return candidate->IsScriptFunction() && candidate->AsScriptFunction()->Id() != nullptr &&
                   candidate->AsScriptFunction()->Id()->Name().Is("keep");
        });
        ASSERT_NE(node, nullptr);
        auto *function = node->AsScriptFunction();
        auto *signature = function->Signature();
        ASSERT_TRUE(signature->Params()[0]->TsType()->IsArrowType());
        ASSERT_TRUE(signature->ReturnType()->IsArrowType());
        compiler::BuildTypedBody(context, function);
        ASSERT_EQ(context->bodies.count(function), 1U);
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(function->Signature(), signature);
        EXPECT_EQ(function->Params()[0]->AsParameterExpression()->TypeAnnotation()->TsType(),
                  signature->Params()[0]->TsType());
        EXPECT_EQ(function->Params()[0]->AsParameterExpression()->Ident()->Variable()->TsType(),
                  signature->Params()[0]->TsType());
        EXPECT_EQ(function->ReturnTypeAnnotation()->TsType(), signature->ReturnType());
        checked = true;
    });
    EXPECT_TRUE(checked);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, TypedClosureUsesImplicitEntryParameters)
{
    public_lib::Context *context = nullptr;
    ASSERT_TRUE(CheckSource("implicit_closure_parameters.ets", R"(
        function main(): int {
            const read: (first: int, second: int) => int = () => 7;
            return read(1, 2);
        }
    )",
                            [&](public_lib::Context *ctx) { context = ctx; }));
    context->state = public_lib::Stage::LOWERING;
    auto *entry = Program()->Ast()->FindChild([](auto *candidate) {
        return candidate->IsScriptFunction() && candidate->AsScriptFunction()->Id() != nullptr &&
               candidate->AsScriptFunction()->Id()->Name().Is("main");
    });
    ASSERT_NE(entry, nullptr);
    auto *owner = entry->AsScriptFunction();
    auto *node = owner->FindChild([](auto *candidate) { return candidate->IsArrowFunctionExpression(); });
    ASSERT_NE(node, nullptr);
    auto *source = node->AsArrowFunctionExpression()->Function();
    ASSERT_TRUE(source->Params().empty());
    ASSERT_EQ(source->Signature()->ArgCount(), 2U);
    compiler::BuildTypedBody(context, owner);
    ASSERT_EQ(context->bodies.count(owner), 1U);
    EXPECT_TRUE(source->Params().empty());
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ScalarLiteralsShareCanonicalSemanticTypes)
{
    InitializeChecker("scalar_literal_types.ets", R"(
        function main(): void {
            let first: int = 1;
            let second: int = 2;
            let yes = true;
            let no = false;
            let a = c'a';
            let b = c'b';
            let bigFirst = 1n;
            let bigSecond = 2n;
            let firstText = "first";
            let secondText = "second";
        }
    )", [&](public_lib::Context *context) {
        auto *checker = context->GetChecker();
        std::array<checker::Type *, 5U> canonical {
            checker->GlobalIntBuiltinType(), checker->GlobalBooleanBuiltinType(),
            checker->GlobalCharBuiltinType(), checker->GlobalBigIntType(), checker->GlobalBuiltinStringType()};
        std::array<size_t, 5U> counts {};
        context->parserProgram->Ast()->IterateRecursivelyPreorder([&](ir::AstNode *node) {
            size_t index;
            switch (node->Type()) {
                case ir::AstNodeType::NUMBER_LITERAL:
                    index = 0U;
                    break;
                case ir::AstNodeType::BOOLEAN_LITERAL:
                    index = 1U;
                    break;
                case ir::AstNodeType::CHAR_LITERAL:
                    index = 2U;
                    break;
                case ir::AstNodeType::BIGINT_LITERAL:
                    index = 3U;
                    break;
                case ir::AstNodeType::STRING_LITERAL:
                    index = 4U;
                    break;
                default: return;
            }
            auto *type = node->AsExpression()->TsType();
            ASSERT_NE(type, nullptr);
            EXPECT_EQ(type, canonical[index]);
            ++counts[index];
        });
        for (auto count : counts) {
            EXPECT_EQ(count, 2U);
        }
    });
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, BigIntLiteralsShareTheBuiltinValueType)
{
    checker::Type *literal = nullptr;
    InitializeChecker("bigint_identity.ets", "function main() { let value = 1n; }", [&](public_lib::Context *context) {
        auto *node = context->parserProgram->Ast()->FindChild([](ir::AstNode *candidate) {
            return candidate->IsBigIntLiteral();
        });
        ASSERT_NE(node, nullptr);
        literal = node->AsExpression()->TsType();
    });
    auto *checker = Checker();
    ASSERT_NE(literal, nullptr);
    EXPECT_EQ(literal, checker->GlobalBigIntType());
    auto *builtin = checker->GlobalBuiltinBigIntType();
    auto *relation = checker->Relation();
    EXPECT_TRUE(relation->IsIdenticalTo(literal, builtin));
    EXPECT_TRUE(relation->IsIdenticalTo(builtin, literal));
    EXPECT_TRUE(relation->IsSubtypeOf(builtin, literal));
    EXPECT_TRUE(relation->IsSubtypeOf(literal, builtin));
    EXPECT_TRUE(relation->IsAssignableTo(literal, builtin));
    EXPECT_TRUE(relation->IsAssignableTo(builtin, literal));
    EXPECT_TRUE(relation->IsRuntimeIdenticalTo(literal, builtin));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, RecursiveAliasRetainsAUnionValueAlternative)
{
    InitializeChecker("recursive_union_value.ets", R"(
        type X<T> = FixedArray<Y<T> | T>;
        type Y<T> = Array<X<T> | T | string>;
        class AliasUse { accept(value: X<number>): void {} }
    )");
    auto *checker = Checker();
    auto *owner = FindClassType(checker->Binder(), "AliasUse")->AsObjectType();
    auto *method = owner->InstanceMethods(checker).at("accept")->TsType()->AsMethodType();
    auto *array = checker->GetMemberLookupType(method->CallSignatures()[0]->Params()[0]->TsType());
    ASSERT_TRUE(array->IsArrayType());
    auto *element = checker->GetElementTypeOfArray(array);
    ASSERT_NE(element, nullptr);
    SCOPED_TRACE(checker::TypePrinter::ToString(element));
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(checker->GlobalDoubleBuiltinType(), element));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, PendingUnionErasureIsNotPublishedAsACompletedFact)
{
    InitializeChecker("late_alias_erasure.ets", "");
    auto *checker = Checker();
    auto *object = checker->GlobalObjectType();
    auto *pending = checker->CreateTypeAliasType("Pending", nullptr, true);
    auto *type = checker::CreateUnionType(checker, {object, pending});
    ASSERT_TRUE(type->IsUnionType());
    checker::RuntimeTypeQuery query(type->Domain());
    auto const &provisional = query.Get(type);
    EXPECT_EQ(provisional.kind, checker::RuntimeType::Kind::ANY);
    EXPECT_FALSE(checker->Relation()->IsRuntimeSubtypeOf(type, object));
    pending->SetTargetType(checker->GlobalBuiltinStringType());
    auto const &completed = query.Get(type);
    ASSERT_EQ(completed.kind, checker::RuntimeType::Kind::UNION);
    ASSERT_EQ(completed.members.size(), 2U);
    EXPECT_TRUE(*completed.members[0] == query.Get(object));
    EXPECT_TRUE(*completed.members[1] == query.Get(checker->GlobalBuiltinStringType()));
    EXPECT_TRUE(checker->Relation()->IsRuntimeSubtypeOf(type, object));
    EXPECT_EQ(provisional.kind, checker::RuntimeType::Kind::ANY);
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ErasedDispatchDoesNotProveValueMembership)
{
    InitializeChecker("value_membership.ets", "");
    auto *checker = Checker();
    auto *string = checker->GlobalBuiltinStringType();
    auto *undefined = checker->GlobalUndefinedType();
    EXPECT_TRUE(checker->Relation()->IsRuntimeSubtypeOf(undefined, string));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(undefined, string));
    auto *optional = checker::CreateUnionType(checker, {string, undefined});
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(optional, string));
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(string, optional));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, UnionAssignmentPreservesAReferenceRepresentation)
{
    InitializeChecker("union_conversion.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *floating = checker->GlobalFloatBuiltinType();
    auto *doubleType = checker->GlobalDoubleBuiltinType();
    auto *either = checker::CreateUnionType(checker, {floating, doubleType});
    EXPECT_TRUE(relation->IsAssignableTo(floating, doubleType));
    EXPECT_TRUE(relation->IsAssignableTo(either, checker->GlobalObjectType()));
    EXPECT_FALSE(relation->IsAssignableTo(either, doubleType));
    EXPECT_FALSE(relation->IsAssignableTo(either, checker->GlobalDoubleType()));
    EXPECT_FALSE(relation->IsRuntimeIdenticalTo(checker->GlobalTypeError(), checker->GlobalTypeError()));
    EXPECT_FALSE(relation->IsRuntimeSubtypeOf(checker->GlobalTypeError(), checker->GlobalObjectType()));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, VarianceValidationKeepsCallerContext)
{
    bool validated = false;
    InitializeChecker(
        "_.ets", R"(
        class VarianceOwner<out T> { value(): T { throw new Error(); } }
        interface VarianceInterface<out T> { value(): T; }
    )",
        [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            auto *owner = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
                return node->IsClassDefinition() && node->AsClassDefinition()->Ident()->Name() == "VarianceOwner";
            });
            auto *iface = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
                return node->IsTSInterfaceDeclaration() &&
                       node->AsTSInterfaceDeclaration()->Id()->Name() == "VarianceInterface";
            });
            ASSERT_NE(owner, nullptr);
            ASSERT_NE(iface, nullptr);
            auto *scope = checker->Scope();

            checker->CheckTypeParameterVariance(owner->AsClassDefinition());
            checker->CheckTypeParameterVariance(iface->AsTSInterfaceDeclaration());
            EXPECT_EQ(checker->Scope(), scope);
            validated = true;
        });
    EXPECT_TRUE(validated);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, StructuralQueriesPreserveTypeAnswers)
{
    InitializeChecker("conversion_context.ets", "");
    auto *checker = Checker();

    {
        ArenaVector<ir::TypeNode *> members(Allocator()->Adapter());
        members.push_back(Allocator()->New<ir::OpaqueTypeNode>(checker->GlobalBuiltinStringType(), Allocator()));
        members.push_back(Allocator()->New<ir::OpaqueTypeNode>(checker->GlobalBooleanBuiltinType(), Allocator()));
        auto *typeNode = Allocator()->New<ir::UnionType>(std::move(members), Allocator());
        ASSERT_TRUE(checker::TypeResolver(checker).Resolve(typeNode)->IsUnionType());
        EXPECT_FALSE(checker->IsAnyError());
    }
    {
        auto *argument = Allocator()->New<ir::BooleanLiteral>(false);
        argument->SetTsType(checker->GlobalBooleanType());
        auto *statement = Allocator()->New<ir::ReturnStatement>(argument);
        argument->SetParent(statement);
        checker::ApplyReturnType(checker, statement, checker->GlobalBooleanBuiltinType());
        EXPECT_EQ(statement->ReturnType(), checker->GlobalBooleanBuiltinType());
        EXPECT_FALSE(checker->IsAnyError());
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ReturnInferenceReturnsUnionType)
{
    InitializeChecker("return_flags.ets", "function choose(value: boolean) { if (value) return 'a'; return true; }",
        [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            auto *node = context->parserProgram->Ast()->FindChild([](ir::AstNode *candidate) {
                return candidate->IsReturnStatement();
            });
            ASSERT_NE(node, nullptr);
            auto *function = util::Helpers::GetContainingFunction(node);
            ASSERT_NE(function, nullptr);
            auto *result = function->Signature()->ReturnType();
            auto *expected = checker::CreateUnionType(
                checker, {checker->GlobalBuiltinStringType(), checker->GlobalBooleanBuiltinType()});
            EXPECT_TRUE(checker->Relation()->IsIdenticalTo(result, expected));
            EXPECT_FALSE(checker->IsAnyError());
        });
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ImplicitConversionsReturnTheirOwnAnswer)
{
    InitializeChecker("conversion_answers.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *object = checker->GlobalObjectType();
    auto *integer = checker->GlobalIntType();
    auto *boolean = checker->GlobalBooleanType();

    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_EQ(relation->GetAssignmentResult(object, integer), checker::AssignmentResult::REJECTED);
        EXPECT_EQ(relation->GetAssignmentResult(object, checker->GlobalLongType()),
                  checker::AssignmentResult::REJECTED);
        EXPECT_EQ(relation->GetAssignmentResult(object, checker->GlobalBooleanBuiltinType()),
                  checker::AssignmentResult::REJECTED);
        EXPECT_FALSE(relation->IsAssignableTo(boolean, integer));
        EXPECT_TRUE(relation->IsAssignableTo(integer, checker->GlobalLongType()));
        auto *target =
            checker::CreateUnionType(checker, {checker->GlobalLongBuiltinType(), checker->GlobalDoubleBuiltinType()});
        EXPECT_EQ(relation->GetAssignmentResult(checker->GlobalIntBuiltinType(), target),
                  checker::AssignmentResult::AMBIGUOUS);
        EXPECT_EQ(relation->GetAssignmentResult(checker->GlobalIntType(), target),
                  checker::AssignmentResult::AMBIGUOUS);
        EXPECT_EQ(relation->GetAssignmentResult(checker->GlobalIntBuiltinType(), integer),
                  checker::AssignmentResult::ACCEPTED);
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, BoxingLookupsPreserveRelationAnswers)
{
    InitializeChecker("boxing_lookups.ets", "");
    auto *checker = Checker();
    auto *boolean = checker->GlobalBooleanType();
    auto *boxed = checker->GlobalBooleanBuiltinType();

    EXPECT_FALSE(checker->Relation()->IsAssignableTo(boxed, checker->GlobalIntBuiltinType()));
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_EQ(checker->MaybeBoxInRelation(boolean), boxed);
        EXPECT_EQ(checker->MaybeUnboxInRelation(boxed), boolean);
        EXPECT_EQ(checker->MaybeBoxInRelation(boxed), boxed);
        EXPECT_EQ(checker->MaybeUnboxInRelation(boolean), boolean);
        EXPECT_EQ(checker->MaybeBoxInRelation(checker->GlobalObjectType()), nullptr);
        EXPECT_EQ(checker->MaybeUnboxInRelation(checker->GlobalObjectType()), nullptr);
        EXPECT_EQ(checker->MaybeBoxInRelation(nullptr), nullptr);
        EXPECT_EQ(checker->MaybeUnboxInRelation(nullptr), nullptr);
        EXPECT_FALSE(checker->IsAnyError());
        EXPECT_FALSE(checker->Relation()->IsAssignableTo(boxed, checker->GlobalIntBuiltinType()));
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, PrimitiveWideningAndBoxedCasts)
{
    InitializeChecker("primitive_conversions.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    std::array<checker::Type *, 8> types {checker->GlobalByteType(), checker->GlobalShortType(),
                                        checker->GlobalIntType(), checker->GlobalLongType(),
                                        checker->GlobalFloatType(), checker->GlobalDoubleType(),
                                        checker->GlobalCharType(), checker->GlobalBooleanType()};
    for (size_t source = 0; source < types.size(); ++source) {
        auto *boxed = checker->MaybeBoxType(types[source]);
        for (size_t target = 0; target < types.size(); ++target) {
            SCOPED_TRACE(::testing::Message() << "source " << source << ", target " << target);
            const bool widens = source < target && target < 6;
            // Numeric assertions do not request widening or character conversion.
            // Boolean/numeric reference assertions still have a runtime class check.
            const bool casts = source == target || source == 7 || target == 7;
            for (int attempt = 0; attempt < 2; ++attempt) {
                EXPECT_EQ(relation->IsSubtypeOf(types[source], types[target]), source == target);
                EXPECT_EQ(relation->IsAssignableTo(boxed, checker->MaybeBoxType(types[target])), source == target || widens);
                EXPECT_EQ(relation->GetCastResult(boxed, types[target]),
                          casts ? checker::TypeRelation::CastResult::ACCEPTED
                                : checker::TypeRelation::CastResult::REJECTED);
                for (int repeat = 0; repeat < 2; ++repeat) {

                    EXPECT_EQ(relation->IsAssignableTo(types[source], types[target]), source == target || widens);
                }
            }
        }
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, SubtypeJudgmentReturnsCompleteAnswers)
{
    InitializeChecker("subtype_judgment.ets", "class Parent {} class Child extends Parent {} class Other {}");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *parent = FindClassType(checker->Binder(), "Parent");
    auto *child = FindClassType(checker->Binder(), "Child");
    auto *other = FindClassType(checker->Binder(), "Other");
    auto *source = checker::CreateUnionType(checker, {child, other});
    auto *target = checker::CreateUnionType(checker, {parent, other});
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    parameter->SetConstraintType(source);
    auto *optional = checker::CreateUnionType(checker, {parameter, checker->GlobalUndefinedType()});
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_TRUE(relation->IsSubtypeOf(source, target));
        EXPECT_TRUE(relation->IsSubtypeOf(parameter, target));
        EXPECT_TRUE(relation->IsSubtypeOf(parameter, optional));
        EXPECT_FALSE(relation->IsSubtypeOf(parameter, parent));
        EXPECT_FALSE(relation->IsSubtypeOf(target, source));
        EXPECT_FALSE(relation->IsSubtypeOf(source, parent));
        EXPECT_TRUE(relation->IsSubtypeOf(child, parent));
        EXPECT_FALSE(relation->IsSubtypeOf(other, parent));
        EXPECT_FALSE(relation->IsSubtypeOf(nullptr, parent));
        EXPECT_FALSE(
            relation->IsSubtypeOf(static_cast<checker::Type *>(nullptr), static_cast<checker::Type *>(nullptr)));
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, CastErasureIsIndependentOfPossibleSuccess)
{
    InitializeChecker("cast_erasure.ets", R"(
        class ErasedBox<T> {}
        type PlainString = string;
        type ErasedArgument = ErasedBox<string>;
        type ErasedArrow = (value: int) => string;
        type CheckedArray = FixedArray<string | undefined>;
        type ErasedArray = FixedArray<string>;
    )");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    for (auto name : {"PlainString", "CheckedArray"}) {
        auto *target = FindTypeAlias(checker, name);
        EXPECT_TRUE(relation->IsSubtypeOf(checker::EffectiveTypeQuery(checker).GetInstanceofUpperBound(target),
                                          checker::CreateUnionType(checker, {target, checker->GlobalUndefinedType()})));
        EXPECT_EQ(relation->GetCastResult(checker->GlobalObjectType(), target),
                  checker::TypeRelation::CastResult::ACCEPTED);
    }
    for (auto name : {"ErasedArgument", "ErasedArrow", "ErasedArray"}) {
        auto *target = FindTypeAlias(checker, name);
        auto *erased = checker::EffectiveTypeQuery(checker).GetInstanceofUpperBound(target);
        EXPECT_TRUE(relation->IsSubtypeOf(target, erased));
        EXPECT_FALSE(relation->IsSubtypeOf(erased,
                                          checker::CreateUnionType(checker, {target, checker->GlobalUndefinedType()})));
        EXPECT_EQ(relation->GetCastResult(checker->GlobalObjectType(), target),
                  checker::TypeRelation::CastResult::ACCEPTED);
    }
    EXPECT_EQ(relation->GetCastResult(checker->GlobalBuiltinStringType(), checker->GlobalBigIntType()),
              checker::TypeRelation::CastResult::ACCEPTED);
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, EffectiveTypesBroadenAndAreIdempotent)
{
    InitializeChecker("effective_types.ets", R"(
        class EffectiveInvariant<T> {}
        class EffectiveOut<out T> {}
        class EffectiveIn<in T> {}
        class EffectiveBound<out T extends Comparable<T>> {}
        class EffectiveSelf<out T extends EffectiveSelf<T>> {}
        class EffectiveChild extends EffectiveSelf<EffectiveChild> {}
        class EffectiveDependent<A, B extends A> {}
        type InvariantCase = EffectiveInvariant<string>;
        type OutCase = EffectiveOut<string>;
        type InCase = EffectiveIn<string>;
        type BoundCase = EffectiveBound<Int>;
        type SelfCase = EffectiveSelf<EffectiveChild>;
        type DependentCase = EffectiveDependent<string, string>;
        type ValueArrayCase = ValueArray<int>;
        type AwaitedCase = Awaited<Promise<string>>;
        type ArrowCase = (value: string) => string;
        type RestCase = (...values: FixedArray<string>) => string;
        type TupleRestCase = (...values: [string, int]) => string;
        type EmptyRestCase = (value?: string, ...values: []) => string;
        type LargeArrowCase = (p0: string, p1: string, p2: string, p3: string, p4: string, p5: string, p6: string, p7: string, p8: string, p9: string, p10: string, p11: string, p12: string, p13: string, p14: string, p15: string, p16: string) => string;
        type TupleCase = [string, int];
        type ArrayCase = FixedArray<string>;
        type NestedArrayCase = FixedArray<FixedArray<string>>;
        type ReadonlyCase = readonly Array<string>;
        type RecursiveCase = FixedArray<RecursiveCase> | string;
        type RecursiveValueCase = FixedArray<RecursiveValueCase> | ValueArray<int>;
        type RecursiveReadonlyCase = FixedArray<RecursiveReadonlyCase> | readonly Array<string>;
    )");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    checker::EffectiveTypeQuery query(checker);
    for (auto name : {"InvariantCase", "OutCase", "InCase", "BoundCase", "ArrowCase", "RestCase", "TupleCase",
                      "ArrayCase", "NestedArrayCase", "ReadonlyCase", "RecursiveCase", "SelfCase",
                      "DependentCase", "ValueArrayCase", "AwaitedCase",
                      "RecursiveValueCase", "RecursiveReadonlyCase", "TupleRestCase", "EmptyRestCase", "LargeArrowCase"}) {
        auto *source = FindTypeAlias(checker, name);
        auto *erased = query.GetInstanceofUpperBound(source);
        EXPECT_TRUE(relation->IsSubtypeOf(source, erased)) << name << ": " << checker::TypePrinter::ToString(source)
                                                          << " -> " << checker::TypePrinter::ToString(erased);
        EXPECT_TRUE(relation->IsSubtypeOf(query.GetInstanceofUpperBound(erased), erased)) << name;
        EXPECT_TRUE(relation->IsSubtypeOf(erased, query.GetInstanceofUpperBound(erased))) << name;
        EXPECT_EQ(query.GetInstanceofUpperBound(source), erased) << name;
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ErasureDoesNotPublishAnUnfinishedDeclarationHeader)
{
    InitializeChecker("erasure_header.ets", "class ErasureHeader<T> {}");
    auto *checker = Checker();
    auto *source = FindClassType(checker->Binder(), "ErasureHeader")->AsObjectType();
    auto *pending = checker->CreateObjectType(source->GetDeclNode(), checker::ObjectFlags::CLASS);
    pending->SetVariable(source->Variable());
    checker::EffectiveTypeQuery query(checker);
    EXPECT_TRUE(query.GetInstanceofUpperBound(pending)->IsTypeError());
    ArenaVector<checker::Type *> parameters(Allocator()->Adapter());
    parameters.push_back(source->TypeArguments()[0]);
    pending->SetTypeArguments(std::move(parameters));
    pending->SetSuperType(checker->GlobalObjectType());
    pending->MarkHeaderResolved(checker::ObjectFlags::RESOLVED_HEADER);
    checker::CompleteObjectHeaderApplications(checker, pending);
    auto *erased = query.GetInstanceofUpperBound(pending);
    EXPECT_FALSE(erased->IsTypeError());
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(pending, erased));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(erased,
                 checker::CreateUnionType(checker, {pending, checker->GlobalUndefinedType()})));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, CastJudgmentKeepsOutputsLocal)
{
    InitializeChecker("cast_outputs.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *object = checker->GlobalObjectType();
    auto *integer = checker->GlobalIntBuiltinType();
    for (int repeat = 0; repeat < 2; ++repeat) {
        for (int attempt = 0; attempt < 2; ++attempt) {
            EXPECT_EQ(relation->GetCastResult(object, integer), checker::TypeRelation::CastResult::ACCEPTED);
            EXPECT_EQ(relation->GetCastResult(checker->GlobalBooleanType(), checker->GlobalIntType()),
                      checker::TypeRelation::CastResult::REJECTED);
            EXPECT_FALSE(checker->IsAnyError());
            EXPECT_EQ(relation->GetCastResult(checker->GlobalAnyType(), integer),
                      checker::TypeRelation::CastResult::ACCEPTED);
            EXPECT_FALSE(checker->IsAnyError());
        }
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, EnumAssertionsAdmitRuntimeChecksWithoutDiagnostics)
{
    InitializeChecker("enum_cast_probe.ets", R"(
        enum NumericCastProbe { A, B }
        enum StringCastProbe { A = "a", B = "b" }
    )");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *numeric = FindClassType(checker->Binder(), "NumericCastProbe");
    auto *string = FindClassType(checker->Binder(), "StringCastProbe");
    ASSERT_TRUE(numeric->IsNumericEnumType());
    ASSERT_TRUE(string->IsStringEnumType());

    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_EQ(relation->GetCastResult(numeric, numeric), checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(string, string), checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(numeric, checker->GlobalIntType()),
                  checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(checker->GlobalIntType(), numeric),
                  checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(numeric, checker->GlobalIntBuiltinType()),
                  checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(checker->GlobalIntBuiltinType(), numeric),
                  checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(string, checker->GlobalBuiltinStringType()),
                  checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(checker->GlobalBuiltinStringType(), string),
                  checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_FALSE(checker->IsAnyError());
    }
}

TEST_F(GlobalObjectTypeTest, EnumAssignmentRejectsUnsupportedUnionValueConversion)
{
    InitializeChecker("enum_assignment_plan.ets", "enum PlannedEnum { A }");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *source = FindClassType(checker->Binder(), "PlannedEnum");
    auto *target = checker->GlobalIntBuiltinType();
    auto *mixed = checker::CreateUnionType(checker, {source, checker->GlobalBooleanBuiltinType()});
    for (int attempt = 0; attempt < 2; ++attempt) {
        auto accepted = relation->GetAssignmentResult(source, target);
        EXPECT_EQ(accepted, checker::AssignmentResult::ACCEPTED);
        auto rejected = relation->GetAssignmentResult(mixed, target);
        EXPECT_EQ(rejected, checker::AssignmentResult::REJECTED);
        EXPECT_EQ(relation->GetAssignmentResult(source, checker->GlobalObjectType()),
                  checker::AssignmentResult::ACCEPTED);
        EXPECT_FALSE(checker->IsAnyError());
    }
}

TEST_F(GlobalObjectTypeTest, AmbiguousAssignmentHasNoDiagnosticSideEffects)
{
    InitializeChecker("ambiguous_assignment.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *target =
        checker::CreateUnionType(checker, {checker->GlobalIntBuiltinType(), checker->GlobalLongBuiltinType()});
    for (int repeat = 0; repeat < 2; ++repeat) {

        for (int attempt = 0; attempt < 2; ++attempt) {
            EXPECT_EQ(relation->GetAssignmentResult(checker->GlobalShortType(), target),
                      checker::AssignmentResult::AMBIGUOUS);
            EXPECT_FALSE(relation->IsAssignableTo(checker->GlobalShortType(), target));
            EXPECT_EQ(relation->GetAssignmentResult(checker->GlobalIntType(), target),
                      checker::AssignmentResult::ACCEPTED);
            EXPECT_FALSE(checker->IsAnyError());
        }
    }
}

TEST_F(GlobalObjectTypeTest, AssignmentJudgmentHandlesUnionAndReadonlyInputs)
{
    InitializeChecker("assignment_judgment.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *object = checker->GlobalObjectType();
    auto *integer = checker->GlobalIntBuiltinType();
    auto *mixed = checker::CreateUnionType(checker, {integer, checker->GlobalBooleanBuiltinType()});
    auto *array = checker->CreateResizableArrayType(checker->GlobalBuiltinStringType());
    auto *readonly = checker->GetReadonlyCollectionType(array);
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_TRUE(relation->IsAssignableTo(mixed, object));
        EXPECT_FALSE(relation->IsAssignableTo(mixed, integer));
        EXPECT_FALSE(relation->IsAssignableTo(mixed, checker->GlobalIntType()));
        EXPECT_TRUE(relation->IsAssignableTo(array, readonly));
        EXPECT_TRUE(relation->IsAssignableTo(readonly, object));
        EXPECT_FALSE(relation->IsAssignableTo(readonly, array));
    }
    EXPECT_FALSE(checker->IsAnyError());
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

TEST_F(GlobalObjectTypeTest, InstalledCheckerDoesNotDependOnPhase)
{
    util::DiagnosticEngine diagnostics;
    checker::Checker laterChecker(Allocator(), diagnostics);
    checker::Checker otherChecker(Allocator(), diagnostics);
    public_lib::Context first;
    public_lib::Context second;
    compiler::PhaseManager firstPhases;
    compiler::PhaseManager secondPhases;
    first.phaseManager = &firstPhases;
    second.phaseManager = &secondPhases;
    first.SetChecker(Checker());
    first.SetChecker(&laterChecker);
    second.SetChecker(&otherChecker);
    EXPECT_EQ(first.GetChecker(), &laterChecker);
    EXPECT_EQ(second.GetChecker(), &otherChecker);

    ASSERT_NE(firstPhases.NextPhase(), nullptr);
    firstPhases.Reset();
    EXPECT_EQ(firstPhases.CurrentPhase(), nullptr);
    EXPECT_EQ(secondPhases.CurrentPhase(), nullptr);
    EXPECT_EQ(first.GetChecker(), &laterChecker);
    EXPECT_EQ(second.GetChecker(), &otherChecker);
}

TEST_F(GlobalObjectTypeTest, ProgramDependenciesSurviveSchedulerReset)
{
    InitializeChecker("_.ets", "class A {}\n");
    auto *program = Program();
    auto *binder = program->Binder();
    auto *phases = binder->GetContext()->phaseManager;
    phases->Reset();
    EXPECT_EQ(program->Binder(), binder);
    EXPECT_EQ(std::as_const(*program).Binder(), binder);
}

TEST_F(GlobalObjectTypeTest, ArrayAssemblyWithoutActivePhase)
{
    auto *element = Checker()->GlobalIntType();
    checker::ArrayType array(Checker()->Types(), element, true);
    std::stringstream assembly;
    assembly << checker::RuntimeTypeQuery(array.Domain()).Get(&array).name;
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
        auto [created, inserted] = types.InternArray(element, true);
        ASSERT_TRUE(inserted);
        array = created;
    }
    auto *element = types.GlobalTypes()->GlobalIntType();
    auto [reused, inserted] = types.InternArray(element, true);
    EXPECT_FALSE(inserted);
    EXPECT_EQ(reused, array);
    std::stringstream assembly;
    assembly << checker::RuntimeTypeQuery(array->Domain()).Get(array).name;
    EXPECT_EQ(assembly.str(), "i32[]");
}

TEST_F(GlobalObjectTypeTest, PreparedTypesNeedOnlySemanticValues)
{
    auto *allocator = Allocator();
    checker::GlobalTypeContext types(allocator);
    auto *element = types.GlobalTypes()->GlobalIntType();
    auto *info = allocator->New<checker::SignatureInfo>(types);
    auto *source = allocator->New<checker::Signature>(info, element, nullptr,
                                                       checker::SignatureFlags::NEED_RETURN_TYPE);

    checker::ObjectType functionClass(types, allocator, "Function0", "prepared.Function", nullptr,
                                      checker::ObjectFlags::NO_OPTS);
    types.GlobalTypes()->SetIfAbsent(checker::GlobalTypeId::FUNCTION0_CLASS, &functionClass);
    checker::ArrowType function(types, source);
    EXPECT_EQ(function.ArrowSignature()->ReturnType(), element);
    EXPECT_FALSE(function.ArrowSignature()->HasSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE));
    EXPECT_TRUE(source->HasSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE));
    std::stringstream functionAssembly;
    functionAssembly << checker::RuntimeTypeQuery(types).Get(&function).name;
    EXPECT_EQ(functionAssembly.str(), "prepared.Function");

    checker::ObjectType wrapper(types, allocator, util::StringView("Tuple"), util::StringView("prepared.Tuple"),
                                nullptr, checker::ObjectFlags::NO_OPTS);
    ArenaVector<checker::Type *> elements(allocator->Adapter());
    elements.push_back(&functionClass);
    wrapper.SetTypeArguments(std::move(elements));
    checker::TupleType tuple(types, &wrapper, false);
    EXPECT_EQ(tuple.GetTypeAtIndex(0), &functionClass);
    EXPECT_EQ(tuple.GetWrapperType(), &wrapper);
    std::stringstream tupleAssembly;
    tupleAssembly << checker::RuntimeTypeQuery(types).Get(&tuple).name;
    EXPECT_EQ(tupleAssembly.str(), "prepared.Tuple");

    checker::TypeAliasType alias(types, allocator, util::StringView("Alias"), nullptr);
    alias.SetTargetType(element);
    EXPECT_EQ(alias.GetTargetType(), element);
}

TEST_F(GlobalObjectTypeTest, TypeViewsKeepIndependentInterners)
{
    checker::GlobalTypeContext first(Allocator());
    checker::GlobalTypeContext second(Allocator());
    auto *element = first.GlobalTypes()->GlobalIntType();
    auto [firstArray, firstInserted] = first.InternArray(element, true);
    auto *secondElement = second.GlobalTypes()->GlobalIntType();
    auto [secondArray, secondInserted] = second.InternArray(secondElement, true);
    EXPECT_TRUE(firstInserted);
    EXPECT_TRUE(secondInserted);
    EXPECT_NE(firstArray, secondArray);
    EXPECT_EQ(first.InternArray(element, true).first, firstArray);
    auto [stillSecond, inserted] = second.InternArray(secondElement, true);
    EXPECT_FALSE(inserted);
    EXPECT_EQ(stillSecond, secondArray);
}

TEST_F(GlobalObjectTypeTest, QueryStorageBelongsToInputView)
{
    InitializeChecker("_.ets", "class A {}\n");
    checker::GlobalTypeContext first(Allocator());
    checker::GlobalTypeContext second(Allocator());
    auto *object = Allocator()->New<checker::ObjectType>(
        first, Allocator(), "A", "A", nullptr, checker::ObjectFlags::CLASS);
    util::DiagnosticEngine diagnostics;
    {
        checker::Checker producer(first, diagnostics);
        producer.Types().CacheObjectInstantiation(object, "retained", object);
    }
    checker::Checker consumer(first, diagnostics);
    checker::Checker otherView(second, diagnostics);
    auto *other =
        Allocator()->New<checker::ObjectType>(second, Allocator(), "A", "A", nullptr, checker::ObjectFlags::CLASS);
    EXPECT_EQ(consumer.Types().FindObjectInstantiation(object, "retained"), object);
    EXPECT_EQ(otherView.Types().FindObjectInstantiation(other, "retained"), nullptr);
    EXPECT_DEATH(otherView.Types().FindObjectInstantiation(object, "retained"), "different storage domains");
    EXPECT_DEATH(consumer.Types().CacheObjectInstantiation(object, "foreign", other), "different storage domains");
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
    first.Analyzer().State().EndPath();
    EXPECT_TRUE(second.Analyzer().State().HasNormalContinuation());
    {
        checker::FlowScope nested(first.Analyzer());
        EXPECT_TRUE(first.Analyzer().State().HasNormalContinuation());
        first.Analyzer().State().EndPath();
        EXPECT_TRUE(second.Analyzer().State().HasNormalContinuation());
    }
    EXPECT_FALSE(first.Analyzer().State().HasNormalContinuation());
    checker::TypeStackElement firstEntry(&first, &first, std::nullopt, lexer::SourcePosition {}, true);
    ASSERT_FALSE(firstEntry.HasTypeError());
    firstEntry.SetElementType(first.GlobalIntType());
    checker::TypeStackElement secondEntry(&second, &first, std::nullopt, lexer::SourcePosition {}, true);
    ASSERT_FALSE(secondEntry.HasTypeError());
    EXPECT_EQ(secondEntry.GetElementType(), nullptr);
    EXPECT_EQ(firstEntry.GetElementType(), first.GlobalIntType());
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
    compilation.SetChecker(operation);
    EXPECT_FALSE(operation->Relation()->IsIdenticalTo(operation->GlobalIntType(), operation->GlobalBooleanType()));
    auto freedBefore = EHeap::FreedSize();
    compilation.ClearChecker();
    // The root's arena-backed cache must run its destructor before heap release.
    EXPECT_GT(EHeap::FreedSize(), freedBefore);
    compilation.ClearChecker();
    auto *nextOperation = compilation.CreateChecker();
    EXPECT_FALSE(nextOperation->Relation()->IsIdenticalTo(nextOperation->GlobalIntType(), nextOperation->GlobalBooleanType()));
}

TEST_F(GlobalObjectTypeTest, ExplicitDeclarationQueryNeedsNoRetainedRelation)
{
    InitializeChecker("_.ets", "class A { value: int = 1; }\n");
    auto *source = FindClassType(Checker()->Binder(), "A")->AsObjectType();
    checker::ObjectType representation(Checker()->Types(), Allocator(), source->Name(),
                                       checker::RuntimeTypeQuery(source->Domain()).Get(source).name,
                                       source->GetDeclNode(), source->GetObjectFlags());
    ASSERT_FALSE(checker::ObjectMemberQuery(Checker()).IsComplete(&representation));
    checker::ObjectMemberQuery(Checker()).Resolve(&representation);
    ASSERT_TRUE(checker::ObjectMemberQuery(Checker()).IsComplete(&representation));
    auto *field =
        representation.GetOwnProperty(Checker(), checker::PropertyType::INSTANCE_FIELD, util::StringView("value"));
    ASSERT_NE(field, nullptr);
    EXPECT_EQ(field->TsType(), Checker()->GlobalIntBuiltinType());
    EXPECT_TRUE(field->Declaration()->Node()->AsClassProperty()->TsType()->IsIntType());
}

TEST_F(GlobalObjectTypeTest, ExternalMethodLookupBindsOnlyTheRequestedOverloadGroup)
{
    InitializeChecker("_.ets", "type Strings = Array<string>;");
    auto *checker = Checker();
    auto *array = FindTypeAlias(checker, "Strings")->AsObjectType();
    auto *ownerScope = array->GetDeclNode()->AsClassDefinition()->Scope()->AsClassScope();
    EXPECT_FALSE(ownerScope->HasMemberScopes());
    EXPECT_EQ(array->GetOwnProperty(checker, checker::PropertyType::INSTANCE_METHOD, "absent"), nullptr);
    ASSERT_TRUE(ownerScope->HasMemberScopes());
    auto *scope = ownerScope->InstanceMethodScope();
    auto method = [&](util::StringView name) {
        return scope->Bindings().at(name)->Declaration()->Node()->AsMethodDefinition();
    };
    auto *other = method("toSpliced")->Function();
    ASSERT_EQ(other->Scope(), nullptr);
    auto *selected = array->GetOwnProperty(checker, checker::PropertyType::INSTANCE_METHOD, "lastIndexOf");
    ASSERT_NE(selected, nullptr);
    auto *group = method("lastIndexOf");
    auto *owner = scope->DeclaringProgram();
    ASSERT_NE(owner, nullptr);
    EXPECT_NE(owner, Program());
    EXPECT_EQ(group->Function()->Scope()->DeclaringProgram(), owner);
    EXPECT_EQ(selected->GetScope()->DeclaringProgram(), owner);
    ASSERT_NE(group->Function()->Signature(), nullptr);
    ASSERT_FALSE(group->Overloads().empty());
    for (auto *overload : group->Overloads()) {
        EXPECT_EQ(overload->Function()->Scope()->DeclaringProgram(), owner);
        EXPECT_NE(overload->Function()->Signature(), nullptr);
    }
    EXPECT_EQ(other->Scope(), nullptr);
    EXPECT_EQ(other->Signature(), nullptr);

    auto *signature = selected->TsType()->AsMethodType()->CallSignatures().front();
    EXPECT_EQ(signature->Params().front()->TsType(), checker->GlobalBuiltinStringType());
    auto selectedMethod = checker::FindSelectedMethod(checker, array, {signature, signature});
    EXPECT_EQ(selectedMethod.signature, signature);
    EXPECT_EQ(other->Scope(), nullptr);
    EXPECT_EQ(other->Signature(), nullptr);

    auto const &all = array->InstanceMethods(checker);
    EXPECT_NE(other->Signature(), nullptr);
    EXPECT_EQ(all.at("lastIndexOf"), selected);
    EXPECT_EQ(array->GetOwnProperty(checker, checker::PropertyType::INSTANCE_METHOD, "lastIndexOf"), selected);
}

TEST_F(GlobalObjectTypeTest, ImportedConstructorsAndFieldsAreIndependentOfMethodLookup)
{
    InitializeChecker("_.ets", R"(
        type Strings = PromiseFulfilledResult<string>;
        type Numbers = PromiseFulfilledResult<int>;
    )");
    auto *checker = Checker();
    auto *strings = FindTypeAlias(checker, "Strings")->AsObjectType();
    auto *numbers = FindTypeAlias(checker, "Numbers")->AsObjectType();
    auto *decl = strings->GetDeclNode()->AsClassDefinition();
    ASSERT_FALSE(decl->Body().empty());
    auto *method = decl->FindChild([](ir::AstNode *node) {
        return node->IsMethodDefinition() && node->AsMethodDefinition()->IsConstructor();
    });
    ASSERT_NE(method, nullptr);
    auto *ctor = method->AsMethodDefinition()->Function();
    auto *ownerScope = decl->Scope()->AsClassScope();
    EXPECT_FALSE(ownerScope->HasMemberScopes());
    EXPECT_EQ(strings->GetOwnProperty(checker, checker::PropertyType::INSTANCE_METHOD, "absent"), nullptr);
    ASSERT_TRUE(ownerScope->HasMemberScopes());
    auto *fields = ownerScope->InstanceFieldScope();
    auto *field = fields->FindLocal("value", varbinder::ResolveBindingOptions::BINDINGS);
    ASSERT_NE(field, nullptr);
    auto *status = fields->FindLocal("status", varbinder::ResolveBindingOptions::BINDINGS);
    ASSERT_NE(status, nullptr);
    auto *type = field->Declaration()->Node()->AsClassProperty()->TypeAnnotation();
    ASSERT_TRUE(type->IsTypeReference());
    EXPECT_EQ(type->AsTypeReference()->BaseName()->Variable(), nullptr);
    EXPECT_EQ(ctor->Scope(), nullptr);
    EXPECT_EQ(field->TsType(), nullptr);
    auto *ints = numbers->GetOwnProperty(checker, checker::PropertyType::INSTANCE_FIELD, "value");
    ASSERT_NE(ints, nullptr);
    EXPECT_EQ(ints->Original(), field);
    EXPECT_NE(type->AsTypeReference()->BaseName()->Variable(), nullptr);
    EXPECT_TRUE(status->HasFlag(varbinder::VariableFlags::DEFERRED_FIELD));
    EXPECT_EQ(ctor->Scope(), nullptr);
    EXPECT_EQ(numbers->InstanceFields(checker).at("value"), ints);
    varbinder::LocalVariable *text = strings->InstanceFields(checker).at("value");
    EXPECT_EQ(text->Original(), field);
    EXPECT_EQ(text->TsType(), checker->GlobalBuiltinStringType());
    EXPECT_EQ(ints->TsType(), numbers->TypeArguments().front());

    auto const &group = strings->ConstructSignatures(checker);
    ASSERT_NE(ctor->Scope(), nullptr);
    ASSERT_FALSE(group.empty());
    EXPECT_EQ(group.front()->Function(), ctor);
    EXPECT_EQ(&group, &strings->ConstructSignatures(checker));
    EXPECT_EQ(group.size(), numbers->ConstructSignatures(checker).size());
}

TEST_F(GlobalObjectTypeTest, LazyObjectConstructionNeedsOnlyStorage)
{
    InitializeChecker("_.ets", "class A { value: int = 1; }\n");
    auto *source = FindClassType(Checker()->Binder(), "A")->AsObjectType();
    auto &types = Checker()->Types();
    util::DiagnosticEngine diagnostics;
    auto *representation = Allocator()->New<checker::ObjectType>(
        Checker()->Types(), Allocator(), source->Name(), checker::RuntimeTypeQuery(source->Domain()).Get(source).name,
        source->GetDeclNode(), source->GetObjectFlags());
    checker::Checker consumer(types, diagnostics);
    consumer.Initialize(Checker()->Binder());
    ASSERT_FALSE(checker::ObjectMemberQuery(&consumer).IsComplete(representation));
    auto *field =
        representation->GetOwnProperty(&consumer, checker::PropertyType::INSTANCE_FIELD, util::StringView("value"));
    ASSERT_NE(field, nullptr);
    EXPECT_EQ(field->TsType(), Checker()->GlobalIntBuiltinType());
    EXPECT_TRUE(field->Declaration()->Node()->AsClassProperty()->TsType()->IsIntType());
    EXPECT_TRUE(checker::ObjectMemberQuery(&consumer).IsComplete(representation));
}

static void InstallTestCallableKind(public_lib::Context *context)
{
    static plugin::CallableKind const special {
        "special", 2U, [](plugin::QualifiedName annotation) { return annotation.name == "specialKind"; }};
    context->callableKinds.push_back(&special);
}

TEST_F(GlobalObjectTypeTest, CallableKindSurvivesInferenceAndMethodReferences)
{
    ASSERT_TRUE(CheckSource("kind.ets", R"(
        @Retention("SOURCE")
        @interface specialKind {}
        type Special<T> = @specialKind (x: T) => T;
        @specialKind
        function special(x: int): int { return x; }
        function apply<T>(fn: Special<T>, x: T): T { return fn(x); }
        function test(): int {
            const fn: Special<int> = special;
            return apply(fn, apply((x: int): int => x, 1));
        }
    )", InstallTestCallableKind));
    ASSERT_FALSE(Checker()->IsAnyError());
    size_t arrows = 0;
    Program()->Ast()->IterateRecursively([&](ir::AstNode *node) {
        if (node->IsArrowFunctionExpression()) {
            auto *signature = node->AsArrowFunctionExpression()->Function()->Signature();
            ASSERT_NE(signature->Kind(), nullptr);
            EXPECT_EQ(signature->InvocationArity(), 1U);
            EXPECT_EQ(signature->RuntimeInvocationArity(), 3U);
            ++arrows;
        }
    });
    EXPECT_EQ(arrows, 1U);
}

TEST_F(GlobalObjectTypeTest, CallableKindIsIndependentOfErasedArity)
{
    ASSERT_TRUE(CheckSource("kind.ets", R"(
        @Retention("SOURCE")
        @interface specialKind {}
        type Special = @specialKind () => int;
        type Plain = () => int;
        type Pair = (a: int, b: int) => int;
    )", InstallTestCallableKind));
    auto *special = FindTypeAlias(Checker(), "Special");
    auto *plain = FindTypeAlias(Checker(), "Plain");
    auto *pair = FindTypeAlias(Checker(), "Pair");
    ASSERT_NE(special, nullptr);
    ASSERT_NE(plain, nullptr);
    ASSERT_NE(pair, nullptr);
    auto *relation = Checker()->Relation();
    EXPECT_FALSE(relation->IsIdenticalTo(special, plain));
    EXPECT_FALSE(relation->IsSubtypeOf(plain, special));
    EXPECT_FALSE(relation->IsSubtypeOf(special, plain));
    EXPECT_NE(checker::TypePrinter::ToString(special).find("@special"), std::string::npos);
    checker::RuntimeTypeQuery query(Checker()->Types());
    EXPECT_TRUE(query.Get(special).SameDescriptor(query.Get(pair)));
    EXPECT_FALSE(query.Get(special).SameDescriptor(query.Get(plain)));
}

TEST_F(GlobalObjectTypeTest, ArrowConstructionUsesExplicitCheckingOperation)
{
    InitializeChecker("_.ets", "class A {}\n");
    checker::GlobalTypeContext types(Allocator());
    util::DiagnosticEngine diagnostics;
    checker::Checker operation(types, diagnostics);
    // Binding may come from a driver with a different phase-selected checker.
    // A semantic operation must use its explicit storage, not that selection.
    operation.Initialize(Checker()->Binder());
    auto *info = Allocator()->New<checker::SignatureInfo>(types);
    auto *signature = Allocator()->New<checker::Signature>(info, operation.GlobalIntType());
    auto *arrow = operation.CreateArrowType(signature);
    ASSERT_NE(arrow, nullptr);
    EXPECT_EQ(arrow->ArrowSignature()->ReturnType(), operation.GlobalIntType());
    EXPECT_EQ(&arrow->Domain(), &types);
    EXPECT_DEATH(Checker()->CreateArrowType(signature), "different storage domains");
}

TEST_F(GlobalObjectTypeTest, SelectedOverloadDoesNotReplaceBinding)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
        class OverloadBindingProbe {
            f(value: int): int { return value; }
            f(value: string): string { return value; }
        }
        function main() { new OverloadBindingProbe().f("selected"); }
    )", [&](public_lib::Context *context) {
        context->parserProgram->Ast()->IterateRecursively([&](ir::AstNode *node) {
            if (!node->IsCallExpression() || !node->AsCallExpression()->Callee()->IsMemberExpression()) {
                return;
            }
            auto *call = node->AsCallExpression();
            auto *id = call->Callee()->AsMemberExpression()->Property()->AsIdentifier();
            if (!id->Name().Is("f")) {
                return;
            }
            EXPECT_EQ(id->Variable()->TsType(), call->Callee()->TsType());
            EXPECT_EQ(compiler::DeclarationFromIdentifier(id), call->Signature()->Function()->Parent()->Parent());
            checked = true;
        });
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, GenericOverridesReferToOriginalDeclarations)
{
    InitializeChecker("override_lifetime.ets", R"(
        interface Consumer<T> { consume(value: T): string; }
        class StringConsumer implements Consumer<string> {
            consume(value: string): string { return value; }
        }
    )");
    auto *checker = Checker();
    auto *owner = FindClassType(checker->Binder(), "StringConsumer")->AsObjectType();
    auto *derived = owner->InstanceMethods(checker).at("consume")->TsType()->AsMethodType()->CallSignatures()[0];
    auto *base = owner->Interfaces()[0]->InstanceMethods(checker).at("consume")
                     ->TsType()->AsMethodType()->CallSignatures()[0];
    auto *program = checker->Binder()->Program();
    ASSERT_NE(program, nullptr);
    ASSERT_EQ(ir::EnclosingModule(derived->Function()), program);
    EXPECT_TRUE(checker->Overrides(derived->Function(), base->Function()));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, MovedLoopJumpsUseTheirCurrentParent)
{
    InitializeChecker("jump_targets.ets", R"(
        function run(values: int[]): void {
            for (const value of values) {
                if (value == 0) { continue; }
                break;
            }
            for (const value of values) {}
        }
    )", [](public_lib::Context *context) {
        auto *program = context->parserProgram;
        std::vector<ir::ForOfStatement *> loops;
        program->Ast()->IterateRecursively([&](ir::AstNode *node) {
            if (node->IsForOfStatement()) {
                loops.push_back(node->AsForOfStatement());
            }
        });
        ASSERT_EQ(loops.size(), 2U);
        auto *movedBody = loops[0]->Body();
        auto *continued = movedBody->FindChild([](ir::AstNode *node) { return node->IsContinueStatement(); });
        auto *broken = movedBody->FindChild([](ir::AstNode *node) { return node->IsBreakStatement(); });
        ASSERT_NE(continued, nullptr);
        ASSERT_NE(broken, nullptr);
        EXPECT_EQ(continued->AsContinueStatement()->Target(), loops[0]);
        EXPECT_EQ(broken->AsBreakStatement()->Target(), loops[0]);

        loops[0]->SetBody(loops[1]->Body());
        loops[1]->SetBody(movedBody);
        EXPECT_EQ(continued->AsContinueStatement()->Target(), loops[1]);
        EXPECT_EQ(broken->AsBreakStatement()->Target(), loops[1]);
        EXPECT_FALSE(context->GetChecker()->IsAnyError());
    });
}

TEST_F(GlobalObjectTypeTest, PropertySpecializationDoesNotRebindSharedTypes)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
        class PropertySpecializationProbe<T> {
            value: int | string = 1;
            getValue(): int | string { return this.value; }
            echo(x: T): T { return x; }
        }
    )",
                      [&](public_lib::Context *context) {
                          auto *checker = context->GetChecker();
                          auto *base = FindClassType(checker->Binder(), "PropertySpecializationProbe")->AsObjectType();
                          varbinder::LocalVariable *field = base->InstanceFields(checker).at("value");
                          varbinder::LocalVariable *method = base->InstanceMethods(checker).at("getValue");
                          varbinder::LocalVariable *genericMethod = base->InstanceMethods(checker).at("echo");
                          auto *fieldType = field->TsType();
                          auto *methodType = method->TsType();
                          auto *fieldBinding = fieldType->Variable();
                          auto *methodBinding = methodType->Variable();
                          auto *genericBinding = genericMethod->TsType()->Variable();
                          ArenaVector<checker::Type *> arguments {Allocator()->Adapter()};
                          arguments.push_back(checker->GlobalBuiltinStringType());
                          auto *specialized = base->SubstituteArguments(checker->Relation(), arguments);
                          varbinder::LocalVariable *specializedField = specialized->InstanceFields(checker).at("value");
                          varbinder::LocalVariable *specializedMethod = specialized->InstanceMethods(checker).at("getValue");
                          varbinder::LocalVariable *specializedGeneric = specialized->InstanceMethods(checker).at("echo");

                          EXPECT_NE(specializedField, field);
                          EXPECT_NE(specializedMethod, method);
                          EXPECT_EQ(fieldType->Variable(), fieldBinding);
                          EXPECT_EQ(methodType->Variable(), methodBinding);
                          EXPECT_EQ(specializedGeneric->TsType()->Variable(), genericBinding);
                          auto *signature = specializedGeneric->TsType()->AsMethodType()->CallSignatures()[0];
                          EXPECT_EQ(signature->Params()[0]->TsType(), checker->GlobalBuiltinStringType());
                          EXPECT_EQ(signature->ReturnType(), checker->GlobalBuiltinStringType());
                          checked = true;
                      });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, OrdinaryPreludeClassesDoNotOccupyGlobalSlots)
{
    bool checked = false;
    InitializeChecker("ordinary_prelude.ets", R"(
        function makeDate(): Date { return new Date(0 as long); }
        function readArray(values: ReadonlyArray<int>): int { return values[0]; }
    )",
                      [&](public_lib::Context *context) {
                          auto *checker = context->GetChecker();
                          auto *globals = checker->GetGlobalTypesHolder();
                          EXPECT_FALSE(globals->NameToId("std.core.Date").has_value());
                          auto *scope = checker->Binder()->TopScope();
                          auto *date = scope->FindLocal("Date", varbinder::ResolveBindingOptions::ALL);
                          ASSERT_NE(date, nullptr);
                          EXPECT_FALSE(date->HasFlag(varbinder::VariableFlags::BUILTIN_TYPE));
                          ASSERT_NE(date->TsType(), nullptr);
                          EXPECT_TRUE(date->TsType()->IsObjectType());
                          auto *readonlyArray = scope->FindLocal("ReadonlyArray", varbinder::ResolveBindingOptions::ALL);
                          ASSERT_NE(readonlyArray, nullptr);
                          ASSERT_NE(readonlyArray->TsType(), nullptr);
                          EXPECT_TRUE(readonlyArray->TsType()->IsReadonlyArrayType());
                          checked = true;
                      });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, DeclarationQueryRejectsAmbientInitializerWithoutCheckingIt)
{
    bool queried = false;
    InitializeChecker("_.d.ets", "class AmbientQuery { field: int = 1; }", {}, [&](public_lib::Context *context) {
        auto *checker = context->GetChecker();
        checker->Initialize(context->parserProgram->Binder());
        checker->InitializeBuiltins(checker->Binder());
        auto *declaration = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
                              return node->IsClassDefinition() &&
                                     node->AsClassDefinition()->Ident()->Name().Is("AmbientQuery");
                          });
                          ASSERT_NE(declaration, nullptr);
                          auto *type = checker->BuildBasicClassProperties(declaration->AsClassDefinition())->AsObjectType();
        auto *field = type->InstanceFields(checker).at("field")->Declaration()->Node()->AsClassProperty();
        EXPECT_FALSE(type->GetDeclNode()->AsClassDefinition()->IsClassDefinitionChecked());
        EXPECT_EQ(field->TsType(), nullptr);
        EXPECT_EQ(field->Value()->TsType(), nullptr);
        ASSERT_TRUE(checker->IsAnyError());
        EXPECT_EQ(GetAnyError().GetId(), 125125U);
        queried = true;
    });
    EXPECT_TRUE(queried);
}

TEST_F(GlobalObjectTypeTest, MemberSpecializationLeavesBodiesUnchecked)
{
    ir::ClassDefinition *declaration = nullptr;
    ir::ScriptFunction *method = nullptr;
    ir::ClassProperty *label = nullptr;
    bool queried = false;
    bool checked = false;
    InitializeChecker(
        "_.ets", R"(
        class MemberQueryProbe<T> {
            value: T;
            label: string = "label";
            constructor(value: T) { this.value = value; }
            echo(value: T): T { return value; }
            inferred() { return this.value; }
        }
    )",
        [&](public_lib::Context *) {
            ASSERT_TRUE(queried);
            EXPECT_TRUE(declaration->IsClassDefinitionChecked());
            EXPECT_TRUE(method->WasChecked());
            EXPECT_EQ(method->Body()->AsBlockStatement()->Scope(), method->Scope());
            ASSERT_NE(label, nullptr);
            EXPECT_NE(label->TsType(), nullptr);
            EXPECT_NE(label->Value()->TsType(), nullptr);
            checked = true;
        },
        [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            checker->Initialize(context->parserProgram->Binder());
            checker->InitializeBuiltins(checker->Binder());
            auto *node = context->parserProgram->Ast()->FindChild([](ir::AstNode *candidate) {
                return candidate->IsClassDefinition() &&
                       candidate->AsClassDefinition()->Ident()->Name() == "MemberQueryProbe";
            });
            ASSERT_NE(node, nullptr);
            declaration = node->AsClassDefinition();
            auto *function = declaration->FindChild([](ir::AstNode *candidate) {
                return candidate->IsScriptFunction() && candidate->AsScriptFunction()->Id()->Name() == "echo";
            });
            ASSERT_NE(function, nullptr);
            method = function->AsScriptFunction();
            ASSERT_FALSE(declaration->IsClassDefinitionChecked());
            ASSERT_FALSE(method->WasChecked());
            ASSERT_EQ(method->Body()->AsBlockStatement()->Scope(), nullptr);
            auto *base = checker->BuildBasicClassProperties(declaration)->AsObjectType();
            ArenaVector<checker::Type *> arguments {Allocator()->Adapter()};
            arguments.push_back(checker->GlobalBuiltinStringType());
            auto *specialized = base->SubstituteArguments(checker->Relation(), arguments);
            varbinder::LocalVariable *field = specialized->InstanceFields(checker).at("value");
            label = base->InstanceFields(checker).at("label")->Declaration()->Node()->AsClassProperty();
            EXPECT_EQ(label->TsType(), nullptr);
            EXPECT_EQ(label->Value()->TsType(), nullptr);
            varbinder::LocalVariable *echo = specialized->InstanceMethods(checker).at("echo");
            auto *signature = echo->TsType()->AsMethodType()->CallSignatures()[0];
            EXPECT_EQ(field->TsType(), checker->GlobalBuiltinStringType());
            EXPECT_EQ(signature->Params()[0]->TsType(), checker->GlobalBuiltinStringType());
            EXPECT_EQ(signature->ReturnType(), checker->GlobalBuiltinStringType());
            auto *inferred = specialized->InstanceMethods(checker).at("inferred")->TsType()->AsMethodType();
            auto *header = inferred->CallSignatures()[0];
            EXPECT_TRUE(header->HasSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE));
            EXPECT_FALSE(header->Function()->WasChecked());
            EXPECT_EQ(header->Function()->Body()->AsBlockStatement()->Scope(), nullptr);
            auto *completed = checker::ResolveInferredReturnType(checker, header);
            EXPECT_EQ(completed->ReturnType(), checker->GlobalBuiltinStringType());
            EXPECT_TRUE(header->Function()->WasChecked());
            EXPECT_EQ(header->Function()->Body()->AsBlockStatement()->Scope(), header->Function()->Scope());
            EXPECT_FALSE(specialized->ConstructSignatures(checker).empty());
            EXPECT_FALSE(declaration->IsClassDefinitionChecked());
            EXPECT_FALSE(method->WasChecked());
            EXPECT_EQ(method->Body()->AsBlockStatement()->Scope(), nullptr);
            queried = true;
        });
    EXPECT_TRUE(queried);
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, TypeParameterCopiesRetainTheirOwnDeclaration)
{
    bool checked = false;
    InitializeChecker(
        "_.ets", "class ParameterIdentityProbe<T> {} class Other<T> {}\n", [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            auto *program = context->parserProgram;
            auto *before = FindClassType(program->Binder(), "ParameterIdentityProbe")->AsObjectType();
            ASSERT_EQ(before->TypeArguments().size(), 1U);
            auto *original = before->TypeArguments()[0]->AsTypeParameter();
            auto *copy = checker->Allocator()->New<checker::TypeParameter>(checker->Types(), original, true);
            EXPECT_EQ(copy->GetOriginal(), original);

            auto *after = FindClassType(program->Binder(), "Other")->AsObjectType();
            ASSERT_EQ(after->TypeArguments().size(), 1U);
            auto *replacement = after->TypeArguments()[0]->AsTypeParameter();
            EXPECT_NE(replacement, original);
            EXPECT_EQ(original->GetOriginal(), original);
            EXPECT_EQ(copy->GetOriginal(), original);
            EXPECT_EQ(replacement->GetOriginal(), replacement);

            checker::Substitution substitution {{original, checker->GlobalBuiltinStringType()}};
            EXPECT_EQ(copy->Substitute(checker->Relation(), &substitution), checker->GlobalBuiltinStringType());
            EXPECT_EQ(replacement->Substitute(checker->Relation(), &substitution), replacement);
            checked = true;
        });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, ExtensionCallCandidatesStaySeparateFromArrowValues)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
class ConstRelationReceiver {
    pick(value: int): int { return value + 1; }
}
function pick(this: ConstRelationReceiver, value: string): string { return value + "!"; }
function probe(receiver: ConstRelationReceiver): void {
    receiver.pick(1);
    receiver.pick("yes");
    const arrow = (value: int): int => receiver.pick(value);
    arrow(2);
}
    )", [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        auto *candidateNode = root->FindChild([](ir::AstNode *node) {
            return node->IsMemberExpression() && node->AsMemberExpression()->TsType() != nullptr &&
                   node->AsMemberExpression()->TsType()->IsExtensionFuncHelperType();
        });
        auto *arrowNode = root->FindChild([](ir::AstNode *node) {
            return node->IsVariableDeclarator() && node->AsVariableDeclarator()->Id()->IsIdentifier() &&
                   node->AsVariableDeclarator()->Id()->AsIdentifier()->Name().Is("arrow");
        });
        ASSERT_NE(candidateNode, nullptr);
        ASSERT_NE(arrowNode, nullptr);
        auto *helper = candidateNode->AsMemberExpression()->TsType()->AsExtensionFuncHelperType();
        checker::Type const *arrow = arrowNode->AsVariableDeclarator()->Init()->TsType();
        ASSERT_TRUE(arrow->IsArrowType());
        ASSERT_NE(helper->ClassMethodType(), nullptr);
        ASSERT_NE(helper->ExtensionMethodType(), nullptr);
        EXPECT_NE(helper->ClassMethodType(), helper->ExtensionMethodType());
        EXPECT_FALSE(helper->ClassMethodType()->IsExtensionFunctionType());
        EXPECT_TRUE(helper->ExtensionMethodType()->IsExtensionFunctionType());
        ASSERT_TRUE(candidateNode->Parent()->IsCallExpression());
        auto const *call = candidateNode->Parent()->AsCallExpression();
        EXPECT_EQ(call->Callee(), candidateNode);
        ASSERT_NE(call->Signature(), nullptr);
        EXPECT_FALSE(call->Signature()->HasSignatureFlag(checker::SignatureFlags::EXTENSION_FUNCTION));
        auto *checker = context->GetChecker();
        EXPECT_TRUE(checker->Relation()->IsSubtypeOf(arrow, checker->GlobalBuiltinFunctionType()));
        EXPECT_TRUE(checker->Relation()->IsAssignableTo(arrow, checker->GlobalBuiltinFunctionType()));
        checked = true;
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, RejectedOverloadRetainsCompilerFailures)
{
    bool checked = false;
    InitializeChecker("_.ets", "module trial\nlet value = 1\n", [&](public_lib::Context *context) {
        auto *engine = context->diagnosticEngine;
        auto *program = context->parserProgram;
        auto *checker = context->GetChecker();
        auto range = program->Ast()->Range();
        engine->ClearDiagnostics();
        {
            checker::InferMatchContext trial(checker, range, false);
            checker->LogError(diagnostic::UNKNOWN_INTRINSIC, {}, range.start);
            checker->LogError(diagnostic::INVALID_CAST_CONVERSION, {"int", "string"}, range.start);
            EXPECT_TRUE(trial.HasErrors());
        }
        EXPECT_TRUE(engine->GetDiagnosticStorage(util::DiagnosticType::SEMANTIC).empty());
        auto const &failures = engine->GetDiagnosticStorage(util::DiagnosticType::FATAL);
        ASSERT_EQ(failures.size(), 1U);
        EXPECT_EQ(failures.front()->GetId(), diagnostic::UNKNOWN_INTRINSIC.Id());
        EXPECT_TRUE(engine->CompilationFailed());
        engine->ClearDiagnostics();
        checked = true;
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, LineWarningSuppressionsPreserveErrorsAndSourceLifetime)
{
    std::string const source =
        "module suppressions\r\n"
        "function first(x: Object): Array<int> {\r\n"
        "// @SuppressWarnings(\"W369037\")\r\n"
        "return x as Array<int>;\r\n}\r\n"
        "function second(x: Object): Array<int> {\u2028"
        "return x as Array<int>;\u2028}\n";
    bool checked = false;
    InitializeChecker("_.ets", source, [&](public_lib::Context *context) {
        auto *program = context->parserProgram;
        auto *engine = context->diagnosticEngine;
        auto const first = source.find("x as");
        auto const second = source.find("x as", first + 1);
        auto const id = diagnostic::UNCHECKED_CAST.Id();
        ASSERT_TRUE(program->IsWarningSuppressed(first, id));
        ASSERT_FALSE(program->IsWarningSuppressed(second, id));
        EXPECT_EQ(engine->GetDiagnosticStorage(util::DiagnosticType::WARNING).size(), 1U);
        engine->ClearDiagnostics();
        engine->SetWError(true);
        util::DiagnosticMessageParams params {"Object", "yes"};
        // Byte offsets are authoritative even if an AST line field was compressed.
        lexer::SourcePosition firstPosition(first, 0, program);
        lexer::SourcePosition secondPosition(second, 0, program);
        EXPECT_EQ(engine->LogDiagnostic(diagnostic::UNCHECKED_CAST, params, firstPosition), nullptr);
        EXPECT_FALSE(engine->IsAnyError());
        auto const checkpoint = engine->Save();
        EXPECT_NE(engine->LogDiagnostic(diagnostic::UNCHECKED_CAST, params, secondPosition), nullptr);
        EXPECT_FALSE(engine->IsAnyError());
        EXPECT_TRUE(engine->CompilationFailed());
        engine->Rollback(checkpoint);
        EXPECT_FALSE(engine->IsAnyError());
        EXPECT_FALSE(engine->CompilationFailed());
        engine->LogDiagnostic(diagnostic::INVALID_CAST_CONVERSION, params, firstPosition);
        EXPECT_TRUE(engine->IsAnyError());
        engine->ClearDiagnostics();

        std::string const fragment = "// @SuppressWarnings(\"W369037\")\n1";
        EXPECT_NE(context->parser->ParseExpressionFragment(fragment), nullptr);
        EXPECT_FALSE(program->IsWarningSuppressed(fragment.find('1'), id));
        EXPECT_TRUE(program->IsWarningSuppressed(first, id));

        // Replacing source must discard directives before the replacement is parsed.
        program->SetSource(source);
        EXPECT_FALSE(program->IsWarningSuppressed(first, id));
        EXPECT_NE(engine->LogDiagnostic(diagnostic::UNCHECKED_CAST, params, firstPosition), nullptr);
        EXPECT_FALSE(engine->IsAnyError());
        EXPECT_TRUE(engine->CompilationFailed());
        checked = true;
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, RolledBackWarningDoesNotUseSuppression)
{
    const std::string source =
        "module suppressions\n"
        "function copy(value: string): string {\n"
        "// @SuppressWarnings(\"unchecked-cast\")\n"
        "return value;\n}\n";
    InitializeChecker("_.ets", source, [&](public_lib::Context *context) {
        auto *program = context->parserProgram;
        auto *engine = context->diagnosticEngine;
        const auto checkpoint = engine->Save();
        const lexer::SourcePosition pos(source.rfind("value"), 3, program);
        const util::DiagnosticMessageParams params {"Object", "yes"};
        EXPECT_EQ(engine->LogDiagnostic(diagnostic::UNCHECKED_CAST, params, pos), nullptr);
        {
            public_lib::Context unrelated;
            engine->FinishCompilation(unrelated);
        }
        engine->FinalizeProgramDiagnostics(*program);
        EXPECT_TRUE(engine->GetDiagnosticStorage(util::DiagnosticType::WARNING).empty());
        engine->Rollback(checkpoint);
        engine->FinalizeProgramDiagnostics(*program);
        const auto &warnings = engine->GetDiagnosticStorage(util::DiagnosticType::WARNING);
        ASSERT_EQ(warnings.size(), 1U);
        EXPECT_EQ(warnings.front()->GetId(), diagnostic::UNUSED_WARNING_SUPPRESSION.Id());
        EXPECT_FALSE(engine->IsAnyError());
    });
}

TEST_F(GlobalObjectTypeTest, FunctionBodiesSeeParametersWithoutOwningTheirBindings)
{
    size_t visited = 0;
    auto output = RunCheckerWithCustomFunc("params.ets", R"(
        class C {
            read(input: int): int {
                let local = input;
                const f = (delta: int): int => local + delta;
                return f(1);
            }
        }
    )", [&](ir::AstNode *node) {
        if (!node->IsScriptFunction()) {
            return;
        }
        auto *scope = node->AsScriptFunction()->Scope();
        auto *params = scope->ParamScope();
        for (auto *param : params->Params()) {
            EXPECT_EQ(param->GetScope(), params);
            EXPECT_EQ(scope->Bindings().count(param->Name()), 0U);
            EXPECT_EQ(scope->FindLocal(param->Name(), varbinder::ResolveBindingOptions::BINDINGS), param);
            if (param->Name() == "input" || param->Name() == "delta") {
                ++visited;
            }
        }
    });
    ASSERT_NE(output, nullptr);
    EXPECT_EQ(visited, 2U);
}

static tir::Value const *ReturnedValue(tir::Body const &body)
{
    if (body.code.statements.empty()) {
        return nullptr;
    }
    auto const *ret = std::get_if<tir::Return>(&body.code.statements.back());
    return ret != nullptr ? ret->value : nullptr;
}

TEST_F(GlobalObjectTypeTest, ReflectedTypeKeepsTheCheckedArgument)
{
    public_lib::Context *context = nullptr;
    ir::ScriptFunction const *owner = nullptr;
    InitializeChecker("reflected_type.ets", R"(
        import { Type } from "arkruntime";
        class Item {}
        function reflected(): Type { return Type.from<Item>(); }
    )", [&](public_lib::Context *ctx) {
        context = ctx;
        auto *call = Program()->Ast()->FindChild([](auto *node) {
            return node->IsCallExpression() && node->AsCallExpression()->TypeParams() != nullptr;
        });
        ASSERT_NE(call, nullptr);
        owner = util::Helpers::GetContainingFunction(call);
    });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    ASSERT_EQ(context->bodies.count(owner), 1U);
    auto const &body = *context->bodies.at(owner);
    ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), owner, body));
    auto *value = ReturnedValue(body);
    ASSERT_NE(value, nullptr);
    auto *constant = value->GetIf<tir::Constant>();
    ASSERT_NE(constant, nullptr);
    EXPECT_EQ(constant->type, Checker()->GlobalBuiltinClassType());
    EXPECT_EQ(std::get<checker::Type const *>(constant->data), FindClassType(Checker()->Binder(), "Item"));
}

TEST_F(GlobalObjectTypeTest, TypedBodyKeepsTheAppliedTargetAndTheSourceLocal)
{
    public_lib::Context *context = nullptr;
    ir::ScriptFunction *owner = nullptr;
    ir::ScriptFunction *target = nullptr;
    ir::AstNode *source = nullptr;
    InitializeChecker("typed_body.ets", R"(
        function keep<T>(input: T): T { return input; }
        function forward(input: string): string {
            const saved = input;
            return keep<string>(saved);
        }
    )", [&](public_lib::Context *ctx) {
        context = ctx;
        ctx->parserProgram->Ast()->IterateRecursively([&](ir::AstNode *node) {
            if (node->IsScriptFunction() && node->AsScriptFunction()->Id() != nullptr &&
                node->AsScriptFunction()->Id()->Name() == "forward") {
                owner = node->AsScriptFunction();
                source = owner->Body();
            }
            if (node->IsCallExpression()) {
                target = node->AsCallExpression()->Signature()->Function();
            }
        });
    });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    ASSERT_NE(owner, nullptr);
    ASSERT_NE(target, nullptr);
    ASSERT_EQ(context->bodies.count(owner), 1U);
    auto const &body = *context->bodies.at(owner);
    EXPECT_EQ(body.source, source);
    EXPECT_EQ(owner->Body(), source);
    ASSERT_EQ(body.code.statements.size(), 2U);
    auto *result = ReturnedValue(body);
    ASSERT_NE(result, nullptr);
    ASSERT_TRUE(result->Is<tir::Call>());
    auto const &call = result->As<tir::Call>();
    EXPECT_EQ(call.site.target->Function(), target);
    EXPECT_TRUE(Checker()->Relation()->IsIdenticalTo(call.site.result, Checker()->GlobalBuiltinStringType()));
    ASSERT_EQ(call.inputs.size(), 1U);
    EXPECT_EQ(call.inputs[0]->As<tir::LocalRead>().variable,
              std::get<varbinder::LocalVariable *>(std::get<tir::Evaluate>(body.code.statements.front()).destination));
}

TEST_F(GlobalObjectTypeTest, TypedStatementsRespectBindingOrderAndDiscardedResults)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("discard.ets", R"(
        function keep<T>(value: T): T { return value; }
        function discard(value: string): void {
            const saved = value;
            keep(saved);
            return;
        }
    )", [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "discard") {
            continue;
        }
        ASSERT_EQ(body->code.statements.size(), 3U);
        EXPECT_TRUE(std::holds_alternative<varbinder::LocalVariable *>(
            std::get<tir::Evaluate>(body->code.statements[0]).destination));
        EXPECT_TRUE(
            std::holds_alternative<std::monostate>(std::get<tir::Evaluate>(body->code.statements[1]).destination));
        EXPECT_EQ(ReturnedValue(*body), nullptr);
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto copy = body->code;
        std::swap(copy.statements[0], copy.statements[1]);
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
        return;
    }
    FAIL() << "Missing typed body for discard";
}

TEST_F(GlobalObjectTypeTest, TypedArithmeticUsesTheCheckedOperandWidth)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("arithmetic.ets", R"(
        function increment(id: int): int { return id + 1; }
        function scale(x: double, y: double): double { return x * y; }
    )", [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();

    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto name = function->Id()->Name();
        if (name != "increment" && name != "scale") {
            continue;
        }
        ++seen;
        ASSERT_NE(ReturnedValue(*body), nullptr);
        auto *binary = ReturnedValue(*body)->GetIf<tir::Arithmetic>();
        ASSERT_NE(binary, nullptr);
        EXPECT_TRUE(name == "increment" ? binary->type->IsIntType() : binary->type->IsDoubleType());
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedUnaryNarrowsAfterComplementWithoutFolding)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("narrow.ets", R"(
        function narrow(): byte { return ~16; }
    )", [&](public_lib::Context *ctx) {
        context = ctx;
        ctx->parserProgram->Ast()->IterateRecursively([&](ir::AstNode *node) {
            if (node->IsUnaryExpression()) {
                ctx->GetChecker()->ForgetConstant(node->AsUnaryExpression());
            }
        });
    });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "narrow") {
            continue;
        }
        ASSERT_NE(ReturnedValue(*body), nullptr);
        auto *conversion = ReturnedValue(*body)->GetIf<tir::Call>();
        ASSERT_NE(conversion, nullptr);
        EXPECT_TRUE(conversion->primitiveCast);
        EXPECT_TRUE(conversion->site.result->IsByteType());
        ASSERT_EQ(conversion->inputs.size(), 1U);
        auto *unary = conversion->inputs.front()->GetIf<tir::Unary>();
        ASSERT_NE(unary, nullptr);
        EXPECT_EQ(unary->op, lexer::TokenType::PUNCTUATOR_TILDE);
        EXPECT_TRUE(unary->type->IsIntType());
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        return;
    }
    FAIL() << "Missing narrow body";
}

TEST_F(GlobalObjectTypeTest, TypedLocalUpdatesPreserveTheResultAndSlot)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("updates.ets", R"(
        function change(x: int): int {
            let y = x;
            y = ++x;
            y += x++;
            return y--;
        }
    )", [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();

    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "change") {
            continue;
        }
        ASSERT_EQ(body->code.statements.size(), 4U);
        ASSERT_NE(ReturnedValue(*body), nullptr);
        auto *write = ReturnedValue(*body)->GetIf<tir::LocalWrite>();
        ASSERT_NE(write, nullptr);
        EXPECT_TRUE(write->postfix);
        auto *slot =
            std::get<varbinder::LocalVariable *>(std::get<tir::Evaluate>(body->code.statements.front()).destination);
        EXPECT_EQ(write->variable, slot);
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        return;
    }
    FAIL() << "Missing typed body for change";
}

TEST_F(GlobalObjectTypeTest, TypedUpdatesUseTheCheckedFieldAndAccessors)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("member_updates.ets", R"(
        class Cell<T> {
            current: T;
            constructor(initial: T) { this.current = initial; }
            get value(): T { return this.current; }
            set value(item: T) { this.current = item; }
        }
        enum Mark { End = "!" }
        function append(cell: Cell<string>, item: Mark): string { return cell.value += item; }
        function advance(cell: Cell<Int>): int { return cell.value++; }
        function increment(cell: Cell<Int>): int { return ++cell.current; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();

    size_t updates = 0;
    for (auto const &[function, body] : context->bodies) {
        auto name = function->Id()->Name();
        if (name != "append" && name != "advance" && name != "increment") {
            continue;
        }
        ++updates;
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        ASSERT_NE(ReturnedValue(*body), nullptr);
        auto *sequence = ReturnedValue(*body)->GetIf<tir::Sequence>();
        ASSERT_NE(sequence, nullptr);
        EXPECT_FALSE(sequence->code.statements.empty());
    }
    EXPECT_EQ(updates, 3U);
}

TEST_F(GlobalObjectTypeTest, TypedAssertionsPreserveTheOperandAndCheckDiscardedResults)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("assertions.ets", R"(
        interface Item { name: string; }
        function select(value: Any): Item {
            let item = { name: "before" } as Item;
            value as Item;
            item = { name: "after" };
            return item;
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();

    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "select") {
            continue;
        }
        ASSERT_EQ(body->code.statements.size(), 4U);
        for (size_t i : {0U, 1U}) {
            auto *value = std::get<tir::Evaluate>(body->code.statements[i]).value;
            auto *cast = value->GetIf<tir::Cast>();
            ASSERT_NE(cast, nullptr);
            EXPECT_EQ(cast->mode, tir::Cast::Mode::SOURCE_ASSERTION);
            EXPECT_TRUE(Checker()->Relation()->IsIdenticalTo(cast->type, function->Signature()->ReturnType()));
        }
        auto *store = std::get<tir::Evaluate>(body->code.statements[2]).value;
        auto *write = store->GetIf<tir::LocalWrite>();
        ASSERT_NE(write, nullptr);
        EXPECT_FALSE(Checker()->Relation()->IsIdenticalTo(write->value->Type(), write->variable->TsType()));
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        return;
    }
    FAIL() << "Missing typed body for select";
}

TEST_F(GlobalObjectTypeTest, TypedTemplateInterleavesTextAndValues)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("template.ets", R"(
        function format(value: Any, index: int): string { return `[${value}]${index}`; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();

    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "format") {
            continue;
        }
        ASSERT_NE(ReturnedValue(*body), nullptr);
        auto *text = ReturnedValue(*body)->GetIf<tir::StringConcat>();
        ASSERT_NE(text, nullptr);
        EXPECT_EQ(text->operation, tir::StringOperation::INTERPOLATION);
        ASSERT_EQ(text->parts.size(), 4U);
        EXPECT_TRUE(text->parts[0]->Type()->IsStringType());
        EXPECT_TRUE(text->parts[1]->Type()->IsAnyType());
        EXPECT_TRUE(text->parts[2]->Type()->IsStringType());
        EXPECT_TRUE(text->parts[3]->Type()->IsIntType());
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        return;
    }
    FAIL() << "Missing typed body for format";
}

TEST_F(GlobalObjectTypeTest, TypedStringAdditionPreservesNumericAndNestedOperands)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("concat.ets", R"(
        function format(i: int, j: int, text: string): string { return i + j + text + (text + i); }
    )", [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();

    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "format") {
            continue;
        }
        ASSERT_NE(ReturnedValue(*body), nullptr);
        auto *text = ReturnedValue(*body)->GetIf<tir::StringConcat>();
        ASSERT_NE(text, nullptr);
        EXPECT_EQ(text->operation, tir::StringOperation::ADDITION);
        ASSERT_EQ(text->parts.size(), 3U);
        EXPECT_TRUE(text->parts[0]->Is<tir::Arithmetic>());
        EXPECT_TRUE(text->parts[1]->Type()->IsStringType());
        EXPECT_TRUE(text->parts[2]->Is<tir::StringConcat>());
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        return;
    }
    FAIL() << "Missing typed body for format";
}

TEST_F(GlobalObjectTypeTest, TypedStringAdditionJoinsOnlyAdjacentFragments)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("fragments.ets", R"(
        function format(i: int): string { return i + "a" + "b" + "c" + i + "d" + "e"; }
    )", [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();

    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "format") {
            continue;
        }
        ASSERT_NE(ReturnedValue(*body), nullptr);
        auto *text = ReturnedValue(*body)->GetIf<tir::StringConcat>();
        ASSERT_NE(text, nullptr);
        ASSERT_EQ(text->parts.size(), 4U);
        EXPECT_TRUE(text->parts[0]->Type()->IsIntType());
        ASSERT_TRUE(text->parts[1]->Is<tir::Constant>());
        EXPECT_EQ(std::get<util::StringView>(text->parts[1]->As<tir::Constant>().data), "abc");
        EXPECT_TRUE(text->parts[2]->Type()->IsIntType());
        ASSERT_TRUE(text->parts[3]->Is<tir::Constant>());
        EXPECT_EQ(std::get<util::StringView>(text->parts[3]->As<tir::Constant>().data), "de");
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        return;
    }
    FAIL() << "Missing typed body for format";
}

TEST_F(GlobalObjectTypeTest, TypedMemberAccessPreservesStorageAndDispatch)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("member_reads.ets", R"(
        class Cell<T> {
            value: T;
            constructor(value: T) { this.value = value; }
            get current(): T { return this.value; }
        }
        class Bytes {
            data: ValueArray<byte> = new ValueArray<byte>(1);
            load(): ValueArray<byte> { return this.data; }
        }
        function fromField(cell: Cell<string>): string { return cell.value; }
        function fromGetter(cell: Cell<string>): string { return cell.current; }
        function store(cell: Cell<int>, value: int): void { cell.value = value; }
    )", [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();

    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto name = function->Id()->Name();
        if (name == "load") {
            ASSERT_NE(ReturnedValue(*body), nullptr);
            auto *read = ReturnedValue(*body)->GetIf<tir::Field>();
            ASSERT_NE(read, nullptr);
            EXPECT_EQ(read->type, tir::FieldStorage(read->variable)->TsType());
        } else if (name == "fromField") {
            ASSERT_NE(ReturnedValue(*body), nullptr);
            auto *read = ReturnedValue(*body)->GetIf<tir::Field>();
            ASSERT_NE(read, nullptr);
            EXPECT_TRUE(read->type->IsStringType());
            EXPECT_TRUE(tir::FieldStorage(read->variable)->TsType()->IsTypeParameter());
            ASSERT_NE(read->layout, nullptr);
            ASSERT_TRUE(read->guard);
            EXPECT_EQ(read->guard->target, read->type);
            auto copy = body->code;
            auto &result = std::get<tir::Return>(copy.statements.back()).value;
            tir::ValueBuilder values(context, result->origin);
            auto field = *read;
            field.guard = nullptr;
            result = values.CreateFieldRead(field);
            EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
            field = *read;
            auto *layout = context->Allocator()->New<tir::FieldLayout>(*read->layout);
            layout->name = "other";
            field.layout = layout;
            result = values.CreateFieldRead(field);
            EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
            result = values.CreateUninitializedReference(read->type);
            EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
        } else if (name == "fromGetter") {
            ASSERT_NE(ReturnedValue(*body), nullptr);
            auto *call = ReturnedValue(*body)->GetIf<tir::Call>();
            ASSERT_NE(call, nullptr);
            EXPECT_EQ(call->site.kind, tir::CallSite::Kind::VIRTUAL);
            EXPECT_TRUE(call->site.target->Function()->IsGetter());
        } else if (name == "store") {
            ASSERT_EQ(body->code.statements.size(), 1U);
            auto const &statement = std::get<tir::Evaluate>(body->code.statements.front());
            auto const *field = statement.FieldDestination();
            ASSERT_NE(field, nullptr);
            EXPECT_TRUE(tir::FieldStorage(field->variable)->TsType()->IsTypeParameter());
            EXPECT_TRUE(statement.value->Type()->IsReferenceType());
        } else {
            continue;
        }
        ++seen;
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
    }
    EXPECT_EQ(seen, 4U);
}

TEST_F(GlobalObjectTypeTest, TypedStaticReadsCheckInitializationAtTheUseSite)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("static_read.ets", R"(
        class Cell { text: string = "ready"; }
        class Holder { static cell: Cell = new Cell(); }
        function direct(): Cell { return Holder.cell; }
        function discard(): void { Holder.cell; }
        function nested(): string { return Holder.cell.text; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto name = function->Id()->Name();
        if (name != "direct" && name != "discard" && name != "nested") {
            continue;
        }
        ++seen;
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *read =
            name == "discard" ? std::get<tir::Evaluate>(body->code.statements.front()).value : ReturnedValue(*body);
        ASSERT_NE(read, nullptr);
        if (name == "nested") {
            ASSERT_TRUE(read->Is<tir::Field>());
            read = read->As<tir::Field>().receiver;
            ASSERT_NE(read, nullptr);
        }
        auto *field = read->GetIf<tir::Field>();
        ASSERT_NE(field, nullptr);
        EXPECT_EQ(field->receiver, nullptr);
        EXPECT_EQ(field->readCheck,
                  name == "nested" ? tir::Field::ReadCheck::NONE : tir::Field::ReadCheck::STATIC_INITIALIZATION);
        if (name == "discard") {
            auto stripped = *field;
            stripped.readCheck = tir::Field::ReadCheck::NONE;
            auto copy = body->code;
            std::get<tir::Evaluate>(copy.statements.front()).value =
                tir::ValueBuilder(context, read->origin).CreateFieldRead(stripped);
            EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
        }
    }
    EXPECT_EQ(seen, 3U);
}

TEST_F(GlobalObjectTypeTest, TypedStaticFieldsUseTheirDefiningStorageWithoutAReceiver)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("static_fields.ets", R"(
        enum Mode { Fixed, Stretched }
        class Cell {
            static slot: long = 0;
            value: long = 1;
        }
        type Alias = Cell;
        function inspect(cell: Cell): long {
            Mode.Stretched;
            return cell.value;
        }
        function store(cell: Cell, value: int): void { Alias.slot = value; }
    )", [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();

    auto *relation = Checker()->Relation();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto name = function->Id()->Name();
        if (name == "inspect") {
            ASSERT_TRUE(tir::VerifyBody(relation, function, *body));
            auto malformed = body->code;
            auto &statement = std::get<tir::Evaluate>(malformed.statements.front());
            auto *enumValue = statement.value;
            auto field = enumValue->As<tir::Field>();
            EXPECT_EQ(field.receiver, nullptr);
            EXPECT_EQ(field.variable, enumValue->origin->AsMemberExpression()->PropVar());
            ASSERT_NE(tir::FieldStorage(field.variable), nullptr);
            EXPECT_TRUE(tir::FieldStorage(field.variable)->HasAnyModifier(ir::ModifierFlags::STATIC));
            field.type = Checker()->GlobalBuiltinStringType();
            statement.value = tir::ValueBuilder(context, enumValue->origin).CreateFieldRead(field);
            EXPECT_FALSE(tir::VerifyBody(relation, function, malformed));
            statement.value = enumValue;

            auto &ret = std::get<tir::Return>(malformed.statements.back());
            auto instance = ret.value->As<tir::Field>();
            ASSERT_NE(instance.receiver, nullptr);
            instance.receiver = nullptr;
            ret.value = tir::ValueBuilder(context, ret.value->origin).CreateFieldRead(instance);
            EXPECT_FALSE(tir::VerifyBody(relation, function, malformed));
        } else if (name == "store") {
            ASSERT_TRUE(tir::VerifyBody(relation, function, *body));
            auto malformed = body->code;
            auto &statement = std::get<tir::Evaluate>(malformed.statements.front());
            auto field = *statement.FieldDestination();
            EXPECT_EQ(field.receiver, nullptr);
            EXPECT_TRUE(statement.value->Type()->IsLongType());
            auto *parameter = checker::GetParameterBinding(function->Signature()->Params().front());
            ASSERT_NE(parameter, nullptr);
            auto const *storage = tir::FieldStorage(field.variable);
            ASSERT_NE(storage, nullptr);
            EXPECT_EQ(storage->Parent(), parameter->TsType()->AsObjectType()->GetDeclNode());
            field.receiver = tir::ValueBuilder(context, statement.value->origin).CreateRead(parameter);
            statement.destination = &field;
            EXPECT_FALSE(tir::VerifyBody(relation, function, malformed));
        } else {
            continue;
        }
        ++seen;
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedGlobalIdentifiersKeepTheSelectedStorageAndGetter)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("global_identifiers.ets", R"(
        let stored: int = 17;
        get current(): int { return stored; }
        function inspect(parameter: int): void {
            stored;
            current;
            parameter;
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    auto found = std::find_if(context->bodies.begin(), context->bodies.end(),
                              [](auto const &entry) { return entry.first->Id()->Name() == "inspect"; });
    ASSERT_NE(found, context->bodies.end());
    auto const &[function, body] = *found;
    ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
    ASSERT_EQ(body->code.statements.size(), 3U);
    auto *read = std::get<tir::Evaluate>(body->code.statements[0]).value;
    auto *field = read->GetIf<tir::Field>();
    ASSERT_NE(field, nullptr);
    EXPECT_EQ(field->receiver, nullptr);
    EXPECT_EQ(field->variable, read->origin->AsIdentifier()->Variable());
    ASSERT_NE(tir::FieldStorage(field->variable), nullptr);
    EXPECT_EQ(tir::FieldStorage(field->variable)->Parent(), Program()->GlobalClass());
    auto *access = std::get<tir::Evaluate>(body->code.statements[1]).value;
    auto *call = access->GetIf<tir::Call>();
    ASSERT_NE(call, nullptr);
    EXPECT_EQ(call->site.kind, tir::CallSite::Kind::STATIC);
    EXPECT_EQ(call->site.target->Function(), access->origin->AsIdentifier()->Accessors()->Getter()->Function());
    EXPECT_TRUE(call->inputs.empty());
    auto *parameter = std::get<tir::Evaluate>(body->code.statements[2]).value;
    auto *local = parameter->GetIf<tir::LocalRead>();
    ASSERT_NE(local, nullptr);
    EXPECT_EQ(local->variable, checker::GetParameterBinding(function->Signature()->Params().front()));

    // New reads occupy just their own payload, even when the same body has larger operations.
    auto before = context->allocatedValues;
    auto *copy = tir::ValueBuilder(context, parameter->origin).CreateRead(local->variable);
    EXPECT_EQ(context->allocatedValues.count, before.count + 1U);
    EXPECT_LT(context->allocatedValues.used - before.used, sizeof(tir::Value) + sizeof(tir::Call));
    EXPECT_EQ(copy->Type(), parameter->Type());
    EXPECT_EQ(copy->GetIf<tir::Call>(), nullptr);
    EXPECT_EQ(copy->As<tir::LocalRead>().variable, local->variable);
}

TEST_F(GlobalObjectTypeTest, LiftedLambdaReadsItsCaptureAndParameterFromDistinctSlots)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("lift.ets", R"(
        function add(offset: int): (n: int) => int {
            return (n: int): int => offset + n;
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        auto const &slots = function->Scope()->ParamScope()->Params();
        if (slots.size() != 2U || function->Signature()->Owner()->GetDeclNode() != Program()->GlobalClass() ||
            !function->HasAnyModifier(ir::ModifierFlags::STATIC)) {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        ASSERT_EQ(body->code.statements.size(), 1U);
        auto const *result = std::get_if<tir::Return>(&body->code.statements.front());
        ASSERT_NE(result, nullptr);
        auto *sum = result->value->GetIf<tir::Arithmetic>();
        ASSERT_NE(sum, nullptr);
        EXPECT_EQ(sum->left->As<tir::LocalRead>().variable, slots.front());
        EXPECT_EQ(sum->right->As<tir::LocalRead>().variable, slots.back());
        return;
    }
    FAIL() << "Missing lifted lambda body";
}

TEST_F(GlobalObjectTypeTest, AppliedResultStillNeedsTheDeclarationGuard)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("guard.ets", R"(
        class Box<T> {
            value: T;
            constructor(value: T) { this.value = value; }
            read(): T { return this.value; }
        }
        function discard(box: Box<string>): void { box.read(); }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "discard") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto code = body->code;
        auto &eval = std::get<tir::Evaluate>(code.statements.front());
        ASSERT_TRUE(eval.value->Is<tir::Call>());
        auto call = eval.value->As<tir::Call>();
        ASSERT_TRUE(call.site.result->IsStringType());
        ASSERT_EQ(call.site.result, call.site.target->ReturnType());
        ASSERT_NE(call.site.guard, nullptr);
        call.site.guard = nullptr;
        eval.value = tir::ValueBuilder(context, eval.value->origin).CreateCall(call.site, std::move(call.inputs));
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, code));
        return;
    }
    FAIL() << "Missing generic method call";
}

TEST_F(GlobalObjectTypeTest, TypedCallbackChecksTheResultEvenWhenDiscarded)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("invoke.ets", R"(
        function discard(callback: (text: string, count?: int) => string, text: string): void {
            callback(text);
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "discard") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        ASSERT_EQ(body->code.statements.size(), 1U);
        auto *result = std::get<tir::Evaluate>(body->code.statements.front()).value;
        auto *guard = result->GetIf<tir::Cast>();
        ASSERT_NE(guard, nullptr);
        EXPECT_TRUE(guard->type->IsStringType());
        auto *call = guard->operand->GetIf<tir::Call>();
        ASSERT_NE(call, nullptr);
        EXPECT_EQ(call->site.kind, tir::CallSite::Kind::VIRTUAL);
        EXPECT_TRUE(call->site.target->ReturnType()->IsAnyType());
        ASSERT_EQ(call->inputs.size(), 3U);
        EXPECT_TRUE(call->inputs.back()->Type()->IsUndefinedType());
        return;
    }
    FAIL() << "Missing typed callback invocation";
}

TEST_F(GlobalObjectTypeTest, TypedCallsDistinguishOmittedAndExplicitUndefined)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("omitted.ets", R"(
        function keep<T>(value: T): T { return value; }
        class Base {
            read(value: int, callback: (value: int) => int = (value: int): int => value): int {
                return callback(value);
            }
        }
        class Child extends Base {
            throughSuper(value: int): int { return super.read(value); }
        }
        function throughVirtual(receiver: Base, value: int): int { return receiver.read(value); }
        function throughLiteral(receiver: Base): int { return receiver.read(1, undefined); }
        function throughExplicit(receiver: Base, value: int, absent: undefined): int {
            return receiver.read(value, keep<undefined>(absent));
        }
    )", [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();

    size_t calls = 0;
    for (auto const &[function, body] : context->bodies) {
        auto const name = function->Id()->Name();
        if (name != "throughSuper" && name != "throughVirtual" && name != "throughExplicit" && name != "throughLiteral") {
            continue;
        }
        ++calls;
        ASSERT_NE(ReturnedValue(*body), nullptr);
        auto *call = ReturnedValue(*body)->GetIf<tir::Call>();
        ASSERT_NE(call, nullptr);
        auto const kind = name == "throughSuper" ? tir::CallSite::Kind::DIRECT : tir::CallSite::Kind::VIRTUAL;
        EXPECT_EQ(call->site.kind, kind);
        EXPECT_EQ(call->site.ParameterCount(), 2U);
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));

        bool const explicitArgument = name == "throughExplicit" || name == "throughLiteral";
        EXPECT_EQ(ReturnedValue(*body)->origin->AsCallExpression()->Arguments().size(), explicitArgument ? 2U : 1U);
        ASSERT_EQ(call->inputs.size(), explicitArgument ? 3U : 2U);
        if (explicitArgument) {
            auto const &input = *call->inputs.back();
            if (name == "throughLiteral") {
                ASSERT_TRUE(input.Is<tir::Constant>());
                EXPECT_TRUE(call->inputs[1]->Is<tir::Constant>());
            } else {
                EXPECT_TRUE(input.Is<tir::Call>());
            }
            EXPECT_TRUE(input.Type()->IsUndefinedType());
        }
    }
    EXPECT_EQ(calls, 4U);
}

TEST_F(GlobalObjectTypeTest, TypedOptionalChainReadsOneScopedReceiver)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("chain.ets", R"(
        class Cell { value: int = 1; }
        function load(cell: Cell | null | undefined): Cell | null | undefined { return cell; }
        function read(cell: Cell | null | undefined): int | undefined { return load(cell)?.value; }
        function notify(cb: ((n: int) => void) | undefined): void { cb?.(3); }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto name = function->Id()->Name();
        if (name != "read" && name != "notify") {
            continue;
        }
        ++seen;
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *value =
            name == "read" ? ReturnedValue(*body) : std::get<tir::Evaluate>(body->code.statements.front()).value;
        ASSERT_NE(value, nullptr);
        auto *sequence = value->GetIf<tir::Sequence>();
        ASSERT_NE(sequence, nullptr);
        ASSERT_EQ(sequence->code.statements.size(), 1U);
        auto *receiver = std::get<varbinder::LocalVariable *>(
            std::get<tir::Evaluate>(sequence->code.statements.front()).destination);
        EXPECT_EQ(receiver->GetScope(), sequence->code.scope);
        auto const &choice = sequence->result->As<tir::Conditional>();
        auto const &test = std::get<tir::Comparison>(choice.condition.operation);
        EXPECT_EQ(test.op, lexer::TokenType::PUNCTUATOR_EQUAL);
        EXPECT_EQ(test.left->As<tir::LocalRead>().variable, receiver);
        EXPECT_TRUE(test.right->Type()->IsNullType());
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedNonNullPreservesTheCheckedOperand)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("assertion.ets", R"(
        function source(s: string | null | undefined): string | null | undefined { return s; }
        function read(s: string | null | undefined): string { return source(s)!; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "read") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = std::get<tir::Return>(body->code.statements.back()).value;
        auto const &check = result->As<tir::NonNull>();
        EXPECT_TRUE(check.operand->Is<tir::Call>());
        EXPECT_FALSE(Checker()->Relation()->IsDisjointFromNullish(check.operand->Type()));
        EXPECT_TRUE(Checker()->Relation()->IsDisjointFromNullish(check.type));
        return;
    }
    FAIL() << "Missing typed body for read";
}

TEST_F(GlobalObjectTypeTest, TypedCoalescingTestsAndReturnsTheSameValue)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("coalesce.ets", R"(
        function source(s: string | null | undefined): string | null | undefined { return s; }
        function choose(s: string | null | undefined): string { return source(s) ?? "fallback"; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "choose") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto const &sequence = ReturnedValue(*body)->As<tir::Sequence>();
        ASSERT_EQ(sequence.code.statements.size(), 1U);
        auto const &save = std::get<tir::Evaluate>(sequence.code.statements.front());
        EXPECT_TRUE(save.value->Is<tir::Call>());
        auto *slot = std::get<varbinder::LocalVariable *>(save.destination);
        auto const &choice = sequence.result->As<tir::Conditional>();
        auto const &test = std::get<tir::Condition::Predicate>(choice.condition.operation);
        EXPECT_EQ(test.kind, tir::Condition::Kind::IS_NOT_NULLISH);
        EXPECT_EQ(test.operand->As<tir::LocalRead>().variable, slot);
        EXPECT_EQ(choice.consequent->As<tir::LocalRead>().variable, slot);
        return;
    }
    FAIL() << "Missing typed body for choose";
}

TEST_F(GlobalObjectTypeTest, TypedConditionalVerifiesPredicatesAndResultSlots)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("typed_conditionals.ets", R"(
        function truthy(value: Any): int { return value ? 1 : 0; }
        function choose(flag: boolean, left: int, right: int): int {
            return flag ? left : right;
        }
        function fallback(): int { return 73; }
        function defaulted(value: int = fallback()): int { return value; }
        type Callback = (value: int) => int;
        function makeCallback(): Callback { return (value: int): int => value; }
        function callbackDefault(callback: Callback = makeCallback()): Callback { return callback; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();

    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto const name = function->Id()->Name();
        if (name != "truthy" && name != "choose" && name != "defaulted" && name != "callbackDefault") {
            continue;
        }
        ++seen;
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        if (name != "truthy" && name != "choose") {
            ASSERT_EQ(body->code.statements.size(), 2U);
            auto *value = std::get<tir::Evaluate>(body->code.statements.front()).value;
            auto *conditional = value->GetIf<tir::Conditional>();
            ASSERT_NE(conditional, nullptr);
            auto const *test = std::get_if<tir::Comparison>(&conditional->condition.operation);
            ASSERT_NE(test, nullptr);
            EXPECT_EQ(test->op, lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL);
            EXPECT_TRUE(test->left->Type()->IsReferenceType());
            EXPECT_TRUE(test->right->Type()->IsUndefinedType());
            if (name == "callbackDefault") {
                EXPECT_TRUE(conditional->consequent->Type()->IsArrowType());
                EXPECT_TRUE(conditional->alternate->Type()->IsArrowType());
                continue;
            }

            EXPECT_TRUE(conditional->consequent->Type()->IsIntType());
            EXPECT_TRUE(conditional->alternate->Type()->IsIntType());

            auto *unbox = conditional->consequent->GetIf<tir::Call>();
            ASSERT_NE(unbox, nullptr);
            ASSERT_EQ(unbox->inputs.size(), 1U);
            auto *refined = unbox->inputs.front()->GetIf<tir::LocalRead>();
            ASSERT_NE(refined, nullptr);
            ASSERT_NE(refined->refinement, nullptr);
            EXPECT_TRUE(refined->refinement->IsObjectType());
            EXPECT_NE(refined->refinement, refined->variable->TsType());
            EXPECT_TRUE(refined->guard);
            continue;
        }

        ASSERT_NE(ReturnedValue(*body), nullptr);
        auto malformed = body->code;
        ASSERT_TRUE(ReturnedValue(*body)->Is<tir::Conditional>());
        auto conditional = ReturnedValue(*body)->As<tir::Conditional>();
        auto *predicate = std::get_if<tir::Condition::Predicate>(&conditional.condition.operation);
        ASSERT_NE(predicate, nullptr);
        ASSERT_EQ(predicate->kind, tir::Condition::Kind::TRUTHY);
        if (name == "truthy") {
            EXPECT_TRUE(predicate->operand->Type()->IsReferenceType());
            continue;
        }
        EXPECT_TRUE(predicate->operand->Type()->IsBooleanType());
        EXPECT_TRUE(conditional.type->IsIntType());
        auto verify = [&, owner = function, origin = ReturnedValue(*body)->origin] {
            auto &ret = std::get<tir::Return>(malformed.statements.back());
            ret.value = tir::ValueBuilder(context, origin)
                            .CreateConditional(conditional.condition, conditional.consequent, conditional.alternate,
                                               conditional.type);
            return tir::VerifyBody(Checker()->Relation(), owner, malformed);
        };

        predicate->kind = tir::Condition::Kind::IS_NOT_NULLISH;
        EXPECT_FALSE(verify());
        predicate->kind = tir::Condition::Kind::TRUTHY;

        auto *consequent = conditional.consequent;
        conditional.consequent = predicate->operand;
        EXPECT_FALSE(verify());
        conditional.consequent = consequent;

        auto *read = predicate->operand->GetIf<tir::LocalRead>();
        auto *intRead = consequent->GetIf<tir::LocalRead>();
        ASSERT_NE(read, nullptr);
        ASSERT_NE(intRead, nullptr);
        auto *operand = predicate->operand;
        predicate->operand = tir::ValueBuilder(context, operand->origin).CreateRead(intRead->variable, operand->Type());
        EXPECT_FALSE(verify());
    }
    EXPECT_EQ(seen, 4U);
}

TEST_F(GlobalObjectTypeTest, TypedArraysKeepPhysicalReadSlots)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("array_access.ets", R"(
        function item<T>(array: FixedArray<T>, index: byte): T { return array[index]; }
        function size<T extends FixedArray<Int>>(array: T): int { return array.length; }
        function discard(array: FixedArray<Int>, index: int): void { array[index]; }
        function value(array: ValueArray<char>, index: short): char { return array[index]; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto const name = function->Id()->Name();
        if (name != "item" && name != "size" && name != "discard" && name != "value") {
            continue;
        }
        ++seen;
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto copy = body->code;
        auto &statement = copy.statements.front();
        auto &operand =
            name == "discard" ? std::get<tir::Evaluate>(statement).value : std::get<tir::Return>(statement).value;
        ASSERT_NE(operand, nullptr);
        ASSERT_TRUE(operand->Is<tir::ArrayAccess>());
        auto array = operand->As<tir::ArrayAccess>();
        EXPECT_TRUE(array.arrayType->IsArrayType());
        if (name == "size") {
            EXPECT_TRUE(std::holds_alternative<tir::ArrayAccess::Length>(array.operation));
            continue;
        }
        auto *read = std::get_if<tir::ArrayAccess::Element>(&array.operation);
        ASSERT_NE(read, nullptr);
        ASSERT_NE(read->index, nullptr);
        if (name == "item") {
            EXPECT_TRUE(array.type->IsTypeParameter());
            EXPECT_TRUE(read->index->Type()->IsByteType());
        } else if (name == "value") {
            EXPECT_TRUE(array.type->IsCharType());
            EXPECT_TRUE(read->index->Type()->IsShortType());
        } else {
            EXPECT_TRUE(array.type->IsReferenceType());
            EXPECT_TRUE(read->index->Type()->IsIntType());
        }
        tir::ValueBuilder values(context, operand->origin);
        auto checks = read->checks;
        tir::ReferenceGuard extra {Checker()->GlobalAnyType(), array.type, array.type, nullptr, false, false};
        read->checks.guard = checks.guard == nullptr ? &extra : nullptr;
        operand = values.CreateArrayAccess(array);
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
        read->checks = checks;
        read->checks.checkUndefined = !checks.checkUndefined;
        operand = values.CreateArrayAccess(array);
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
        read->checks = checks;
        read->index = values.CreateBoolean(true);
        operand = values.CreateArrayAccess(array);
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
    }
    EXPECT_EQ(seen, 4U);
}

TEST_F(GlobalObjectTypeTest, ErasedArrayReadsKeepTheirGuardThroughSpread)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("recursive.ets", R"(
        type Item = string | FixedArray<Item>;
        function discard(items: FixedArray<Item>): void { items[0]; }
        function count(...values: FixedArray<Object>): int { return values.length; }
        function spread(items: FixedArray<Item>): int { return count(...items); }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto name = function->Id()->Name();
        if (name != "discard" && name != "spread") {
            continue;
        }
        ++seen;
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto copy = body->code;
        if (name == "discard") {
            auto &value = std::get<tir::Evaluate>(copy.statements.front()).value;
            ASSERT_TRUE(value->Is<tir::ArrayAccess>());
            auto array = value->As<tir::ArrayAccess>();
            auto &read = std::get<tir::ArrayAccess::Element>(array.operation);
            ASSERT_NE(read.checks.guard, nullptr);
            ASSERT_EQ(read.checks.guard->source, Checker()->GlobalAnyType());
            read.checks.guard = nullptr;
            value = tir::ValueBuilder(context, value->origin).CreateArrayAccess(array);
        } else {
            auto &value = std::get<tir::Return>(copy.statements.back()).value;
            ASSERT_TRUE(value->Is<tir::Call>());
            auto call = value->As<tir::Call>();
            ASSERT_EQ(call.inputs.size(), 1U);
            ASSERT_TRUE(call.inputs[0]->Is<tir::ArrayCopy>());
            auto array = call.inputs[0]->As<tir::ArrayCopy>();
            ASSERT_NE(array.checks.guard, nullptr);
            ASSERT_EQ(array.checks.guard->source, Checker()->GlobalAnyType());
            array.checks.guard = nullptr;
            call.inputs[0] = tir::ValueBuilder(context, call.inputs[0]->origin).CreateArrayCopy(array);
            value = tir::ValueBuilder(context, value->origin).CreateCall(call.site, std::move(call.inputs));
        }
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedArrayCopyVerifiesTheInputElementAndDestinationStorage)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("rest_array.ets", R"(
        function keep(...values: FixedArray<string>): FixedArray<string> { return values; }
        function reference(): (...values: FixedArray<string>) => FixedArray<string> { return keep; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "invoke") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto *target = result->GetIf<tir::Call>();
        ASSERT_NE(target, nullptr);
        ASSERT_EQ(target->inputs.size(), 1U);
        ASSERT_TRUE(target->inputs[0]->Is<tir::ArrayCopy>());
        auto rest = target->inputs[0]->As<tir::ArrayCopy>();
        EXPECT_TRUE(rest.element->TsType()->IsAnyType());
        auto verify = [&, owner = function, code = &body->code] {
            auto inputs = target->inputs;
            inputs[0] = tir::ValueBuilder(context, inputs[0]->origin).CreateArrayCopy(rest);
            auto *ret = tir::ValueBuilder(context, result->origin).CreateCall(target->site, std::move(inputs));
            auto copy = *code;
            std::get<tir::Return>(copy.statements.back()).value = ret;
            return tir::VerifyBody(Checker()->Relation(), owner, copy);
        };
        EXPECT_TRUE(verify());
        auto *input = rest.input;
        rest.input = target->inputs[0];
        EXPECT_FALSE(verify());
        rest.input = input;
        rest.type = Checker()->GlobalObjectType();
        EXPECT_FALSE(verify());
        return;
    }
    FAIL() << "Missing typed invoke body for keep";
}

TEST_F(GlobalObjectTypeTest, TypedConstructorsInitializeFieldsAfterSuperExactlyOnce)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("constructors.ets", R"(
        class Parent { constructor(n: int) {} }
        class Child extends Parent {
            x: int = 1;
            y: string | undefined;
            constructor(n: int) { super(n); this.x = n; }
            constructor() { this(3); }
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        if (!function->IsConstructor() || function->Signature()->Owner()->Name() != "Child") {
            continue;
        }
        ++seen;
        auto *relation = Checker()->Relation();
        ASSERT_TRUE(tir::VerifyBody(relation, function, *body));
        auto copy = body->code;
        auto &steps = copy.statements;
        if (function->Signature()->ArgCount() == 0U) {
            ASSERT_EQ(steps.size(), 1U);
            steps.clear();
        } else {
            ASSERT_EQ(steps.size(), 4U);
            ASSERT_NE(std::get<tir::InitializeField>(steps[1]).value, nullptr);
            auto *defaultValue = std::get<tir::InitializeField>(steps[2]).value;
            ASSERT_NE(defaultValue, nullptr);
            EXPECT_TRUE(defaultValue->Is<tir::Constant>());
            EXPECT_TRUE(defaultValue->Type()->IsUndefinedType());
            std::swap(steps[1], steps[2]);
            EXPECT_FALSE(tir::VerifyBody(relation, function, copy));
            std::swap(steps[1], steps[2]);
            steps.erase(steps.begin() + 1);
        }
        EXPECT_FALSE(tir::VerifyBody(relation, function, copy));
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedConstructionAndThrowKeepPhysicalContracts)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("typed_construction.ets", R"(
        class Payload<T> {
            constructor(value: T, label?: string) {}
        }
        function allocate<T>(value: T): void { new Payload<T>(value); }
        function raise(message: string): never { throw new RangeError(message); }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto const name = function->Id()->Name();
        if (name != "allocate" && name != "raise") {
            continue;
        }
        ++seen;
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto copy = body->code;
        ASSERT_EQ(copy.statements.size(), 1U);
        auto &statement = copy.statements.front();
        if (name == "allocate") {
            auto &eval = std::get<tir::Evaluate>(statement);
            ASSERT_TRUE(eval.value->Is<tir::Call>());
            auto call = eval.value->As<tir::Call>();
            EXPECT_EQ(call.site.kind, tir::CallSite::Kind::CONSTRUCT);
            EXPECT_TRUE(call.site.target->Function()->IsConstructor());
            EXPECT_EQ(call.site.target->ArgCount(), 2U);
            EXPECT_EQ(call.inputs.size(), 1U);
            call.site.result = Checker()->GlobalObjectType();
            eval.value = tir::ValueBuilder(context, eval.value->origin).CreateCall(call.site, std::move(call.inputs));
            EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
            continue;
        }
        auto &thrown = std::get<tir::Throw>(statement);
        EXPECT_FALSE(copy.FallsThrough());
        ASSERT_NE(thrown.value, nullptr);
        auto *call = thrown.value->GetIf<tir::Call>();
        ASSERT_NE(call, nullptr);
        EXPECT_EQ(call->site.kind, tir::CallSite::Kind::CONSTRUCT);
        EXPECT_EQ(call->site.target->ArgCount(), 2U);
        EXPECT_EQ(call->inputs.size(), 1U);
        thrown.value = tir::ValueBuilder(context, thrown.origin).CreateInt32(1);
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedSwitchPreservesSearchOrderAndTargets)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("switch.ets", R"(
        function select(tag: long, key: double): int {
            switch (tag) {
                case key: return 1;
                default: return 2;
                case "other": return 3;
            }
        }
        function exitCase(tag: int): int {
            switch (tag) {
                case 0: break;
                default: return 2;
            }
            return 1;
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();

    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto name = function->Id()->Name();
        if (name != "select" && name != "exitCase") {
            continue;
        }
        ++seen;
        auto *relation = Checker()->Relation();
        ASSERT_TRUE(tir::VerifyBody(relation, function, *body));
        auto copy = body->code;
        auto selection = *std::get<tir::Switch const *>(copy.statements.front());
        copy.statements.front() = &selection;
        auto &cases = selection.cases;
        ASSERT_TRUE(selection.exhaustive);
        if (name == "select") {
            ASSERT_EQ(cases.size(), 3U);
            EXPECT_FALSE(selection.FallsThrough());
            auto const &numeric = std::get<tir::Comparison>(cases[0].miss->operation);
            EXPECT_TRUE(numeric.left->Type()->IsLongType());
            EXPECT_TRUE(numeric.type->IsDoubleType());
            EXPECT_FALSE(cases[1].miss.has_value());
            EXPECT_TRUE(std::get<tir::Comparison>(cases[2].miss->operation).type->IsReferenceType());
            cases[2].miss.reset();
            EXPECT_FALSE(tir::VerifyBody(relation, function, copy));
        } else {
            EXPECT_TRUE(selection.FallsThrough());
            auto &jump = std::get<tir::Jump>(cases.front().body.statements.front());
            EXPECT_EQ(jump.target, selection.target);
            jump.kind = tir::Jump::Kind::CONTINUE;
            EXPECT_FALSE(tir::VerifyBody(relation, function, copy));
        }
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedLoopExitsRequireAnEnclosingTarget)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("loops.ets", R"(
        function count(n: int): int {
            let sum = 0;
            for (let i = 0; i < n; ++i) { sum = sum + i; }
            return sum;
        }
        function run(test: boolean, repeat: boolean): int {
            outer: while (test) {
                do {
                    if (repeat) { continue outer; }
                    break;
                } while (test);
                break outer;
            }
            return 0;
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() == "count") {
            ++seen;
            ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
            auto *region = std::get<tir::Block const *>(body->code.statements.at(1));
            auto *loop = std::get<tir::Loop const *>(region->statements.back());
            ASSERT_NE(loop->update, nullptr);
            EXPECT_TRUE(loop->condition.has_value());
        }
        if (function->Id()->Name() != "run") {
            continue;
        }
        auto *relation = Checker()->Relation();
        ASSERT_TRUE(tir::VerifyBody(relation, function, *body));
        auto copy = body->code;
        auto label = *std::get<tir::Labelled const *>(copy.statements.front());
        copy.statements.front() = &label;
        auto outer = *std::get<tir::Loop const *>(label.body.statements.front());
        label.body.statements.front() = &outer;
        auto *inner = std::get<tir::Loop const *>(outer.body.statements.front());
        EXPECT_EQ(outer.test, tir::Loop::Test::BEFORE_BODY);
        EXPECT_EQ(inner->test, tir::Loop::Test::AFTER_BODY);
        auto *branch = std::get<tir::If const *>(inner->body.statements.front());
        auto const &next = std::get<tir::Jump>(branch->consequent.statements.front());
        EXPECT_EQ(next.kind, tir::Jump::Kind::CONTINUE);
        EXPECT_EQ(next.target, outer.target);
        EXPECT_EQ(std::get<tir::Jump>(inner->body.statements.back()).target, inner->target);
        auto &exit = std::get<tir::Jump>(outer.body.statements.back());
        EXPECT_EQ(exit.target, label.target);
        label.origin = inner->origin;
        outer.origin = inner->origin;
        EXPECT_TRUE(tir::VerifyBody(relation, function, copy));
        auto *id = outer.target;
        outer.target = label.target;
        EXPECT_FALSE(tir::VerifyBody(relation, function, copy));
        outer.target = id;
        outer.hasBreak = true;
        EXPECT_FALSE(tir::VerifyBody(relation, function, copy));
        outer.hasBreak = false;
        exit.target = inner->target;
        EXPECT_FALSE(tir::VerifyBody(relation, function, copy));
        ++seen;
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedArrayAllocationChecksLengthAndFillStorage)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("allocation.ets", R"(
        function objects(n: int, i: int): FixedArray<int> { return new FixedArray<int>(n, i); }
        function values(n: short, i: long): ValueArray<long> { return new ValueArray<long>(n, i); }
        function matrix(n: int, row: FixedArray<int>): FixedArray<FixedArray<int>> {
            return new FixedArray<FixedArray<int>>(n, row);
        }
        function empty(n: int): FixedArray<string | undefined> { return new FixedArray<string | undefined>(n); }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto name = function->Id()->Name();
        if (name != "objects" && name != "values" && name != "empty" && name != "matrix") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *value = ReturnedValue(*body);
        ASSERT_NE(value, nullptr);
        auto *array = value->GetIf<tir::ArrayAllocation>();
        ASSERT_NE(array, nullptr) << name;
        checker::RuntimeTypeQuery query(Checker()->Types());
        EXPECT_EQ(query.Get(array->type).rank, name == "matrix" ? 2U : 1U);
        ASSERT_EQ(array->fill == nullptr, name == "empty");
        if (array->fill != nullptr) {
            EXPECT_EQ(array->fill->Type()->IsPrimitiveType(), name == "values");
            auto copy = body->code;
            auto &ret = std::get<tir::Return>(copy.statements.back());
            auto op = *array;
            op.fill = nullptr;
            tir::ValueBuilder values(context, value->origin);
            ret.value = values.CreateArray(op);
            EXPECT_EQ(tir::VerifyBody(Checker()->Relation(), function, copy), name == "values");
            op.fill = array->fill;
            op.length = array->fill;
            ret.value = values.CreateArray(op);
            EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
        }
        ++seen;
    }
    EXPECT_EQ(seen, 4U);
}

static_assert(std::is_const_v<decltype(tir::EntryLayout::leading)>);
static_assert(std::is_const_v<decltype(tir::Body::code)>);
static_assert(!std::is_copy_assignable_v<tir::Value>);
static_assert(!std::is_constructible_v<tir::Value, ir::AstNode const *, tir::Constant>);
static_assert(std::is_same_v<decltype(std::declval<tir::Value &>().GetIf<tir::Call>()), tir::Call const *>);
static_assert(std::is_same_v<decltype(std::declval<tir::Value &>().As<tir::Constant>()), tir::Constant const &>);
static_assert(std::is_same_v<decltype(public_lib::Context::pendingLiterals)::value_type, tir::Value const *>);

TEST_F(GlobalObjectTypeTest, ClosureLoweringPublishesMethodsAfterTypedConstruction)
{
    public_lib::Context *context = nullptr;
    ASSERT_TRUE(CheckSource("closure_phase.ets", R"(
        class Factory<T> {
            static one(): int { return 1; }
            read(value: T): () => T { return (): T => value; }
            constant(): () => int { return (): int => 2; }
            reference(): () => int { return Factory.one; }
        }
    )",
                            [&](public_lib::Context *ctx) { context = ctx; }));
    auto *checker = Checker();
    auto *owner = FindClassType(checker->Binder(), "Factory")->AsObjectType();
    auto *applied =
        checker::InstantiateType(
            checker, owner, ArenaVector<checker::Type *>({checker->GlobalBuiltinStringType()}, Allocator()->Adapter()),
            owner->GetDeclNode()->Start())
            ->AsObjectType();
    auto const &before = owner->StaticMethods(checker);
    auto const &specialized = applied->StaticMethods(checker);
    auto const count = before.size();
    auto const members = owner->GetDeclNode()->AsClassDefinition()->Body().size();
    context->state = public_lib::Stage::LOWERING;
    while (auto *phase = context->phaseManager->NextPhase()) {
        if (phase->Name() != "ClosureLowering") {
            ASSERT_TRUE(phase->Apply(context));
            continue;
        }
        EXPECT_EQ(owner->GetDeclNode()->AsClassDefinition()->Body().size(), members);
        EXPECT_EQ(&owner->StaticMethods(checker), &before);
        ASSERT_EQ(context->pendingClosures.size(), 3U);
        std::vector<tir::Value const *> allocations;
        std::vector<std::pair<ir::ScriptFunction *, tir::Body const *>> implementations;
        for (auto const &plan : context->pendingClosures) {
            ASSERT_TRUE(plan.allocation->Is<tir::ClosureAllocation>());
            EXPECT_EQ(context->loweredAllocations.count(plan.allocation), 0U);
            allocations.push_back(plan.allocation);
            if (auto *closure = std::get_if<compiler::DeferredClosure>(&plan.target)) {
                auto *function = closure->prepared.implementation;
                EXPECT_EQ(context->bodies.count(function), 0U);
                implementations.emplace_back(function, closure->body);
            }
        }
        ASSERT_TRUE(phase->Apply(context));
        EXPECT_TRUE(context->pendingClosures.empty());
        ASSERT_EQ(implementations.size(), 2U);
        for (auto [function, body] : implementations) {
            EXPECT_EQ(context->bodies.at(function), body);
        }
        for (auto *allocation : allocations) {
            EXPECT_TRUE(allocation->Is<tir::ClosureAllocation>());
            ASSERT_EQ(context->loweredAllocations.count(allocation), 1U);
            EXPECT_EQ(context->loweredAllocations.at(allocation)->As<tir::Call>().site.kind,
                      tir::CallSite::Kind::CONSTRUCT);
        }
        // A method reference reuses its target. Only the two arrows add entries.
        EXPECT_EQ(owner->StaticMethods(checker).size(), count + 2U);
        EXPECT_EQ(applied->StaticMethods(checker).size(), count + 2U);
        EXPECT_EQ(before.size(), count);
        EXPECT_EQ(specialized.size(), count);
        return;
    }
    FAIL() << "Missing closure lowering";
}

TEST_F(GlobalObjectTypeTest, UnboxingPreservesCheckedBodiesAndValueTypes)
{
    public_lib::Context *context = nullptr;
    ASSERT_TRUE(CheckSource("immutable.ets", R"(
        interface Box { readonly value: int; }
        function box(n: int): Box { return { value: n }; }
        function choose(flag: boolean, n: int): int {
            if (flag) { return n; }
            return 0;
        }
        function impossible(n: never): int { return 7; }
        function copy(source: Array<string>): FixedArray<string> { return [...source]; }
    )",
                            [&](public_lib::Context *ctx) { context = ctx; }));
    context->state = public_lib::Stage::LOWERING;
    while (auto *phase = context->phaseManager->NextPhase()) {
        ASSERT_TRUE(phase->Apply(context));
        if (phase->Name() == "BuildTypedBodies") {
            break;
        }
    }

    auto const checked = context->bodies;
    auto find = [&](std::string_view name) -> ir::ScriptFunction const * {
        for (auto const &[function, body] : checked) {
            if (function->Id() != nullptr && function->Id()->Name().Utf8() == name) {
                return function;
            }
        }
        return nullptr;
    };
    auto *choose = find("choose");
    auto *box = find("box");
    auto *impossible = find("impossible");
    auto *copy = find("copy");
    ASSERT_NE(choose, nullptr);
    ASSERT_NE(box, nullptr);
    ASSERT_NE(impossible, nullptr);
    ASSERT_NE(copy, nullptr);
    auto *spread = ReturnedValue(*checked.at(copy));
    ASSERT_NE(spread, nullptr);
    ASSERT_TRUE(spread->Is<tir::ArrayCopy>());
    auto *calls = spread->As<tir::ArrayCopy>().calls;
    ASSERT_NE(calls, nullptr);
    auto *length = calls->length.result;
    auto branch = [](tir::Body const *body) { return std::get<tir::If const *>(body->code.statements.front()); };
    auto read = [](tir::If const *test) { return std::get<tir::Return>(test->consequent.statements.back()).value; };
    auto *original = branch(checked.at(choose));
    auto *input = read(original);
    ASSERT_TRUE(input->Is<tir::LocalRead>());
    auto *type = input->Type();
    ASSERT_TRUE(type->IsObjectType());
    auto *literal = ReturnedValue(*checked.at(box));
    ASSERT_NE(literal, nullptr);
    ASSERT_EQ(context->pendingLiterals.size(), 1U);
    EXPECT_EQ(context->pendingLiterals.front(), literal);
    auto *constant = ReturnedValue(*checked.at(impossible));
    ASSERT_NE(constant, nullptr);

    while (auto *phase = context->phaseManager->NextPhase()) {
        ASSERT_TRUE(phase->Apply(context));
    }
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto *function : {choose, box, impossible, copy}) {
        auto *lowered = context->bodies.at(function);
        EXPECT_NE(lowered, checked.at(function));
        EXPECT_EQ(lowered->source, checked.at(function)->source);
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *lowered));
    }
    auto *physical = ReturnedValue(*context->bodies.at(copy));
    ASSERT_NE(physical, nullptr);
    ASSERT_TRUE(physical->Is<tir::ArrayCopy>());
    auto *loweredCalls = physical->As<tir::ArrayCopy>().calls;
    ASSERT_NE(loweredCalls, nullptr);
    EXPECT_NE(loweredCalls, calls);
    EXPECT_EQ(spread->As<tir::ArrayCopy>().calls, calls);
    EXPECT_EQ(calls->length.result, length);
    EXPECT_TRUE(loweredCalls->length.result->IsIntType());
    EXPECT_EQ(branch(checked.at(choose)), original);
    EXPECT_EQ(read(original), input);
    EXPECT_EQ(input->Type(), type);
    auto *lowered = branch(context->bodies.at(choose));
    EXPECT_NE(lowered, original);
    EXPECT_TRUE(read(lowered)->Type()->IsIntType());
    EXPECT_EQ(ReturnedValue(*checked.at(box)), literal);
    EXPECT_TRUE(literal->Is<tir::ObjectLiteral>());
    EXPECT_TRUE(context->pendingLiterals.empty());
    EXPECT_TRUE(ReturnedValue(*context->bodies.at(box))->Is<tir::Call>());
    EXPECT_EQ(ReturnedValue(*checked.at(impossible)), constant);
    auto const &entry = std::get<tir::Evaluate>(context->bodies.at(impossible)->code.statements.front());
    EXPECT_TRUE(entry.value->Is<tir::Trap>());
}

static void RejectBrokenResolution(GlobalObjectTypeTest *fixture, bool cycle)
{
    public_lib::Context *context = nullptr;
    ASSERT_TRUE(fixture->CheckSource("invalid_resolution.ets", R"(
        interface Box { readonly value: int; }
        function box(n: int): Box { return { value: n }; }
    )",
                                     [&](public_lib::Context *ctx) { context = ctx; }));
    context->state = public_lib::Stage::LOWERING;
    while (auto *phase = context->phaseManager->NextPhase()) {
        if (phase->Name() != "Unbox") {
            ASSERT_TRUE(phase->Apply(context));
            continue;
        }
        auto it = std::find_if(context->bodies.begin(), context->bodies.end(), [](auto const &entry) {
            tir::Value const *value = ReturnedValue(*entry.second);
            return value != nullptr && value->Is<tir::ObjectLiteral>();
        });
        ASSERT_NE(it, context->bodies.end());
        auto *function = it->first;
        auto *checked = it->second;
        auto *literal = ReturnedValue(*checked);
        ASSERT_EQ(context->loweredAllocations.erase(literal), 1U);
        if (cycle) {
            tir::Sequence indirect {context->Allocator()};
            indirect.result = literal;
            auto *replacement = tir::ValueBuilder(context, literal->origin).CreateSequence(std::move(indirect));
            tir::ResolveAllocation(context, *literal, replacement);
        }
        EXPECT_FALSE(phase->Apply(context));
        EXPECT_EQ(context->bodies.at(function), checked);
        ASSERT_TRUE(fixture->Checker()->IsAnyError());
        EXPECT_NE(fixture->GetAnyError().Message().find("typed allocation"), std::string::npos);
        return;
    }
    FAIL() << "Unboxing did not run";
}

TEST_F(GlobalObjectTypeTest, RejectsIndirectAllocationCyclesBeforePublication)
{
    RejectBrokenResolution(this, true);
}

TEST_F(GlobalObjectTypeTest, RejectsMissingAllocationsBeforePublication)
{
    RejectBrokenResolution(this, false);
}

TEST_F(GlobalObjectTypeTest, SharedLiteralClassHasAppliedConstructorAndField)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("typed_interface.ets", R"(
        interface Pair<T> { readonly first: T; second: T; }
        function pair(s: string): Pair<string> { return { first: s, second: s }; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "pair") {
            continue;
        }
        EXPECT_TRUE(context->pendingLiterals.empty());
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = std::get<tir::Return>(body->code.statements.back()).value;
        auto const &steps = result->As<tir::Sequence>().code.statements;
        ASSERT_EQ(steps.size(), 2U);
        auto const &ctor = std::get<tir::Evaluate>(steps.front()).value->As<tir::Call>();
        EXPECT_EQ(ctor.site.kind, tir::CallSite::Kind::CONSTRUCT);
        ASSERT_EQ(ctor.inputs.size(), 1U);
        EXPECT_TRUE(ctor.inputs[0]->Type()->IsStringType());
        auto const &field = *std::get<tir::Evaluate>(steps.back()).FieldDestination();
        EXPECT_EQ(field.variable->Name(), "second");
        EXPECT_TRUE(field.type->IsStringType());
        return;
    }
    FAIL() << "Missing typed interface literal";
}

TEST_F(GlobalObjectTypeTest, ObjectLiteralUsesCheckedInitializers)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("typed_initializer.ets", R"(
        class Parent<T> {
            field: T | undefined;
            set item(value: T) { this.field = value; }
        }
        class Child extends Parent<string> {}
        function create(s: string): Child { return {field: s, item: s}; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "create") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = std::get<tir::Return>(body->code.statements.back()).value;
        auto const &sequence = result->As<tir::Sequence>();
        ASSERT_EQ(sequence.code.statements.size(), 3U);
        EXPECT_TRUE(std::holds_alternative<varbinder::LocalVariable *>(
            std::get<tir::Evaluate>(sequence.code.statements[0]).destination));
        auto const &field = *std::get<tir::Evaluate>(sequence.code.statements[1]).FieldDestination();
        auto const &setter = std::get<tir::Evaluate>(sequence.code.statements[2]).value->As<tir::Call>();
        EXPECT_EQ(field.receiver, sequence.result);
        EXPECT_EQ(setter.inputs.front(), sequence.result);
        EXPECT_TRUE(setter.site.target->HasSignatureFlag(checker::SignatureFlags::SETTER));
        return;
    }
    FAIL() << "Missing typed object literal";
}

TEST_F(GlobalObjectTypeTest, TypedStoresReturnTheConvertedValue)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("typed_stores.ets", R"(
        class Sink {
            $_set(key: int, value: long): void {}
        }
        function indexed(s: Sink, n: int): long { return s[0] = n; }
        function primitive(xs: ValueArray<long>, n: int): long { return xs[0] = n; }
        function nominal(xs: Array<Object | undefined>, s: string): string { return xs[0] = s; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto name = function->Id()->Name();
        if (name != "indexed" && name != "primitive" && name != "nominal") {
            continue;
        }
        ++seen;
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body)) << name;
        auto copy = body->code;
        auto &result = std::get<tir::Return>(copy.statements.back());
        tir::ValueBuilder values(context, result.value->origin);
        if (name == "primitive") {
            ASSERT_TRUE(result.value->Is<tir::ArrayAccess>());
            auto access = result.value->As<tir::ArrayAccess>();
            auto &store = std::get<tir::ArrayAccess::Store>(access.operation);
            EXPECT_TRUE(store.value->Type()->IsLongType());
            store.value = store.index;
            result.value = values.CreateArrayAccess(access);
        } else {
            auto *call = result.value->GetIf<tir::Call>();
            ASSERT_NE(call, nullptr) << name;
            ASSERT_NE(call->site.assignmentType, nullptr);
            EXPECT_TRUE(call->site.result->IsVoidType());
            EXPECT_EQ(result.value->Type(), call->inputs.back()->Type());
            EXPECT_EQ(result.value->Type()->IsLongType(), name == "indexed");
            auto site = call->site;
            site.assignmentType = Checker()->GlobalIntType();
            auto inputs = call->inputs;
            result.value = values.CreateCall(site, std::move(inputs));
        }
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
    }
    EXPECT_EQ(seen, 3U);
}

TEST_F(GlobalObjectTypeTest, TypedArrayConstructionUsesElementStorage)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("typed_arrays.ets", R"(
        function values(i: int): ValueArray<int> { return [i]; }
        function collect(...xs: FixedArray<int>): FixedArray<int> { return xs; }
        function direct(i: int): FixedArray<int> { return collect(i); }
        function indirect(f: (...xs: ValueArray<int>) => int, i: int): int { return f(i); }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto name = function->Id()->Name();
        if (name != "values" && name != "direct" && name != "indirect") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *value = ReturnedValue(*body);
        ASSERT_NE(value, nullptr);
        if (name != "values") {
            if (name == "indirect") {
                auto *unbox = value->GetIf<tir::Call>();
                ASSERT_NE(unbox, nullptr);
                ASSERT_EQ(unbox->inputs.size(), 1U);
                auto *checked = unbox->inputs.front()->GetIf<tir::Cast>();
                ASSERT_NE(checked, nullptr);
                value = checked->operand;
            }
            auto *call = value->GetIf<tir::Call>();
            ASSERT_NE(call, nullptr);
            ASSERT_FALSE(call->inputs.empty());
            value = call->inputs.back();
        }
        auto *array = value->GetIf<tir::ArrayLiteral>();
        ASSERT_NE(array, nullptr) << name;
        ASSERT_EQ(array->elements.size(), 1U);
        auto *element = tir::ArrayElementType(Checker(), array->type);
        EXPECT_EQ(element->IsPrimitiveType(), name == "values");
        EXPECT_EQ(element->IsAnyType(), name == "indirect");
        EXPECT_EQ(array->elements.front()->Type()->IsPrimitiveType(), name == "values");
        ++seen;
    }
    EXPECT_EQ(seen, 3U);
}

TEST_F(GlobalObjectTypeTest, TypedUnsafeCallPacksOnceAndInvokesItsOwnAdapter)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("typed_unsafe_call.ets", R"(
        function run(): Any {
            const f = (a: int = 7, b: int = 8): int => a + b;
            return f.unsafeCall(2);
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "unsafeCall") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        ASSERT_EQ(body->code.statements.size(), 2U);
        auto const &init = std::get<tir::Evaluate>(body->code.statements.front());
        auto *local = std::get<varbinder::LocalVariable *>(init.destination);
        ASSERT_NE(local, nullptr);
        EXPECT_EQ(local->Declaration(), nullptr);
        auto *packed = init.value->GetIf<tir::Call>();
        ASSERT_NE(packed, nullptr);
        EXPECT_EQ(packed->site.kind, tir::CallSite::Kind::STATIC);
        EXPECT_EQ(packed->site.target->Function()->Id()->Name(), "packArguments");
        EXPECT_EQ(packed->inputs.size(), 4U);
        EXPECT_NE(local, packed->inputs.front()->As<tir::LocalRead>().variable);
        auto const &result = std::get<tir::Return>(body->code.statements.back());
        auto *invoked = result.value->GetIf<tir::Call>();
        ASSERT_NE(invoked, nullptr);
        EXPECT_EQ(invoked->site.kind, tir::CallSite::Kind::VIRTUAL);
        EXPECT_EQ(invoked->site.target->Owner(), function->Signature()->Owner());
        EXPECT_EQ(invoked->site.target->Function()->Id()->Name(), "invoke");
        ASSERT_EQ(invoked->inputs.size(), 3U);
        for (size_t i = 1; i < invoked->inputs.size(); ++i) {
            auto *element = invoked->inputs[i]->GetIf<tir::ArrayAccess>();
            ASSERT_NE(element, nullptr);
            EXPECT_EQ(element->receiver->As<tir::LocalRead>().variable, local);
        }
        return;
    }
    FAIL() << "Missing typed unsafeCall body";
}

TEST_F(GlobalObjectTypeTest, TypedBranchesKeepLocalsInTheirOwnScopes)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("branches.ets", R"(
        function choose(flag: boolean, value: int | undefined): int {
            if (flag) {
                if (value === undefined) { return 0; }
                const local = value;
                return local;
            } else {
                const local = 1;
                return local;
            }
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "choose") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        EXPECT_FALSE(body->code.FallsThrough());
        ASSERT_EQ(body->code.statements.size(), 1U);
        auto copy = body->code;
        auto branch = *std::get<tir::If const *>(copy.statements.front());
        copy.statements.front() = &branch;
        ASSERT_EQ(branch.consequent.statements.size(), 3U);
        ASSERT_EQ(branch.alternate.statements.size(), 2U);
        auto &first = branch.consequent.statements.back();
        auto &second = branch.alternate.statements.back();
        std::swap(first, second);
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
        std::swap(first, second);
        branch.alternate.statements.pop_back();
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
        return;
    }
    FAIL() << "Missing typed body for choose";
}

TEST_F(GlobalObjectTypeTest, TypedFieldStoresCopyBigInt)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("bigint_field.ets", R"(
        class Holder {
            value: BigInt = 0n;
            replace(value: BigInt): void { this.value = value; }
        }
        function capture(value: BigInt): () => BigInt {
            return (): BigInt => value;
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t captures = 0;
    size_t replacements = 0;
    for (auto const &[function, body] : context->bodies) {
        auto *owner = function->Signature()->Owner()->GetDeclNode();
        bool const captureConstructor = function->IsConstructor() && owner->IsClassDefinition() &&
                                        !owner->AsClassDefinition()->Implements().empty();
        if (!captureConstructor && !function->Id()->Name().Is("replace")) {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        for (auto const &statement : body->code.statements) {
            tir::Value const *input = nullptr;
            if (auto *init = std::get_if<tir::InitializeField>(&statement)) {
                ASSERT_TRUE(captureConstructor);
                ASSERT_TRUE(init->hasInitializer);
                input = init->value;
                ++captures;
            } else if (auto *write = std::get_if<tir::Evaluate>(&statement);
                       write != nullptr && write->FieldDestination() != nullptr) {
                ASSERT_FALSE(captureConstructor);
                input = write->value;
                ++replacements;
            } else {
                continue;
            }
            ASSERT_NE(input, nullptr);
            auto *copy = input->GetIf<tir::Call>();
            ASSERT_NE(copy, nullptr);
            EXPECT_EQ(copy->site.kind, tir::CallSite::Kind::CONSTRUCT);
            EXPECT_EQ(copy->site.target->Owner(), Checker()->GlobalBuiltinBigIntType());
            ASSERT_EQ(copy->inputs.size(), 1U);
            EXPECT_TRUE(copy->inputs[0]->Type()->IsBigIntType());
        }
    }
    EXPECT_EQ(captures, 1U);
    EXPECT_EQ(replacements, 1U);
}

TEST_F(GlobalObjectTypeTest, TypedClosureUsesCapturedFieldsAndTheSelectedMethod)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("closure.ets", R"(
        class Reader {
            read<T>(text: T): T { return text; }
        }
        function bound(reader: Reader): (value: string) => string {
            return reader.read<string>;
        }
        function capture(value: string): () => string {
            return () => value;
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t bound = 0;
    size_t lifted = 0;
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "invoke") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto *call = result->GetIf<tir::Call>();
        ASSERT_NE(call, nullptr);
        ASSERT_FALSE(call->inputs.empty());
        auto *field = call->inputs.front()->GetIf<tir::Field>();
        ASSERT_NE(field, nullptr);
        EXPECT_TRUE(field->receiver->Is<tir::LocalRead>());
        EXPECT_EQ(function->Start().Line() + 1U, call->site.HasReceiver() ? 6U : 9U);
        EXPECT_EQ(call->inputs.front()->origin->Start().Line(), function->Start().Line());
        if (call->site.HasReceiver()) {
            EXPECT_EQ(call->site.kind, tir::CallSite::Kind::VIRTUAL);
            EXPECT_EQ(call->site.target->Function()->Id()->Name(), "read");
            EXPECT_TRUE(call->site.target->Params()[0]->TsType()->IsStringType());
            ASSERT_EQ(call->inputs.size(), 2U);
            EXPECT_TRUE(call->inputs[1]->Is<tir::Cast>());
            ++bound;
        } else {
            EXPECT_EQ(call->site.kind, tir::CallSite::Kind::STATIC);
            EXPECT_EQ(call->inputs.size(), 1U);
            auto const &constructors = function->Signature()->Owner()->ConstructSignatures(Checker());
            ASSERT_EQ(constructors.size(), 1U);
            auto *constructor = constructors.front()->Function();
            auto const &code = context->bodies.at(constructor)->code;
            ASSERT_FALSE(code.statements.empty());
            auto *init = std::get_if<tir::InitializeField>(&code.statements.back());
            ASSERT_NE(init, nullptr);
            EXPECT_EQ(field->variable, init->field->Id()->Variable());
            ASSERT_TRUE(init->hasInitializer);
            ASSERT_NE(init->value, nullptr);
            auto *parameter = init->value->GetIf<tir::LocalRead>();
            ASSERT_NE(parameter, nullptr);
            ASSERT_EQ(constructor->Params().size(), 1U);
            EXPECT_EQ(parameter->variable, constructor->Scope()->ParamScope()->Params().back());
            ++lifted;
        }
    }
    EXPECT_EQ(bound, 1U);
    EXPECT_EQ(lifted, 1U);
}

TEST_F(GlobalObjectTypeTest, TypedClosureConstructionKeepsSourceAndAllocatedTypes)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("closure_construction.ets", R"(
        class Reader {
            read<T>(text: T): T { return text; }
        }
        function receiver(reader: Reader): Reader { return reader; }
        function bound(reader: Reader): (value: string) => string {
            return receiver(reader).read<string>;
        }
        function capture(value: string): () => string {
            return () => value;
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto const name = function->Id()->Name();
        if (name != "bound" && name != "capture") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto *call = result->GetIf<tir::Call>();
        ASSERT_NE(call, nullptr);
        EXPECT_EQ(call->site.kind, tir::CallSite::Kind::CONSTRUCT);
        ASSERT_TRUE(name == "bound" ? call->site.origin->IsGenericInstantiatedNode()
                                    : call->site.origin->IsArrowFunctionExpression());
        auto *source = call->site.origin->AsExpression();
        EXPECT_TRUE(source->TsType()->IsArrowType());
        EXPECT_TRUE(Checker()->Relation()->IsRuntimeSubtypeOf(call->site.result, source->TsType()));
        EXPECT_EQ(call->site.result, call->site.target->Owner());
        ASSERT_EQ(call->inputs.size(), 1U);
        if (name == "bound") {
            auto *closure = call->site.result->AsObjectType()->GetDeclNode()->AsClassDefinition();
            auto *selected = source->TsType()->AsArrowType()->ArrowSignature()->OwnerVar();
            ASSERT_NE(selected, nullptr);
            ASSERT_NE(selected->Declaration(), nullptr);
            ir::MethodDefinition const *referenced = closure->ReferencedMethod().method;
            EXPECT_EQ(referenced, selected->Declaration()->Node());
            auto *receiver = call->inputs.front()->GetIf<tir::Call>();
            ASSERT_NE(receiver, nullptr);
            EXPECT_EQ(receiver->site.target->Function()->Id()->Name(), "receiver");
            ASSERT_EQ(receiver->inputs.size(), 1U);
            EXPECT_TRUE(receiver->inputs[0]->Is<tir::LocalRead>());
        } else {
            auto *read = call->inputs.front()->GetIf<tir::LocalRead>();
            ASSERT_NE(read, nullptr);
            EXPECT_EQ(read->variable, function->Params()[0]->AsParameterExpression()->Variable());
        }
        ++seen;
    }
    EXPECT_EQ(seen, 2U);
}

static std::optional<compiler::PreparedClosure> PrepareUnboundClosure(public_lib::Context *context,
                                                                      ir::ArrowFunctionExpression const *source,
                                                                      Span<checker::Type *const> prefix)
{
    auto *function = util::Helpers::GetContainingFunction(source);
    return compiler::PrepareClosure(context, source, prefix, {function, compiler::AnalyzeLocals(function)});
}

TEST_F(GlobalObjectTypeTest, PreparedClosureKeepsCheckedSourceAndPublishesPhysicalEntry)
{
    public_lib::Context *context = nullptr;
    ASSERT_TRUE(CheckSource("physical_callback.ets", R"(
        function source(captured: int): void {
            let changed = captured;
            const rejected = (): int => ++changed;
            const accepted = (): int => 7;
            const copy = captured;
            const reader = (): int => copy;
            const changingParameter = (): int => captured;
            captured++;
        }

        function unchanged(parameter: int): void {
            const stable = (): int => parameter;
        }
    )",
                            [&](public_lib::Context *ctx) { context = ctx; }));
    context->state = public_lib::Stage::LOWERING;
    std::vector<ir::ArrowFunctionExpression *> arrows;
    Program()->Ast()->IterateRecursively([&](ir::AstNode *node) {
        if (node->IsArrowFunctionExpression()) {
            arrows.push_back(node->AsArrowFunctionExpression());
        }
    });
    ASSERT_EQ(arrows.size(), 5U);
    auto *source = arrows[1];
    auto *sourceType = source->TsType();
    auto *sourceSignature = source->Function()->Signature();
    auto *sourceBody = source->Function()->Body();
    auto *sourceScope = source->Function()->Scope();

    std::array<checker::Type *, 2U> prefix {Checker()->GlobalBuiltinStringType(), Checker()->GlobalIntType()};
    auto *binder = Checker()->Binder();
    auto const functions = binder->FunctionScopes().size();
    auto const members = Program()->GlobalClass()->Body().size();
    auto const temporary = context->Names().NextTemporary();
    EXPECT_FALSE(PrepareUnboundClosure(context, arrows[0], {prefix.data(), prefix.size()}));
    EXPECT_FALSE(PrepareUnboundClosure(context, arrows[3], {prefix.data(), prefix.size()}));
    EXPECT_TRUE(PrepareUnboundClosure(context, arrows[4], {prefix.data(), prefix.size()}));
    auto reader = PrepareUnboundClosure(context, arrows[2], {prefix.data(), prefix.size()});
    ASSERT_TRUE(reader);
    ASSERT_EQ(reader->captures.size(), 1U);
    EXPECT_EQ(reader->captures.front().source->Name().Utf8(), "copy");
    auto const &slots = reader->implementation->Scope()->ParamScope()->Params();
    ASSERT_EQ(slots.size(), 3U);
    EXPECT_EQ(slots[0]->TsType(), reader->captures.front().binding.slot->TsType());
    EXPECT_EQ(slots[1], reader->bodyInputs[0]);
    EXPECT_EQ(slots[2], reader->bodyInputs[1]);
    EXPECT_EQ(reader->physical->ArrowSignature()->InvocationArity(), 2U);

    tir::Block invalid {reader->implementation->Scope(), ArenaVector<tir::Statement>(Allocator()->Adapter())};
    tir::ValueBuilder values(context, arrows[2]);
    auto *read = values.CreateRead(slots[0]);
    invalid.statements.emplace_back(tir::Return {arrows[2], read});
    // A missing constructor operand must fail before publishing either method.
    auto *missing = values.CreateClosure(arrows[2]->TsType());
    auto *invalidBody = tir::Body::Create(context, reader->implementation, std::move(invalid));
    EXPECT_FALSE(compiler::CommitClosure(context, *reader, invalidBody, *missing));
    EXPECT_TRUE(missing->Is<tir::ClosureAllocation>());
    EXPECT_EQ(context->loweredAllocations.count(missing), 0U);
    auto prepared = PrepareUnboundClosure(context, source, {prefix.data(), prefix.size()});
    ASSERT_TRUE(prepared);
    ASSERT_EQ(prepared->bodyInputs.Size(), 2U);
    EXPECT_EQ(prepared->physical->ArrowSignature()->InvocationArity(), 2U);
    EXPECT_EQ(prepared->bodyInputs[0]->TsType(), prefix[0]);
    EXPECT_EQ(prepared->bodyInputs[1]->TsType(), prefix[1]);

    tir::Block code {prepared->implementation->Scope(), ArenaVector<tir::Statement>(Allocator()->Adapter())};
    tir::ValueBuilder sourceValues(context, source);
    auto *closure = sourceValues.CreateClosure(sourceType);
    auto *empty = tir::Body::Create(context, prepared->implementation, tir::Block {code});
    EXPECT_FALSE(compiler::CommitClosure(context, *prepared, empty, *closure));
    EXPECT_EQ(context->loweredAllocations.count(closure), 0U);
    EXPECT_TRUE(closure->Is<tir::ClosureAllocation>());
    EXPECT_EQ(context->Names().NextTemporary(), temporary + 1U);
    EXPECT_EQ(binder->FunctionScopes().size(), functions);
    EXPECT_EQ(Program()->GlobalClass()->Body().size(), members);
    EXPECT_TRUE(context->bodies.empty());

    auto *id = sourceValues.CreateRead(prepared->bodyInputs[1]);
    code.statements.emplace_back(tir::Return {source, id});
    auto *implementation = tir::Body::Create(context, prepared->implementation, std::move(code));
    ASSERT_TRUE(compiler::CommitClosure(context, *prepared, implementation, *closure));
    EXPECT_TRUE(closure->Is<tir::ClosureAllocation>());
    EXPECT_EQ(closure->Type(), sourceType);
    auto *resolved = context->loweredAllocations.at(closure);
    auto *allocation = resolved->GetIf<tir::Call>();
    ASSERT_NE(allocation, nullptr);
    auto const installed = binder->FunctionScopes().size();
    tir::Block duplicate {prepared->implementation->Scope(), ArenaVector<tir::Statement>(Allocator()->Adapter())};
    duplicate.statements.emplace_back(tir::Return {source, id});
    auto *duplicateBody = tir::Body::Create(context, prepared->implementation, std::move(duplicate));
    EXPECT_FALSE(compiler::CommitClosure(context, *prepared, duplicateBody, *closure));
    EXPECT_EQ(context->loweredAllocations.at(closure), resolved);
    EXPECT_EQ(binder->FunctionScopes().size(), installed);
    EXPECT_EQ(allocation->site.kind, tir::CallSite::Kind::CONSTRUCT);
    EXPECT_TRUE(Checker()->Relation()->IsRuntimeSubtypeOf(resolved->Type(), prepared->physical));
    EXPECT_EQ(binder->Program(), Program());
    EXPECT_EQ(source->TsType(), sourceType);
    EXPECT_EQ(source->Function()->Signature(), sourceSignature);
    EXPECT_EQ(source->Function()->Body(), sourceBody);
    EXPECT_EQ(source->Function()->Scope(), sourceScope);
    EXPECT_EQ(prepared->implementation->Signature()->ArgCount(), 2U);
    EXPECT_EQ(ReturnedValue(*context->bodies.at(prepared->implementation)), id);

    varbinder::LocalVariable *invoke = resolved->Type()->AsObjectType()->InstanceMethods(Checker()).at("invoke");
    auto *adapter = invoke->Declaration()->Node()->AsMethodDefinition()->Function();
    auto *result = ReturnedValue(*context->bodies.at(adapter));
    ASSERT_NE(result, nullptr);
    auto *forwarding = result->GetIf<tir::Call>();
    ASSERT_NE(forwarding, nullptr);
    EXPECT_EQ(forwarding->site.target->Function(), prepared->implementation);
    EXPECT_EQ(forwarding->inputs.size(), 2U);
}

TEST_F(GlobalObjectTypeTest, PreparedClosurePreservesOptionalInvocationArity)
{
    public_lib::Context *context = nullptr;
    ASSERT_TRUE(CheckSource("optional_callback.ets", R"(
        function source(): void {
            const optional = (value: int, extra?: string): int => value;
            const defaulted = (value: int, extra: string = "default"): int => value;
        }
    )",
                            [&](public_lib::Context *ctx) { context = ctx; }));
    context->state = public_lib::Stage::LOWERING;
    std::vector<ir::ArrowFunctionExpression *> arrows;
    Program()->Ast()->IterateRecursively([&](ir::AstNode *node) {
        if (node->IsArrowFunctionExpression()) {
            arrows.push_back(node->AsArrowFunctionExpression());
        }
    });
    ASSERT_EQ(arrows.size(), 2U);
    std::array<checker::Type *, 2U> prefix {Checker()->GlobalBuiltinStringType(), Checker()->GlobalIntType()};
    auto *source = arrows.front();
    auto *signature = source->Function()->Signature();
    ASSERT_EQ(signature->MinArgCount(), 1U);
    ASSERT_EQ(signature->ArgCount(), 2U);
    auto defaulted = PrepareUnboundClosure(context, arrows.back(), {prefix.data(), prefix.size()});
    ASSERT_TRUE(defaulted);
    compiler::PlannedCalls calls;
    tir::Block defaults {defaulted->implementation->Scope(), ArenaVector<tir::Statement>(Allocator()->Adapter())};
    auto lifted = compiler::LiftedInputs::FromClosure(*defaulted);
    ASSERT_TRUE(compiler::BuildAdaptedBody(
        context, arrows.back()->Function(), defaults, calls, defaulted->bodyInputs,
        [&](auto const &body) {
            EXPECT_TRUE(Checker()->Relation()->IsIdenticalTo(body.parameters[1].input.Type(),
                                                             Checker()->GlobalBuiltinStringType()));
            return body.EmitSource();
        },
        &lifted));
    ASSERT_EQ(defaults.statements.size(), 2U);
    EXPECT_TRUE(std::get<tir::Evaluate>(defaults.statements[0]).value->Is<tir::Conditional>());

    auto prepared = PrepareUnboundClosure(context, source, {prefix.data(), prefix.size()});
    ASSERT_TRUE(prepared);
    EXPECT_EQ(prepared->physical->ArrowSignature()->MinArgCount(), 3U);
    EXPECT_EQ(prepared->physical->ArrowSignature()->InvocationArity(), 4U);
    ASSERT_EQ(prepared->parameters.Size(), 2U);
    EXPECT_EQ(prepared->parameters[1]->TsType(), signature->Params()[1]->TsType());
    EXPECT_TRUE(
        Checker()->Relation()->IsSubtypeOf(Checker()->GlobalUndefinedType(), prepared->parameters[1]->TsType()));

    tir::Block code {prepared->implementation->Scope(), ArenaVector<tir::Statement>(Allocator()->Adapter())};
    tir::ValueBuilder values(context, source);
    auto *value = values.CreateRead(prepared->parameters[0]);
    code.statements.emplace_back(tir::Return {source, value});
    auto *closure = values.CreateClosure(source->TsType());
    auto *implementation = tir::Body::Create(context, prepared->implementation, std::move(code));
    ASSERT_TRUE(compiler::CommitClosure(context, *prepared, implementation, *closure));
    EXPECT_EQ(source->Function()->Signature(), signature);
    EXPECT_EQ(prepared->implementation->Signature()->MinArgCount(), 4U);
    EXPECT_EQ(prepared->implementation->Signature()->ArgCount(), 4U);

    auto *resolved = context->loweredAllocations.at(closure);
    varbinder::LocalVariable *unsafe = resolved->Type()->AsObjectType()->InstanceMethods(Checker()).at("unsafeCall");
    auto *adapter = unsafe->Declaration()->Node()->AsMethodDefinition()->Function();
    compiler::UnboxPhase unbox;
    ASSERT_TRUE(unbox.Apply(context));
    auto *body = context->bodies.at(adapter);
    ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), adapter, *body));
    ASSERT_FALSE(body->code.statements.empty());
    auto const &pack = std::get<tir::Evaluate>(body->code.statements.front());
    auto const &call = pack.value->As<tir::Call>();
    EXPECT_EQ(call.site.target->Function()->Id()->Name(), "packArguments");
    ASSERT_EQ(call.inputs.size(), 4U);
    EXPECT_EQ(std::get<int64_t>(call.inputs[1]->As<tir::Constant>().data), 3);
    EXPECT_EQ(std::get<int64_t>(call.inputs[2]->As<tir::Constant>().data), 4);
    EXPECT_FALSE(std::get<bool>(call.inputs[3]->As<tir::Constant>().data));
}

static void TestPrefixEntry(public_lib::Context *ctx, ir::ScriptFunction *target)
{
    ArenaVector<varbinder::LocalVariable *> leading(ctx->Allocator()->Adapter());
    auto *checker = ctx->GetChecker();
    auto *allocator = ctx->Allocator();
    for (auto *type : std::array<checker::Type *, 2U> {checker->GlobalBuiltinStringType(), checker->GlobalIntType()}) {
        auto *decl = allocator->New<varbinder::ParameterDecl>(util::StringView {});
        auto *slot = allocator->New<varbinder::LocalVariable>(decl, varbinder::VariableFlags::LOCAL);
        slot->SetScope(target->Scope()->ParamScope());
        slot->SetTsType(type);
        leading.push_back(slot);
    }
    ctx->entryLayouts.emplace(target, allocator->New<tir::EntryLayout>(std::move(leading)));
}

TEST_F(GlobalObjectTypeTest, TypedStaticReferenceSuppliesTheProjectedCallbackSlot)
{
    public_lib::Context *context = nullptr;
    ir::ScriptFunction const *owner = nullptr;
    ir::ScriptFunction *forwarded = nullptr;
    ir::ScriptFunction *consumer = nullptr;
    ir::Expression *source = nullptr;
    checker::Type *logical = nullptr;
    checker::Type *slot = nullptr;
    InitializeChecker("projected_reference.ets", R"(
        @Retention("SOURCE")
        @interface specialKind {}
        type Special = @specialKind (value: int) => int;
        @specialKind
        function special(value: int): int { return value; }
        function accept(callback: Special, omitted: int = 0): int { return omitted; }
        class Tools { static prepare(): void {} }
        function caller(): int { Tools.prepare(); return accept(special); }
    )",
                      [&](public_lib::Context *ctx) {
                          context = ctx;
                          auto *node = Program()->Ast()->FindChild([](auto *node) {
                              return node->IsCallExpression() && node->AsCallExpression()->Callee()->IsIdentifier() &&
                                     node->AsCallExpression()->Callee()->AsIdentifier()->Name() == "accept";
                          });
                          ASSERT_NE(node, nullptr);
                          auto *call = node->AsCallExpression();
                          owner = util::Helpers::GetContainingFunction(call);
                          source = call->Arguments().front();
                          logical = source->TsType();
                          forwarded = logical->AsArrowType()
                                          ->ArrowSignature()
                                          ->OwnerVar()
                                          ->Declaration()
                                          ->Node()
                                          ->AsMethodDefinition()
                                          ->Function();
                          consumer = call->Signature()->Function();
                          slot = call->Signature()->Params()[0]->TsType();
                          auto transforms = std::make_shared<compiler::BodyTransforms>();
                          auto *kind = forwarded->Signature()->Kind();
                          ASSERT_NE(kind, nullptr);
                          transforms->prefixes[kind] = {Checker()->GlobalBuiltinStringType(), Checker()->GlobalIntType()};
                          transforms->bodies[forwarded] = [](auto const &body) { return body.EmitSource(); };
                          ASSERT_TRUE(compiler::RegisterTransforms(ctx, transforms));
                          transforms->prefixes.clear();
                          transforms->bodies.clear();
                          EXPECT_EQ(ctx->bodyTransforms->prefixes.at(kind).size(), 2U);
                          EXPECT_EQ(ctx->bodyTransforms->bodies.count(forwarded), 1U);
                      },
                      InstallTestCallableKind);
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    EXPECT_EQ(source->TsType(), logical);
    ASSERT_EQ(context->bodies.count(owner), 1U);
    auto const &body = *context->bodies.at(owner);
    ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), owner, body));
    auto *result = ReturnedValue(body);
    ASSERT_NE(result, nullptr);
    auto *call = result->GetIf<tir::Call>();
    ASSERT_NE(call, nullptr);
    EXPECT_EQ(call->site.target->Function(), consumer);
    EXPECT_EQ(call->site.target->Params()[0]->TsType(), slot);
    EXPECT_EQ(slot->AsArrowType()->ArrowSignature()->InvocationArity(), 1U);
    EXPECT_EQ(slot->AsArrowType()->ArrowSignature()->RuntimeInvocationArity(), 3U);
    EXPECT_EQ(forwarded->Signature()->ArgCount(), 3U);
    ASSERT_EQ(call->inputs.size(), 1U);
    auto *allocation = call->inputs.front()->GetIf<tir::Call>();
    ASSERT_NE(allocation, nullptr);
    EXPECT_EQ(allocation->site.kind, tir::CallSite::Kind::CONSTRUCT);
    EXPECT_TRUE(Checker()->Relation()->IsRuntimeSubtypeOf(allocation->site.result, slot));
    auto *generated = allocation->site.result->AsObjectType()->GetDeclNode()->AsClassDefinition();
    EXPECT_EQ(generated->ReferencedMethod().method->Function(), forwarded);
}

TEST_F(GlobalObjectTypeTest, SourceCallRejectsAnUnprojectedEntryWithLeadingOperands)
{
    InitializeChecker("unprojected_call.ets", R"(
        function action(value: int): int { return value; }
        function caller(): int { return action(7); }
    )",
                      [&](public_lib::Context *ctx) {
                          auto *node = Program()->Ast()->FindChild([](auto *node) {
                              return node->IsCallExpression() && node->AsCallExpression()->Callee()->IsIdentifier() &&
                                     node->AsCallExpression()->Callee()->AsIdentifier()->Name() == "action";
                          });
                          ASSERT_NE(node, nullptr);
                          TestPrefixEntry(ctx, node->AsCallExpression()->Signature()->Function());
                      });
    ASSERT_TRUE(Checker()->IsAnyError());
    EXPECT_NE(GetAnyError().Message().find("projected source call"), std::string::npos);
}

TEST_F(GlobalObjectTypeTest, TypedShortCircuitKeepsTheAbruptOperandConditional)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("branches.ets", R"(
        function stop(): never { throw new Error("stop"); }
        function check(x: int, y: int): boolean { return !(x < y || stop()); }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "check") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = std::get<tir::Return>(body->code.statements.back()).value;
        auto const &choice = result->As<tir::Conditional>();
        auto const &test = choice.condition;
        EXPECT_FALSE(test.negated);
        EXPECT_FALSE(std::get<bool>(choice.consequent->As<tir::Constant>().data));
        EXPECT_TRUE(std::get<bool>(choice.alternate->As<tir::Constant>().data));
        auto const &logical = std::get<tir::Condition::Logical>(test.operation);
        EXPECT_TRUE(std::holds_alternative<tir::Comparison>(logical.left->operation));
        EXPECT_TRUE(logical.right->NeverCompletes());
        EXPECT_FALSE(test.NeverCompletes());
        EXPECT_TRUE(result->Type()->IsBooleanType());
        return;
    }
    FAIL() << "Missing typed body for check";
}

TEST_F(GlobalObjectTypeTest, TypedTypeOperatorsRetainSelectedRuntimeOperations)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("type_operators.ets", R"(
        function matches(value: Any): boolean { return value instanceof string | undefined; }
        function tag(value: int): string { return typeof value; }
        function negate<T extends long>(value: T): long { return -value; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto const name = function->Id()->Name();
        if (name != "matches" && name != "tag" && name != "negate") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        if (name == "matches") {
            auto *test = result->GetIf<tir::InstanceOf>();
            ASSERT_NE(test, nullptr);
            EXPECT_TRUE(test->target->IsUnionType());
            EXPECT_TRUE(test->type->IsBooleanType());
            tir::ValueBuilder values(context, result->origin);
            auto *source = values.CreateSourceInstanceOf(test->operand, test->target);
            auto *guard = values.CreateInstanceOf(test->operand, test->target);
            EXPECT_EQ(source->Type(), Checker()->GlobalBooleanBuiltinType());
            EXPECT_EQ(guard->Type(), test->type);
            EXPECT_EQ(source->origin, result->origin);
            EXPECT_EQ(source->As<tir::InstanceOf>().target, test->target);
            EXPECT_EQ(guard->GetIf<tir::Call>(), nullptr);
            EXPECT_EQ(values.CreateCast(guard, source->Type()), nullptr);
        } else if (name == "tag") {
            auto *tag = result->GetIf<tir::TypeOf>();
            ASSERT_NE(tag, nullptr);
            EXPECT_TRUE(tag->operand->Type()->IsIntType());
        } else {
            auto *unary = result->GetIf<tir::Unary>();
            ASSERT_NE(unary, nullptr);
            EXPECT_TRUE(unary->operand->Type()->IsLongType());
        }
        ++seen;
    }
    EXPECT_EQ(seen, 3U);
}

TEST_F(GlobalObjectTypeTest, TypedStaticInitializerKeepsFieldAndBlockOrder)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("static_initialization.ets", R"(
        function mark(n: int): int { return n; }
        class Order {
            static readonly first: int = mark(1);
            static { mark(2); }
            static readonly last: int = mark(3);
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (!function->IsStaticBlock() || function->Signature()->Owner()->Name() != "Order") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto const &code = body->code.statements;
        ASSERT_EQ(code.size(), 3U);
        EXPECT_TRUE(std::holds_alternative<tir::Evaluate>(code[1]));
        EXPECT_EQ(std::get<tir::InitializeField>(code.front()).field->Id()->Name(), "first");
        EXPECT_EQ(std::get<tir::InitializeField>(code.back()).field->Id()->Name(), "last");
        return;
    }
    FAIL() << "Missing typed static initializer";
}

TEST_F(GlobalObjectTypeTest, TypedConstructionRetainsStringAndArrayContracts)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("construct.ets", R"(
        function text(value: Any): string { return new String(value); }
        function array(): Array<int> { return new Array<int>(5, 6, 7); }
        function box(value: int): Object { return new Int(value); }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto const name = function->Id()->Name();
        if (name != "text" && name != "array" && name != "box") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        if (name == "text") {
            auto *conversion = result->GetIf<tir::StringConversion>();
            ASSERT_NE(conversion, nullptr);
            EXPECT_TRUE(conversion->parameter->IsAnyType());
        } else {
            auto *call = result->GetIf<tir::Call>();
            ASSERT_NE(call, nullptr);
            EXPECT_EQ(call->site.kind, tir::CallSite::Kind::CONSTRUCT);
        }
        ++seen;
    }
    EXPECT_EQ(seen, 3U);
}

TEST_F(GlobalObjectTypeTest, TypedTryRetainsHandlersAndFinalizer)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("exception_region.ets", R"(
        function recover(fail: boolean): string {
            try {
                if (fail) { throw new Error("error"); }
                return "ok";
            } catch (e) {
                return e.message;
            } finally {
                console.log("finally");
            }
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "recover") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto copy = body->code;
        auto region = *std::get<tir::Try const *>(copy.statements.front());
        copy.statements.front() = &region;
        ASSERT_EQ(region.handlers.size(), 1U);
        EXPECT_TRUE(region.handlers.front().binding->Name().Is("e"));
        EXPECT_TRUE(region.finalizer.has_value());
        EXPECT_FALSE(region.FallsThrough());
        auto &handler = region.handlers.front();
        handler.binding = nullptr;
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
        return;
    }
    FAIL() << "Missing typed exception region";
}

TEST_F(GlobalObjectTypeTest, TypedAwaitUsesReferenceOperandsAndRetainsTheResult)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("suspension.ets", R"(
        async function wait(value: Promise<int>): Promise<int> { return await value; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "wait") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto *operation = result->GetIf<tir::Await>();
        ASSERT_NE(operation, nullptr);
        EXPECT_TRUE(operation->operand->Type()->IsObjectType());
        EXPECT_TRUE(operation->type->IsReferenceType());
        return;
    }
    FAIL() << "Missing typed async body";
}

TEST_F(GlobalObjectTypeTest, FixedArrayIterationBuildsATypedLoop)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("typed_iteration.ets", R"(
        function sum(values: ValueArray<int>): int {
            let result: int = 0;
            for (const value of values) {
                result += value;
            }
            return result;
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() == "sum") {
            EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
            ASSERT_GT(body->code.statements.size(), 1U);
            auto const *region = std::get_if<tir::Block const *>(&body->code.statements[1]);
            ASSERT_NE(region, nullptr);
            ASSERT_FALSE((*region)->statements.empty());
            auto const *operation = std::get_if<tir::Loop const *>(&(*region)->statements.back());
            ASSERT_NE(operation, nullptr);
            auto *loop = *operation;
            EXPECT_TRUE(loop->origin->IsForOfStatement());
            EXPECT_NE(loop->update, nullptr);
            return;
        }
    }
    FAIL() << "Missing typed body for the array loop";
}

TEST_F(GlobalObjectTypeTest, TypedLocalsInitializeTheirStorageBeforeWrites)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("local_storage.ets", R"(
        function choose(input: string | undefined): string | undefined {
            let result: string | undefined;
            if (input !== undefined) { result = input; }
            return result;
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "choose") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto const &init = std::get<tir::Evaluate>(body->code.statements.front());
        auto *slot = std::get<varbinder::LocalVariable *>(init.destination);
        EXPECT_TRUE(init.value->Is<tir::Constant>());
        EXPECT_TRUE(init.value->Type()->IsUndefinedType());
        EXPECT_TRUE(Checker()->Relation()->IsSubtypeOf(init.value->Type(), slot->TsType()));
        return;
    }
    FAIL() << "Missing typed body with default local storage";
}

TEST_F(GlobalObjectTypeTest, TypedDefaultMethodRetainsInterfaceOwner)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("default_method.ets", R"(
        interface Counter {
            count(): int;
            incremented(): int { return this.count() + 1; }
        }
        class Concrete implements Counter {
            count(): int { return 7; }
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() == "incremented" &&
            function->Signature()->Owner()->GetDeclNode()->IsTSInterfaceDeclaration()) {
            EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
            return;
        }
    }
    FAIL() << "Missing typed default method on the interface";
}

TEST_F(GlobalObjectTypeTest, TypedArithmeticRetainsMixedOperandPromotions)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("numeric_operations.ets", R"(
        function width(a: int, b: double): double { return a + b; }
        function shift(a: long, b: int): long { return a >>> b; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto const name = function->Id()->Name();
        if (name != "width" && name != "shift") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto *operation = result->GetIf<tir::Arithmetic>();
        ASSERT_NE(operation, nullptr);
        EXPECT_TRUE(Checker()->Relation()->IsIdenticalTo(operation->left->Type(), operation->type));
        EXPECT_TRUE(Checker()->Relation()->IsIdenticalTo(operation->right->Type(), operation->type));
        EXPECT_TRUE(name == "width" ? operation->type->IsDoubleType() : operation->type->IsLongType());
        ++seen;
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedAssertionChecksTheErasedCarrierBeforeUnboxing)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("typed_assertion.ets", R"(
        function cast(value: Any): Object { return value as int; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "cast") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto *cast = result->GetIf<tir::Cast>();
        ASSERT_NE(cast, nullptr);
        EXPECT_TRUE(cast->operand->Type()->IsAnyType());
        EXPECT_TRUE(cast->type->IsObjectType());
        EXPECT_TRUE(cast->type->AsObjectType()->IsBoxedPrimitive());
        EXPECT_EQ(cast->mode, tir::Cast::Mode::SOURCE_ASSERTION);
        return;
    }
    FAIL() << "Missing typed assertion";
}

TEST_F(GlobalObjectTypeTest, TypedTupleLiteralCallsItsSelectedWrapperConstructor)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("tuple_literal.ets", R"(
        function pair(value: string): [int, string] { return [1, value]; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "pair") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto *call = result->GetIf<tir::Call>();
        ASSERT_NE(call, nullptr);
        EXPECT_EQ(call->site.kind, tir::CallSite::Kind::CONSTRUCT);
        ASSERT_EQ(call->inputs.size(), 2U);
        EXPECT_TRUE(Checker()->Relation()->IsRuntimeIdenticalTo(result->Type(), function->Signature()->ReturnType()));
        return;
    }
    FAIL() << "Missing typed tuple construction";
}

TEST_F(GlobalObjectTypeTest, TypedBigIntOrderingKeepsIntegralAndFloatingRepresentations)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("bigint_ordering.ets", R"(
        function exact(x: bigint, y: long): boolean { return x > y; }
        function rounded(x: bigint, y: double): boolean { return x <= y; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto const name = function->Id()->Name();
        if (name != "exact" && name != "rounded") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto const &conditional = result->As<tir::Conditional>();
        auto const &test = std::get<tir::Comparison>(conditional.condition.operation);
        if (name == "exact") {
            EXPECT_TRUE(test.type->IsBigIntType());
            EXPECT_TRUE(test.right->Is<tir::Call>());
        } else {
            EXPECT_TRUE(test.type->IsDoubleType());
            EXPECT_TRUE(test.left->Is<tir::BigIntToDouble>());
        }
        ++seen;
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedQualifiedMembersUseTheirSelectedStaticEntries)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("static_members.ets", R"(
        namespace Lib {
            export namespace Inner {
                export enum Mode { On = 3, Off }
                export class Source {
                    static get(): int { return 7; }
                }
            }
        }
        function read(): Lib.Inner.Mode { return Lib.Inner.Mode.On; }
        function call(): int { return Lib.Inner.Source.get(); }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto name = function->Id()->Name();
        if (name != "read" && name != "call") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        if (name == "read") {
            auto *field = result->GetIf<tir::Field>();
            ASSERT_NE(field, nullptr);
            EXPECT_EQ(field->receiver, nullptr);
        } else {
            auto *call = result->GetIf<tir::Call>();
            ASSERT_NE(call, nullptr);
            EXPECT_EQ(call->site.kind, tir::CallSite::Kind::STATIC);
            EXPECT_TRUE(call->inputs.empty());
        }
        ++seen;
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedIndexedUpdateRetainsOneAddress)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("indexed_update.ets", R"(
        function update(values: ValueArray<int>, index: int): int { return values[index]++; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "update") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto const &steps = result->As<tir::Sequence>().code.statements;
        ASSERT_EQ(steps.size(), 4U);
        auto const &read = std::get<tir::Evaluate>(steps[2]).value->As<tir::ArrayAccess>();
        auto const &write = std::get<tir::Evaluate>(steps[3]).value->As<tir::ArrayAccess>();
        auto const &element = std::get<tir::ArrayAccess::Element>(read.operation);
        auto const &store = std::get<tir::ArrayAccess::Store>(write.operation);
        EXPECT_EQ(read.receiver->As<tir::LocalRead>().variable, write.receiver->As<tir::LocalRead>().variable);
        EXPECT_EQ(element.index->As<tir::LocalRead>().variable, store.index->As<tir::LocalRead>().variable);
        return;
    }
    FAIL() << "Missing typed indexed update";
}

TEST_F(GlobalObjectTypeTest, TypedLabelledBreaksAndInfiniteLoopsKeepTheirExitEdges)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("labelled_exits.ets", R"(
        function choose(x: boolean): int {
            done: while (true) { if (x) { break done; } return 3; }
            return 7;
        }
        function forever(x: int): int { while (true) { if (x != 0) { return x; } } }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto name = function->Id()->Name();
        if (name != "choose" && name != "forever") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        if (name == "choose") {
            auto *label = std::get<tir::Labelled const *>(body->code.statements.front());
            EXPECT_TRUE(label->hasBreak);
            auto *loop = std::get<tir::Loop const *>(label->body.statements.front());
            EXPECT_FALSE(loop->hasBreak);
            EXPECT_FALSE(loop->FallsThrough());
        } else {
            auto *loop = std::get<tir::Loop const *>(body->code.statements.back());
            EXPECT_FALSE(loop->condition.has_value());
            EXPECT_FALSE(loop->FallsThrough());
        }
        EXPECT_FALSE(body->code.FallsThrough());
        ++seen;
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedLoopAndSwitchKeepTheirActualDestinations)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("control_destinations.ets", R"(
        function fail(): never { throw new Error("stop"); }
        function loop(): never { while (fail()) { new Object(); } }
        function select(x: int): int {
            result: switch (x) { case 1: break result; case fail(): return 2; default: return 3; }
            return 4;
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() == "loop") {
            auto *loop = std::get<tir::Loop const *>(body->code.statements.front());
            ASSERT_TRUE(loop->condition.has_value());
            EXPECT_TRUE(loop->condition->NeverCompletes());
            EXPECT_TRUE(loop->body.statements.empty());
            EXPECT_FALSE(loop->FallsThrough());
        } else if (function->Id()->Name() == "select") {
            auto *label = std::get<tir::Labelled const *>(body->code.statements.front());
            EXPECT_TRUE(label->hasBreak);
            auto *selection = std::get<tir::Switch const *>(label->body.statements.front());
            EXPECT_FALSE(selection->hasBreak);
            auto const &jump = std::get<tir::Jump>(selection->cases.front().body.statements.front());
            EXPECT_EQ(jump.target, label->target);
            EXPECT_TRUE(selection->cases[1].miss->NeverCompletes());
        } else {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        ++seen;
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedLiteralInputsConvertBeforeEnteringAnErasedField)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("converted_inputs.ets", R"(
        enum Label { Name = "name" }
        interface Layout { gap: double | undefined; title: string | undefined; }
        function layout(space: int, label: Label): Layout { return { gap: space, title: label }; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "layout") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto const &init = result->As<tir::Sequence>();
        ASSERT_EQ(init.code.statements.size(), 3U);
        auto const &gap = *std::get<tir::Evaluate>(init.code.statements[1]).FieldDestination();
        ASSERT_TRUE(gap.type->IsUnionType());
        auto *title = std::get<tir::Evaluate>(init.code.statements[2]).value->GetIf<tir::Call>();
        ASSERT_NE(title, nullptr);
        EXPECT_TRUE(title->site.target->ReturnType()->IsStringType());
        return;
    }
    FAIL() << "Missing typed literal with converted inputs";
}

TEST_F(GlobalObjectTypeTest, TypedUnionReadsUseCheckedDispatch)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("union_reads.ets", R"(
        class A { value: int = 5; }
        class B { get value(): int { return 9; } }
        function read(value: A | B): int { return value.value; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "read") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto const &dispatch = result->As<tir::Sequence>();
        ASSERT_EQ(dispatch.code.statements.size(), 1U);
        auto const &guarded = dispatch.result->As<tir::Conditional>();
        auto const &guard = std::get<tir::Condition::Predicate>(guarded.condition.operation);
        EXPECT_TRUE(guard.operand->Is<tir::InstanceOf>());
        return;
    }
    FAIL() << "Missing typed union dispatch";
}

TEST_F(GlobalObjectTypeTest, TypedIndexedSpreadUsesTheCheckedDestinationArray)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("indexed_spread.ets", R"(
        function collect(...values: ValueArray<double>): ValueArray<double> { return values; }
        function copy(source: ValueArray<int>): ValueArray<double> { return collect(...source); }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "copy") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto const &call = result->As<tir::Call>();
        ASSERT_EQ(call.inputs.size(), 1U);
        auto const &copy = call.inputs[0]->As<tir::ArrayCopy>();
        EXPECT_TRUE(copy.element->TsType()->IsIntType());
        EXPECT_TRUE(copy.converted->Type()->IsDoubleType());
        EXPECT_TRUE(copy.type->AsArrayType()->IsValueArray());
        return;
    }
    FAIL() << "Missing typed indexed spread";
}

TEST_F(GlobalObjectTypeTest, TypedCapturedWriteKeepsTheCheckedResultType)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("captured_write.ets", R"(
        function update(): int {
            let value: int | undefined = undefined;
            const store = (): int => value = 5;
            const read = (): int | undefined => value;
            const written = store();
            read();
            return written;
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (!function->Id()->Name().StartsWith("lambda_invoke")) {
            continue;
        }
        auto *result = ReturnedValue(*body);
        if (result == nullptr || !result->Type()->IsIntType()) {
            continue;
        }
        auto *assignment = result->GetIf<tir::Sequence>();
        ASSERT_NE(assignment, nullptr);
        ASSERT_EQ(assignment->code.statements.size(), 2U);
        auto const *saved = std::get_if<tir::Evaluate>(&assignment->code.statements.front());
        auto const *stored = std::get_if<tir::Evaluate>(&assignment->code.statements.back());
        ASSERT_NE(saved, nullptr);
        ASSERT_NE(stored, nullptr);
        auto const *slot = std::get_if<varbinder::LocalVariable *>(&saved->destination);
        ASSERT_NE(slot, nullptr);
        auto *read = assignment->result->GetIf<tir::LocalRead>();
        ASSERT_NE(read, nullptr);
        EXPECT_EQ(read->variable, *slot);
        auto *write = stored->value->GetIf<tir::Call>();
        ASSERT_NE(write, nullptr);
        EXPECT_TRUE(write->site.target->ReturnType()->IsUnionType());
        ASSERT_NE(write->site.target->OwnerVar(), nullptr);
        EXPECT_TRUE(write->site.target->OwnerVar()->Name().Is("set"));
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        return;
    }
    FAIL() << "Missing typed captured write";
}

TEST_F(GlobalObjectTypeTest, TypedUnionCallsKeepTheCheckedAlternativesAndOneArgumentList)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("union_calls.ets", R"(
        class A { call(x: string, y: Object): int { return 1; } }
        class B { call(x: Object, y: string): int { return 2; } }
        function dispatch(value: A | B): int { return value.call("a", "b"); }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "dispatch") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto const &dispatch = result->As<tir::Sequence>();
        ASSERT_EQ(dispatch.code.statements.size(), 3U);
        auto const &cases = dispatch.result->As<tir::Conditional>();
        auto const &first = cases.consequent->As<tir::Call>();
        auto const &second = cases.alternate->As<tir::Call>();
        EXPECT_NE(first.site.target->Function(), second.site.target->Function());
        EXPECT_EQ(first.inputs.size(), 3U);
        EXPECT_EQ(second.inputs.size(), 3U);
        return;
    }
    FAIL() << "Missing typed union call";
}

TEST_F(GlobalObjectTypeTest, TypedIndexedSpreadKeepsArrayAccessorCalls)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("indexed_array_spread.ets", R"(
        function copy(source: Array<string>): FixedArray<string> { return [...source]; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "copy") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto const &copy = result->As<tir::ArrayCopy>();
        ASSERT_NE(copy.calls, nullptr);
        EXPECT_EQ(copy.calls->length.kind, tir::CallSite::Kind::VIRTUAL);
        EXPECT_TRUE(copy.calls->length.result->IsIntType());
        EXPECT_EQ(copy.calls->element.kind, tir::CallSite::Kind::VIRTUAL);
        EXPECT_TRUE(copy.element->TsType()->IsStringType());
        auto calls = *copy.calls;
        ASSERT_NE(calls.element.guard, nullptr);
        calls.element.guard = nullptr;
        auto malformed = copy;
        malformed.calls = &calls;
        auto code = body->code;
        auto *invalid = tir::ValueBuilder(context, result->origin).CreateArrayCopy(malformed);
        calls.element.guard = copy.calls->element.guard;
        EXPECT_EQ(invalid->As<tir::ArrayCopy>().calls->element.guard, nullptr);
        std::get<tir::Return>(code.statements.back()).value = invalid;
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, code));
        return;
    }
    FAIL() << "Missing typed array accessor copy";
}

TEST_F(GlobalObjectTypeTest, TypedSpreadCopiesEachOperandBeforeTheNextOne)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("indexed_spreads.ets", R"(
        function copy(first: Array<string>, second: FixedArray<string>): FixedArray<string> {
            return [...first, "middle", ...second];
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "copy") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto const &sequence = result->As<tir::Sequence>();
        auto const &statements = sequence.code.statements;
        ASSERT_EQ(statements.size(), 8U);
        EXPECT_TRUE(std::holds_alternative<tir::Loop const *>(statements[3]));
        EXPECT_TRUE(std::holds_alternative<tir::Evaluate>(statements[4]));
        EXPECT_TRUE(std::holds_alternative<tir::Loop const *>(statements[7]));
        EXPECT_TRUE(sequence.result->Is<tir::ArrayCopy>());
        return;
    }
    FAIL() << "Missing typed spread copy";
}

TEST_F(GlobalObjectTypeTest, TypedLogicalExpressionCanYieldItsLeftValue)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("logic_values.ets", R"(
        function choose(x: int): int | string { return x || "none"; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "choose") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto const &sequence = result->As<tir::Sequence>();
        ASSERT_EQ(sequence.code.statements.size(), 1U);
        auto const &value = sequence.result->As<tir::Conditional>();
        auto const &predicate = std::get<tir::Condition::Predicate>(value.condition.operation);
        EXPECT_EQ(predicate.kind, tir::Condition::Kind::TRUTHY);
        EXPECT_TRUE(value.consequent->Type()->IsReferenceType());
        EXPECT_TRUE(value.alternate->Type()->IsStringType());
        return;
    }
    FAIL() << "Missing typed logical value";
}

TEST_F(GlobalObjectTypeTest, TypedMethodRestRebuildsTheSpreadTuple)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("method_tuple_rest.ets", R"(
        class Reader {
            read(...values: [int, string]): string { return values[1]; }
        }
        function copy(reader: Reader, tuple: [int, string]): string {
            return reader.read(...tuple);
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "copy") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto *call = result->GetIf<tir::Call>();
        ASSERT_NE(call, nullptr);
        ASSERT_EQ(call->inputs.size(), 2U);
        auto *rest = call->inputs[1]->GetIf<tir::Sequence>();
        ASSERT_NE(rest, nullptr);
        ASSERT_EQ(rest->code.statements.size(), 3U);
        auto const &tuple = rest->result->As<tir::Call>();
        EXPECT_EQ(tuple.site.kind, tir::CallSite::Kind::CONSTRUCT);
        EXPECT_EQ(tuple.inputs.size(), 2U);
        return;
    }
    FAIL() << "Missing typed tuple rest";
}

TEST_F(GlobalObjectTypeTest, TypedTupleRestArrowEvaluatesItsCalleeBeforeTheSpread)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("arrow_tuple_spread.ets", R"(
        type Pair = [string, string];
        type Reader = (...values: Pair) => string;
        function read(select: () => Reader, input: () => Pair): string {
            return select()(...input());
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "read") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto *cast = result->GetIf<tir::Cast>();
        ASSERT_NE(cast, nullptr);
        auto const &sequence = cast->operand->As<tir::Sequence>();
        ASSERT_EQ(sequence.code.statements.size(), 2U);
        auto const &invoke = sequence.result->As<tir::Call>();
        EXPECT_EQ(invoke.inputs.size(), 3U);
        return;
    }
    FAIL() << "Missing typed tuple spread invocation";
}

TEST_F(GlobalObjectTypeTest, TypedFunctionNPacksTheErasedArguments)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("packed_invoke.ets", R"(
        type Callback = (a: int, b: int, c: int, d: int, e: int, f: int, g: int, h: int, i: int, j: int, k: int,
                         l: int, m: int, n: int, o: int, ...rest: FixedArray<int>) => int;
        function run(callback: Callback): int {
            return callback(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17);
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "run") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto *unbox = result->GetIf<tir::Call>();
        ASSERT_NE(unbox, nullptr);
        auto *cast = unbox->inputs.front()->GetIf<tir::Cast>();
        ASSERT_NE(cast, nullptr);
        auto *call = cast->operand->GetIf<tir::Call>();
        ASSERT_NE(call, nullptr);
        ASSERT_EQ(call->inputs.size(), 2U);
        auto const &pack = call->inputs[1]->As<tir::Sequence>();
        ASSERT_EQ(pack.code.statements.size(), checker::GlobalTypesHolder::FUNCTION_N_ARITY);
        auto const &packed = pack.result->As<tir::ArrayLiteral>();
        ASSERT_EQ(packed.elements.size(), pack.code.statements.size());
        EXPECT_TRUE(packed.type->AsArrayType()->ElementType()->IsAnyType());
        auto const &last = std::get<tir::Evaluate>(pack.code.statements.back());
        auto const &read = packed.elements.back()->As<tir::LocalRead>();
        EXPECT_EQ(read.variable, std::get<varbinder::LocalVariable *>(last.destination));
        auto *value = last.value;
        if (auto *view = value->GetIf<tir::Cast>()) {
            value = view->operand;
        }
        auto const &rest = value->As<tir::ArrayLiteral>();
        EXPECT_EQ(rest.elements.size(), 2U);
        return;
    }
    FAIL() << "Missing typed FunctionN invocation";
}

TEST_F(GlobalObjectTypeTest, TypedLocalAssignmentYieldsTheCheckedValue)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("local_assignment_result.ets", R"(
        function assign(x: string): string {
            let slot: string | undefined;
            return (slot = x);
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "assign") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto *sequence = result->GetIf<tir::Sequence>();
        ASSERT_NE(sequence, nullptr);
        ASSERT_EQ(sequence->code.statements.size(), 2U);
        auto const &store = std::get<tir::Evaluate>(sequence->code.statements.back());
        auto const &write = store.value->As<tir::LocalWrite>();
        EXPECT_TRUE(write.variable->TsType()->IsUnionType());
        EXPECT_TRUE(sequence->result->Type()->IsStringType());
        return;
    }
    FAIL() << "Missing typed assignment result";
}

TEST_F(GlobalObjectTypeTest, TypedCallsEndBeforeArgumentsWithoutAnEvaluationPath)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("nonreturning_argument.ets", R"(
        function stop<T extends never>(): T { throw new Error("stop"); }
        function consume(arg: Any, action: () => void): void {}
        function run(): never { consume(stop<never>(), () => {}); }
        function conditional() { return stop<never>() == 1 ? conditional() : conditional(); }
        function choose(): string { if (false) { return 7; } return "selected"; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() == "run") {
            ASSERT_EQ(body->code.statements.size(), 1U);
            auto const &statement = std::get<tir::Evaluate>(body->code.statements.front());
            auto const &exit = statement.value->As<tir::Sequence>();
            ASSERT_EQ(exit.code.statements.size(), 1U);
            auto const &prefix = std::get<tir::Evaluate>(exit.code.statements.front());
            auto const &call = prefix.value->As<tir::Call>();
            ASSERT_EQ(call.inputs.size(), 1U);
            EXPECT_TRUE(call.inputs[0]->Type()->IsNeverType());
            EXPECT_TRUE(exit.result->Type()->IsNeverType());
        } else if (function->Id()->Name() == "conditional") {
            auto *result = ReturnedValue(*body);
            ASSERT_NE(result, nullptr);
            auto const &conditional = result->As<tir::Conditional>();
            EXPECT_TRUE(conditional.condition.NeverCompletes());
            EXPECT_TRUE(conditional.type->IsNeverType());
        } else if (function->Id()->Name() == "choose") {
            ASSERT_EQ(body->code.statements.size(), 1U);
            EXPECT_TRUE(std::holds_alternative<tir::Return>(body->code.statements.front()));
        } else {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        ++seen;
    }
    EXPECT_EQ(seen, 3U);
}

TEST_F(GlobalObjectTypeTest, TypedIterableSpreadTestsDoneBeforeReadingTheValue)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("iterable_spread.ets", R"(
        class Items implements Iterable<string | undefined> {
            $_iterator(): Iterator<string | undefined> { throw new Error("stop"); }
        }
        function copy(source: Items): Array<string | undefined> { return [...source]; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "copy") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto *sequence = result->GetIf<tir::Sequence>();
        ASSERT_NE(sequence, nullptr);
        ASSERT_EQ(sequence->code.statements.size(), 3U);
        auto *iteration = std::get<tir::Loop const *>(sequence->code.statements.back());
        ASSERT_EQ(iteration->body.statements.size(), 3U);
        auto const &branch = *std::get<tir::If const *>(iteration->body.statements[1]);
        auto const &test = std::get<tir::Condition::Predicate>(branch.condition.operation);
        EXPECT_TRUE(test.operand->Type()->IsBooleanType());
        EXPECT_TRUE(std::holds_alternative<tir::Jump>(branch.consequent.statements.front()));
        return;
    }
    FAIL() << "Missing typed iterator spread";
}

TEST_F(GlobalObjectTypeTest, TypedCallsUseTheSelectedEntryFromAMixedMethodGroup)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("method_and_extension.ets", R"(
        class Reader { read(): string { return "member"; } }
        function read(this: Reader, x: int): string { return "extension"; }
        function select(reader: Reader): string { return reader.read(); }
        function extend(reader: Reader): string { return reader.read(1); }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto const name = function->Id()->Name();
        if (name != "select" && name != "extend") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto const &call = result->As<tir::Call>();
        EXPECT_EQ(call.site.kind, name == "select" ? tir::CallSite::Kind::VIRTUAL : tir::CallSite::Kind::STATIC);
        EXPECT_EQ(call.inputs.size(), name == "select" ? 1U : 2U);
        ++seen;
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedReadonlyArrowRestStillUsesAnErasedArray)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("readonly_arrow_rest.ets", R"(
        function run(value: (...items: readonly string[]) => string): string {
            return value("first", "second");
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "run") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto const &call = result->As<tir::Cast>().operand->As<tir::Call>();
        ASSERT_EQ(call.inputs.size(), 2U);
        auto const &storage = call.inputs[1]->As<tir::ArrayLiteral>();
        EXPECT_TRUE(storage.type->AsArrayType()->ElementType()->IsAnyType());
        EXPECT_EQ(storage.elements.size(), 2U);
        return;
    }
    FAIL() << "Missing typed readonly rest";
}

TEST_F(GlobalObjectTypeTest, TypedObjectLiteralUsesItsMaterializedReadonlyConstructor)
{
    public_lib::Context *context = nullptr;
    ASSERT_TRUE(CheckSource("literal_constructor.ets", R"(
        interface Item { readonly name: string; read(): int; }
        function make(): Item { return { name: "item", read(): int { return 7; } }; }
    )",
                            [&](public_lib::Context *ctx) { context = ctx; }));
    context->state = public_lib::Stage::LOWERING;
    auto *syntax = Program()->Ast()->FindChild([](auto *node) { return node->IsObjectExpression(); });
    ASSERT_NE(syntax, nullptr);
    auto &properties = syntax->AsObjectExpression()->Properties();
    ArenaVector<ir::Expression *> saved(Allocator()->Adapter());
    while (auto *phase = context->phaseManager->NextPhase()) {
        ASSERT_TRUE(phase->Apply(context));
        if (phase->Name() == "BuildTypedBodies") {
            // Both the method and the readonly input are already selected.
            properties.swap(saved);
        }
    }
    ASSERT_EQ(saved.size(), 2U);
    saved.swap(properties);
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "make") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto *call = result->GetIf<tir::Call>();
        ASSERT_NE(call, nullptr);
        EXPECT_EQ(call->site.kind, tir::CallSite::Kind::CONSTRUCT);
        ASSERT_EQ(call->inputs.size(), 1U);
        EXPECT_EQ(std::get<util::StringView>(call->inputs.front()->As<tir::Constant>().data), "item");
        return;
    }
    FAIL() << "Missing typed materialized constructor";
}

TEST_F(GlobalObjectTypeTest, LiteralMethodKeepsItsCheckedCallAndCapturesStorage)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("method_inputs.ets", R"(
        interface Counter { next(step: int): int; }
        function add(x: int, step: int): int { return x + step; }
        function counter(start: int): Counter {
            let count = start;
            const result: Counter = { next(step: int): int { return add(count, step); } };
            count++;
            return result;
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "next") {
            continue;
        }
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        ASSERT_NE(body->source, nullptr);
        EXPECT_TRUE(body->source->Statements().empty());
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto *call = result->GetIf<tir::Call>();
        ASSERT_NE(call, nullptr);
        ASSERT_TRUE(call->site.origin->IsCallExpression());
        EXPECT_EQ(call->site.target->Function(), call->site.origin->AsCallExpression()->Signature()->Function());
        ASSERT_EQ(call->inputs.size(), 2U);
        EXPECT_TRUE(call->inputs.front()->Is<tir::Call>());
        EXPECT_EQ(call->inputs.back()->As<tir::LocalRead>().variable, function->Scope()->ParamScope()->Params().back());
        return;
    }
    FAIL() << "Missing typed literal method";
}

TEST_F(GlobalObjectTypeTest, TypedReturnEffectsFollowTheCheckedFinallyPaths)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("checked_exits.ets", R"(
        function choose() { try { return 7; } finally { return "changed"; } }
        function guarded(x: Error): string { if (x instanceof Error) { return x.message; } }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() == "choose") {
            auto const &region = *std::get<tir::Try const *>(body->code.statements.front());
            auto const &replaced = std::get<tir::Return>(region.body.statements.front());
            ASSERT_NE(region.path, nullptr);
            EXPECT_EQ(replaced.ReplacedOn(), region.path);
            ASSERT_NE(replaced.value, nullptr);
            EXPECT_TRUE(Checker()->MaybeUnboxType(replaced.value->Type())->IsIntType());
            auto copy = body->code;
            auto unprotected = region;
            copy.statements.front() = &unprotected;
            unprotected.finalizer->statements.front() = replaced;
            EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
            unprotected = region;
            tir::FinalizerPath unrelated {nullptr};
            unprotected.path = &unrelated;
            EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
        } else if (function->Id()->Name() == "guarded") {
            auto const &effect = std::get<tir::Evaluate>(body->code.statements.back());
            EXPECT_TRUE(effect.value->Is<tir::Trap>());
            EXPECT_FALSE(body->code.FallsThrough());
        } else {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        ++seen;
    }
    EXPECT_EQ(seen, 2U);
}

TEST_F(GlobalObjectTypeTest, TypedUnionIndexKeepsTheCheckedIndexMethod)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("union_index_method.ets", R"(
        function read(value: Array<int> | Array<string>, index: () => int): int | string {
            return value[index()];
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "read") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        auto const &sequence = result->As<tir::Sequence>();
        EXPECT_EQ(sequence.code.statements.size(), 2U);
        EXPECT_TRUE(sequence.result->Type()->IsUnionType());
        return;
    }
    FAIL() << "Missing typed union index";
}

TEST_F(GlobalObjectTypeTest, TypedNestedArrayIndexExposesTheCapturedResult)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("nested_array_index.ets", R"(
        function read(i: int): boolean {
            let nested = [[1], [1.0]];
            return nested[i][0] instanceof Int;
        }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (function->Id()->Name() != "read") {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        EXPECT_TRUE(result->Type()->IsBooleanType());
        return;
    }
    FAIL() << "Missing typed nested array index";
}

TEST_F(GlobalObjectTypeTest, TypedUninhabitedEntriesTrapBeforeExecutingTheBody)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("uninhabited_entries.ets", R"(
        class Impossible {
            marker: int = 1;
            constructor(input: never) {}
        }
        function read(input: never): int { return 7; }
        async function wait(input: never): Promise<int> { return 8; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t entries = 0;
    for (auto const &[function, body] : context->bodies) {
        auto impossible = tir::HasUninhabitedParameter(Checker()->Relation(), function->Signature());
        EXPECT_EQ(body->HasImpossibleEntry(), impossible);
        if (!impossible) {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        ASSERT_EQ(body->code.statements.size(), 1U);
        auto const &entry = std::get<tir::Evaluate>(body->code.statements.front());
        EXPECT_TRUE(entry.value->Is<tir::Trap>());
        ++entries;
    }
    EXPECT_EQ(entries, 3U);
}

TEST_F(GlobalObjectTypeTest, TypedGeneratedAsyncImplementationKeepsAwait)
{
    public_lib::Context *context = nullptr;
    InitializeChecker(
        "async_implementation.ets", R"(
        async function read(input: Promise<int>): Promise<int> { return await input; }
    )",
        [&](public_lib::Context *ctx) { context = ctx; },
        [](public_lib::Context *ctx) { const_cast<util::Options *>(ctx->options)->SetStacklessCoros(false); });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    for (auto const &[function, body] : context->bodies) {
        if (!function->IsAsyncImplFunc()) {
            continue;
        }
        EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto *result = ReturnedValue(*body);
        ASSERT_NE(result, nullptr);
        EXPECT_TRUE(result->Is<tir::Await>());
        return;
    }
    FAIL() << "Missing typed async implementation";
}

TEST_F(GlobalObjectTypeTest, TypedComparisonsKeepCheckedWidth)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("numeric_conditions.ets", R"(
        function branch(left: long, right: double): int {
            if (left < right) { return 1; }
            return 0;
        }
        function generic<T extends long>(left: T, right: double): int {
            if (!(left > right)) { return 1; }
            return 0;
        }
        function choose(left: int, right: float): int { return left === right ? 1 : 0; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t seen = 0;
    for (auto const &[function, body] : context->bodies) {
        auto const name = function->Id()->Name();
        if (name == "choose") {
            auto *value = ReturnedValue(*body);
            ASSERT_NE(value, nullptr);
            auto *conditional = value->GetIf<tir::Conditional>();
            ASSERT_NE(conditional, nullptr);
            auto const *comparison = std::get_if<tir::Comparison>(&conditional->condition.operation);
            ASSERT_NE(comparison, nullptr);
            EXPECT_TRUE(comparison->left->Type()->IsIntType());
            EXPECT_TRUE(comparison->right->Type()->IsFloatType());
            EXPECT_TRUE(comparison->type->IsDoubleType());
            EXPECT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
            ++seen;
            continue;
        }
        if (name != "branch" && name != "generic") {
            continue;
        }
        ++seen;
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        auto copy = body->code;
        auto branch = *std::get<tir::If const *>(copy.statements.front());
        copy.statements.front() = &branch;
        EXPECT_EQ(branch.condition.negated, name == "generic");
        auto *comparison = std::get_if<tir::Comparison>(&branch.condition.operation);
        ASSERT_NE(comparison, nullptr);
        EXPECT_TRUE(comparison->left->Type()->IsLongType());
        EXPECT_TRUE(comparison->right->Type()->IsDoubleType());
        auto const checked = *comparison;
        comparison->type = Checker()->GlobalLongType();
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
        *comparison = checked;
        comparison->op = lexer::TokenType::PUNCTUATOR_PLUS;
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
        *comparison = checked;
        comparison->right = nullptr;
        EXPECT_FALSE(tir::VerifyBody(Checker()->Relation(), function, copy));
    }
    EXPECT_EQ(seen, 3U);
}

TEST_F(GlobalObjectTypeTest, TypedCallsKeepReceiverAndDispatch)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("dispatch.ets", R"(
        class Base {
            read(value: string): string { return value; }
        }
        class Child extends Base {
            override read(value: string): string { return super.read(value); }
            forward(value: string): string { return this.read(value); }
        }
        function invoke(reader: Base, value: string): string { return reader.read(value); }
        function asDouble(value: long): double { return value.toDouble(); }
    )", [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t calls = 0;
    for (auto const &[function, body] : context->bodies) {
        if (ReturnedValue(*body) == nullptr) {
            continue;
        }
        auto *call = ReturnedValue(*body)->GetIf<tir::Call>();
        if (call == nullptr) {
            continue;
        }
        ++calls;
        auto name = function->Id()->Name();
        if (name == "asDouble") {
            EXPECT_EQ(call->site.kind, tir::CallSite::Kind::STATIC);
            EXPECT_TRUE(call->primitiveCast);
            ASSERT_EQ(call->inputs.size(), 1U);
            EXPECT_TRUE(call->inputs.front()->Type()->IsLongType());
            EXPECT_TRUE(call->site.result->IsDoubleType());
            continue;
        }
        EXPECT_EQ(call->site.kind, name == "read" ? tir::CallSite::Kind::DIRECT : tir::CallSite::Kind::VIRTUAL);
        ASSERT_EQ(call->inputs.size(), 2U);
        auto const &params = function->Scope()->ParamScope()->Params();
        EXPECT_EQ(call->inputs[0]->As<tir::LocalRead>().variable, params.front());
    }
    EXPECT_EQ(calls, 4U);
}

TEST_F(GlobalObjectTypeTest, RestSlotIsSelectedWithoutRewritingSourceArguments)
{
    std::vector<std::pair<ir::AstNode *, std::vector<ir::Expression *>>> inputs;
    size_t empty = 0;
    size_t pairs = 0;
    size_t forwarded = 0;
    auto output = RunCheckerWithCustomFunc("rest_slots.ets", R"(
        class Values { constructor(...xs: FixedArray<int>) {} }
        class Derived extends Values {}
        function consume(...xs: FixedArray<int>): void {}
        function run(xs: FixedArray<int>) {
            consume();
            consume(1, 2);
            consume(...xs);
            new Values(3, 4);
        }
    )", [&](ir::AstNode *node) {
        if (node->IsScriptFunction()) {
            auto *function = node->AsScriptFunction();
            auto const &bodies = Program()->Binder()->GetContext()->bodies;
            auto it = bodies.find(function);
            if (it == bodies.end()) {
                return;
            }
            for (auto const &statement : it->second->code.statements) {
                auto *eval = std::get_if<tir::Evaluate>(&statement);
                auto *call = eval == nullptr ? nullptr : eval->value->GetIf<tir::Call>();
                if (call == nullptr || !call->site.target->HasRestParameter()) {
                    continue;
                }
                ASSERT_EQ(call->site.ParameterCount(), 1U);
                auto *container = call->inputs.back();
                ASSERT_TRUE(container->Type()->IsArrayType());
                if (auto *elements = container->GetIf<tir::ArrayLiteral>()) {
                    if (elements->elements.empty()) {
                        ++empty;
                    } else {
                        EXPECT_EQ(elements->elements.size(), 2U);
                        ++pairs;
                    }
                } else {
                    EXPECT_TRUE(container->Is<tir::ArrayCopy>());
                    ++forwarded;
                }
            }
            return;
        }
        if (!node->IsCallExpression() && !node->IsNewClassInstanceExpression()) {
            return;
        }
        auto *signature = node->IsCallExpression() ? node->AsCallExpression()->Signature()
                                                   : node->AsNewClassInstanceExpression()->Signature();
        if (!signature->HasRestParameter()) {
            return;
        }
        auto const &args = node->IsCallExpression() ? node->AsCallExpression()->Arguments()
                                                    : node->AsNewClassInstanceExpression()->GetArguments();
        inputs.emplace_back(node, std::vector<ir::Expression *>(args.begin(), args.end()));
    });
    ASSERT_NE(output, nullptr);
    EXPECT_EQ(empty, 2U);
    EXPECT_EQ(pairs, 2U);
    EXPECT_EQ(forwarded, 1U);
    for (auto const &[node, saved] : inputs) {
        auto const &args = node->IsCallExpression() ? node->AsCallExpression()->Arguments()
                                                    : node->AsNewClassInstanceExpression()->GetArguments();
        EXPECT_TRUE(std::equal(args.begin(), args.end(), saved.begin(), saved.end()));
        for (auto *arg : args) {
            EXPECT_EQ(arg->Parent(), node);
        }
    }
}

TEST_F(GlobalObjectTypeTest, EmissionCanReuseCheckedInputs)
{
    InitializeChecker("twice.ets", R"(
        class Payload { static readonly code: int = 2 + 3; }
        function first(values: FixedArray<Payload | null>): Payload | null { return values[0]; }
        function number(): int { return Payload.code; }
    )");
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    const auto &context = *Program()->Binder()->GetContext();
    auto *lines = Program()->CachedLineIndex();
    auto bytes = EHeap::AllocatedSize();
    compiler::CompileQueue queue(2);
    auto first = compiler::EmitProgram(context, queue);
    ASSERT_EQ(first.size(), 1U);
    EXPECT_FALSE(EHeap::IsReadOnly());
    EXPECT_EQ(EHeap::AllocatedSize(), bytes);
    EXPECT_EQ(Program()->CachedLineIndex(), lines);

    SetDebugInfo(true);
    auto second = compiler::EmitProgram(context, queue);
    ASSERT_EQ(second.size(), 1U);
    EXPECT_FALSE(EHeap::IsReadOnly());
    EXPECT_EQ(EHeap::AllocatedSize(), bytes);
    EXPECT_EQ(Program()->CachedLineIndex(), lines);
    const auto &before = *first.begin()->second;
    const auto &after = *second.at(first.begin()->first);
    ASSERT_FALSE(before.functionStaticTable.empty());
    ASSERT_EQ(before.functionStaticTable.size(), after.functionStaticTable.size());
    for (const auto &[name, function] : before.functionStaticTable) {
        const auto &other = after.functionStaticTable.at(name);
        ASSERT_EQ(function.ins.size(), other.ins.size());
        for (size_t i = 0; i < function.ins.size(); ++i) {
            EXPECT_EQ(function.ins[i].ToString(), other.ins[i].ToString());
        }
    }
}

TEST_F(GlobalObjectTypeTest, EmissionRequiresATypedBody)
{
    auto output =
        RunCheckerWithCustomFunc("missing_body.ets", "function read(): int { return 7; }", [&](ir::AstNode *node) {
            if (!node->IsScriptFunction()) {
                return;
            }
            auto *function = node->AsScriptFunction();
            if (function->Id() != nullptr && function->Id()->Name() == "read") {
                EXPECT_EQ(Program()->Binder()->GetContext()->bodies.erase(function), 1U);
            }
        });
    EXPECT_EQ(output, nullptr);
    ASSERT_TRUE(Checker()->IsAnyError());
    EXPECT_NE(GetAnyError().Message().find("typed function body"), std::string::npos);
}

TEST_F(GlobalObjectTypeTest, EmissionRequiresGeneratedBodiesEvenWithoutSyntax)
{
    bool removed = false;
    auto output = RunCheckerWithCustomFunc("generated.ets", R"(
        interface Entry<T> { read(value: T): T }
        class Reader implements Entry<int> {
            read(value: int): int { return value; }
        }
    )",
                                           [&](ir::AstNode *node) {
                                               if (!node->IsMethodDefinition() ||
                                                   node->AsMethodDefinition()->BridgeDeclaration() == nullptr) {
                                                   return;
                                               }
                                               auto *ctx = Program()->Binder()->GetContext();
                                               auto *function = node->AsMethodDefinition()->Function();
                                               auto it = ctx->bodies.find(function);
                                               ASSERT_NE(it, ctx->bodies.end());
                                               EXPECT_EQ(it->second->source, nullptr);
                                               EXPECT_FALSE(function->HasBody());
                                               ctx->bodies.erase(it);
                                               removed = true;
                                           });
    ASSERT_TRUE(removed);
    EXPECT_EQ(output, nullptr);
    ASSERT_TRUE(Checker()->IsAnyError());
    EXPECT_NE(GetAnyError().Message().find("missing typed function body"), std::string::npos);
}

TEST_F(GlobalObjectTypeTest, StaticAndInstanceMethodsUseDistinctTables)
{
    auto output = RunCheckerWithCustomFunc("dispatch.ets", R"(
        class A {
            static f(x: int): int { return x; }
            f(x: int): int { return -x; }
        }
    )",
                                           [](ir::AstNode *) {});
    ASSERT_NE(output, nullptr) << GetAnyError().Message();
    bool found = false;
    for (auto const &[name, method] : output->functionInstanceTable) {
        if (name.find(".A.f:") != std::string::npos) {
            EXPECT_EQ(output->functionStaticTable.count(name), 1U);
            found = true;
        }
    }
    EXPECT_TRUE(found);
}

TEST_F(GlobalObjectTypeTest, EmissionRejectsDuplicateEntries)
{
    auto output =
        RunCheckerWithCustomFunc("duplicate.ets", "function run(): int { return 7; }", [&](ir::AstNode *node) {
            if (node->IsScriptFunction() && node->AsScriptFunction()->Id() != nullptr &&
                node->AsScriptFunction()->Id()->Name() == "run") {
                Program()->Binder()->FunctionScopes().push_back(node->AsScriptFunction()->Scope());
            }
        });
    EXPECT_EQ(output, nullptr);
    ASSERT_TRUE(Checker()->IsAnyError());
    EXPECT_NE(GetAnyError().Message().find("duplicate typed entry"), std::string::npos);
}

TEST_F(GlobalObjectTypeTest, EmissionRejectsSwappedSlotsOfTheSameType)
{
    auto output = RunCheckerWithCustomFunc(
        "swapped.ets", "function sub(x: int, y: int): int { return x - y; }", [&](ir::AstNode *node) {
            if (node->IsScriptFunction() && node->AsScriptFunction()->Id() != nullptr &&
                node->AsScriptFunction()->Id()->Name() == "sub") {
                auto &params = node->AsScriptFunction()->Scope()->ParamScope()->Params();
                ASSERT_EQ(params.size(), 2U);
                std::swap(params[0], params[1]);
            }
        });
    EXPECT_EQ(output, nullptr);
    ASSERT_TRUE(Checker()->IsAnyError());
    EXPECT_NE(GetAnyError().Message().find("incompatible typed entry"), std::string::npos);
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
        compiler::Emitter emitter(*context->options, *Checker()->GetGlobalTypesHolder(), Checker()->Constants());
        compiler::CodeGen first(&firstArena, &firstSpiller, emitter, scope);
        compiler::CodeGen second(&secondArena, &secondSpiller, emitter, scope);
        auto const *body = context->bodies.at(node->AsScriptFunction());
        compiler::FunctionCompiler::Compile(&first, body);
        compiler::FunctionCompiler::Compile(&second, body);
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

TEST_F(GlobalObjectTypeTest, WideningAnIntegerIgnoresNegativeZeroInTheOrigin)
{
    bool exercised = false;
    auto output =
        RunCheckerWithCustomFunc("origin.ets", "function widen(x: int): double { return x; }", [&](ir::AstNode *node) {
            if (!node->IsScriptFunction() || node->AsScriptFunction()->Id() == nullptr ||
                node->AsScriptFunction()->Id()->Name() != "widen") {
                return;
            }
            auto *function = node->AsScriptFunction();
            auto *ctx = Program()->Binder()->GetContext();
            auto *body = ctx->bodies.at(function);
            auto copy = body->code;
            auto &result = std::get<tir::Return>(copy.statements.back()).value;
            ASSERT_TRUE(result->Is<tir::Call>());
            auto call = result->As<tir::Call>();
            ASSERT_TRUE(call.primitiveCast);
            ASSERT_EQ(call.inputs.size(), 1U);
            auto *read = call.inputs.front()->GetIf<tir::LocalRead>();
            ASSERT_NE(read, nullptr);
            auto *zero = ctx->AllocNode<ir::NumberLiteral>(lexer::Number(int32_t {0}));
            auto *origin = ctx->AllocNode<ir::UnaryExpression>(zero, lexer::TokenType::PUNCTUATOR_MINUS);
            call.inputs.front() = tir::ValueBuilder(ctx, origin).CreateRead(read->variable);
            result = tir::ValueBuilder(ctx, result->origin).CreateCall(call.site, std::move(call.inputs));
            tir::Body moved {nullptr, std::move(copy)};
            ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, moved));
            compiler::Emitter emitter(*ctx->options, *Checker()->GetGlobalTypesHolder(), Checker()->Constants());
            compiler::CompileJob original(emitter, function->Scope(), body);
            compiler::CompileJob changed(emitter, function->Scope(), &moved);
            original.Run();
            changed.Run();
            auto const &before = original.GetProgramElement()->Function()->ins;
            auto const &after = changed.GetProgramElement()->Function()->ins;
            ASSERT_EQ(before.size(), after.size());
            for (size_t i = 0; i < before.size(); ++i) {
                EXPECT_EQ(before[i].ToString(), after[i].ToString());
            }
            exercised = true;
        });
    EXPECT_NE(output, nullptr);
    EXPECT_TRUE(exercised);
}

TEST_F(GlobalObjectTypeTest, DebugStoresSurviveSpillingAndSharedOrigins)
{
    std::string source = "function pressure(input: int): int {\n";
    // Force stores beyond the eight-bit register range.
    for (size_t i = 0; i < 265U; ++i) {
        source += "let slot" + std::to_string(i) + ": int = input;\n";
    }
    source += R"(
        try {
            if (input < 0) { throw new Error("negative"); }
            return slot264;
        } catch (failure) {
            return slot0;
        }
    })";
    bool exercised = false;
    auto output = RunCheckerWithCustomFunc("debug_stores.ets", source, [&](ir::AstNode *node) {
        if (!node->IsScriptFunction() || node->AsScriptFunction()->Id() == nullptr ||
            node->AsScriptFunction()->Id()->Name() != "pressure") {
            return;
        }
        auto *function = node->AsScriptFunction();
        auto *ctx = Program()->Binder()->GetContext();
        auto *body = ctx->bodies.at(function);
        auto copy = body->code;
        auto region = *std::get<tir::Try const *>(copy.statements.back());
        region.origin = function;
        region.handlers.front().origin = function;
        copy.statements.back() = &region;
        tir::Body moved {nullptr, std::move(copy)};
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, moved));

        compiler::Emitter emitter(*ctx->options, *Checker()->GetGlobalTypesHolder(), Checker()->Constants());
        compiler::CompileJob original(emitter, function->Scope(), body);
        SetDebugInfo(true);
        compiler::CompileJob debug(emitter, function->Scope(), &moved);
        SetDebugInfo(false);
        original.Run();
        debug.Run();
        auto const &a = *original.GetProgramElement()->Function();
        auto const &b = *debug.GetProgramElement()->Function();
        ASSERT_EQ(a.ins.size(), b.ins.size());
        EXPECT_EQ(a.regsNum, b.regsNum);
        bool differentLine = false;
        for (size_t i = 0; i < a.ins.size(); ++i) {
            EXPECT_EQ(a.ins[i].ToString(), b.ins[i].ToString());
            EXPECT_EQ(a.ins[i].IsDevirtual(), b.ins[i].IsDevirtual());
            differentLine |= a.ins[i].insDebug.LineNumber() != b.ins[i].insDebug.LineNumber();
        }
        EXPECT_TRUE(differentLine);
        ASSERT_EQ(a.catchBlocks.size(), 1U);
        ASSERT_EQ(b.catchBlocks.size(), 1U);
        auto const &before = a.catchBlocks.front();
        auto const &after = b.catchBlocks.front();
        EXPECT_EQ(before.exceptionRecord, after.exceptionRecord);
        EXPECT_EQ(before.tryBeginLabel, after.tryBeginLabel);
        EXPECT_EQ(before.tryEndLabel, after.tryEndLabel);
        EXPECT_EQ(before.catchBeginLabel, after.catchBeginLabel);
        EXPECT_EQ(before.catchEndLabel, after.catchEndLabel);

        size_t checked = 0;
        for (auto const &local : b.localVariableDebug) {
            if (local.name != "slot264" && local.name != "failure" && local.name != "slot0") {
                continue;
            }
            ASSERT_LT(local.start, b.ins.size());
            EXPECT_GT(local.length, 0U);
            EXPECT_LE(local.start + local.length, b.ins.size());
            EXPECT_EQ(b.ins[local.start].Def(), static_cast<size_t>(local.reg)) << local.name;
            if (local.name == "failure") {
                EXPECT_GT(local.reg, 255);
            }
            ++checked;
        }
        EXPECT_EQ(checked, 3U);
        exercised = true;
    });
    EXPECT_TRUE(exercised);
    ASSERT_NE(output, nullptr) << GetAnyError().Message();
}

TEST_F(GlobalObjectTypeTest, ConcurrentEmissionRetainsGenericAndFinalizerProtocols)
{
    bool exercised = false;
    auto output = RunCheckerWithCustomFunc("concurrent_result.ets", R"(
        function evaluate<T extends int | undefined>(value: T): T {
            try { return value; } finally { let counter = 0; counter += 1; }
        }
        function main() { evaluate<int>(1); evaluate<undefined>(undefined); }
    )", [&](ir::AstNode *node) {
        if (!node->IsScriptFunction() || node->AsScriptFunction()->Id() == nullptr ||
            node->AsScriptFunction()->Id()->Name() != "evaluate") {
            return;
        }
        auto *context = Program()->Binder()->GetContext();
        auto *scope = node->AsScriptFunction()->Scope();
        std::array<std::size_t, 4> instructionCounts {};
        std::array<std::thread, 4> workers;
        auto const *body = context->bodies.at(node->AsScriptFunction());
        compiler::Emitter emitter(*context->options, *Checker()->GetGlobalTypesHolder(), Checker()->Constants());
        std::array<std::unique_ptr<compiler::CompileJob>, 4> jobs;
        for (auto &job : jobs) {
            job = std::make_unique<compiler::CompileJob>(emitter, scope, body);
        }
        std::atomic<std::size_t> ready {0};
        for (std::size_t i = 0; i < workers.size(); ++i) {
            workers[i] = std::thread([&, i] {
                ready.fetch_add(1);
                while (ready.load() != workers.size()) {
                    std::this_thread::yield();
                }
                jobs[i]->Run();
                instructionCounts[i] = jobs[i]->GetProgramElement()->Function()->ins.size();
            });
        }
        for (auto &worker : workers) {
            worker.join();
        }
        EXPECT_GT(instructionCounts.front(), 0U);
        for (auto count : instructionCounts) {
            EXPECT_EQ(count, instructionCounts.front());
        }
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

TEST_F(GlobalObjectTypeTest, EmptyProgramLeavesBuiltinHeadersAndObjectMembersUnresolved)
{
    ASSERT_TRUE(CheckSource("empty.ets", "module empty"));
    auto *checker = Checker();
    auto *globals = checker->GetGlobalTypesHolder();
    auto *object = checker->GlobalObjectType();
    ASSERT_NE(object, nullptr);
    EXPECT_FALSE(object->GetDeclNode()->AsClassDefinition()->IsClassDefinitionChecked());
    for (auto const &[name, id] : globals->BuiltinNames()) {
        if (id != checker::GlobalTypeId::OBJECT_BUILTIN) {
            EXPECT_EQ(globals->Get(id), nullptr) << name.Utf8();
        }
    }

    auto *string = checker->GlobalBuiltinStringType();
    ASSERT_NE(string, nullptr);
    auto *prelude = checker->Binder()->TopScope()->Prelude();
    auto *binding = prelude->FindLocal("String", varbinder::ResolveBindingOptions::ALL);
    ASSERT_NE(binding, nullptr);
    EXPECT_EQ(binding->TsType(), string);
    EXPECT_TRUE(binding->HasFlag(varbinder::VariableFlags::BUILTIN_TYPE));
    EXPECT_EQ(globals->Get(checker::GlobalTypesHolder::FunctionId(1)), nullptr);
    EXPECT_EQ(globals->Get(checker::GlobalTypesHolder::TupleId(2)), nullptr);
}

TEST_F(GlobalObjectTypeTest, DeclaredArrowRequiresOnlyItsInvocationArity)
{
    ASSERT_TRUE(CheckSource("arrow.ets", "function use(f: (n: int) => int): void {}"));
    auto *globals = Checker()->GetGlobalTypesHolder();
    EXPECT_EQ(globals->Get(checker::GlobalTypesHolder::FunctionId(0)), nullptr);
    EXPECT_NE(globals->Get(checker::GlobalTypesHolder::FunctionId(1)), nullptr);
    EXPECT_EQ(globals->Get(checker::GlobalTypesHolder::FunctionId(2)), nullptr);
    EXPECT_EQ(globals->Get(checker::GlobalTypeId::FUNCTIONN_CLASS), nullptr);
}

TEST_F(GlobalObjectTypeTest, UnusedImportedTypesPublishNamesWithoutBindingMembers)
{
    ASSERT_TRUE(CheckSource("empty.ets", "module empty"));
    auto *prelude = Checker()->Binder()->TopScope()->Prelude();
    for (auto name : {"ArrayBuffer", "ArrayBufferView"}) {
        auto *variable = prelude->FindLocal(name, varbinder::ResolveBindingOptions::ALL);
        ASSERT_NE(variable, nullptr);
        auto *decl = variable->Declaration()->Node();
        ASSERT_TRUE(decl->IsClassDefinition() || decl->IsTSInterfaceDeclaration());
        EXPECT_EQ(decl->Scope(), nullptr);
        EXPECT_EQ(variable->TsType(), nullptr);
        auto *again = prelude->FindLocal(name, varbinder::ResolveBindingOptions::ALL);
        ASSERT_EQ(variable, again);
        EXPECT_EQ(decl, again->Declaration()->Node());
        EXPECT_EQ(decl->Scope(), nullptr);
        EXPECT_EQ(variable->TsType(), nullptr);
        size_t methods = 0;
        decl->IterateRecursively([&](ir::AstNode *node) {
            if (node->IsMethodDefinition()) {
                ++methods;
                EXPECT_EQ(node->AsMethodDefinition()->Id()->Variable(), nullptr);
                EXPECT_EQ(node->AsMethodDefinition()->Function()->Scope(), nullptr);
            }
        });
        EXPECT_GT(methods, 0U);
    }
}

TEST_F(GlobalObjectTypeTest, CheckedImportsBindOnlyTheRequestedSpelling)
{
    ASSERT_TRUE(CheckSource("empty.ets", "module empty"));
    auto *binder = Checker()->Binder();
    auto *caller = binder->TopScope();
    auto *array = caller->Prelude()->FindLocal("ArrayBuffer", varbinder::ResolveBindingOptions::ALL);
    ASSERT_NE(array, nullptr);
    auto *core = array->GetScope()->DeclaringProgram();
    auto *scope = core->GlobalScope();
    auto *index = core->GetImportInfo().Interface();
    ASSERT_NE(index, nullptr);
    ASSERT_NE(core->Declarations(), nullptr);
    ASSERT_NE(index->FindImport("Type"), nullptr);
    ASSERT_NE(index->FindImport("annotation"), nullptr);
    for (auto *statement : core->Ast()->Statements()) {
        EXPECT_FALSE(statement->IsImportDeclaration());
    }
    const auto &requests = core->Declarations()->requests;
    ASSERT_EQ(requests.size(), 1U);
    auto *target = requests.front().target;
    ASSERT_NE(target, nullptr);
    EXPECT_EQ(target->ModuleName(), "arkruntime");
    EXPECT_EQ(scope->Bindings().count("Type"), 0U);
    EXPECT_EQ(scope->Bindings().count("annotation"), 0U);
    auto *binding = scope->FindLocal("Type", varbinder::ResolveBindingOptions::ALL);
    ASSERT_NE(binding, nullptr);
    EXPECT_EQ(binding, binder->FindNamedExport(target, "Type"));
    EXPECT_EQ(binding, scope->Bindings().at("Type"));
    EXPECT_TRUE(scope->IsForeignBinding("Type"));
    EXPECT_EQ(binding, scope->FindLocal("Type", varbinder::ResolveBindingOptions::ALL));
    EXPECT_EQ(scope->Bindings().count("annotation"), 0U);
    EXPECT_EQ(binder->TopScope(), caller);
    EXPECT_EQ(binder->Program(), Program());
}

TEST_F(GlobalObjectTypeTest, ImportedTypeAnnotationsDoNotRequestMembers)
{
    ASSERT_TRUE(CheckSource("buffer.ets", R"(
        function identity(buf: ArrayBuffer): ArrayBuffer { return buf; }
    )"));
    auto *prelude = Checker()->Binder()->TopScope()->Prelude();
    auto *process = prelude->FindLocal("StdProcess", varbinder::ResolveBindingOptions::ALL);
    ASSERT_NE(process, nullptr);
    auto *ns = process->Declaration()->Node()->AsClassDefinition();
    ASSERT_TRUE(ns->IsNamespaceTransformed());
    EXPECT_EQ(ns->Scope(), nullptr);
    auto *buffer = prelude->FindLocal("ArrayBuffer", varbinder::ResolveBindingOptions::ALL);
    ASSERT_NE(buffer, nullptr);
    auto *cls = buffer->Declaration()->Node()->AsClassDefinition();
    ASSERT_NE(cls->TsType(), nullptr);
    ASSERT_FALSE(cls->Body().empty());
    auto *method = cls->FindChild([](auto *node) { return node->IsMethodDefinition(); });
    ASSERT_NE(method, nullptr);
    EXPECT_EQ(method->AsMethodDefinition()->Id()->Variable(), nullptr);
    EXPECT_FALSE(cls->TsType()->AsObjectType()->ConstructSignatures(Checker()).empty());
    EXPECT_NE(method->AsMethodDefinition()->Id()->Variable(), nullptr);
}

TEST_F(GlobalObjectTypeTest, FirstImportedTypeUsePreservesOverloadSyntax)
{
    ir::ClassDefinition *date = nullptr;
    std::vector<ir::AstNode *> members;
    ASSERT_TRUE(CheckSource("dates.ets", R"(
        function dates(): Date[] { return [new Date(0 as long), new Date()]; }
    )", [&](public_lib::Context *context) {
        auto *prelude = context->parserProgram->Binder()->TopScope()->Prelude();
        auto *var = prelude->FindLocal("Date", varbinder::ResolveBindingOptions::ALL);
        ASSERT_NE(var, nullptr);
        date = var->Declaration()->Node()->AsClassDefinition();
        ASSERT_EQ(date->Scope(), nullptr);
        EXPECT_TRUE(date->InternalName().Is("std.core.Date"));
        ASSERT_FALSE(date->Body().empty());
        members.assign(date->Body().begin(), date->Body().end());
    }));
    ASSERT_NE(date, nullptr);
    ASSERT_NE(date->Scope(), nullptr);
    ASSERT_EQ(members.size(), date->Body().size());
    varbinder::Variable *ctor = nullptr;
    size_t constructors = 0;
    for (size_t i = 0; i < members.size(); ++i) {
        auto *member = members[i];
        EXPECT_EQ(date->Body()[i], member);
        EXPECT_EQ(member->Parent(), date);
        if (!member->IsMethodDefinition() || !member->AsMethodDefinition()->IsConstructor()) {
            continue;
        }
        auto *method = member->AsMethodDefinition();
        if (constructors++ == 0) {
            ctor = method->Id()->Variable();
            ASSERT_NE(ctor, nullptr);
        }
        EXPECT_EQ(method->Id()->Variable(), ctor);
        EXPECT_NE(method->Function()->Scope(), nullptr);
    }
    EXPECT_GT(constructors, 1U);
    EXPECT_EQ(ir::ConstructorsInOrder(date).size(), constructors);
}

TEST_F(GlobalObjectTypeTest, LoweringLeavesUnusedBuiltinMethodsUnchanged)
{
    std::vector<std::pair<ir::ScriptFunction *, checker::Signature const *>> methods;
    InitializeChecker("empty.ets", "module empty", [&](public_lib::Context *context) {
        auto *builder = context->GetChecker()->GlobalStringBuilderBuiltinType()->GetDeclNode();
        ASSERT_FALSE(builder->AsClassDefinition()->Body().empty());
        builder->IterateRecursively([&](ir::AstNode *node) {
            if (node->IsScriptFunction()) {
                auto *function = node->AsScriptFunction();
                methods.emplace_back(function, function->Signature());
            }
        });
    });
    ASSERT_FALSE(Checker()->IsAnyError());
    ASSERT_FALSE(methods.empty());
    for (auto [method, signature] : methods) {
        EXPECT_EQ(method->Signature(), signature);
    }
}

TEST_F(GlobalObjectTypeTest, UnboxingPreservesDeclaredAndSpecializedFieldTypes)
{
    InitializeChecker("field_slots.ets", R"(
        class Cell<T> {
            value: T;
            count: int = 0;
            constructor(value: T) { this.value = value; }
        }
        function read(cell: Cell<int>): int { return cell.value + cell.count; }
    )", [&](public_lib::Context *context) {
        auto *checker = context->GetChecker();
        auto *cell = FindClassType(checker->Binder(), "Cell")->AsObjectType();
        varbinder::LocalVariable *count = cell->InstanceFields(checker).at("count");
        auto *source = count->TsType();
        ASSERT_TRUE(source->IsObjectType());
        auto *read = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
            return node->IsMemberExpression() && node->AsMemberExpression()->Property()->IsIdentifier() &&
                   node->AsMemberExpression()->Property()->AsIdentifier()->Name() == "value" &&
                   node->AsMemberExpression()->Object()->IsIdentifier();
        });
        ASSERT_NE(read, nullptr);
        auto *receiver = read->AsMemberExpression()->Object()->TsType()->AsObjectType();
        ASSERT_EQ(receiver->InstanceFields(checker).at("value")->TsType(), source);
        compiler::UnboxPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        EXPECT_TRUE(count->Declaration()->Node()->AsClassProperty()->TsType()->IsIntType());
        EXPECT_EQ(count->TsType(), source);
        EXPECT_EQ(receiver->InstanceFields(checker).at("value")->TsType(), source);
        EXPECT_EQ(receiver->InstanceFields(checker).at("count")->TsType(), source);
    });
}

TEST_F(GlobalObjectTypeTest, LoweringReplacesSignaturesWithoutEditingSharedRecords)
{
    bool lowered = false;
    InitializeChecker("signature_views.ets", R"(
        class Bounded<T extends int> { identity(value: T): T { return value; } }
        function numeric(value: int): int { return value + 1; }
        function reference(value: string): string { return value; }
        function main(): void { numeric(1); reference("value"); }
    )", [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        auto findFunction = [root](std::string_view name) {
            auto *node = root->FindChild([name](ir::AstNode *candidate) {
                return candidate->IsScriptFunction() && candidate->AsScriptFunction()->Id() != nullptr &&
                       candidate->AsScriptFunction()->Id()->Name().Utf8() == name;
            });
            return node == nullptr ? nullptr : node->AsScriptFunction();
        };
        auto *numeric = findFunction("numeric");
        auto *reference = findFunction("reference");
        auto *identity = findFunction("identity");
        ASSERT_NE(numeric, nullptr);
        ASSERT_NE(reference, nullptr);
        ASSERT_NE(identity, nullptr);
        auto *source = numeric->Signature();
        auto *parameter = source->Params()[0];
        auto *sourceParameterType = parameter->TsType();
        auto *sourceResultType = source->ReturnType();
        auto *referenceSource = reference->Signature();
        auto *typeParameter = identity->Signature()->Params()[0]->TsType()->AsTypeParameter();
        auto *bound = typeParameter->GetConstraintType();
        compiler::UnboxPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        EXPECT_NE(numeric->Signature(), source);
        EXPECT_EQ(source->Params()[0], parameter);
        EXPECT_EQ(parameter->TsType(), sourceParameterType);
        EXPECT_EQ(source->ReturnType(), sourceResultType);
        EXPECT_TRUE(sourceParameterType->IsObjectType());
        EXPECT_TRUE(sourceResultType->IsObjectType());
        EXPECT_TRUE(numeric->Signature()->Params()[0]->TsType()->IsIntType());
        EXPECT_TRUE(numeric->Signature()->ReturnType()->IsIntType());
        auto const &slot = checker::RuntimeTypeQuery(context->GetChecker()->Types())
                               .Get(numeric->Signature()->ReturnType(), checker::RuntimeTypeUse::RETURN);
        EXPECT_EQ(slot.kind, checker::RuntimeType::Kind::PRIMITIVE);
        EXPECT_EQ(reference->Signature(), referenceSource);
        EXPECT_EQ(typeParameter->GetConstraintType(), bound);
        EXPECT_TRUE(bound->IsObjectType());
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, GeneratedAnnotationsKeepCheckedCallableTypes)
{
    bool checked = false;
    InitializeChecker("checked_arrow_annotation.ets", R"(
        function consume(callback: (value: int) => int): int { return callback(1); }
    )", [&](public_lib::Context *context) {
        auto *declaration = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
            return node->IsScriptFunction() && node->AsScriptFunction()->Id() != nullptr &&
                   node->AsScriptFunction()->Id()->Name().Is("consume");
        });
        ASSERT_NE(declaration, nullptr);
        auto *function = declaration->AsScriptFunction();
        auto *arrow = function->Signature()->Params()[0]->TsType();
        ASSERT_TRUE(arrow->IsArrowType());
        auto resolve = [&](checker::Type *type) {
            auto *node = context->AllocNode<ir::OpaqueTypeNode>(type, context->Allocator());
            return checker::TypeResolver(context->GetChecker()).Resolve(node);
        };
        auto *resolved = resolve(arrow);
        ASSERT_NE(resolved, nullptr);
        EXPECT_TRUE(context->GetChecker()->Relation()->IsIdenticalTo(arrow, resolved));

        auto *method = function->Id()->Variable()->TsType()->AsMethodType();
        auto *resolvedMethod = resolve(method);
        ASSERT_NE(resolvedMethod, nullptr);
        ASSERT_TRUE(resolvedMethod->IsMethodType());
        EXPECT_EQ(resolvedMethod->AsMethodType()->CallSignatures(), method->CallSignatures());
        checked = true;
    });
    EXPECT_TRUE(checked);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, PublishedSignaturesIgnoreLaterBindingEdits)
{
    InitializeChecker("_.ets", "");
    auto *checker = Checker();
    auto *info = Allocator()->New<checker::SignatureInfo>(checker->Types());
    auto *decl = Allocator()->New<varbinder::ParameterDecl>("p");
    auto *binding = Allocator()->New<varbinder::LocalVariable>(decl, varbinder::VariableFlags::LOCAL);
    binding->SetTsType(checker->GlobalIntType());
    info->params.push_back(Allocator()->New<checker::SignatureParameter>(binding));
    info->minArgCount = 1;
    auto *source = Allocator()->New<checker::Signature>(info, checker->GlobalIntType());
    auto *first = checker->CreateArrowType(source);
    auto *second = checker->CreateArrowType(source);
    auto *relation = checker->Relation();
    EXPECT_TRUE(relation->IsIdenticalTo(first, second));
    EXPECT_EQ(first->ArrowSignature()->Params()[0], source->Params()[0]);

    // Both binder state and the consumed construction builder can change without
    // retargeting a published signature or invalidating a cached relation answer.
    binding->SetTsType(checker->GlobalBooleanType());
    info->params.clear();
    info->minArgCount = 0;
    EXPECT_EQ(source->Params().size(), 1U);
    EXPECT_EQ(source->MinArgCount(), 1U);
    EXPECT_EQ(source->Params()[0]->TsType(), checker->GlobalIntType());
    EXPECT_EQ(first->ArrowSignature()->Params()[0]->TsType(), checker->GlobalIntType());
    EXPECT_TRUE(relation->IsIdenticalTo(first, second));
    EXPECT_EQ(source->WithReturnType(source->ReturnType()), source);

    auto *specialized = source->MapTypes(
        [&](auto *, size_t) { return checker->GlobalBooleanType(); },
        [&](auto *) { return checker->GlobalBooleanType(); });
    auto *different = checker->CreateArrowType(specialized);
    EXPECT_FALSE(relation->IsIdenticalTo(first, different));
    EXPECT_EQ(source->ReturnType(), checker->GlobalIntType());
    EXPECT_EQ(second->ArrowSignature()->ReturnType(), checker->GlobalIntType());
}

TEST_F(GlobalObjectTypeTest, MethodGroupsShareStableSignaturesWithoutSharingAnEditableArray)
{
    InitializeChecker("_.ets", "");
    auto *checker = Checker();
    auto *info = Allocator()->New<checker::SignatureInfo>(checker->Types());
    auto *first = Allocator()->New<checker::Signature>(info, checker->GlobalIntType());
    auto *second = first->WithReturnType(checker->GlobalBooleanType());
    checker::MethodType group(checker->Types(), "method",
                              ArenaVector<checker::Signature const *> {{first}, Allocator()->Adapter()});
    auto *extended = group.WithAddedSignature(second);
    ASSERT_EQ(group.CallSignatures().size(), 1U);
    ASSERT_EQ(extended->CallSignatures().size(), 2U);
    EXPECT_EQ(group.CallSignatures()[0], first);
    EXPECT_EQ(extended->CallSignatures()[0], first);
    EXPECT_EQ(extended->CallSignatures()[1], second);
    EXPECT_FALSE(group.IsArrowType());
    EXPECT_FALSE(checker->CreateArrowType(first)->IsMethodType());
}

TEST_F(GlobalObjectTypeTest, TypeDomainsRejectForeignValuesEvenWithSharedArena)
{
    InitializeChecker("_.ets", "function main() {}");
    checker::GlobalTypeContext foreign(Allocator());
    auto *local = Checker()->GlobalIntType();
    auto *other = foreign.GlobalTypes()->GlobalIntType();
    EXPECT_NE(&local->Domain(), &other->Domain());
    tir::ValueBuilder values(Program()->Binder()->GetContext(), Program()->Ast());
    EXPECT_DEATH((void)values.CreateConstant({other, int64_t {1}}), "different storage domains");
    EXPECT_DEATH(Checker()->Types().InternArray(other, false), "different storage domains");
    EXPECT_DEATH(checker::RuntimeTypeQuery(Checker()->Types()).Get(other), "different storage domains");
    EXPECT_DEATH((void)Allocator()->New<checker::ArrayType>(Checker()->Types(), other, false),
                 "different storage domains");
    EXPECT_DEATH(Checker()->Relation()->IsIdenticalTo(other, other), "different storage domains");
    EXPECT_DEATH(Checker()->Relation()->IsAssignableTo(local, other), "different storage domains");
    EXPECT_DEATH(checker::CreateUnionType(Checker(), {other}), "different storage domains");
    auto *parameter = Allocator()->New<checker::TypeParameter>(Checker()->Types());
    EXPECT_DEATH(parameter->SetConstraintType(other), "different storage domains");
    EXPECT_NO_THROW(parameter->SetConstraintType(local));
    EXPECT_NO_THROW(Checker()->Types().InternArray(local, false));
}

TEST_F(GlobalObjectTypeTest, SignaturesAndBuiltinSlotsRejectForeignDomains)
{
    InitializeChecker("_.ets", "function main() {}");
    auto &types = Checker()->Types();
    checker::GlobalTypeContext foreign(Allocator());
    auto *local = Checker()->GlobalIntType();
    auto *other = foreign.GlobalTypes()->GlobalIntType();
    auto *info = Allocator()->New<checker::SignatureInfo>(types);
    auto *decl = Allocator()->New<varbinder::ParameterDecl>("p");
    auto *binding = Allocator()->New<varbinder::LocalVariable>(decl, varbinder::VariableFlags::LOCAL);
    binding->SetTsType(local);
    info->params.push_back(Allocator()->New<checker::SignatureParameter>(binding));
    auto *signature = Allocator()->New<checker::Signature>(info, local);
    EXPECT_DEATH((void)signature->WithReturnType(other), "different storage domains");
    EXPECT_DEATH((void)Allocator()->New<checker::Signature>(info, other), "different storage domains");
    auto *foreignInfo = Allocator()->New<checker::SignatureInfo>(foreign);
    auto *foreignSignature = Allocator()->New<checker::Signature>(foreignInfo, other);
    EXPECT_DEATH((void)Allocator()->New<checker::ArrowType>(types, foreignSignature),
                 "different storage domains");
    binding->SetTsType(other);
    // Semantic shape no longer follows later edits to the parameter binding.
    EXPECT_NO_FATAL_FAILURE(signature->CheckDomain(types));
    EXPECT_EQ(signature->Params()[0]->TsType(), local);
    info->params.push_back(Allocator()->New<checker::SignatureParameter>(binding));
    EXPECT_DEATH((void)Allocator()->New<checker::Signature>(info, local), "different storage domains");
    EXPECT_DEATH(types.GlobalTypes()->SetIfAbsent(checker::GlobalTypeId::INT, other), "different storage domains");
    EXPECT_EQ(types.GlobalTypes()->GlobalIntType(), local);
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
    EXPECT_EQ(first.Names().NextLambda(), 0U);
    EXPECT_EQ(first.Names().NextLambda(), 1U);
    EXPECT_EQ(second.Names().NextLambda(), 0U);
    auto *firstIdent = compiler::Gensym(&first);
    auto *secondIdent = compiler::Gensym(&second);
    EXPECT_NE(firstIdent->Name(), secondIdent->Name());
}

TEST_F(GlobalObjectTypeTest, EmitterDependenciesBelongToCompilationAndProgram)
{
    InitializeChecker("_.ets", "class A {}\n");
    util::DiagnosticEngine diagnostics;
    util::Options options("es2panda", diagnostics);
    compiler::Emitter firstEmitter(options, *Checker()->GetGlobalTypesHolder(), Checker()->Constants());
    compiler::Emitter secondEmitter(options, *Checker()->GetGlobalTypesHolder(), Checker()->Constants());
    auto *firstName = &firstEmitter.AddDependence("shared");
    auto *secondName = &secondEmitter.AddDependence("shared");
    EXPECT_NE(firstName, secondName);
    std::array<const std::string *, 4> observed {};
    std::array<std::thread, 4> jobs;
    for (std::size_t i = 0; i < jobs.size(); ++i) {
        jobs[i] = std::thread([&, i]() {
            observed[i] = &firstEmitter.AddDependence("shared");
            for (std::size_t j = 0; j < 32; ++j) {
                firstEmitter.AddDependence(std::to_string(i) + ":" + std::to_string(j));
            }
        });
    }
    for (auto &job : jobs) {
        job.join();
    }
    for (auto *name : observed) {
        EXPECT_EQ(name, firstName);
    }
    EXPECT_EQ(&secondEmitter.AddDependence("shared"), secondName);
}

TEST_F(GlobalObjectTypeTest, ImportCachesAreIsolatedAndRetainBorrowedBuffers)
{
    public_lib::Context first;
    public_lib::Context second;
    auto &sources = *first.importCache;
    auto *original = first.KeepImport(sources.Store("module", util::ModuleKind::MODULE, "module.ets", "original"));
    second.importCache->Store("module", util::ModuleKind::MODULE, "module.ets", "independent");
    EXPECT_EQ(std::get<std::string>(sources.Find("module")->contents), "original");
    EXPECT_EQ(std::get<std::string>(second.importCache->Find("module")->contents), "independent");

    auto *promoted = first.KeepImport(sources.Store("module", util::ModuleKind::CACHE_DECL, "", "declaration"));
    EXPECT_EQ(std::get<std::string>(promoted->contents), "declaration");
    EXPECT_EQ(promoted->path, "module.ets");
    EXPECT_EQ(sources.Find("module").get(), promoted);
    auto duplicate = sources.Store("module", util::ModuleKind::MODULE, "other.ets", "duplicate");
    EXPECT_EQ(sources.Find("module").get(), promoted);
    EXPECT_EQ(std::get<std::string>(duplicate->contents), "duplicate");
    auto usage = sources.SourceUsage();
    EXPECT_EQ(usage.count, 1U);
    EXPECT_EQ(usage.used, std::string_view("declaration").size());
    EXPECT_GE(usage.capacity, usage.used);
    sources.Clear();
    EXPECT_EQ(sources.SourceUsage().used, 0U);
    EXPECT_EQ(sources.Find("module"), nullptr);
    EXPECT_EQ(std::get<std::string>(original->contents), "original");
    EXPECT_EQ(std::get<std::string>(promoted->contents), "declaration");
    EXPECT_EQ(std::get<std::string>(duplicate->contents), "duplicate");
}

TEST_F(GlobalObjectTypeTest, ImportBuffersOutliveSessionOwnerWhileContextRetainsThem)
{
    public_lib::Context consumer;
    std::weak_ptr<parser::ImportCache> lifetime;
    std::string_view borrowed;
    {
        public_lib::Context session;
        consumer.importCache = session.importCache;
        lifetime = session.importCache;
        session.importCache->Store("module", util::ModuleKind::MODULE, "module.ets", "source");
        auto *buffer = consumer.KeepImport(consumer.importCache->Find("module"));
        borrowed = std::get<std::string>(buffer->contents);
    }
    EXPECT_FALSE(lifetime.expired());
    EXPECT_EQ(borrowed, "source");
    consumer.importCache.reset();
    EXPECT_TRUE(lifetime.expired());
    EXPECT_EQ(borrowed, "source");
}

TEST_F(GlobalObjectTypeTest, StandardDeclarationsAreAvailableWithoutOpeningBytecode)
{
    parser::ImportBufferPtr retained;
    std::weak_ptr<const std::string> storage;
    std::string_view borrowed;
    size_t moduleCount = 0;
    auto beforeCheck = [&](public_lib::Context *ctx) {
        for (auto const &program : ctx->programs) {
            auto const &info = program->GetImportInfo();
            if (info.IsCompiled()) {
                EXPECT_TRUE(util::Helpers::EndsWith(info.LibraryPath(), ".etsd"));
                EXPECT_FALSE(program->SourceCode().empty());
                const auto *module = info.Interface();
                ASSERT_NE(module, nullptr);
                if (!retained) {
                    retained = std::make_shared<parser::ImportBuffer>(std::string(info.LibraryPath()), *module);
                    storage = module->storage;
                    borrowed = program->SourceCode();
                }
                EXPECT_EQ(storage.lock(), module->storage);
                const auto offset = module->storage->find(program->SourceCode());
                ASSERT_NE(offset, std::string::npos);
                EXPECT_EQ(program->SourceCode().data(), module->storage->data() + offset);
                ++moduleCount;
            }
        }
    };
    ASSERT_TRUE(CheckSource("imports.ets", "function size(s: string): int { return s.length; }", beforeCheck));
    ASSERT_NE(retained, nullptr);
    EXPECT_EQ(retained->Source().data(), borrowed.data());
    EXPECT_GT(moduleCount, 1U);
    EXPECT_NE(borrowed.find("module "), std::string_view::npos);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ImportBuffersExpireWithTheirLastReader)
{
    auto session = std::make_shared<parser::ImportCache>();
    std::weak_ptr<parser::ImportBuffer const> source;
    std::weak_ptr<parser::ImportBuffer const> declaration;
    {
        public_lib::Context input;
        input.importCache = session;
        auto buffer = session->Store("module", util::ModuleKind::MODULE, "module.ets", "source");
        source = buffer;
        input.KeepImport(std::move(buffer));
        session->Store("module", util::ModuleKind::CACHE_DECL, "", "declaration");
        auto header = std::make_shared<parser::ImportBuffer>(util::ModuleKind::SOURCE_DECL, "lib.d.ets", "header");
        declaration = header;
        input.KeepImport(std::move(header));
        EXPECT_FALSE(source.expired());
        EXPECT_FALSE(declaration.expired());
    }
    EXPECT_TRUE(source.expired());
    EXPECT_TRUE(declaration.expired());
    EXPECT_EQ(session->Find("module")->path, "module.ets");
    EXPECT_EQ(std::get<std::string>(session->Find("module")->contents), "declaration");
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
    auto method = [](ir::ClassDeclaration *decl) -> ir::ScriptFunction * {
        for (auto *member : decl->Definition()->Body()) {
            if (member->IsMethodDefinition() && member->AsMethodDefinition()->Id()->Name() == "f") {
                return member->AsMethodDefinition()->Function();
            }
        }
        return nullptr;
    };
    auto *derived = findClass("B");
    ASSERT_NE(derived, nullptr);
    ASSERT_NE(method(derived), nullptr);
    auto overridden = Checker()->OverriddenMethods(method(derived));
    ASSERT_EQ(overridden.size(), 1U);
    EXPECT_EQ(overridden[0], method(base));
    EXPECT_NE(overridden[0], method(unrelated));
}

TEST_F(GlobalObjectTypeTest, AnalyzerSurvivesDriverStackAndKeepsRootState)
{
    InitializeChecker("_.ets", "");
    auto *checker = Checker();
    auto &analyzer = checker->Analyzer();
    auto entry = analyzer.State().Facts();
    analyzer.State().EndPath();
    auto *literal = Allocator()->New<ir::BooleanLiteral>(true);
    auto type = analyzer.CheckNode(literal);
    ASSERT_NE(*type, nullptr);
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(*type, checker->GlobalBooleanBuiltinType()));
    EXPECT_EQ(literal->TsType(), *type);
    EXPECT_FALSE(analyzer.State().HasNormalContinuation());
    analyzer.State().RestoreFlowFacts(entry);
}

TEST_F(GlobalObjectTypeTest, CompletedAliasRelationsIgnoreConstructionDepth)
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
        EXPECT_TRUE(checker->Relation()->IsAssignableTo(source, alias));
    }
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(source, alias));
    // Repeating the query must agree after the complete result is cached.
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(source, alias));
}

TEST_F(GlobalObjectTypeTest, UnresolvedAliasIdentityDoesNotReuseAnotherJudgment)
{
    InitializeChecker("alias_identity.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *string = checker->GlobalBuiltinStringType();
    auto *alias = checker->CreateTypeAliasType("Unresolved", nullptr, true);
    EXPECT_TRUE(relation->IsIdenticalTo(string, string));
    EXPECT_FALSE(relation->IsIdenticalTo(alias, string));
    EXPECT_FALSE(relation->IsIdenticalTo(string, alias));
    alias->SetTargetType(string);
    EXPECT_TRUE(relation->IsIdenticalTo(string, alias));
    EXPECT_FALSE(checker->IsAnyError());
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

    EXPECT_TRUE(relation->IsIdenticalTo(integer, integer));
    EXPECT_FALSE(relation->IsIdenticalTo(integer, boolean));

    // The public query agrees with the primitive identity judgment.
    EXPECT_FALSE(relation->IsIdenticalTo(integer, boolean));
}

TEST_F(GlobalObjectTypeTest, NestedIdentityReturnsItsJudgment)
{
    InitializeChecker("nested_identity_result.ets", "");
    auto *checker = Checker();
    auto *integer = checker->GlobalIntType();
    auto *boolean = checker->GlobalBooleanType();
    auto *left = Allocator()->New<checker::ArrayType>(Checker()->Types(), integer, false);
    auto *same = Allocator()->New<checker::ArrayType>(Checker()->Types(), integer, false);
    auto *different = Allocator()->New<checker::ArrayType>(Checker()->Types(), boolean, false);
    auto *relation = checker->Relation();

    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_TRUE(relation->IsIdenticalTo(left, same));
        EXPECT_FALSE(relation->IsIdenticalTo(left, different));
    }
}

TEST_F(GlobalObjectTypeTest, ParameterIdentityDoesNotDependOnArgumentInference)
{
    InitializeChecker("parameter_identity.ets", "class Bound {} class Unrelated {}");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *bound = FindClassType(checker->Binder(), "Bound");
    auto *unrelated = FindClassType(checker->Binder(), "Unrelated");
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    parameter->SetConstraintType(bound);
    auto *copy = checker->Allocator()->New<checker::TypeParameter>(checker->Types(), parameter, true);
    ArenaVector<checker::Type *> parameters {Allocator()->Adapter()};
    parameters.push_back(parameter);
    for (int attempt = 0; attempt < 3; ++attempt) {
        checker::ArgumentInferenceScope inference {checker->Analyzer(), parameters};
        EXPECT_TRUE(checker->Analyzer().ContainsInferenceParameter(copy));
        EXPECT_TRUE(relation->IsIdenticalTo(parameter, copy));
        EXPECT_TRUE(relation->IsIdenticalTo(copy, parameter));
        EXPECT_FALSE(relation->IsIdenticalTo(parameter, bound));
        EXPECT_FALSE(relation->IsIdenticalTo(bound, parameter));
        EXPECT_TRUE(relation->IsSubtypeOf(parameter, bound));
        EXPECT_FALSE(relation->IsSubtypeOf(bound, parameter));
        EXPECT_FALSE(relation->IsSubtypeOf(parameter, unrelated));
    }
    EXPECT_FALSE(checker->Analyzer().ContainsInferenceParameter(parameter));
}

TEST_F(GlobalObjectTypeTest, NominalIdentityIgnoresResolutionFlags)
{
    InitializeChecker("nominal_identity.ets", "class Cell<T> {}");
    auto *checker = Checker();
    auto *declaration = FindClassType(checker->Binder(), "Cell")->AsObjectType();
    auto *copy = checker->CreateObjectType(
        declaration->GetDeclNode(),
        static_cast<checker::ObjectFlags>(declaration->GetObjectFlags() & ~checker::ObjectFlags::RESOLVED_HEADER),
        declaration);
    copy->SetVariable(declaration->Variable());
    copy->SetTypeArguments(ArenaVector<checker::Type *>(declaration->TypeArguments()));
    auto *relation = checker->Relation();
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_TRUE(relation->IsIdenticalTo(declaration, copy));
        EXPECT_TRUE(relation->IsIdenticalTo(copy, declaration));
        EXPECT_TRUE(relation->IsSubtypeOf(copy, declaration));
        EXPECT_TRUE(relation->IsAssignableTo(copy, declaration));
    }
    copy->MarkHeaderResolved(checker::ObjectFlags::RESOLVED_HEADER);
    EXPECT_TRUE(relation->IsIdenticalTo(declaration, copy));
}

TEST_F(GlobalObjectTypeTest, FunctionIdentityDistinguishesOptionalParameters)
{
    InitializeChecker("function_identity.ets", "");
    auto *checker = Checker();
    auto signature = [&](size_t minimum) {
        auto *info = Allocator()->New<checker::SignatureInfo>(checker->Types());
        auto *decl = Allocator()->New<varbinder::ParameterDecl>("p");
        auto *param = Allocator()->New<varbinder::LocalVariable>(decl, varbinder::VariableFlags::LOCAL);
        param->SetTsType(checker->GlobalIntBuiltinType());
        info->params.push_back(Allocator()->New<checker::SignatureParameter>(param));
        info->minArgCount = minimum;
        return checker->CreateArrowType(Allocator()->New<checker::Signature>(info, checker->GlobalIntBuiltinType()));
    };
    auto *required = signature(1);
    auto *optional = signature(0);
    auto *same = signature(1);
    auto *relation = checker->Relation();
    EXPECT_TRUE(relation->IsIdenticalTo(required, same));
    EXPECT_FALSE(relation->IsIdenticalTo(required, optional));
    EXPECT_FALSE(relation->IsIdenticalTo(optional, required));
    EXPECT_TRUE(relation->IsSubtypeOf(optional, required));
    EXPECT_FALSE(relation->IsSubtypeOf(required, optional));
}

TEST_F(GlobalObjectTypeTest, DeferredArgumentChecksRejectIncompatibleSubstitution)
{
    InitializeChecker("deferred_argument.ets", "");
    auto *checker = Checker();
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    parameter->SetConstraintType(checker->GlobalAnyType());
    ArenaVector<checker::Type *> parameters {Allocator()->Adapter()};
    parameters.push_back(parameter);
    auto *expression = Allocator()->New<ir::BooleanLiteral>(true);
    expression->SetTsType(checker->GlobalBooleanBuiltinType());
    checker::ArgumentInferenceScope inference {checker->Analyzer(), parameters};
    checker::AssignmentContext provisional {checker->Relation(), expression,          expression->TsType(),
                                            parameter,           expression->Start(), std::nullopt};
    EXPECT_TRUE(provisional.IsAssignable());
    checker::Substitution substitution {{parameter, checker->GlobalIntBuiltinType()}};
    EXPECT_FALSE(inference.Check(substitution));
    substitution[parameter] = checker->GlobalBooleanBuiltinType();
    EXPECT_TRUE(inference.Check(substitution));
    EXPECT_FALSE(checker->Relation()->IsIdenticalTo(parameter, expression->TsType()));
}

TEST_F(GlobalObjectTypeTest, ReadonlySmartArrayDoesNotQualifyInternedMutableArray)
{
    bool checked = false;
    InitializeChecker("readonly_smart_array.ets", R"(
        function store(value: Object[]): void {
            let target: readonly Object[] = value;
        }
    )", [&](public_lib::Context *context) {
        auto *checker = context->GetChecker();
        auto *declaration = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
            return node->IsVariableDeclarator() && node->AsVariableDeclarator()->Id()->IsIdentifier() &&
                   node->AsVariableDeclarator()->Id()->AsIdentifier()->Name().Is("target");
        });
        ASSERT_NE(declaration, nullptr);
        auto *mutableArray = checker->CreateArrayType(checker->GlobalObjectType());
        auto *readonlyArray = checker->GetReadonlyCollectionType(mutableArray);
        auto *relation = checker->Relation();
        EXPECT_FALSE(relation->IsIdenticalTo(mutableArray, readonlyArray));
        auto *smart = declaration->AsVariableDeclarator()->TsType();
        ASSERT_NE(smart, nullptr);
        EXPECT_TRUE(smart->HasTypeFlag(checker::TypeFlag::READONLY));
        EXPECT_FALSE(mutableArray->HasTypeFlag(checker::TypeFlag::READONLY));
        EXPECT_EQ(checker->CreateArrayType(checker->GlobalObjectType()), mutableArray);
        EXPECT_FALSE(relation->IsIdenticalTo(mutableArray, readonlyArray));
        EXPECT_TRUE(relation->IsSubtypeOf(mutableArray, readonlyArray));
        EXPECT_FALSE(relation->IsSubtypeOf(readonlyArray, mutableArray));
        checked = true;
    });
    EXPECT_TRUE(checked);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, EnumRelationQueriesDoNotChangeExpressionMetadata)
{
    InitializeChecker("enum_assignment_judgment.ets", R"(
        enum Text { A = 'a', B = 'b' }
        function extract(value: Text): string { return value; }
    )");
    auto *function = Checker()->Binder()->Program()->Ast()->FindChild([](ir::AstNode *node) {
        return node->IsScriptFunction() && node->AsScriptFunction()->Id() != nullptr &&
               node->AsScriptFunction()->Id()->Name().Is("extract");
    });
    ASSERT_NE(function, nullptr);
    auto *statement = function->FindChild([](ir::AstNode *node) { return node->IsReturnStatement(); });
    ASSERT_NE(statement, nullptr);
    // The fixture runs post-check lowering, so inspect the enum receiver kept
    // inside the generated valueOf call.
    auto *value = statement->FindChild(
        [](ir::AstNode *node) { return node->IsIdentifier() && node->AsIdentifier()->Name().Is("value"); });
    ASSERT_NE(value, nullptr);
    auto *expression = value->AsExpression();
    ASSERT_TRUE(expression->TsType()->IsEnumType());
    auto *expressionType = expression->TsType();
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_EQ(
            Checker()->Relation()->GetAssignmentResult(expression->TsType(), Checker()->GlobalBuiltinStringType()),
            checker::AssignmentResult::ACCEPTED);
        EXPECT_EQ(expression->TsType(), expressionType);
    }
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, UnpublishedAliasDoesNotPoisonAssignmentCache)
{
    InitializeChecker("unpublished_alias.ets", "");
    auto *checker = Checker();
    auto *source = checker->GlobalBuiltinStringType();
    auto *alias = checker->CreateTypeAliasType("Unpublished", nullptr, true);
    EXPECT_FALSE(checker->Relation()->IsAssignableTo(source, alias));
    alias->SetTargetType(checker::CreateUnionType(checker, {source, checker->GlobalUndefinedType()}));
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(source, alias));
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(source, alias));
}

TEST_F(GlobalObjectTypeTest, SyntheticNominalIdentityUsesDeclarationIdentity)
{
    InitializeChecker("synthetic_nominal.ets", "");
    auto *checker = Checker();
    auto create = [&](checker::ObjectType *base = nullptr) {
        return Allocator()->New<checker::ObjectType>(checker->Types(), Allocator(), "Synthetic", "Synthetic", nullptr,
                                                     checker::ObjectFlags::CLASS, checker::TypeFlag::NONE, base);
    };
    auto *first = create();
    auto *second = create();
    auto *view = create(first);
    auto *relation = checker->Relation();
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_FALSE(relation->IsIdenticalTo(first, second));
        EXPECT_FALSE(relation->IsIdenticalTo(second, first));
        EXPECT_FALSE(relation->IsSubtypeOf(first, second));
        EXPECT_FALSE(relation->IsSubtypeOf(second, first));
        EXPECT_TRUE(relation->IsIdenticalTo(first, view));
        EXPECT_TRUE(relation->IsIdenticalTo(view, first));
    }
}

TEST_F(GlobalObjectTypeTest, FunctionSubtypingPreservesArityAndTupleParameters)
{
    bool checked = false;
    InitializeChecker("function_domains.ets", R"(
        type TupleCallback = (...values: [string]) => int;
        type EmptyCallback = () => int;
        type IntegerCallback = (value: int) => int;
    )",
                      [&](public_lib::Context *context) {
                          auto *checker = context->GetChecker();
                          auto *tuple = FindTypeAlias(checker, "TupleCallback");
                          auto *empty = FindTypeAlias(checker, "EmptyCallback");
                          auto *integer = FindTypeAlias(checker, "IntegerCallback");
                          ASSERT_TRUE(tuple->IsArrowType());
                          ASSERT_TRUE(empty->IsArrowType());
                          ASSERT_TRUE(integer->IsArrowType());
                          auto *relation = checker->Relation();
                          for (int attempt = 0; attempt < 2; ++attempt) {
                              EXPECT_FALSE(relation->IsSubtypeOf(tuple, empty));
                              EXPECT_FALSE(relation->IsSubtypeOf(empty, integer));
                              EXPECT_FALSE(relation->IsSubtypeOf(tuple, integer));
                          }
                          checked = true;
                      });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, RuntimeArrayProjectionUsesResolvedElementsAndFullDimensions)
{
    checker::GlobalTypeContext types(Allocator());
    checker::RuntimeTypeQuery query(types);
    auto *integer = types.GlobalTypes()->GlobalIntType();
    auto *inner = types.InternArray(integer, true).first;
    checker::TypeAliasType alias(types, Allocator(), "Row", nullptr);
    alias.SetTargetType(inner);
    auto *matrix = types.InternArray(&alias, false).first;
    auto const &view = query.Get(matrix);
    EXPECT_EQ(view.rank, 2U);
    EXPECT_EQ(view.name.Mutf8(), "i32[][]");
    EXPECT_EQ(compiler::EncodeRuntimeType(view).GetDescriptor(), "[[I");
    ASSERT_EQ(view.members.size(), 1U);
    EXPECT_EQ(view.members[0], &query.Get(integer));
    EXPECT_EQ(&view, &query.Get(matrix));
    EXPECT_EQ(&query.Get(&alias), &query.Get(inner));
    checker::TypeParameter parameter(types, nullptr, matrix);
    EXPECT_EQ(&query.Get(&parameter), &view);
    EXPECT_EQ(checker::TypePrinter::ToString(matrix), "FixedArray<ValueArray<int>>");
}

TEST_F(GlobalObjectTypeTest, RuntimeNominalIdentityDoesNotConflateSyntheticDeclarations)
{
    checker::GlobalTypeContext types(Allocator());
    checker::ObjectType first(types, Allocator(), "A", "first.A", nullptr, checker::ObjectFlags::CLASS);
    checker::ObjectType second(types, Allocator(), "A", "second.A", nullptr, checker::ObjectFlags::CLASS);
    checker::ObjectType sameRecord(types, Allocator(), "A", "first.A", nullptr, checker::ObjectFlags::CLASS);
    checker::RuntimeTypeQuery query(types);
    EXPECT_FALSE(query.Get(&first) == query.Get(&second));
    EXPECT_TRUE(query.Get(&first) == query.Get(&sameRecord));
    EXPECT_EQ(compiler::EncodeRuntimeType(query.Get(&first)).GetDescriptor(), "Lfirst/A;");
}

TEST_F(GlobalObjectTypeTest, RuntimeProjectionInvalidationKeepsPublishedValuesAlive)
{
    checker::GlobalTypeContext types(Allocator());
    checker::RuntimeTypeQuery query(types);
    checker::TypeAliasType pending(types, Allocator(), "Pending", nullptr);
    auto const &opaque = query.Get(&pending);
    EXPECT_EQ(opaque.kind, checker::RuntimeType::Kind::ANY);
    pending.SetTargetType(types.GlobalTypes()->GlobalIntType());
    EXPECT_EQ(query.Get(&pending).primitive, checker::TypeFlag::INT);
    checker::TypeParameter parameter(types, nullptr, types.GlobalTypes()->GlobalIntType());
    auto const &before = query.Get(&parameter);
    checker::TypeParameter replacement(types, nullptr, types.GlobalTypes()->GlobalLongType());
    EXPECT_EQ(query.Get(&replacement).primitive, checker::TypeFlag::LONG);
    EXPECT_EQ(query.Get(&parameter).primitive, checker::TypeFlag::INT);
    EXPECT_EQ(before.primitive, checker::TypeFlag::INT);
    EXPECT_EQ(opaque.kind, checker::RuntimeType::Kind::ANY);
}

TEST_F(GlobalObjectTypeTest, IdentityCachesOneAnswerPerUnorderedPair)
{
    auto *integer = Checker()->GlobalIntType();
    auto *boolean = Checker()->GlobalBooleanType();
    checker::TypeRelation relation(Checker());
    EXPECT_FALSE(relation.IsIdenticalTo(integer, boolean));
    EXPECT_FALSE(relation.IsIdenticalTo(boolean, integer));
    std::ostringstream report;
    relation.DumpMemoryUsage(report);
    EXPECT_NE(report.str().find("@memory/relation.identical count=1 "), std::string::npos);

    auto *never = Checker()->GlobalNeverType();
    EXPECT_TRUE(relation.IsSubtypeOf(never, integer));
    EXPECT_FALSE(relation.IsSubtypeOf(integer, never));
}

TEST_F(GlobalObjectTypeTest, RuntimeReturnProjectionDistinguishesReachableAndNonreturningResults)
{
    auto *checker = Checker();
    checker::RuntimeTypeQuery query(checker->Types());
    auto use = checker::RuntimeTypeUse::RETURN;
    EXPECT_EQ(query.Get(checker->GlobalVoidType(), use).name.Mutf8(), "void");
    EXPECT_EQ(query.Get(checker->GlobalUndefinedType(), use).name.Mutf8(), "N");
    EXPECT_EQ(query.Get(checker->GlobalNeverType(), use).name.Mutf8(), "novalue");
    EXPECT_EQ(query.Get(checker->GlobalNeverType()).name.Mutf8(), "N");
    checker::TypeAliasType stop(checker->Types(), Allocator(), "Stop", nullptr);
    stop.SetTargetType(checker->GlobalNeverType());
    EXPECT_EQ(query.Get(&stop, use).name.Mutf8(), "novalue");
    EXPECT_EQ(query.Get(checker->GlobalUndefinedType()).kind, checker::RuntimeType::Kind::UNDEFINED);
    EXPECT_EQ(query.Get(checker->GlobalNeverType()).kind, checker::RuntimeType::Kind::UNDEFINED);
    EXPECT_EQ(query.Get(&stop, use).kind, checker::RuntimeType::Kind::NON_RETURNING);
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), checker->GlobalNeverType()));
    checker::TypeParameter parameter(checker->Types(), nullptr, checker->GlobalNeverType());
    // A source-empty generic result still uses its declaration's reference slot.
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(&parameter, checker->GlobalNeverType()));
    EXPECT_EQ(query.Get(&parameter, use).kind, checker::RuntimeType::Kind::UNDEFINED);
    EXPECT_EQ(query.Get(&parameter, use).name.Mutf8(), "N");
}

TEST_F(GlobalObjectTypeTest, RuntimeDeclarationProjectionPreservesGenericReferenceSlots)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    checker::RuntimeTypeQuery query(checker->Types());
    auto parameterUse = checker::RuntimeTypeUse::DECLARATION_PARAMETER;
    auto returnUse = checker::RuntimeTypeUse::DECLARATION_RETURN;
    auto *boxed = checker->GlobalIntBuiltinType();
    checker::TypeParameter parameter(checker->Types(), nullptr, boxed);
    EXPECT_EQ(query.Get(boxed, parameterUse).name.Mutf8(), "i32");
    EXPECT_EQ(query.Get(boxed, returnUse).name.Mutf8(), "i32");
    EXPECT_EQ(&query.Get(&parameter, parameterUse), &query.Get(boxed));
    EXPECT_EQ(&query.Get(&parameter, returnUse), &query.Get(boxed));
    EXPECT_EQ(query.Get(checker->GlobalUndefinedType(), returnUse).name.Mutf8(), "void");
    EXPECT_EQ(query.Get(checker->GlobalNeverType(), returnUse).name.Mutf8(), "novalue");
    EXPECT_EQ(query.Get(checker->GlobalUndefinedType(), parameterUse).name.Mutf8(), "N");
}

TEST_F(GlobalObjectTypeTest, RuntimeNullIsRetainedUnlessTheErasedBoundIncludesIt)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    auto *any = checker->GlobalAnyType();
    auto *nullType = checker->GlobalNullType();
    checker::TypeParameter parameter(checker->Types(), nullptr, any);
    checker::RuntimeTypeQuery query(checker->Types());
    auto *erased = checker::CreateUnionType(checker, {&parameter, nullType});
    EXPECT_EQ(&query.Get(erased), &query.Get(any));
    // Explicit nullable signatures retain Null. Collapsing it into Object would
    // change runtime signature identity.
    auto *nullableObject = checker::CreateUnionType(checker, {checker->GlobalObjectType(), nullType});
    EXPECT_EQ(query.Get(nullableObject).kind, checker::RuntimeType::Kind::UNION);
    EXPECT_EQ(query.Get(nullableObject).members.size(), 2U);
    auto *specific = checker::CreateUnionType(checker, {checker->GlobalIntBuiltinType(), nullType});
    EXPECT_EQ(query.Get(specific).kind, checker::RuntimeType::Kind::UNION);
    EXPECT_EQ(query.Get(specific).members.size(), 2U);
}

TEST_F(GlobalObjectTypeTest, RuntimeArraySubtypeDistributesOverUnionAndIncludesObject)
{
    InitializeChecker("_.ets", "class A {} class B {} function main() {}\n");
    auto *checker = Checker();
    auto *strings = checker->CreateArrayType(checker->GlobalBuiltinStringType());
    auto *integers = checker->CreateArrayType(checker->GlobalIntBuiltinType());
    auto *objects = checker->CreateArrayType(checker->GlobalObjectType());
    auto *both = checker::CreateUnionType(checker, {strings, integers});
    EXPECT_TRUE(checker->Relation()->IsRuntimeSubtypeOf(both, objects));
    EXPECT_TRUE(checker->Relation()->IsRuntimeSubtypeOf(both, checker->GlobalObjectType()));
    EXPECT_FALSE(checker->Relation()->IsRuntimeSubtypeOf(objects, strings));
    auto *values = checker->CreateArrayType(checker->GlobalIntType(), true);
    EXPECT_FALSE(checker->Relation()->IsRuntimeSubtypeOf(values, objects));
    checker::ObjectType marker(checker->Types(), Allocator(), "Marker", "Marker", nullptr,
                               checker::ObjectFlags::INTERFACE);
    EXPECT_FALSE(checker->Relation()->IsRuntimeSubtypeOf(strings, &marker));
}

TEST_F(GlobalObjectTypeTest, RuntimeDescriptorsAgreeWithAssemblerIncludingNestedArraysAndUnions)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    checker::RuntimeTypeQuery query(checker->Types());
    auto verify = [&](checker::Type const *type) {
        auto const &view = query.Get(type);
        auto encoded = pandasm::Type::FromName(view.name.Mutf8());
        EXPECT_EQ(compiler::EncodeRuntimeType(view).GetDescriptor(), encoded.GetDescriptor());
    };
    verify(checker->GlobalIntType());
    verify(checker->GlobalBooleanType());
    verify(checker->GlobalVoidType());
    verify(checker->GlobalBuiltinStringType());
    verify(checker->GlobalAnyType());
    verify(checker->GlobalNeverType());
    auto *strings = checker->CreateArrayType(checker->GlobalBuiltinStringType());
    verify(checker->CreateArrayType(strings));
    verify(checker::CreateUnionType(checker, {strings, checker->GlobalBooleanBuiltinType()}));
}

TEST_F(GlobalObjectTypeTest, RecursiveArrayProjectionIsFiniteAndIndependentOfQueryRoot)
{
    checker::GlobalTypeContext types(Allocator());
    checker::RuntimeTypeQuery query(types);
    checker::TypeAliasType recursive(types, Allocator(), "Recursive", nullptr, true);
    auto *array = types.InternArray(&recursive, false).first;
    recursive.SetTargetType(array);
    auto const &aliasView = query.Get(&recursive);
    auto const &arrayView = query.Get(array);
    EXPECT_EQ(aliasView.name.Mutf8(), "Y[]");
    EXPECT_EQ(&aliasView, &arrayView);
    EXPECT_EQ(compiler::EncodeRuntimeType(query.Get(&recursive)).GetDescriptor(), "[LY;");
    EXPECT_EQ(recursive.GetTargetType(), array);
    EXPECT_EQ(array->ElementType(), &recursive);
}


TEST_F(GlobalObjectTypeTest, RuntimeProjectionDoesNotReuseAnEarlierDeclarationHierarchy)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    auto &types = checker->Types();
    auto flags = checker::ObjectFlags::CLASS;
    auto *parent = Allocator()->New<checker::ObjectType>(types, Allocator(), "P", "P", nullptr, flags);
    auto *replacementParent = Allocator()->New<checker::ObjectType>(types, Allocator(), "Q", "Q", nullptr, flags);
    auto *before = Allocator()->New<checker::ObjectType>(types, Allocator(), "A", "A", nullptr, flags);
    auto *after = Allocator()->New<checker::ObjectType>(types, Allocator(), "A", "A", nullptr, flags);
    parent->SetSuperType(checker->GlobalObjectType());
    replacementParent->SetSuperType(checker->GlobalObjectType());
    before->SetSuperType(parent);
    after->SetSuperType(replacementParent);
    checker::RuntimeTypeQuery query(types);
    auto const &published = query.Get(before);
    EXPECT_TRUE(checker->Relation()->IsRuntimeSubtypeOf(before, parent));
    auto const &replacement = query.Get(after);
    EXPECT_NE(&published, &replacement);
    EXPECT_TRUE(published == replacement);
    EXPECT_TRUE(checker->Relation()->IsRuntimeSubtypeOf(after, replacementParent));
    EXPECT_FALSE(checker->Relation()->IsRuntimeSubtypeOf(after, parent));
    EXPECT_EQ(published.nominal, before);
}

TEST_F(GlobalObjectTypeTest, BuiltinRuntimeViewsDoNotBecomeRecursionCuts)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    checker::RuntimeTypeQuery query(checker->Types());
    auto const &string = query.Get(checker->GlobalBuiltinStringType());
    auto const &bigint = query.Get(checker->GlobalBuiltinBigIntType());
    EXPECT_EQ(string.kind, checker::RuntimeType::Kind::NOMINAL);
    EXPECT_EQ(bigint.kind, checker::RuntimeType::Kind::NOMINAL);
    EXPECT_FALSE(string == bigint);
    EXPECT_EQ(&query.Get(checker->GlobalBigIntType()), &bigint);
}

TEST_F(GlobalObjectTypeTest, RuntimeUnionOfUndefinedBoundsRetainsUndefinedRepresentation)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    auto *left = Allocator()->New<checker::TypeParameter>(checker->Types());
    auto *right = Allocator()->New<checker::TypeParameter>(checker->Types());
    left->SetConstraintType(checker->GlobalUndefinedType());
    right->SetConstraintType(checker->GlobalUndefinedType());
    auto *source = checker::CreateUnionType(checker, {left, right});
    ASSERT_TRUE(source->IsUnionType());
    checker::RuntimeTypeQuery query(checker->Types());
    EXPECT_EQ(query.Get(source).name.Mutf8(), "N");
    EXPECT_EQ(compiler::EncodeRuntimeType(query.Get(checker->GlobalNeverType(), checker::RuntimeTypeUse::RETURN))
                  .GetDescriptor(),
              "X");
}

TEST_F(GlobalObjectTypeTest, EmptyScopeReadsDoNotMaterializeBindings)
{
    using namespace varbinder;
    auto *scope = Allocator()->New<ClassScope>(Allocator(), nullptr);
    auto *fields = scope->InstanceFieldScope();
    auto *statics = scope->StaticFieldScope();
    auto *first = Allocator()->New<GlobalVariable>(nullptr, VariableFlags::NONE);
    auto *second = Allocator()->New<GlobalVariable>(nullptr, VariableFlags::NONE);

    auto const before = EHeap::AllocatedSize();
    EXPECT_EQ(scope->FindLocal("value", ResolveBindingOptions::ALL), nullptr);
    EXPECT_TRUE(fields->Bindings().empty());
    EXPECT_TRUE(statics->CodegenOrderedBindings().empty());
    EXPECT_EQ(fields->EraseBinding("value"), 0U);
    EXPECT_EQ(EHeap::AllocatedSize(), before);

    EXPECT_TRUE(fields->InsertBinding("value", first).second);
    EXPECT_TRUE(statics->Bindings().empty());
    EXPECT_TRUE(statics->InsertBinding("value", second).second);
    EXPECT_EQ(scope->FindLocal("value", ResolveBindingOptions::ALL), first);
    EXPECT_EQ(scope->FindLocal("value", ResolveBindingOptions::STATIC_VARIABLES), second);
    EXPECT_FALSE(fields->InsertOrAssignBinding("value", second).second);
    EXPECT_EQ(fields->Bindings().at("value"), second);
    EXPECT_EQ(fields->EraseBinding("value"), 1U);
    EXPECT_TRUE(fields->Bindings().empty());
    EXPECT_EQ(scope->FindLocal("value", ResolveBindingOptions::ALL), second);
}

TEST_F(GlobalObjectTypeTest, TypeReferenceClonesOwnQualifiersAndArguments)
{
    auto *allocator = Allocator();
    auto name = [allocator](util::StringView text) { return allocator->New<ir::Identifier>(text, allocator); };
    auto *simple = allocator->New<ir::TypeReference>(name("T"), nullptr, allocator);
    EXPECT_FALSE(simple->IsQualified());
    EXPECT_EQ(simple->BaseName(), simple->TargetName());
    EXPECT_EQ(simple->TypeArguments(), nullptr);

    ir::TypeNode *params[] = {simple};
    auto *args = allocator->New<ir::TSTypeParameterInstantiation>(ir::TypeArgumentView {params, 1U});
    ir::Identifier *prefix[] = {name("a"), name("b")};
    auto *source = allocator->New<ir::TypeReference>(name("Box"), args, allocator,
                                                     ir::TypeReference::QualifierList {prefix, 2U});
    auto *copy = source->Clone(allocator, nullptr);
    ASSERT_EQ(copy->Qualifiers().size(), 2U);
    EXPECT_NE(copy->BaseName(), source->BaseName());
    EXPECT_EQ(copy->BaseName()->Name(), "a");
    EXPECT_EQ(copy->Qualifiers()[1]->Name(), "b");
    EXPECT_NE(copy->TargetName(), source->TargetName());
    ASSERT_NE(copy->TypeArguments(), nullptr);
    EXPECT_NE(copy->TypeArguments(), args);
    EXPECT_NE(copy->TypeArguments()->Params()[0], simple);
    ExpectValidParents(copy);
}

TEST_F(GlobalObjectTypeTest, RuntimeQueryNamesDoNotAllocateInFrontendHeap)
{
    checker::GlobalTypeContext types(Allocator());
    std::array<checker::Type *, 16> arrays {};
    checker::Type *element = types.GlobalTypes()->GlobalIntType();
    for (auto &array : arrays) {
        array = types.InternArray(element, false).first;
        element = array;
    }
    auto const allocated = EHeap::AllocatedSize();
    checker::RuntimeTypeQuery query(types);
    auto const &first = query.Get(arrays.front());
    for (auto *array : arrays) {
        query.Get(array);
    }
    // Code-generation queries run under their own lock while other workers
    // can allocate checker metadata. Their cache must own its names without
    // allocating in that separately synchronized frontend heap, even on a miss.
    EXPECT_EQ(EHeap::AllocatedSize(), allocated);
    EXPECT_EQ(first.name.Mutf8(), "i32[]");
}

TEST_F(GlobalObjectTypeTest, RuntimeQueriesPublishOnceDuringParallelCodeGeneration)
{
    checker::GlobalTypeContext types(Allocator());
    auto *row = types.InternArray(types.GlobalTypes()->GlobalIntType(), true).first;
    auto *matrix = types.InternArray(row, false).first;
    std::array<checker::RuntimeType const *, 8> views {};
    std::vector<std::thread> workers;
    for (size_t i = 0; i < views.size(); ++i) {
        workers.emplace_back([&, i]() {
            checker::RuntimeTypeQuery query(types);
            for (size_t repeat = 0; repeat < 100; ++repeat) {
                views[i] = &query.Get(matrix);
            }
        });
    }
    for (auto &worker : workers)
        worker.join();
    for (size_t i = 0; i < views.size(); ++i) {
        EXPECT_EQ(views[i], views[0]);
    }
    EXPECT_EQ(views[0]->name.Mutf8(), "i32[][]");
}

TEST_F(GlobalObjectTypeTest, RuntimeHierarchyQueriesTerminateOnUnpublishedInheritanceCycles)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    auto &types = checker->Types();
    auto flags = checker::ObjectFlags::CLASS;
    auto *first = Allocator()->New<checker::ObjectType>(types, Allocator(), "A", "A", nullptr, flags);
    auto *second = Allocator()->New<checker::ObjectType>(types, Allocator(), "B", "B", nullptr, flags);
    auto *other = Allocator()->New<checker::ObjectType>(types, Allocator(), "C", "C", nullptr, flags);
    first->SetSuperType(second);
    second->SetSuperType(first);
    EXPECT_FALSE(checker->Relation()->IsRuntimeSubtypeOf(first, other));
}

TEST_F(GlobalObjectTypeTest, TypePrinterUsesNominalBuiltinNames)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    auto *string = checker->GlobalBuiltinStringType();
    auto *bigint = checker->GlobalBuiltinBigIntType();
    EXPECT_EQ(checker::TypePrinter::ToString(string), string->Name().Utf8());
    EXPECT_EQ(checker::TypePrinter::ToString(bigint), bigint->Name().Utf8());
    auto *globals = checker->GetGlobalTypesHolder();
    EXPECT_EQ(checker::TypePrinter::ToString(globals->Get(checker::GlobalTypeId::STRING_BUILTIN)), "String");
    EXPECT_EQ(checker::TypePrinter::ToString(globals->Get(checker::GlobalTypeId::BIG_INT_BUILTIN)), "BigInt");
}

TEST_F(GlobalObjectTypeTest, HierarchyConstructionDoesNotSnapshotUnfinishedAncestors)
{
    InitializeChecker("_.ets", "class GraphRoot {} class GraphMiddle {} class GraphLeaf {}");
    auto *checker = Checker();
    auto create = [&](char const *name) {
        auto *declaration = FindClassType(checker->Binder(), name)->AsObjectType()->GetDeclNode();
        return checker->CreateObjectType(declaration, checker::ObjectFlags::CLASS);
    };
    auto *root = create("GraphRoot");
    auto *middle = create("GraphMiddle");
    auto *leaf = create("GraphLeaf");
    root->SetSuperType(checker->GlobalObjectType());
    // All edges are construction inputs. No relation judgment is made until the
    // whole graph is complete, but a child may be linked before its parent.
    leaf->SetSuperType(middle);
    middle->SetSuperType(root);
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(leaf, root));
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(leaf, root));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(root, leaf));
}

TEST_F(GlobalObjectTypeTest, SyntheticMethodGroupRetainsDeclaredSignatureOrder)
{
    InitializeChecker("_.ets", R"(
        class Reader {
            read(value: int): int { return value; }
            read(value: string): string { return value; }
        }
    )");
    auto *checker = Checker();
    auto *owner = FindClassType(checker->Binder(), "Reader")->AsObjectType();
    auto *declared = owner->GetOwnProperty(checker, checker::PropertyType::INSTANCE_METHOD, "read");
    ASSERT_NE(declared, nullptr);
    auto *group = owner->GetProperty(checker, "read", checker::PropertySearchFlags::SEARCH_INSTANCE_METHOD);
    ASSERT_NE(group, nullptr);
    EXPECT_TRUE(group->HasFlag(varbinder::VariableFlags::SYNTHETIC));
    const auto &signatures = group->TsType()->AsMethodType()->CallSignatures();
    ASSERT_EQ(signatures.size(), 2U);
    EXPECT_EQ(signatures, declared->TsType()->AsMethodType()->CallSignatures());
}

TEST_F(GlobalObjectTypeTest, ParameterViewsShareOnePublishedBoundWithoutCachingConstructionFallbacks)
{
    InitializeChecker("_.ets", "");
    auto *checker = Checker();
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    auto *view = Allocator()->New<checker::TypeParameter>(checker->Types(), parameter, true);
    auto *bound = checker->GlobalBuiltinStringType();
    ASSERT_EQ(parameter->GetConstraintType(), nullptr);
    EXPECT_EQ(view->GetOriginal(), parameter);
    EXPECT_TRUE(view->AllowsUnsafeVariance());
    EXPECT_FALSE(parameter->AllowsUnsafeVariance());
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(parameter, view));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(view, bound));
    EXPECT_EQ(checker->GetMemberLookupType(view), checker->GlobalTypeError());
    auto *optional = checker::CreateUnionType(checker, {view, checker->GlobalUndefinedType()});
    checker::RuntimeTypeQuery query(checker->Types());
    auto const &provisional = query.Get(optional);
    EXPECT_EQ(provisional.kind, checker::RuntimeType::Kind::ANY);
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(checker->GetMemberLookupType(optional), bound));

    parameter->SetConstraintType(bound);
    parameter->SetDefaultType(bound);
    EXPECT_EQ(view->GetConstraintType(), bound);
    EXPECT_EQ(view->GetDefaultType(), bound);
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(view, bound));
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(parameter, bound));
    EXPECT_EQ(checker->GetMemberLookupType(view), bound);
    auto *expected = checker::CreateUnionType(checker, {bound, checker->GlobalUndefinedType()});
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(checker->GetMemberLookupType(optional), expected));
    EXPECT_TRUE(query.Get(optional) == query.Get(expected));
    EXPECT_EQ(provisional.kind, checker::RuntimeType::Kind::ANY);
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(parameter, view));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, RecursiveUnionArrayProjectionDoesNotDependOnQueryRoot)
{
    InitializeChecker("_.ets", "");
    auto *checker = Checker();
    auto *alias = checker->CreateTypeAliasType("RecursiveValue", nullptr, true);
    auto *array = checker->CreateArrayType(alias, false);
    auto *body = checker::CreateUnionType(checker, {checker->GlobalBuiltinStringType(), array});
    alias->SetTargetType(body);
    checker::RuntimeTypeQuery query(checker->Types());
    auto aliasName = query.Get(alias).name.Mutf8();
    auto arrayName = query.Get(array).name.Mutf8();
    EXPECT_TRUE(query.GetArrayElement(array) == query.Get(checker->GlobalObjectType()));
    ASSERT_EQ(query.Get(alias).kind, checker::RuntimeType::Kind::UNION);
    EXPECT_TRUE(std::any_of(query.Get(alias).members.begin(), query.Get(alias).members.end(),
                            [&](auto *member) { return *member == query.Get(array); }));
    auto *matrix = checker->CreateArrayType(array, false);
    EXPECT_EQ(query.Get(matrix).rank, 2U);
    EXPECT_EQ(query.Get(array).name.Mutf8(), arrayName);
    EXPECT_EQ(query.Get(alias).name.Mutf8(), aliasName);
    EXPECT_EQ(query.Get(matrix).rank, 2U);
    EXPECT_TRUE(query.GetArrayElement(array) == query.Get(checker->GlobalObjectType()));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, InsertingOneMemberDoesNotCompleteTheObject)
{
    InitializeChecker("member_completion.ets", "class Pair { left: int = 1; right: int = 2; }");
    auto *checker = Checker();
    auto *declaration = FindClassType(checker->Binder(), "Pair")->AsObjectType();
    auto *pending = checker->CreateObjectType(declaration->GetDeclNode(), declaration->GetObjectFlags());
    pending->SetVariable(declaration->Variable());
    varbinder::LocalVariable *left = declaration->InstanceFields(checker).at("left");
    checker::ObjectMemberQuery(checker).Insert(pending, checker::PropertyType::INSTANCE_FIELD, left);
    EXPECT_FALSE(checker::ObjectMemberQuery(checker).IsComplete(pending));
    EXPECT_NE(pending->InstanceFields(checker).find("right"), pending->InstanceFields(checker).end());
    EXPECT_TRUE(checker::ObjectMemberQuery(checker).IsComplete(pending));
}

TEST_F(GlobalObjectTypeTest, MemberSnapshotsAndWarmApplicationsFollowDeclarationReplacement)
{
    InitializeChecker("member_versions.ets", "class Slot<T> { value: T | undefined; }");
    auto *checker = Checker();
    auto *source = FindClassType(checker->Binder(), "Slot")->AsObjectType();
    auto *warm =
        checker::InstantiateType(
            checker, source, ArenaVector<checker::Type *>({checker->GlobalBuiltinStringType()}, Allocator()->Adapter()),
            source->GetDeclNode()->Start())
            ->AsObjectType();
    auto const &before = warm->InstanceFields(checker);
    ASSERT_NE(before.find("value"), before.end());
    auto const &sourceBefore = source->InstanceFields(checker);
    varbinder::LocalVariable *original = sourceBefore.at("value");
    auto *replacement = Allocator()->New<varbinder::LocalVariable>(original->Declaration(), original->Flags());
    replacement->SetTsType(checker->GlobalIntType());
    checker::ObjectMemberQuery(checker).Insert(source, checker::PropertyType::INSTANCE_FIELD, replacement);
    EXPECT_NE(before.find("value"), before.end());
    EXPECT_NE(sourceBefore.find("value"), sourceBefore.end());
    EXPECT_EQ(warm->InstanceFields(checker).at("value")->TsType(), checker->GlobalIntType());
    EXPECT_EQ(before.at("value")->Original(), original);
    EXPECT_EQ(before.at("value")->GetScope(), original->GetScope());
    EXPECT_EQ(warm->InstanceFields(checker).at("value")->Original(), replacement);
    EXPECT_NE(before.at("value")->TsType(), checker->GlobalIntType());
    EXPECT_EQ(sourceBefore.at("value"), original);
    auto *cold =
        checker::InstantiateType(
            checker, source, ArenaVector<checker::Type *>({checker->GlobalIntBuiltinType()}, Allocator()->Adapter()),
            source->GetDeclNode()->Start())
            ->AsObjectType();
    EXPECT_EQ(cold->InstanceFields(checker).at("value")->TsType(), checker->GlobalIntType());
    EXPECT_EQ(warm->ConstructSignatures(checker).size(), cold->ConstructSignatures(checker).size());
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, LexicalOwnershipDoesNotDependOnTheRequestingClass)
{
    InitializeChecker("lexical_owner.ets", "class Requester {} class Independent {}");
    auto *checker = Checker();
    auto *requester = FindClassType(checker->Binder(), "Requester")->AsObjectType();
    auto *independent = FindClassType(checker->Binder(), "Independent")->AsObjectType();
    auto *owner = independent->EnclosingType();
    ASSERT_NE(owner, requester);
    checker::ScopeContext caller(checker, requester->GetDeclNode()->AsClassDefinition()->Scope());
    EXPECT_EQ(checker->BuildBasicClassProperties(independent->GetDeclNode()->AsClassDefinition()), independent);
    EXPECT_EQ(independent->EnclosingType(), owner);
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, PublishedVarianceDoesNotReadMutableDeclarationSyntax)
{
    InitializeChecker("variance_record.ets", "interface Producer<out T> {} type Applied = Producer<string>;");
    auto *checker = Checker();
    auto *source = FindTypeAlias(checker, "Applied")->AsObjectType()->GetOriginalBaseType();
    auto *narrow = checker::InstantiateType(
        checker, source, ArenaVector<checker::Type *>({checker->GlobalBuiltinStringType()}, Allocator()->Adapter()),
        source->GetDeclNode()->Start());
    auto *wide = checker::InstantiateType(
        checker, source, ArenaVector<checker::Type *>({checker->GlobalObjectType()}, Allocator()->Adapter()),
        source->GetDeclNode()->Start());
    ASSERT_TRUE(checker->Relation()->IsSubtypeOf(narrow, wide));
    auto *parameterSyntax = source->GetTypeParams()->Params()[0];
    parameterSyntax->ClearModifiers(ir::ModifierFlags::OUT);
    parameterSyntax->AddModifiers(ir::ModifierFlags::IN);
    checker::TypeRelation freshRelation(checker);
    EXPECT_TRUE(freshRelation.IsSubtypeOf(narrow, wide));
    EXPECT_FALSE(freshRelation.IsSubtypeOf(wide, narrow));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ColdConstructorLookupUsesTheOriginalGenericDeclaration)
{
    InitializeChecker(
        "constructor_lookup.ets", "class Boxed<T> { constructor(value: T) {} }", [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            auto *base = FindClassType(checker->Binder(), "Boxed")->AsObjectType();
            ArenaVector<checker::Type *> arguments({checker->GlobalBuiltinStringType()}, Allocator()->Adapter());
            auto *box = checker::InstantiateType(checker, base, std::move(arguments), base->GetDeclNode()->Start())
                            ->AsObjectType();
            checker::ObjectMemberQuery(checker).Resolve(box);
            auto const &constructors = box->ConstructSignatures(checker);
            ASSERT_EQ(constructors.size(), 1U);
            ASSERT_EQ(constructors.front()->ArgCount(), 1U);
            EXPECT_EQ(constructors.front()->Params()[0]->TsType(), checker->GlobalBuiltinStringType());
            EXPECT_FALSE(checker->IsAnyError());
        });
}

TEST_F(GlobalObjectTypeTest, UnrelatedSubstitutionSharesTheFunctionalInterface)
{
    InitializeChecker("functional_sharing.ets", "class SharingParameter<T> {}");
    auto *checker = Checker();
    auto *declaration = FindClassType(checker->Binder(), "SharingParameter")->AsObjectType();
    checker::Substitution substitution;
    substitution.emplace(declaration->TypeArguments()[0]->AsTypeParameter(), checker->GlobalBuiltinStringType());
    auto *function = checker->Builtin(checker::GlobalTypesHolder::FunctionId(1));
    EXPECT_EQ(function->Substitute(checker->Relation(), &substitution), function);
}

TEST_F(GlobalObjectTypeTest, MissingParameterBoundsRemainConservativeForPossibilityQueries)
{
    InitializeChecker("pending_possibilities.ets", "");
    auto *parameter = Allocator()->New<checker::TypeParameter>(Checker()->Types());
    EXPECT_TRUE(!Checker()->Relation()->IsDisjointFromNullish(parameter));
    EXPECT_EQ(parameter->GetConstraintType(), nullptr);
    parameter->SetConstraintType(Checker()->GlobalBuiltinStringType());
    EXPECT_FALSE(!Checker()->Relation()->IsDisjointFromNullish(parameter));
}

TEST_F(GlobalObjectTypeTest, InterfaceAccessorsUseOneDeclarationBinding)
{
    bool checked = false;
    InitializeChecker("interface_binding.ets", "interface BoundAccessors { value?: string; }",
                      [&](public_lib::Context *context) {
                          auto *declaration = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
                              return node->IsTSInterfaceDeclaration() &&
                                     node->AsTSInterfaceDeclaration()->Id()->Name() == "BoundAccessors";
                          });
                          ASSERT_NE(declaration, nullptr);
                          auto *owner = declaration->AsTSInterfaceDeclaration()->TsType()->AsObjectType();
                          varbinder::LocalVariable *binding = owner->InstanceMethods(Checker()).at("value");
                          ASSERT_TRUE(binding->TsType()->IsMethodType());
                          EXPECT_EQ(binding->TsType()->AsMethodType()->Variable(), binding);
                          auto *root = binding->Declaration()->Node()->AsMethodDefinition();
                          EXPECT_EQ(root->Id()->Variable(), binding);
                          EXPECT_EQ(root->Function()->Id()->Variable(), binding);
                          ASSERT_EQ(root->Overloads().size(), 1U);
                          auto *setter = root->Overloads().front();
                          EXPECT_EQ(setter->Id()->Variable(), binding);
                          EXPECT_EQ(setter->Function()->Id()->Variable(), binding);
                          EXPECT_EQ(root->Function()->Signature()->OwnerVar(), binding);
                          EXPECT_EQ(setter->Function()->Signature()->OwnerVar(), binding);
                          checked = true;
                      });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, ObjectLiteralAccessorsUseBoundStorageWithoutSourceOperations)
{
    public_lib::Context *context = nullptr;
    InitializeChecker("carrier_accessors.ets", R"(
        interface Counter { value: BigInt; }
        function counter(): Counter { return {value: 1n}; }
    )",
                      [&](public_lib::Context *ctx) { context = ctx; });
    ASSERT_FALSE(Checker()->IsAnyError()) << GetAnyError().Message();
    size_t getters = 0;
    size_t setters = 0;
    for (auto const &[function, body] : context->bodies) {
        auto *field = function->BackingField();
        if (field == nullptr) {
            continue;
        }
        ASSERT_TRUE(function->IsGetterOrSetter());
        EXPECT_EQ(function->InterfaceProperty(), nullptr);
        EXPECT_TRUE(body->source->Statements().empty());
        ASSERT_TRUE(tir::VerifyBody(Checker()->Relation(), function, *body));
        ASSERT_EQ(body->code.statements.size(), 1U);
        auto const &statement = body->code.statements.front();
        if (function->IsGetter()) {
            auto *ret = std::get_if<tir::Return>(&statement);
            ASSERT_NE(ret, nullptr);
            ASSERT_NE(ret->value, nullptr);
            auto *read = ret->value->GetIf<tir::Field>();
            ASSERT_NE(read, nullptr);
            EXPECT_EQ(read->variable, field->Id()->Variable());
            ++getters;
        } else {
            auto *write = std::get_if<tir::Evaluate>(&statement);
            ASSERT_NE(write, nullptr);
            auto *storage = write->FieldDestination();
            ASSERT_NE(storage, nullptr);
            EXPECT_EQ(storage->variable, field->Id()->Variable());
            auto *copy = write->value->GetIf<tir::Call>();
            ASSERT_NE(copy, nullptr);
            EXPECT_EQ(copy->site.kind, tir::CallSite::Kind::CONSTRUCT);
            EXPECT_EQ(copy->site.target->Owner(), Checker()->GlobalBuiltinBigIntType());
            ++setters;
        }
    }
    EXPECT_EQ(getters, 1U);
    EXPECT_EQ(setters, 1U);
}

TEST_F(GlobalObjectTypeTest, SubstitutionPreservesTheVarianceExemptionOnAParameterUse)
{
    InitializeChecker("variance_use_substitution.ets", "class VarianceUse<T> {}");
    auto *checker = Checker();
    auto *owner = FindClassType(checker->Binder(), "VarianceUse")->AsObjectType();
    auto *parameter = owner->TypeArguments().front()->AsTypeParameter();
    auto *view = Allocator()->New<checker::TypeParameter>(checker->Types(), parameter, true);
    checker::Substitution identity {{parameter, parameter}};
    EXPECT_EQ(view->Substitute(checker->Relation(), &identity), view);
    auto *fresh = Allocator()->New<checker::TypeParameter>(checker->Types());
    fresh->SetConstraintType(checker->GlobalBuiltinStringType());
    checker::Substitution rename {{parameter, fresh}};
    auto *result = view->Substitute(checker->Relation(), &rename)->AsTypeParameter();
    EXPECT_EQ(result->GetOriginal(), fresh);
    EXPECT_TRUE(result->AllowsUnsafeVariance());
    EXPECT_EQ(result->GetConstraintType(), fresh->GetConstraintType());
    EXPECT_FALSE(fresh->AllowsUnsafeVariance());
}

TEST_F(GlobalObjectTypeTest, AbstractValidationCanRepeatParentQueries)
{
    ASSERT_TRUE(CheckSource("abstract_query.ets", R"(
abstract class AbstractQueryParent { abstract read(): int; }
abstract class AbstractQueryChild extends AbstractQueryParent { read(): int { return 7; } }
)"));
    auto *checker = Checker();
    auto *child = FindClassType(checker->Binder(), "AbstractQueryChild")->AsObjectType();
    EXPECT_TRUE(checker->ValidateOverriding(child, child->GetDeclNode()->Start()).empty());
    EXPECT_TRUE(checker->ValidateOverriding(child, child->GetDeclNode()->Start()).empty());
}

class ReadonlyCollectionMetadataTest : public test::utils::MetadataTest {};

TEST_F(ReadonlyCollectionMetadataTest, ReadonlyArraySurvivesBinaryImport)
{
    auto const library = workingDir + "readonly_library.ets";
    auto const binary = workingDir + "readonly_library.abc";
    auto const consumer = workingDir + "readonly_consumer.ets";
    {
        std::ofstream source(library);
        ASSERT_TRUE(source.good());
        source << R"(
export class MetadataApi {
    static echo(value: readonly Array<string>): readonly Array<string> { return value; }
}
)";
    }
    CompileLibToImport(library, binary);
    ASSERT_FALSE(HasFatalFailure());
    {
        std::ofstream source(consumer);
        ASSERT_TRUE(source.good());
        source << R"(
import { MetadataApi } from 'lib';
function read(value: readonly Array<string>): string { return MetadataApi.echo(value)[0]; }
function main(): void {}
)";
    }
    Compile(consumer, workingDir + "readonly_consumer.abc");
}

}  // namespace ark::es2panda
