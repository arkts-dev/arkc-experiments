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
#include "checker/declarations.h"
#include "checker/queryCacheScope.h"
#include "checker/signatureMatch.h"
#include "checker/signatureRelations.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/objectIndexAccess.h"
#include "compiler/lowering/ets/unionLowering.h"
#include "compiler/lowering/util.h"
#include "ir/base/classProperty.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/opaqueTypeNode.h"
#include "util/perfMetrics.h"
#include "varbinder/declaration.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <cstddef>
#include <optional>
#include <string>
#include <vector>

namespace ark::es2panda::compiler {

static ir::MemberExpression *UnionMember(ir::AstNode *node)
{
    if (!node->IsMemberExpression()) {
        return nullptr;
    }
    auto *member = node->AsMemberExpression();
    return member->GetComponentTypeMemberAccessors().empty() ? nullptr : member;
}

struct UnionDispatchArm final {
    size_t binding;
    checker::Type *receiver;
    checker::Type *test;  // Null only for the unconditional final operation.
    std::optional<checker::SignatureMatch> projectedMethod {};
};

// Declaration identity is independent of the receiver application. A common
// operation still needs its complete applied contract checked below; equal
// erased owners or equal member names do not establish that contract.
static checker::ObjectType *CommonOperationOwner(ir::MemberExpression::ComponentAccessorView bindings,
                                                 std::vector<size_t> const &candidates, bool store)
{
    auto const &first = bindings[candidates.front()].second;
    if (auto *match = std::get_if<checker::SignatureMatch const *>(&first)) {
        auto *function = (*match)->source->Function();
        for (auto index : candidates) {
            auto *candidate = std::get_if<checker::SignatureMatch const *>(&bindings[index].second);
            if (candidate == nullptr || (*candidate)->source->Function() != function) {
                return nullptr;
            }
        }
        return function->Signature()->Owner();
    }
    if (auto *accessors = std::get_if<checker::AccessorResolution const *>(&first)) {
        auto *selected = store ? (*accessors)->Setter() : (*accessors)->Getter();
        if (selected == nullptr) {
            return nullptr;
        }
        for (auto index : candidates) {
            auto *candidate = std::get_if<checker::AccessorResolution const *>(&bindings[index].second);
            auto *signature = candidate == nullptr ? nullptr : store ? (*candidate)->Setter() : (*candidate)->Getter();
            if (signature == nullptr || signature->Function() != selected->Function()) {
                return nullptr;
            }
        }
        return selected->Function()->Signature()->Owner();
    }
    auto *field = std::get<varbinder::LocalVariable *>(first);
    if (field == nullptr || field->Declaration()->Node() == nullptr ||
        !field->Declaration()->Node()->IsClassProperty()) {
        return nullptr;  // Array intrinsics and other operation kinds keep their own facet.
    }
    auto *declaration = field->Declaration()->Node();
    for (auto index : candidates) {
        auto *candidate = std::get_if<varbinder::LocalVariable *>(&bindings[index].second);
        if (candidate == nullptr || *candidate == nullptr || (*candidate)->Declaration()->Node() != declaration) {
            return nullptr;
        }
    }
    for (auto *owner = declaration->Parent(); owner != nullptr; owner = owner->Parent()) {
        if (owner->IsClassDefinition() || owner->IsTSInterfaceDeclaration()) {
            return owner->AsTyped()->TsType()->AsObjectType();
        }
    }
    return nullptr;
}

static checker::Signature const *FindPublishedMethod(checker::Checker *checker, checker::ObjectType const *owner,
                                                      ir::ScriptFunction const *function)
{
    auto const &methods = owner->InstanceMethods(checker);
    auto member = methods.find(function->Id()->Name());
    if (member == methods.end() || !member->second->TsType()->IsMethodType()) {
        return nullptr;
    }
    auto const &group = member->second->TsType()->AsMethodType()->CallSignatures();
    auto it = std::find_if(group.begin(), group.end(),
                           [function](auto *sig) { return sig->HasFunction() && sig->Function() == function; });
    return it == group.end() ? nullptr : *it;
}

static checker::Signature const *ApplyMethod(checker::Checker *checker, checker::Signature const *declaration,
                                             Span<checker::Type *const> arguments)
{
    if (declaration->TypeParams().size() != arguments.size()) {
        return nullptr;
    }
    checker::Substitution substitution;
    for (size_t i = 0; i < arguments.size(); ++i) {
        substitution.insert_or_assign(declaration->TypeParams()[i]->AsTypeParameter()->GetOriginal(),
                                      arguments[i]);
    }
    for (size_t i = 0; i < arguments.size(); ++i) {
        auto *bound = declaration->TypeParams()[i]->AsTypeParameter()->GetConstraintType();
        if (bound == nullptr || !checker->Relation()->IsSubtypeOf(
                                    arguments[i], bound->Substitute(checker->Relation(), &substitution))) {
            return nullptr;
        }
    }
    return declaration->ApplyTypeArguments(checker->Relation(), &substitution);
}

static std::optional<checker::SignatureMatch> ProjectMethod(checker::Checker *checker, checker::ObjectType *owner,
                                                            checker::SignatureMatch const &match)
{
    auto *declaration = FindPublishedMethod(checker, owner, match.source->Function());
    if (declaration == nullptr || declaration->HasSignatureFlag(checker::SignatureFlags::THIS_RETURN_TYPE)) {
        return std::nullopt;
    }
    auto *applied = ApplyMethod(checker, declaration, match.typeArguments);
    return applied == nullptr ? std::nullopt
                              : std::optional {checker::SignatureMatch {declaration, applied, match.typeArguments}};
}

static checker::MethodDeclaration FindSelectedMethod(checker::Checker *checker, checker::ObjectType const *receiver,
                                                     checker::SignatureMatch const &match)
{
    auto *function = match.source->Function();
    if (auto *method = FindPublishedMethod(checker, receiver, function); method != nullptr) {
        return {receiver, method};
    }
    // The declaration owner contains its own binders. Inspect the actual
    // inherited applications, so a selected Base<Int> member keeps Int even
    // when the receiver inherits Base through multiple declarations.
    auto *declaration = match.source->Owner()->GetDeclNode();
    for (auto *base : checker::CollectSupertypes(receiver)) {
        if (base->GetDeclNode() != declaration) {
            continue;
        }
        auto *method = FindPublishedMethod(checker, base, function);
        if (method == nullptr) {
            continue;
        }
        if (method == match.source) {
            return {base, method};
        }
        // Publishing an inferred result can replace the selected header in
        // the member table. Match its completed application of the same declaration.
        auto *applied = ApplyMethod(checker, method, match.typeArguments);
        if (applied != nullptr && checker::SignatureIsIdenticalTo(checker->Relation(), applied, match.applied)) {
            return {base, method};
        }
    }
    ES2PANDA_UNREACHABLE();
}

static std::optional<UnionDispatchArm> CommonOperation(checker::Checker *checker,
                                                       ir::MemberExpression::ComponentAccessorView bindings,
                                                       std::vector<size_t> const &candidates, bool store)
{
    // Both length and indexed loads can use the same readonly reference-array
    // view. The checked source operation determines the element type of a load.
    if (!store && std::all_of(candidates.begin(), candidates.end(), [&](size_t i) {
            auto *type = bindings[i].first;
            return type->IsArrayType() && !type->AsArrayType()->IsValueArray();
        })) {
        return UnionDispatchArm {candidates.front(), checker->CreateArrayType(checker->GlobalAnyType(), false, true),
                                 nullptr};
    }
    if (!store &&
        std::all_of(candidates.begin(), candidates.end(), [&](size_t i) { return bindings[i].first->IsTupleType(); })) {
        // TupleN inherits the fields of every shorter tuple. Reading a common
        // slot only needs a read of that declaration on the common wrapper.
        std::vector<checker::Type *> wrappers;
        auto *shortest = bindings[candidates.front()].first->AsTupleType();
        for (auto index : candidates) {
            auto *tuple = bindings[index].first->AsTupleType();
            wrappers.push_back(tuple->GetWrapperType());
            if (tuple->GetTupleSize() < shortest->GetTupleSize()) {
                shortest = tuple;
            }
        }
        auto *view = checker::CreateCommonNominalSupertype(checker, Span<checker::Type *const>(wrappers),
                                                           shortest->GetWrapperType());
        if (view != nullptr) {
            return UnionDispatchArm {candidates.front(), view, nullptr};
        }
    }
    auto *owner = CommonOperationOwner(bindings, candidates, store);
    if (owner == nullptr) {
        return std::nullopt;
    }
    checker::QueryCacheScope publication;
    std::vector<checker::Type *> sources;
    for (auto index : candidates) {
        sources.push_back(bindings[index].first);
    }
    auto *receiver = checker::CreateCommonNominalSupertype(checker, Span<checker::Type *const>(sources), owner);
    if (receiver == nullptr) {
        return std::nullopt;
    }
    auto *application = receiver->AsObjectType();
    if (auto *projection = application->GetUtilityProjection(); projection != nullptr) {
        application = projection->source;  // The factory only adds readonly access qualification.
    }
    auto substitution = checker::BuildApplicationSubstitution(application);
    auto const &first = bindings[candidates.front()].second;
    auto *method = std::get_if<checker::SignatureMatch const *>(&first);
    UnionDispatchArm arm {candidates.front(), receiver, nullptr,
                          method != nullptr ? ProjectMethod(checker, receiver->AsObjectType(), **method)
                                            : std::nullopt};
    if (method != nullptr && !arm.projectedMethod) {
        return std::nullopt;
    }
    for (auto index : candidates) {
        auto const &operation = bindings[index].second;
        if (auto *match = std::get_if<checker::SignatureMatch const *>(&operation)) {
            auto *initial = std::get<checker::SignatureMatch const *>(first);
            if ((*match)->typeArguments.size() != initial->typeArguments.size()) {
                return std::nullopt;
            }
            for (size_t i = 0; i < initial->typeArguments.size(); ++i) {
                if (!checker->Relation()->IsIdenticalTo(initial->typeArguments[i], (*match)->typeArguments[i])) {
                    return std::nullopt;
                }
            }
            // The common receiver hides its type arguments. For each actual receiver
            // the checker already knows the result of this same declaration. Only
            // its inputs must agree to emit a single call with those arguments.
            if (!checker::SignatureParametersIdentical(checker->Relation(), (*match)->applied,
                                                       arm.projectedMethod->applied)) {
                return std::nullopt;
            }
        } else if (auto *accessors = std::get_if<checker::AccessorResolution const *>(&operation)) {
            auto *selected = store ? (*accessors)->Setter() : (*accessors)->Getter();
            auto *declaration = selected->Function()->Signature();
            if (declaration->HasSignatureFlag(checker::SignatureFlags::THIS_RETURN_TYPE) ||
                (store && !checker::SignatureIsIdenticalTo(checker->Relation(),
                                                           declaration->Substitute(checker->Relation(), &substitution),
                                                           selected))) {
                return std::nullopt;
            }
        } else {
            auto *field = std::get<varbinder::LocalVariable *>(operation);
            auto *declared = field->Declaration()->Node()->AsClassProperty()->TsType();
            if (declared == nullptr ||
                (store && !checker->Relation()->IsIdenticalTo(declared->Substitute(checker->Relation(), &substitution),
                                                              field->TsType()))) {
                return std::nullopt;
            }
        }
    }
    return publication.IsComplete() ? std::optional {arm} : std::nullopt;
}

static bool SameMethodApplication(checker::Checker *checker, checker::SignatureMatch const &first,
                                  checker::SignatureMatch const &second)
{
    auto *relation = checker->Relation();
    if (first.typeArguments.size() != second.typeArguments.size() ||
        !checker::SignatureIsIdenticalTo(relation, first.applied, second.applied)) {
        return false;
    }
    auto *left = first.source->Function();
    auto *right = second.source->Function();
    if (left != right && (!(checker->Overrides(left, right) || checker->Overrides(right, left)) ||
                          !checker::RuntimeSignatureOverrides(left->Signature(), right->Signature()) ||
                          !checker::RuntimeSignatureOverrides(right->Signature(), left->Signature()))) {
        return false;
    }
    return std::equal(first.typeArguments.begin(), first.typeArguments.end(), second.typeArguments.begin(),
                      [relation](auto *left, auto *right) { return relation->IsIdenticalTo(left, right); });
}

static bool HasMoreSpecificClassCarrier(checker::Checker *checker, checker::Type const *first,
                                        checker::Type const *second)
{
    checker::QueryCacheScope publication;
    checker::RuntimeTypeQuery query(checker->Types());
    auto const &left = query.Get(first);
    auto const &right = query.Get(second);
    using Kind = checker::RuntimeType::Kind;
    if (left.kind != Kind::NOMINAL || right.kind != Kind::NOMINAL ||
        !left.nominal->HasObjectFlag(checker::ObjectFlags::CLASS) ||
        !right.nominal->HasObjectFlag(checker::ObjectFlags::CLASS)) {
        return false;
    }
    return checker::TypeRelation::IsRuntimeSubtypeOf(checker->Types(), left, right) &&
           !checker::TypeRelation::IsRuntimeSubtypeOf(checker->Types(), right, left) && publication.IsComplete();
}

// Each guard must establish its own source facet relative to the remaining
// input, not merely match that facet's erased class. Removing a facet on the
// false edge additionally requires that every value of the facet passes the
// actual guard. The final operation needs no check when the remaining input
// already belongs to its facet. This finite elimination constructs no overlap
// approximation and never treats erased generic applications as source types.
static std::optional<std::vector<UnionDispatchArm>> PlanDispatch(checker::Checker *checker, checker::Type *source,
                                                                 ir::MemberExpression::ComponentAccessorView bindings,
                                                                 bool store)
{
    ES2PANDA_PERF_SCOPE("@union dispatch planning");
    auto *relation = checker->Relation();
    checker::EffectiveTypeQuery effective(checker);
    auto *remaining = source;
    std::vector<UnionDispatchArm> plan;
    std::vector<size_t> candidates;
    for (size_t i = 0; i < bindings.size(); ++i) {
        candidates.push_back(i);
    }
    std::vector<checker::Type *> tests(bindings.size());
    while (!candidates.empty()) {
        // A method call cannot select a declaration by union order. A strict
        // subclass carrier takes precedence over its erased base. Its test
        // must still prove the selected source facet below. Otherwise prove
        // that overlapping candidates select one applied operation.
        auto canSelect = [&](size_t index) {
            auto *method = std::get_if<checker::SignatureMatch const *>(&bindings[index].second);
            return std::all_of(candidates.begin(), candidates.end(), [&](size_t other) {
                auto *otherMethod = std::get_if<checker::SignatureMatch const *>(&bindings[other].second);
                return index == other || (method == nullptr && otherMethod == nullptr) ||
                       (method != nullptr && otherMethod != nullptr &&
                        SameMethodApplication(checker, **method, **otherMethod)) ||
                       HasMoreSpecificClassCarrier(checker, bindings[index].first, bindings[other].first) ||
                       relation->IsIntersectionSubtypeOf(bindings[index].first, bindings[other].first,
                                                         checker->GlobalNeverType());
            });
        };
        for (auto i : candidates) {
            if (relation->IsSubtypeOf(remaining, bindings[i].first) && canSelect(i)) {
                plan.push_back({i, bindings[i].first, nullptr});
                return plan;
            }
        }
        if (auto common = CommonOperation(checker, bindings, candidates, store);
            common && relation->IsSubtypeOf(remaining, common->receiver)) {
            plan.push_back(*common);
            return plan;
        }
        size_t next = candidates.size();
        for (size_t position = 0; position < candidates.size(); ++position) {
            auto i = candidates[position];
            if (!canSelect(i)) {
                continue;
            }
            if (tests[i] == nullptr) {
                // Dispatch tests the receiver's VM class. Its source type still
                // determines which member can be read, written or called.
                // In particular, Readonly<C> has the same class as C.
                tests[i] = checker->RemoveUndefinedType(effective.GetErasedType(bindings[i].first));
            }
            auto *test = tests[i];
            if (test->IsTypeError()) {
                continue;
            }
            auto check = checker::GetInstanceofCheck(checker, test);
            auto *accepted = effective.GetInstanceofUpperBound(test);
            if (!accepted->IsTypeError() && relation->IsCoveredByInstanceof(bindings[i].first, check) &&
                relation->IsIntersectionSubtypeOf(remaining, accepted, bindings[i].first)) {
                next = position;
                break;
            }
        }
        if (next == candidates.size()) {
            return std::nullopt;
        }
        auto selected = candidates[next];
        plan.push_back({selected, bindings[selected].first, tests[selected]});
        candidates.erase(candidates.begin() + static_cast<std::ptrdiff_t>(next));
        remaining = checker->GetNormalizedType(CreateDifferenceType(checker, remaining, bindings[selected].first));
    }
    return std::nullopt;  // No unconditional tail was established by completed source proofs.
}

static ir::Expression *CreateArmOperation(public_lib::Context *ctx, ir::MemberExpression *member,
                                          UnionDispatchArm const &branch, checker::SignatureMatch const *match,
                                          ir::Identifier *receiver, std::vector<ir::Identifier *> const &arguments,
                                          ir::CallExpression *call, ir::Identifier *storedValue)
{
    auto *allocator = ctx->Allocator();
    auto *ref = receiver->CloneReference(allocator, nullptr);
    std::vector<ir::AstNode *> nodes;
    std::string source;
    if (member->IsComputed() && match == nullptr) {
        auto *object = ctx->parser->CreateFormattedExpression("(@@I1 as @@T2)", ref, branch.receiver);
        auto bindings = member->GetComponentTypeMemberAccessors();
        if (bindings[branch.binding].first->IsTupleType()) {
            return CreateTupleRead(ctx, object, member->Property()->AsNumberLiteral()->Number().GetInt(),
                                   member->TsType());
        }
        return ctx->parser->CreateFormattedExpression("@@E1[@@I2]", object,
                                                      arguments.front()->CloneReference(allocator, nullptr));
    }
    auto *checker = ctx->GetChecker();
    if (match != nullptr && !match->source->HasSignatureFlag(checker::SignatureFlags::STATIC)) {
        // Check the generated arguments against the selected virtual slot.
        // Resolving a method name again can change selection once earlier
        // lowerings have converted the source operands.
        auto *receiverType = checker->GetMemberLookupType(branch.receiver)->AsObjectType();
        auto selected = branch.projectedMethod
                            ? checker::MethodDeclaration {receiverType, branch.projectedMethod->source}
                            : FindSelectedMethod(checker, receiverType, *match);
        auto *object = ctx->parser->CreateFormattedExpression("(@@I1 as @@T2)", ref, branch.receiver);
        nodes.push_back(CreateMethodReference(ctx, MethodInvocation::VIRTUAL, selected.owner, selected.signature, object));
        source = "@@E1";
    } else {
        // LEGACY enum indexing can select a static accessor. Its checked
        // signature is verified below, since a virtual reference cannot name it.
        auto *name = member->IsComputed() ? match->source->Function()->Id() : member->Property()->AsIdentifier();
        nodes = {ref, ctx->AllocNode<ir::OpaqueTypeNode>(branch.receiver, allocator), name->Clone(allocator, nullptr)};
        source = "(@@I1 as @@T2).@@I3";
    }
    if (match != nullptr) {
        if (!match->typeArguments.Empty()) {
            source += "<";
            bool first = true;
            for (auto *argument : match->typeArguments) {
                nodes.push_back(ctx->AllocNode<ir::OpaqueTypeNode>(argument, allocator));
                source += first ? "" : ", ";
                first = false;
                source += "@@T" + std::to_string(nodes.size());
            }
            source += ">";
        }
        source += "(";
        for (size_t i = 0; i < arguments.size(); ++i) {
            source += i == 0 ? "" : ", ";
            source += call != nullptr && call->Arguments()[i]->IsSpreadElement() ? "..." : "";
            nodes.push_back(arguments[i]->CloneReference(allocator, nullptr));
            source += "@@I" + std::to_string(nodes.size());
        }
        source += ")";
    } else if (storedValue != nullptr) {
        nodes.push_back(storedValue->CloneReference(allocator, nullptr));
        source += " = @@I" + std::to_string(nodes.size());
    }
    return ctx->parser->CreateFormattedExpression(source, nodes);
}

static ir::AstNode *LowerUnionOperation(public_lib::Context *ctx, ir::AstNode *original, ir::MemberExpression *member,
                                        ir::CallExpression *call, ir::AssignmentExpression *assignment)
{
    auto *allocator = ctx->Allocator();
    auto *checker = ctx->GetChecker();
    auto bindings = member->GetComponentTypeMemberAccessors();
    auto plan = PlanDispatch(checker, member->Object()->TsType(), bindings, assignment != nullptr);
    if (!plan.has_value()) {
        auto name = member->IsComputed() ? util::StringView {"index"} : member->Property()->AsIdentifier()->Name();
        checker->LogError(diagnostic::UNRESOLVED_UNION_MEMBER, {name, member->Object()->TsType()}, member->Start());
        return original;
    }
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    CheckedInitializers initializers;
    auto *receiver = CaptureLoweredInput(ctx, member->Object(), statements, initializers);
    std::vector<ir::Identifier *> arguments;
    if (member->IsComputed()) {
        arguments.push_back(CaptureLoweredInput(ctx, member->Property(), statements, initializers));
    }
    if (call != nullptr) {
        for (auto *argument : call->Arguments()) {
            auto *input = argument->IsSpreadElement() ? argument->AsSpreadElement()->Argument() : argument;
            arguments.push_back(CaptureLoweredInput(ctx, input, statements, initializers));
        }
    }
    auto *storedValue =
        assignment == nullptr ? nullptr : CaptureLoweredInput(ctx, assignment->Right(), statements, initializers);
    ir::Expression *dispatch = nullptr;
    std::vector<std::pair<ir::CallExpression *, checker::Signature const *>> invocations;
    for (size_t i = plan->size(); i > 0; --i) {
        auto const &branch = (*plan)[i - 1];
        auto const &operation = bindings[branch.binding].second;
        auto *match = std::get_if<checker::SignatureMatch const *>(&operation);
        auto *arm = CreateArmOperation(ctx, member, branch, match == nullptr ? nullptr : *match, receiver, arguments,
                                       call, storedValue);
        auto *resultType = original->AsTyped()->TsType();
        checker::Type *branchType = nullptr;
        if (match != nullptr) {
            auto *signature = branch.projectedMethod ? branch.projectedMethod->applied : (*match)->applied;
            invocations.emplace_back(arm->AsCallExpression(), signature);
            if (!(*match)->applied->HasSignatureFlag(checker::SignatureFlags::THIS_RETURN_TYPE)) {
                branchType = signature->ReturnType();
            }
        } else if (member->IsComputed()) {
            auto *source = bindings[branch.binding].first;
            branchType =
                source->IsTupleType()
                    ? source->AsTupleType()->GetTypeAtIndex(member->Property()->AsNumberLiteral()->Number().GetInt())
                    : source->AsArrayType()->ElementType();
        } else if (assignment == nullptr) {
            if (auto *accessors = std::get_if<checker::AccessorResolution const *>(&operation)) {
                branchType = (*accessors)->Getter()->ReturnType();
            } else if (auto *field = std::get<varbinder::LocalVariable *>(operation); field != nullptr) {
                branchType = field->TsType();
            } else {
                branchType = checker->GlobalIntBuiltinType();  // Array.length
            }
        }
        // A conditional can promote a numeric result. A common generic receiver
        // can also hide the declared result type of this same field or method.
        // Preserve the result established at the source access in either case.
        if (branchType != nullptr && !branchType->IsNeverType() &&
            (branch.receiver != bindings[branch.binding].first ||
             !checker->Relation()->IsIdenticalTo(branchType, resultType))) {
            arm = ctx->parser->CreateFormattedExpression("(@@E1 as @@T2)", arm,
                                                         ctx->AllocNode<ir::OpaqueTypeNode>(resultType, allocator));
        }
        if (dispatch == nullptr) {
            ES2PANDA_ASSERT(branch.test == nullptr);
            dispatch = arm;
            continue;
        }
        ES2PANDA_ASSERT(branch.test != nullptr);
        dispatch = ctx->parser->CreateFormattedExpression(
            "(@@I1 instanceof @@T2) ? (@@E3) : (@@E4)", receiver->CloneReference(allocator, nullptr),
            ctx->AllocNode<ir::OpaqueTypeNode>(branch.test, allocator), arm, dispatch);
    }
    ES2PANDA_ASSERT(dispatch != nullptr);
    statements.push_back(ctx->parser->CreateFormattedStatement("@@E1;", dispatch));
    auto *result = ctx->AllocNode<ir::BlockExpression>(std::move(statements));
    result->SetParent(original->Parent());
    result->SetRange(original->Range());
    // Every source alternative admitted this operation. The plan separately
    // proves that each emitted guard selects a valid source facet and that its
    // residual input reaches a valid unconditional tail. Ordinary checking of
    // these real member expressions then establishes each declaration's actual
    // field/call protocol; no synthetic field, class or signature is installed.
    {
        ES2PANDA_PERF_SCOPE("@union dispatch checking");
        CheckLoweredNode(checker->Binder(), checker, result, initializers);
    }
    for (auto [invocation, expected] : invocations) {
        ES2PANDA_ASSERT(invocation->Signature() != nullptr);
        ES2PANDA_ASSERT(invocation->Signature()->Function() == expected->Function());
        ES2PANDA_ASSERT(checker::SignatureIsIdenticalTo(checker->Relation(), invocation->Signature(), expected));
    }
    ES2PANDA_ASSERT(checker->Relation()->IsSubtypeOf(result->TsType(), original->AsTyped()->TsType()));
    return result;
}

bool UnionLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively([ctx = Context()](ir::AstNode *node) -> ir::AstNode * {
        if (node->IsCallExpression()) {
            auto *call = node->AsCallExpression();
            auto *member = UnionMember(call->Callee());
            if (member != nullptr && member->TsType()->IsMethodType()) {
                return LowerUnionOperation(ctx, node, member, call, nullptr);
            }
        } else if (node->IsAssignmentExpression()) {
            auto *assignment = node->AsAssignmentExpression();
            if (auto *member = UnionMember(assignment->Left()); member != nullptr) {
                return LowerUnionOperation(ctx, node, member, nullptr, assignment);
            }
        } else if (auto *member = UnionMember(node); member != nullptr) {
            auto *parent = member->Parent();
            if ((parent->IsAssignmentExpression() && parent->AsAssignmentExpression()->Left() == member) ||
                (parent->IsCallExpression() && parent->AsCallExpression()->Callee() == member &&
                 member->TsType()->IsMethodType())) {
                return node;
            }
            return LowerUnionOperation(ctx, node, member, nullptr, nullptr);
        }
        return node;
    });
    return !Context()->GetChecker()->IsAnyError();
}

bool UnionLowering::PostconditionForProgram(const parser::Program *program)
{
    return !program->Ast()->IsAnyChild([](ir::AstNode *node) { return UnionMember(node) != nullptr; });
}

}  // namespace ark::es2panda::compiler
