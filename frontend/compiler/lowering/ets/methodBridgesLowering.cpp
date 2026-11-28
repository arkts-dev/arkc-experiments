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

#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/signatureRelations.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/methodBridgesLowering.h"
#include "compiler/lowering/util.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/sequenceExpression.h"
#include "ir/expressions/thisExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "parser/parser.h"
#include "parser/program/program.h"
#include "varbinder/binder.h"

#include <algorithm>
#include <cstddef>
#include <map>
#include <optional>
#include <set>
#include <sstream>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace ark::es2panda::compiler {
using checker::MethodDeclaration;
using checker::ObjectType;
using checker::Signature;
using checker::SignatureFlags;

static std::string EncodeIdentity(std::string_view identity)
{
    std::string encoded;
    encoded.reserve(identity.size() * 2U);
    constexpr char DIGITS[] = "0123456789abcdef";
    for (unsigned char byte : identity) {
        encoded += DIGITS[byte >> 4U];
        encoded += DIGITS[byte & 0xfU];
    }
    return encoded;
}

// Artifact keys use the runtime declaration name. Source import paths and
// binary-backed module names can spell the same owner differently.
static std::string EncodedOwnerName(ObjectType const *owner)
{
    checker::RuntimeTypeQuery runtime(owner->Domain());
    return EncodeIdentity(checker::CanonicalRuntimeTypeName(runtime.Get(owner)));
}

static constexpr std::string_view METHOD_BRIDGE_OWNER = "// arkts method bridge owner: ";

std::string MethodBridgeDeclarationHeader(Span<ir::AstNode const *const> roots)
{
    std::set<std::string> owners;
    for (auto *root : roots) {
        root->IterateRecursively([&](ir::AstNode const *node) {
            if (node->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
                return;
            }
            if (node->IsClassDefinition() || node->IsTSInterfaceDeclaration()) {
                auto *type = node->AsTyped()->TsType();
                ES2PANDA_ASSERT(type != nullptr && type->IsObjectType());
                owners.insert(EncodedOwnerName(type->AsObjectType()));
            }
        });
    }
    std::string result(METHOD_BRIDGE_LAYOUT);
    for (auto const &owner : owners) {
        result.append(METHOD_BRIDGE_OWNER).append(owner).push_back('\n');
    }
    result.push_back('\n');
    return result;
}

namespace {
enum class BridgeLayout { CLASS_ADAPTERS, INTERFACE_FORWARDERS };

struct BridgePlan final {
    Signature const *requirement;
    MethodDeclaration implementation;
    Signature const *annotations;

    checker::RuntimeSignature Header() const
    {
        return {annotations, requirement->Function()->Signature()};
    }
};

struct RuntimeMethod final {
    Signature const *header;
    // The owner locates the physical entry. For an adapter, its source body
    // can be declared elsewhere; bridge retains that forwarding provenance.
    MethodDeclaration implementation;
    BridgePlan const *bridge {nullptr};

    checker::RuntimeSignature Header() const
    {
        return bridge != nullptr ? bridge->Header() : checker::RuntimeSignature(header);
    }
};

struct MethodBinding final {
    MethodDeclaration requirement;
    MethodDeclaration implementation;
};

struct ForwarderPlan final {
    MethodDeclaration contract;
    MethodDeclaration implementation;
};

struct InterfaceBridgePlan final {
    std::vector<BridgePlan> bridges;
};

struct ClassBridgePlan final {
    ObjectType const *declaration;
    std::vector<ObjectType const *> ancestors;
    std::vector<MethodBinding> bindings;
    std::vector<BridgePlan> bridges;
    std::vector<ForwarderPlan> forwarders;
};

// One declaration plan supplies local emission and imported entry checks.
// Apply receiver arguments to source implementations, never to their raw ABI.
// Generated declarations publish the forwarding convention explicitly; unknown
// producers retain the documented legacy class-owned layout. An opaque native
// promise without a visible implementation does not supply a fabricated body.
class BridgePlanner final {
public:
    explicit BridgePlanner(checker::Checker *checker) : checker_(checker) {}

    ClassBridgePlan const &DeclarationPlan(ObjectType const *type);
    InterfaceBridgePlan const &InterfacePlan(ObjectType const *type);
    std::vector<RuntimeMethod> OwnMethods(ObjectType const *owner, util::StringView name);
    std::optional<MethodDeclaration> ClassImplementation(ObjectType const *owner, MethodDeclaration const &required);
    std::optional<MethodDeclaration> InheritedImplementation(ObjectType const *type, ObjectType const *requiredOwner,
                                                             Signature const *required,
                                                             std::vector<ObjectType const *> const &ancestors);

private:
    ClassBridgePlan ComputeClass(ObjectType const *type);
    BridgeLayout Layout(ObjectType const *type);

    checker::Checker *const checker_;
    std::map<parser::Program const *, std::set<std::string_view>> importedOwners_;
    ClassBridgePlan const empty_ {nullptr, {}, {}, {}, {}};
    InterfaceBridgePlan const emptyInterface_ {};
    std::map<ir::TSInterfaceDeclaration const *, InterfaceBridgePlan> interfacePlans_;
    std::map<ir::ClassDefinition const *, ClassBridgePlan> plans_;
};

}  // namespace

static bool SameMethodRole(Signature const *first, Signature const *second)
{
    return (first->Flags() & SignatureFlags::GETTER_OR_SETTER) == (second->Flags() & SignatureFlags::GETTER_OR_SETTER);
}

static bool IsInstanceEntry(Signature const *signature)
{
    return signature->HasFunction() &&
           !signature->HasSignatureFlag(SignatureFlags::CONSTRUCTOR | SignatureFlags::PRIVATE | SignatureFlags::STATIC |
                                        SignatureFlags::BRIDGE);
}

static void ReportAmbiguousImplementation(checker::Checker *checker, ObjectType const *type, Signature const *required)
{
    auto *definition = type->GetDeclNode()->AsClassDefinition();
    auto const &position = definition->Ident() != nullptr ? definition->Ident()->Start() : definition->Start();
    checker->LogError(diagnostic::AMBIGUOUS_METHOD_IMPLEMENTATION, {required->Function()->Id()->Name(), type},
                      position);
}

static bool CanImplementMethod(checker::Checker *checker, Signature const *required, Signature const *candidate)
{
    if (!SameMethodRole(required, candidate) ||
        !checker::CheckOverrideTypeParameters(checker, Span<checker::Type const *const>(candidate->TypeParams()),
                                              Span<checker::Type const *const>(required->TypeParams()))) {
        return false;
    }
    auto *adapted = checker->AdjustForTypeParameters(required, candidate);
    return adapted != nullptr && checker::SignatureCanOverride(checker->Relation(), required, adapted);
}

static Signature const *FindImplementation(checker::Checker *checker, ObjectType const *owner,
                                           Signature const *required, bool recordedOverride,
                                           ObjectType const *implementingType)
{
    auto const &methods = owner->InstanceMethods(checker);
    auto entry = methods.find(required->Function()->Id()->Name());
    if (entry == methods.end() || !entry->second->TsType()->IsMethodType()) {
        return nullptr;
    }
    Signature const *selected = nullptr;
    // Implementing an interface is a declaration-level obligation, not an
    // overloaded call. Neither source order nor an already matching runtime
    // header gives one of several satisfying declarations priority. Establish
    // uniqueness before deciding whether an adapter is necessary.
    for (auto *candidate : entry->second->TsType()->AsMethodType()->CallSignatures()) {
        if (!IsInstanceEntry(candidate) || candidate->Owner()->GetDeclNode() != owner->GetDeclNode()) {
            continue;
        }
        if (recordedOverride && !checker->Overrides(candidate->Function(), required->Function())) {
            continue;
        }
        if (CanImplementMethod(checker, required, candidate)) {
            if (selected != nullptr && selected->Function() != candidate->Function()) {
                ReportAmbiguousImplementation(checker, implementingType, required);
                return nullptr;
            }
            selected = candidate;
        }
    }
    return selected;
}

static bool SameImplementation(checker::Checker *checker, Signature const *first, Signature const *second)
{
    if (first->Function() != second->Function()) {
        return false;
    }
    auto *adapted = checker->AdjustForTypeParameters(first, second);
    return adapted != nullptr && checker::SignatureParametersIdentical(checker->Relation(), first, adapted) &&
           checker->Relation()->IsIdenticalTo(first->ReturnType(), adapted->ReturnType());
}

std::optional<MethodDeclaration> BridgePlanner::ClassImplementation(ObjectType const *owner,
                                                                    MethodDeclaration const &required)
{
    auto const &plan = DeclarationPlan(owner);
    auto substitution = checker::BuildApplicationSubstitution(owner);
    for (auto const &binding : plan.bindings) {
        if (binding.requirement.owner->GetDeclNode() != required.owner->GetDeclNode() ||
            binding.requirement.signature->Function() != required.signature->Function() ||
            !SameImplementation(checker_,
                                binding.requirement.signature->Substitute(checker_->Relation(), &substitution),
                                required.signature)) {
            continue;
        }
        if (binding.implementation.owner->IsInterface()) {
            return std::nullopt;
        }
        // Class ancestry has a unique applied receiver for the source body.
        // Read that existing application rather than reconstructing its type.
        auto *receiver = owner;
        while (receiver != nullptr && receiver->GetDeclNode() != binding.implementation.owner->GetDeclNode()) {
            receiver = receiver->SuperType();
        }
        ES2PANDA_ASSERT(receiver != nullptr);
        return MethodDeclaration {receiver,
                                  binding.implementation.signature->Substitute(checker_->Relation(), &substitution)};
    }
    return std::nullopt;
}

std::optional<MethodDeclaration> BridgePlanner::InheritedImplementation(
    ObjectType const *type, ObjectType const *requiredOwner, Signature const *required,
    std::vector<ObjectType const *> const &ancestors)
{
    for (auto *base = type->SuperType(); base != nullptr; base = base->SuperType()) {
        if (requiredOwner->IsInterface() && checker_->Relation()->IsSubtypeOf(base, requiredOwner)) {
            // An application preserves its declaration's implementation binding.
            // Newly applicable overloads after substituting T must not compete
            // again. A default binding can still be refined by a subinterface.
            auto implementation = ClassImplementation(base, {requiredOwner, required});
            if (implementation.has_value()) {
                return implementation;
            }
            break;
        }
        if (auto *method = FindImplementation(checker_, base, required, false, type); method != nullptr) {
            return MethodDeclaration {base, method};
        }
        if (checker_->IsAnyError()) {
            return std::nullopt;
        }
    }
    auto methods = checker::MostSpecificInterfaceMethods(checker_, Span<ObjectType const *const>(ancestors),
                                                         requiredOwner, required);
    if (methods.size() == 1) {
        return methods.front();
    }
    if (methods.size() > 1 && !type->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::ABSTRACT)) {
        ReportAmbiguousImplementation(checker_, type, required);
    }
    return std::nullopt;
}

static Signature const *HeaderAnnotations(checker::Checker *checker, Signature const *declaration)
{
    checker::EffectiveTypeQuery annotations(checker);
    return declaration->MapTypes(
        [&](checker::Type *type, [[maybe_unused]] size_t index) {
            return annotations.GetRuntimeHeaderType(type, checker::RuntimeTypeUse::DECLARATION_PARAMETER);
        },
        [&](checker::Type *type) {
            return annotations.GetRuntimeHeaderType(type, checker::RuntimeTypeUse::DECLARATION_RETURN);
        });
}

static bool SourceImplementationOverrides(checker::Checker *checker, Signature const *implementation,
                                          Signature const *base)
{
    if (SameImplementation(checker, implementation, base)) {
        return true;
    }
    if (checker->Overrides(implementation->Function(), base->Function())) {
        return true;
    }
    // Synthetic accessors and inherited implementations need not have a recorded
    // own-declaration override. A distinct concrete body can only be replaced
    // along its declaration's ancestry; accepting its inputs alone is not enough.
    if (!base->HasSignatureFlag(SignatureFlags::ABSTRACT) &&
        (implementation->Owner()->GetDeclNode() == base->Owner()->GetDeclNode() ||
         !checker::IsDerivedFromDeclaration(implementation->Owner(), base->Owner()->GetDeclNode()))) {
        return false;
    }
    return CanImplementMethod(checker, base, implementation);
}

static bool AdapterConflictsWith(checker::Checker *checker, Signature const *required,
                                 checker::RuntimeSignature const &header, Signature const *implementation,
                                 RuntimeMethod const &existing, bool inherited)
{
    if (!SameMethodRole(required, existing.header)) {
        return false;
    }
    if (!inherited) {
        // Same-class declarations are overloads, not overridden methods.
        return checker::RuntimeSignatureOverrides(header, existing.Header());
    }
    // An inherited class method can implement an interface first introduced
    // by this subclass. Its declaring class need not implement that interface;
    // both receivers are already ancestors of the class being planned here.
    // Interface defaults, in contrast, still require declaration ancestry.
    bool implements = existing.implementation.owner->IsInterface() && !implementation->Owner()->IsInterface()
                          ? CanImplementMethod(checker, existing.implementation.signature, implementation)
                          : SourceImplementationOverrides(checker, implementation, existing.implementation.signature);
    return checker::RuntimeSignatureOverrides(existing.Header(), header) &&
           ((existing.bridge == nullptr && existing.header->HasSignatureFlag(SignatureFlags::FINAL)) || !implements);
}

static std::vector<RuntimeMethod> SourceRuntimeMethods(checker::Checker *checker, ObjectType const *owner,
                                                       util::StringView name)
{
    std::vector<RuntimeMethod> result;
    auto const &methods = owner->InstanceMethods(checker);
    auto found = methods.find(name);
    if (found != methods.end() && found->second->TsType()->IsMethodType()) {
        for (auto *method : found->second->TsType()->AsMethodType()->CallSignatures()) {
            if (IsInstanceEntry(method) && method->Owner()->GetDeclNode() == owner->GetDeclNode()) {
                result.push_back({method, {owner, method}});
            }
        }
    }
    return result;
}

std::vector<RuntimeMethod> BridgePlanner::OwnMethods(ObjectType const *owner, util::StringView name)
{
    auto result = SourceRuntimeMethods(checker_, owner, name);
    auto const &bridges = owner->IsInterface() ? InterfacePlan(owner).bridges : DeclarationPlan(owner).bridges;
    if (bridges.empty()) {
        return result;
    }
    auto substitution = checker::BuildApplicationSubstitution(owner);
    for (auto const &bridge : bridges) {
        if (bridge.requirement->Function()->Id()->Name() == name) {
            result.push_back({bridge.requirement,
                              {owner, bridge.implementation.signature->Substitute(checker_->Relation(), &substitution)},
                              &bridge});
        }
    }
    return result;
}

static bool RuntimeMethodOverrides(Signature const *base, Signature const *derived)
{
    return SameMethodRole(base, derived) && checker::RuntimeSignatureOverrides(base, derived);
}

static bool RuntimeMethodOverrides(Signature const *base, RuntimeMethod const &derived)
{
    return SameMethodRole(base, derived.header) &&
           checker::RuntimeSignatureOverrides(checker::RuntimeSignature(base), derived.Header());
}

static bool RuntimeMethodOverrides(RuntimeMethod const &base, RuntimeMethod const &derived)
{
    return SameMethodRole(base.header, derived.header) &&
           checker::RuntimeSignatureOverrides(base.Header(), derived.Header());
}

static bool InterfaceDispatchMatchesImplementation(checker::Checker *checker, BridgePlanner &planner,
                                                   ObjectType const *requiredOwner, Signature const *required,
                                                   MethodDeclaration const &implementation,
                                                   std::vector<ObjectType const *> const &ancestors,
                                                   BridgeLayout layout)
{
    std::vector<RuntimeMethod> candidates;
    std::set<std::pair<ir::AstNode const *, ir::ScriptFunction const *>> declarations;
    for (auto *owner : ancestors) {
        if (!owner->IsInterface() || !checker::IsDerivedFromDeclaration(owner, requiredOwner->GetDeclNode())) {
            continue;
        }
        // Reconstruct a legacy class producer against the interface layout it
        // used. The current dependency can publish newer interface entries;
        // that does not delete physical adapters from the older class binary.
        auto methods = layout == BridgeLayout::CLASS_ADAPTERS
                           ? SourceRuntimeMethods(checker, owner, required->Function()->Id()->Name())
                           : planner.OwnMethods(owner, required->Function()->Id()->Name());
        for (auto const &method : methods) {
            if (RuntimeMethodOverrides(required, method) &&
                declarations.emplace(owner->GetDeclNode(), method.header->Function()).second) {
                candidates.push_back(method);
            }
        }
    }

    // The VM eliminates interface candidates using their emitted headers and
    // declaring-interface ancestry. Source substitution can make a different
    // method applicable: read(T) with T = Other emits read(A), which can replace
    // read(B) although Other and B are unrelated. Matching the selected body's
    // own header to the required entry alone does not establish correct dispatch.
    // A checked class adapter must anchor that entry when the unique source
    // implementation would otherwise be replaced or conflict after erasure.
    RuntimeMethod const *selected = nullptr;
    for (auto const &candidate : candidates) {
        auto *owner = candidate.implementation.owner;
        bool replaced = std::any_of(candidates.begin(), candidates.end(), [&](RuntimeMethod const &other) {
            auto *otherOwner = other.implementation.owner;
            return (candidate.header->Function() != other.header->Function() ||
                    owner->GetDeclNode() != otherOwner->GetDeclNode()) &&
                   checker::IsDerivedFromDeclaration(otherOwner, owner->GetDeclNode()) &&
                   RuntimeMethodOverrides(candidate, other) &&
                   (otherOwner->GetDeclNode() != owner->GetDeclNode() || !RuntimeMethodOverrides(other, candidate));
        });
        if (!replaced) {
            if (selected != nullptr) {
                return false;
            }
            selected = &candidate;
        }
    }
    return selected != nullptr &&
           (SameImplementation(checker, implementation.signature, selected->implementation.signature) ||
            (selected->bridge != nullptr && !implementation.owner->IsInterface() &&
             CanImplementMethod(checker, selected->implementation.signature, implementation.signature)));
}

static std::vector<RuntimeMethod> InheritedRuntimeMethods(BridgePlanner &planner, ObjectType const *type,
                                                          util::StringView name)
{
    if (type->SuperType() == nullptr) {
        return {};
    }
    auto *parent = type->SuperType();
    auto inherited = InheritedRuntimeMethods(planner, parent, name);
    auto own = planner.OwnMethods(parent, name);
    // A historical grandparent header is not a second live implementation once
    // a parent has replaced it. Keep the effective methods at each class layer;
    // same-class overloads never replace one another.
    inherited.erase(std::remove_if(inherited.begin(), inherited.end(),
                                   [&](RuntimeMethod const &base) {
                                       return std::any_of(own.begin(), own.end(), [&](RuntimeMethod const &method) {
                                           return RuntimeMethodOverrides(base, method);
                                       });
                                   }),
                    inherited.end());
    inherited.insert(inherited.end(), own.begin(), own.end());
    return inherited;
}

// Class entries take precedence over interface candidates. This is only a
// physical-header query; implementation eligibility is validated separately.
// Completed own adapters are supplied when deciding whether a helper is needed.
static bool HasClassEntry(checker::Checker *checker, BridgePlanner &planner, ObjectType const *type,
                          Signature const *required, Span<BridgePlan const> adapters)
{
    auto name = required->Function()->Id()->Name();
    for (auto const &method : SourceRuntimeMethods(checker, type, name)) {
        if (RuntimeMethodOverrides(required, method)) {
            return true;
        }
    }
    for (auto const &method : InheritedRuntimeMethods(planner, type, name)) {
        if (RuntimeMethodOverrides(required, method)) {
            return true;
        }
    }
    return std::any_of(adapters.begin(), adapters.end(), [&](auto const &adapter) {
        return adapter.requirement->Function()->Id()->Name() == name && SameMethodRole(required, adapter.requirement) &&
               checker::RuntimeSignatureOverrides(checker::RuntimeSignature(required), adapter.Header());
    });
}

// Follow only the source overrides of an own-class virtual forwarding target.
// A direct default/super forwarding call retains its recorded body instead.
static MethodDeclaration VirtualBridgeImplementation(checker::Checker *checker, BridgePlanner &planner,
                                                     ObjectType const *receiver, RuntimeMethod const &method)
{
    auto target = method.implementation;
    if (method.bridge == nullptr || method.bridge->implementation.owner->GetDeclNode() != target.owner->GetDeclNode()) {
        return target;
    }
    std::vector<ObjectType const *> derived;
    auto *base = receiver;
    while (base != nullptr && base->GetDeclNode() != target.owner->GetDeclNode()) {
        derived.push_back(base);
        base = base->SuperType();
    }
    ES2PANDA_ASSERT(base != nullptr);
    for (auto layer = derived.rbegin(); layer != derived.rend(); ++layer) {
        auto override = planner.ClassImplementation(*layer, target);
        if (checker->IsAnyError()) {
            return target;
        }
        if (override.has_value()) {
            target = *override;
        }
    }
    return target;
}

static bool InheritedEntryCovers(checker::Checker *checker, BridgePlanner &planner, ObjectType const *type,
                                 Signature const *required, MethodDeclaration const &implementation)
{
    auto name = required->Function()->Id()->Name();
    auto own = SourceRuntimeMethods(checker, type, name);
    for (auto const &base : InheritedRuntimeMethods(planner, type, name)) {
        // An abstract adapter declares an entry but has no forwarding body.
        // Its concrete subclass must provide that entry even when the source
        // override can be found through the abstract implementation signature.
        if (base.implementation.signature->HasSignatureFlag(SignatureFlags::ABSTRACT) ||
            !RuntimeMethodOverrides(required, base) ||
            std::any_of(own.begin(), own.end(),
                        [&](RuntimeMethod const &method) { return RuntimeMethodOverrides(base, method); })) {
            continue;
        }
        // A virtual forwarder also follows a source override whose own emitted
        // header replaces its target. If that override needs another adapter,
        // do not assume that an inherited forwarding entry alone supplies it.
        auto const &target = base.implementation;
        bool const virtualForwarder =
            base.bridge != nullptr && base.bridge->implementation.owner->GetDeclNode() == target.owner->GetDeclNode();
        if (SameImplementation(checker, implementation.signature, target.signature) ||
            (virtualForwarder && SourceImplementationOverrides(checker, implementation.signature, target.signature) &&
             checker::RuntimeSignatureOverrides(target.signature, implementation.signature))) {
            return true;
        }
    }
    return false;
}

// A forwarding entry calls the original class method virtually. Inherit it
// while that method's emitted entry still reaches the selected implementation;
// a source override with a different representation needs its own forwarder.
static bool InheritedForwarderCovers(checker::Checker *checker, BridgePlanner &planner, ObjectType const *type,
                                     MethodDeclaration const &contract, MethodDeclaration const &implementation)
{
    for (auto *base = type->SuperType(); base != nullptr; base = base->SuperType()) {
        auto substitution = checker::BuildApplicationSubstitution(base);
        for (auto const &forwarder : planner.DeclarationPlan(base).forwarders) {
            auto *inheritedContract = forwarder.contract.signature->Substitute(checker->Relation(), &substitution);
            if (!SameImplementation(checker, inheritedContract, contract.signature)) {
                continue;
            }
            auto *target = forwarder.implementation.signature->Substitute(checker->Relation(), &substitution);
            return SameImplementation(checker, target, implementation.signature) ||
                   (SourceImplementationOverrides(checker, implementation.signature, target) &&
                    checker::RuntimeSignatureOverrides(target, implementation.signature));
        }
    }
    return false;
}

static ObjectType const *FindAdapterConflict(checker::Checker *checker, BridgePlanner &planner, ObjectType const *type,
                                             std::vector<ObjectType const *> const &ancestors, BridgePlan const &plan,
                                             std::vector<BridgePlan> const &accepted)
{
    auto *required = plan.requirement;
    auto *implementation = plan.implementation.signature;
    auto header = plan.Header();
    auto name = required->Function()->Id()->Name();
    for (auto const &method : SourceRuntimeMethods(checker, type, name)) {
        if (AdapterConflictsWith(checker, required, header, implementation, method, false)) {
            return type;
        }
    }
    for (auto const &existing : accepted) {
        if (existing.requirement->Function()->Id()->Name() == name && SameMethodRole(required, existing.requirement) &&
            checker::RuntimeSignatureOverrides(existing.Header(), header)) {
            return type;
        }
    }
    for (auto const &method : InheritedRuntimeMethods(planner, type, name)) {
        if (SameMethodRole(required, method.header) && checker::RuntimeSignatureOverrides(method.Header(), header) &&
            ((method.bridge == nullptr && method.header->HasSignatureFlag(SignatureFlags::FINAL)) ||
             !SourceImplementationOverrides(checker, implementation, method.implementation.signature))) {
            return method.implementation.owner;
        }
    }
    for (auto *ancestor : ancestors) {
        if (!ancestor->IsInterface()) {
            continue;
        }
        for (auto const &method : planner.OwnMethods(ancestor, name)) {
            if (AdapterConflictsWith(checker, required, header, implementation, method, true)) {
                return ancestor;
            }
        }
    }
    return nullptr;
}

// Source eligibility remains separate from the planned physical entries:
// storing a default forwarder in a class does not make an unrelated interface
// its declaring receiver. Abstract inherited conflicts can be resolved by a
// concrete subclass, whose complete interface set must be validated again.
// LEGACY import boundary: declarations without the published layout still use
// the prior class-adapter convention. They cannot establish that a producer
// contains the new interface forwarding entries.
static bool CheckRuntimeImplementation(checker::Checker *checker, BridgePlanner &planner, ObjectType const *type,
                                       MethodDeclaration const &entry, std::vector<ObjectType const *> const &ancestors)
{
    // A substituted signature still owns its original declaration environment.
    // Keep Entry<string> here, rather than recovering the open Entry<T> owner
    // from that signature and repeating selection against the wrong application.
    auto *required = entry.signature;
    auto name = required->Function()->Id()->Name();
    auto inherited = InheritedRuntimeMethods(planner, type, name);
    auto own = planner.OwnMethods(type, name);
    // The runtime first resolves a surviving superclass implementation. Only
    // methods overriding that selected header can compete with it. In
    // particular, a Marker bridge cannot displace an inherited Object method.
    // With no surviving superclass match, all matching own methods compete,
    // including an original source method and a generated bridge to that body.
    auto count = [&](Signature const *target) {
        return std::count_if(own.begin(), own.end(),
                             [&](RuntimeMethod const &method) { return RuntimeMethodOverrides(target, method); });
    };
    auto *ownSource = FindImplementation(checker, type, required, false, type);
    std::optional<MethodDeclaration> sourceImplementation;
    if (ownSource != nullptr) {
        sourceImplementation = MethodDeclaration {type, ownSource};
    } else {
        sourceImplementation = planner.InheritedImplementation(type, entry.owner, required, ancestors);
    }
    if (checker->IsAnyError()) {
        return false;
    }
    bool inheritedImplementation = false;
    for (auto const &base : inherited) {
        if (!RuntimeMethodOverrides(required, base)) {
            continue;
        }
        bool replaced = std::any_of(own.begin(), own.end(),
                                    [&](RuntimeMethod const &method) { return RuntimeMethodOverrides(base, method); });
        if (!replaced) {
            // Erasure can make an inherited read(T) header match read(B)
            // although its applied parameter Other does not accept B. A new
            // narrow adapter cannot displace that superclass entry; widening
            // it would also replace the independent Parent<Other> contract.
            auto target = VirtualBridgeImplementation(checker, planner, type, base);
            bool eligible = CanImplementMethod(checker, required, target.signature);
            if (target.signature->Owner()->IsInterface()) {
                eligible = eligible && sourceImplementation.has_value() &&
                           SameImplementation(checker, target.signature, sourceImplementation->signature);
            }
            if (checker->IsAnyError()) {
                return false;
            }
            if (!eligible && type->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::ABSTRACT)) {
                continue;
            }
            if (!eligible) {
                auto *definition = type->GetDeclNode()->AsClassDefinition();
                auto const &position =
                    definition->Ident() != nullptr ? definition->Ident()->Start() : definition->Start();
                checker->LogError(diagnostic::BRIDGE_MEMBER_CONFLICT, {name, base.implementation.owner}, position);
                return false;
            }
            inheritedImplementation = true;
        }
    }
    if (!inheritedImplementation && count(required) > 1) {
        ReportAmbiguousImplementation(checker, type, required);
        return false;
    }
    return true;
}

enum class MethodInvocation { DIRECT, VIRTUAL };

struct ForwardingTarget final {
    MethodDeclaration method;
    MethodInvocation invocation;
};

static ir::MethodDefinition *BuildAdapterHeader(public_lib::Context *context, ir::AstNode *definition,
                                                BridgePlan const &plan, util::StringView name, bool hasBody)
{
    auto *required = plan.requirement;
    auto implementation = plan.implementation;
    auto *header = plan.annotations;
    std::vector<ir::AstNode *> nodes;
    auto type = [&](checker::Type *value) {
        nodes.push_back(context->AllocNode<ir::OpaqueTypeNode>(value, context->Allocator()));
        return nodes.size();
    };
    std::ostringstream source;
    if (!hasBody) {
        source << "abstract ";
    }
    auto *function = required->Function();
    if (function->IsGetter()) {
        source << "get ";
    } else if (function->IsSetter()) {
        source << "set ";
    }
    ArenaVector<ir::Expression *> parameterNodes(context->Allocator()->Adapter());
    for (size_t index = 0; index < header->ArgCount(); ++index) {
        auto *identifier = Gensym(context);
        auto *parameter = context->AllocNode<ir::ParameterExpression>(identifier, index >= header->MinArgCount(),
                                                                      context->Allocator());
        parameter->SetTypeAnnotation(
            context->AllocNode<ir::OpaqueTypeNode>(header->Params()[index]->TsType(), context->Allocator()));
        parameter->TypeAnnotation()->SetParent(identifier);
        parameterNodes.push_back(parameter);
    }
    if (header->HasRestParameter()) {
        auto *rest = Gensym(context);
        auto *spread = context->AllocNode<ir::SpreadElement>(ir::AstNodeType::REST_ELEMENT, context->Allocator(), rest);
        auto *parameter = context->AllocNode<ir::ParameterExpression>(spread, false, context->Allocator());
        parameter->SetTypeAnnotation(
            context->AllocNode<ir::OpaqueTypeNode>(header->RestVar()->TsType(), context->Allocator()));
        parameter->TypeAnnotation()->SetParent(spread);
        parameterNodes.push_back(parameter);
    }
    nodes.push_back(context->AllocNode<ir::SequenceExpression>(std::move(parameterNodes)));
    nodes.push_back(context->AllocNode<ir::Identifier>(name, context->Allocator()));
    source << "@@I" << nodes.size() << "(@@[E" << nodes.size() - 1 << ')';
    if (!function->IsSetter()) {
        source << ": @@T" << type(header->ReturnType());
    }
    source << (hasBody ? " {}" : ";");
    auto *method = context->parser->CreateFormattedClassMethodDefinition(source.str(), nodes)->AsMethodDefinition();
    auto modifiers = static_cast<ir::ModifierFlags>(required->Function()->Modifiers() &
                                                    (ir::ModifierFlags::PUBLIC | ir::ModifierFlags::PROTECTED));
    method->AddModifiers(modifiers);
    method->Function()->AddModifiers(modifiers);
    method->SetBridge(
        context->Allocator()->New<ir::MethodBridge>(ir::MethodBridge {required, implementation.signature}));
    if (!implementation.signature->TypeParams().empty()) {
        ArenaVector<ir::TSTypeParameter *> parameters(context->Allocator()->Adapter());
        size_t requiredCount = 0;
        for (auto *parameterType : implementation.signature->TypeParams()) {
            auto *parameter = parameterType->AsTypeParameter();
            auto *parameterName = Gensym(context);
            auto *node = context->AllocNode<ir::TSTypeParameter>(
                parameterName, nullptr, nullptr, parameter->GetDeclNode()->Modifiers(), context->Allocator());
            parameterName->SetParent(node);
            requiredCount += parameter->GetDefaultType() == nullptr ? 1U : 0U;
            parameters.push_back(node);
        }
        auto *declaration = context->AllocNode<ir::TSTypeParameterDeclaration>(std::move(parameters), requiredCount);
        for (auto *parameter : declaration->Params()) {
            parameter->SetParent(declaration);
        }
        method->Function()->SetTypeParams(declaration);
    }
    method->SetParent(definition->IsTSInterfaceDeclaration() ? definition->AsTSInterfaceDeclaration()->Body()
                                                             : definition);
    return method;
}

// Reserve identities through the same declaration checker used for source
// signatures. The whole method binder scope must exist before substituting any
// bound: U : Self<U> must refer to this bridge's U, never to Self<U> as an
// explicit argument or to a binder owned by the original method.
//
// Only syntax and normal declaration metadata are constructed here. Bounds and
// defaults become AST annotations and still pass ordinary signature checking.
// No provisional Any bound is published. The caller holds the normal constraint
// construction barrier until all bounds are checked, before checking the body.
static checker::Substitution BindAdapterTypeParameters(public_lib::Context *context, ir::MethodDefinition *method,
                                                       Signature const *implementation)
{
    auto *declaration = method->Function()->TypeParams();
    checker::Substitution substitution;
    if (declaration == nullptr) {
        return substitution;
    }
    auto *checker = context->GetChecker();
    auto [parameters, valid] = checker->CreateUnconstrainedTypeParameters(declaration);
    if (!valid) {
        return substitution;
    }
    for (size_t index = 0; index < parameters.size(); ++index) {
        checker->EmplaceSubstituted(&substitution, implementation->TypeParams()[index]->AsTypeParameter(),
                                    parameters[index]);
    }
    for (size_t index = 0; index < parameters.size(); ++index) {
        auto *source = implementation->TypeParams()[index]->AsTypeParameter();
        auto *node = declaration->Params()[index];
        auto *bound = source->GetConstraintType()->Substitute(checker->Relation(), &substitution);
        auto *annotation = context->AllocNode<ir::OpaqueTypeNode>(bound, context->Allocator());
        annotation->SetParent(node);
        node->SetConstraint(annotation);
        if (auto *defaultType = source->GetDefaultType(); defaultType != nullptr) {
            auto *value = defaultType->Substitute(checker->Relation(), &substitution);
            auto *defaultNode = context->AllocNode<ir::OpaqueTypeNode>(value, context->Allocator());
            defaultNode->SetParent(node);
            node->SetDefaultType(defaultNode);
        }
    }
    return substitution;
}

static void BuildAdapterBody(public_lib::Context *context, ir::MethodDefinition *method, BridgePlan const &plan,
                             ForwardingTarget const &forwarder, Signature const *target)
{
    auto *checker = context->GetChecker();
    auto implementation = forwarder.method;
    auto *function = method->Function();
    auto *header = plan.annotations;
    std::vector<ir::AstNode *> nodes;
    auto type = [&](checker::Type *value) {
        nodes.push_back(context->AllocNode<ir::OpaqueTypeNode>(value, context->Allocator()));
        return nodes.size();
    };
    auto identifier = [&](size_t index) {
        auto *parameter = function->Params()[index]->AsParameterExpression()->Ident();
        nodes.push_back(parameter->CloneReference(context->Allocator(), nullptr));
        return nodes.size();
    };
    auto *targetMethod = implementation.signature->Function()->Parent()->Parent()->AsMethodDefinition();
    auto *group = targetMethod->TsType()->AsMethodType();
    ArenaVector<Signature const *> selected(context->Allocator()->Adapter());
    selected.push_back(implementation.signature);
    ArenaVector<ir::Expression *> referenceArgs(context->Allocator()->Adapter());
    referenceArgs.push_back(
        context->AllocNode<ir::OpaqueTypeNode>(const_cast<ObjectType *>(implementation.owner), context->Allocator()));
    referenceArgs.push_back(
        context->AllocNode<ir::OpaqueTypeNode>(group->WithSignatures(std::move(selected)), context->Allocator()));
    referenceArgs.push_back(context->AllocNode<ir::ThisExpression>());
    auto *reference = context->AllocNode<ir::IntrinsicNode>(
        forwarder.invocation == MethodInvocation::VIRTUAL ? "virtualmethod" : "directmethod", std::move(referenceArgs));
    for (auto *argument : reference->Arguments()) {
        argument->SetParent(reference);
    }
    nodes.push_back(reference);
    std::ostringstream forwarding;
    forwarding << "@@E" << nodes.size();
    if (!function->Signature()->TypeParams().empty()) {
        forwarding << '<';
        for (size_t index = 0; index < function->Signature()->TypeParams().size(); ++index) {
            if (index != 0) {
                forwarding << ", ";
            }
            forwarding << "@@T" << type(function->Signature()->TypeParams()[index]);
        }
        forwarding << '>';
    }
    forwarding << '(';
    for (size_t index = 0; index < header->ArgCount(); ++index) {
        if (index != 0) {
            forwarding << ", ";
        }
        forwarding << "@@I" << identifier(index) << " as @@T" << type(target->Params()[index]->TsType());
    }
    if (header->HasRestParameter()) {
        if (header->ArgCount() != 0) {
            forwarding << ", ";
        }
        forwarding << "...(@@I" << identifier(header->ArgCount()) << " as @@T" << type(target->RestVar()->TsType())
                   << ')';
    }
    forwarding << ')';
    auto *forwarded = context->parser->CreateFormattedExpression(forwarding.str(), nodes);
    nodes.push_back(forwarded);
    if (!function->IsSetter() && header->ReturnType()->IsReferenceType()) {
        std::ostringstream cast;
        cast << "@@E" << nodes.size() << " as @@T" << type(header->ReturnType());
        forwarded = context->parser->CreateFormattedExpression(cast.str(), nodes);
    }
    ir::Statement *call = function->IsSetter()
                              ? static_cast<ir::Statement *>(context->AllocNode<ir::ExpressionStatement>(forwarded))
                              : static_cast<ir::Statement *>(context->AllocNode<ir::ReturnStatement>(forwarded));
    forwarded->SetParent(call);
    auto *body = function->Body()->AsBlockStatement();
    body->AddStatement(call);
    auto lexical = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), body->Scope());
    BindLoweredNode(checker->Binder(), call);
}

static ir::MethodDefinition *CreateAdapter(public_lib::Context *context, ir::AstNode *definition,
                                           BridgePlan const &plan, util::StringView name,
                                           std::optional<ForwardingTarget> const &forwarder)
{
    auto *method = BuildAdapterHeader(context, definition, plan, name, forwarder.has_value());
    if (definition->IsClassDefinition()) {
        definition->AsClassDefinition()->EmplaceBody(method);
    } else {
        definition->AsTSInterfaceDeclaration()->Body()->Body().push_back(method);
    }
    auto *checker = context->GetChecker();
    auto *binder = checker->Binder();
    auto *scope = definition->Scope();
    auto entered = varbinder::LexicalScope<varbinder::Scope>::Enter(binder, scope);
    auto check = [&]() {
        BindLoweredNode(binder, method);
        auto *owner = definition->AsTyped()->TsType()->AsObjectType();
        auto status = owner->IsInterface()                                   ? checker::CheckerStatus::IN_INTERFACE
                      : owner->HasObjectFlag(checker::ObjectFlags::ABSTRACT) ? checker::CheckerStatus::IN_ABSTRACT
                                                                             : checker::CheckerStatus::IN_CLASS;
        checker::SavedCheckerContext checkerContext(checker, status, owner);
        checker::ScopeContext checkerScope(checker, scope);
        checker::ConstraintCheckScope constraints(checker);
        auto substitution = BindAdapterTypeParameters(context, method, plan.implementation.signature);
        if (checker->IsAnyError()) {
            return;
        }
        method->SetTsType(checker::BuildMethodSignature(checker, method));
        constraints.TryCheckConstraints();
        if (checker->IsAnyError()) {
            return;
        }
        if (forwarder.has_value()) {
            auto *target = checker->AdjustForTypeParameters(plan.implementation.signature, forwarder->method.signature);
            ES2PANDA_ASSERT(target != nullptr);
            target = target->ApplyTypeArguments(checker->Relation(), &substitution);
            BuildAdapterBody(context, method, plan, *forwarder, target);
        }
        checker->Analyzer().CheckNode(method);
        ES2PANDA_ASSERT(checker->IsAnyError() || checker::RuntimeSignatureOverrides(method->BridgeDeclaration(),
                                                                                    method->Function()->Signature()));
    };
    if (definition->IsClassDefinition()) {
        varbinder::BoundContext binding {binder->GetRecordTable(), definition->AsClassDefinition(), true};
        check();
    } else {
        varbinder::BoundContext binding {binder->GetRecordTable(), definition->AsTSInterfaceDeclaration(), true};
        check();
    }
    return method;
}

// Private names encode the declaration's full emitted identity, including the
// accessor role and result. This is lossless, independent of import order and
// cannot collide with source identifiers (the reserved %% component).
static util::StringView ForwarderName(public_lib::Context *context, Signature const *declaration)
{
    auto *source = declaration->Function()->Signature();
    std::string identity;
    auto component = [&](std::string_view value) { identity.append(value).push_back('\0'); };
    checker::RuntimeTypeQuery runtime(source->Domain());
    component(checker::CanonicalRuntimeTypeName(runtime.Get(source->Owner())));
    component(source->Function()->Id()->Name().Utf8());
    component(source->Function()->IsGetter() ? "get" : source->Function()->IsSetter() ? "set" : "method");
    component(std::to_string(source->TypeParams().size()));
    for (auto *parameter : source->Params()) {
        component(checker::CanonicalRuntimeTypeName(
            runtime.Get(parameter->TsType(), checker::RuntimeTypeUse::DECLARATION_PARAMETER)));
    }
    if (source->HasRestParameter()) {
        component(checker::CanonicalRuntimeTypeName(
            runtime.Get(source->RestVar()->TsType(), checker::RuntimeTypeUse::DECLARATION_PARAMETER)));
    }
    component(checker::CanonicalRuntimeTypeName(
        runtime.Get(source->ReturnType(), checker::RuntimeTypeUse::DECLARATION_RETURN)));
    return util::UString("bridge%%" + EncodeIdentity(identity), context->Allocator()).View();
}

static ir::MethodDefinition *CreateForwarder(public_lib::Context *context, ir::AstNode *definition,
                                             MethodDeclaration const &contract, MethodDeclaration const &implementation)
{
    auto *checker = context->GetChecker();
    BridgePlan plan {contract.signature, implementation,
                     HeaderAnnotations(checker, contract.signature->Function()->Signature())};
    std::optional<ForwardingTarget> body;
    if (!implementation.owner->IsInterface() || checker::IsInterfaceDefaultMethod(implementation.signature)) {
        body = ForwardingTarget {implementation, implementation.owner->IsInterface() ? MethodInvocation::DIRECT
                                                                                     : MethodInvocation::VIRTUAL};
    }
    return CreateAdapter(context, definition, plan, ForwarderName(context, contract.signature), body);
}

// Emitted class methods must not replace ancestor methods that they do not
// override in the source hierarchy. This includes unrelated applied parameters
// as well as different method-binder counts; checking counts alone misses a
// class parameter whose erased bound accepts more than the symbolic type.
// Fixed/rest declarations can also lower to the same parameter slots.
static bool HasRuntimeOverrideConflict(checker::Checker *checker, std::vector<ObjectType const *> const &ancestors,
                                       Signature const *signature)
{
    // LEGACY: synthetic functions are omitted from this declaration check.
    // Generated bridges have separate collision validation; other synthetic
    // method families still require an audit before removing this exemption.
    if (signature->Function()->IsSynthetic() || !IsInstanceEntry(signature)) {
        return false;
    }
    for (auto *ancestor : ancestors) {
        auto const &methods = ancestor->InstanceMethods(checker);
        auto found = methods.find(signature->Function()->Id()->Name());
        if (found == methods.end() || !found->second->TsType()->IsMethodType()) {
            continue;
        }
        for (auto *candidate : found->second->TsType()->AsMethodType()->CallSignatures()) {
            if (!IsInstanceEntry(candidate) || !RuntimeMethodOverrides(candidate, signature)) {
                continue;
            }
            if (!SourceImplementationOverrides(checker, signature, candidate)) {
                return true;
            }
        }
    }
    return false;
}

static void ValidateRuntimeOverrides(checker::Checker *checker, ObjectType const *type)
{
    auto ancestors = checker::CollectSupertypes(type);
    for (auto const &[name, member] : type->InstanceMethods(checker)) {
        (void)name;
        for (auto *signature : member->TsType()->AsMethodType()->CallSignatures()) {
            if (signature->Owner()->GetDeclNode() == type->GetDeclNode() &&
                HasRuntimeOverrideConflict(checker, ancestors, signature)) {
                checker->LogError(diagnostic::RUNTIME_OVERRIDE_CONFLICT, {signature->Function()->Id()->Name(), type},
                                  signature->Function()->Id()->Start());
            }
        }
    }
}

ClassBridgePlan BridgePlanner::ComputeClass(ObjectType const *type)
{
    auto *checker = checker_;
    auto *definition = type->GetDeclNode()->AsClassDefinition();
    auto layout = Layout(type);
    ClassBridgePlan result {type, checker::CollectSupertypes(type), {}, {}, {}};
    auto const &ancestors = result.ancestors;
    auto const &position = definition->Ident() != nullptr ? definition->Ident()->Start() : definition->Start();
    std::map<util::StringView, std::vector<BridgePlan>> plans;
    for (auto *owner : ancestors) {
        for (auto const &[name, member] : owner->InstanceMethods(checker)) {
            for (auto *required : member->TsType()->AsMethodType()->CallSignatures()) {
                if (!IsInstanceEntry(required)) {
                    continue;
                }
                std::optional<MethodDeclaration> implementation;
                auto *own = FindImplementation(
                    checker, type, required,
                    !owner->IsInterface() && !definition->HasAnyModifier(ir::ModifierFlags::DECLARE), type);
                if (checker->IsAnyError()) {
                    return result;
                }
                if (own != nullptr) {
                    implementation = MethodDeclaration {type, own};
                } else {
                    // A new subinterface can replace an inherited default even
                    // when the superclass already implements the older contract.
                    if (!owner->IsInterface()) {
                        continue;
                    }
                    implementation = InheritedImplementation(type, owner, required, ancestors);
                    if (checker->IsAnyError()) {
                        return result;
                    }
                }
                if (!implementation.has_value() || (implementation->owner->IsInterface() &&
                                                    !checker::IsInterfaceDefaultMethod(implementation->signature))) {
                    // LEGACY trust boundary for an opaque superclass promise:
                    // no visible implementation means no forwarding body can be
                    // derived here. Its private ABI needs authoritative import
                    // data. Preserve existing native/declaration admission.
                    if (type->SuperType() != nullptr && checker->Relation()->IsSubtypeOf(type->SuperType(), owner)) {
                        continue;
                    }
                    if (!definition->HasAnyModifier(ir::ModifierFlags::ABSTRACT | ir::ModifierFlags::DECLARE) &&
                        owner->IsInterface()) {
                        checker->LogError(diagnostic::MISSING_OVERRIDE_OF_ABSTRACT_METH,
                                          {type->Name(), name, required, owner->Name()}, position);
                        return result;
                    }
                    continue;
                }
                result.bindings.push_back({{owner, required}, *implementation});
                // An abstract class method is still the implementation. When
                // its declaration needs another runtime header, emit an abstract
                // adapter declaration; never revive an interface default body.
                bool const rawCoverage = checker::RuntimeSignatureOverrides(required, implementation->signature);
                bool const covered = (rawCoverage && !implementation->owner->IsInterface()) ||
                                     ((rawCoverage || layout == BridgeLayout::INTERFACE_FORWARDERS) &&
                                      !HasClassEntry(checker, *this, type, required, {}) &&
                                      InterfaceDispatchMatchesImplementation(checker, *this, owner, required,
                                                                             *implementation, ancestors, layout));
                bool const inherited =
                    !covered && InheritedEntryCovers(checker, *this, type, required, *implementation);
                if (checker->IsAnyError()) {
                    return result;
                }
                if (covered || inherited) {
                    continue;
                }
                BridgePlan plan {required, *implementation,
                                 HeaderAnnotations(checker, required->Function()->Signature())};
                auto &family = plans[name];
                // Emit broader headers first. A single adapter can then cover
                // related bounds with the same target, without introducing two
                // matching methods into an interface's runtime implementation.
                auto before = std::find_if(family.begin(), family.end(), [&](BridgePlan const &existing) {
                    return SameMethodRole(existing.requirement, required) &&
                           checker::RuntimeSignatureOverrides(existing.Header(), plan.Header()) &&
                           !checker::RuntimeSignatureOverrides(plan.Header(), existing.Header());
                });
                family.insert(before, plan);
            }
        }
    }
    for (auto const &[name, family] : plans) {
        for (auto const &plan : family) {
            auto covered = std::find_if(result.bridges.begin(), result.bridges.end(), [&](BridgePlan const &existing) {
                return existing.requirement->Function()->Id()->Name() == plan.requirement->Function()->Id()->Name() &&
                       SameMethodRole(plan.requirement, existing.requirement) &&
                       checker::RuntimeSignatureOverrides(checker::RuntimeSignature(plan.requirement),
                                                          existing.Header());
            });
            if (covered != result.bridges.end()) {
                if (!SameImplementation(checker, covered->implementation.signature, plan.implementation.signature)) {
                    checker->LogError(diagnostic::BRIDGE_MEMBER_CONFLICT, {name, type}, position);
                    return result;
                }
                continue;
            }
            if (auto *conflict = FindAdapterConflict(checker, *this, type, ancestors, plan, result.bridges);
                conflict != nullptr) {
                checker->LogError(diagnostic::BRIDGE_MEMBER_CONFLICT, {name, conflict}, position);
                return result;
            }
            result.bridges.push_back(plan);
        }
    }
    if (layout == BridgeLayout::CLASS_ADAPTERS) {
        return result;
    }
    for (auto *owner : ancestors) {
        if (!owner->IsInterface()) {
            continue;
        }
        auto substitution = checker::BuildApplicationSubstitution(owner);
        for (auto const &bridge : InterfacePlan(owner).bridges) {
            if (HasClassEntry(checker, *this, type, bridge.requirement,
                              {result.bridges.data(), result.bridges.size()})) {
                continue;
            }
            MethodDeclaration contract {
                owner, bridge.implementation.signature->Substitute(checker->Relation(), &substitution)};
            bool duplicate = std::any_of(result.forwarders.begin(), result.forwarders.end(), [&](auto const &existing) {
                return SameImplementation(checker, existing.contract.signature, contract.signature);
            });
            if (duplicate) {
                continue;
            }
            auto *own = FindImplementation(checker, type, contract.signature, false, type);
            std::optional<MethodDeclaration> implementation =
                own != nullptr ? std::optional<MethodDeclaration> {{type, own}}
                               : InheritedImplementation(type, owner, contract.signature, ancestors);
            if (checker->IsAnyError()) {
                return result;
            }
            if (implementation.has_value() && !implementation->owner->IsInterface() &&
                !InheritedForwarderCovers(checker, *this, type, contract, *implementation)) {
                result.forwarders.push_back({contract, *implementation});
            }
        }
    }
    return result;
}

BridgeLayout BridgePlanner::Layout(ObjectType const *type)
{
    auto *declaration = type->GetDeclNode();
    auto *program = declaration->Program();
    // Source modules use this compiler's declaration layout, including when
    // another module reads their source headers. Planning that ABI does not
    // emit their classes here. Ambient/imported declarations need the owner's
    // explicit artifact record instead; syntax alone supplies no private ABI.
    if (!declaration->HasAnyModifier(ir::ModifierFlags::DECLARE) && program != nullptr &&
        (program->Is<util::ModuleKind::MODULE>() || program->Is<util::ModuleKind::PACKAGE>())) {
        return BridgeLayout::INTERFACE_FORWARDERS;
    }
    if (program == nullptr) {
        return BridgeLayout::CLASS_ADAPTERS;
    }
    auto found = importedOwners_.find(program);
    if (found == importedOwners_.end()) {
        std::set<std::string_view> owners;
        auto source = program->SourceCode();
        if (source.find(METHOD_BRIDGE_LAYOUT) == 0) {
            source.remove_prefix(METHOD_BRIDGE_LAYOUT.size());
            while (source.find(METHOD_BRIDGE_OWNER) == 0) {
                auto end = source.find('\n');
                if (end == std::string_view::npos) {
                    break;
                }
                owners.insert(source.substr(METHOD_BRIDGE_OWNER.size(), end - METHOD_BRIDGE_OWNER.size()));
                source.remove_prefix(end + 1U);
            }
        }
        found = importedOwners_.emplace(program, std::move(owners)).first;
    }
    return found->second.count(EncodedOwnerName(type)) != 0 ? BridgeLayout::INTERFACE_FORWARDERS
                                                            : BridgeLayout::CLASS_ADAPTERS;
}

InterfaceBridgePlan const &BridgePlanner::InterfacePlan(ObjectType const *type)
{
    auto *node = type->GetDeclNode();
    if (node == nullptr || !node->IsTSInterfaceDeclaration()) {
        return emptyInterface_;
    }
    if (Layout(type) != BridgeLayout::INTERFACE_FORWARDERS) {
        return emptyInterface_;
    }
    auto *definition = node->AsTSInterfaceDeclaration();
    if (auto found = interfacePlans_.find(definition); found != interfacePlans_.end()) {
        return found->second;
    }
    // Imported headers can be resolved without checking their statement AST;
    // its TsType cache can therefore be empty. The semantic receiver already
    // supplies the canonical declaration and its completed parameter domain.
    auto *declaration = type->GetConstOriginalBaseType();
    InterfaceBridgePlan result;
    for (auto *ancestor : checker::CollectSupertypes(declaration)) {
        if (!ancestor->IsInterface()) {
            continue;
        }
        for (auto const &[name, member] : ancestor->InstanceMethods(checker_)) {
            (void)name;
            for (auto *required : member->TsType()->AsMethodType()->CallSignatures()) {
                if (!IsInstanceEntry(required)) {
                    continue;
                }
                Signature const *implementation = nullptr;
                auto const &members = declaration->InstanceMethods(checker_);
                auto own = members.find(required->Function()->Id()->Name());
                if (own != members.end()) {
                    for (auto *candidate : own->second->TsType()->AsMethodType()->CallSignatures()) {
                        if (!IsInstanceEntry(candidate) ||
                            candidate->Owner()->GetDeclNode() != declaration->GetDeclNode() ||
                            !CanImplementMethod(checker_, required, candidate)) {
                            continue;
                        }
                        if (implementation != nullptr) {
                            // A declaration can leave competing inherited contracts
                            // for its implementing class to resolve. No adapter
                            // may choose a body by source order here.
                            implementation = nullptr;
                            break;
                        }
                        implementation = candidate;
                    }
                }
                if (implementation == nullptr || checker::RuntimeSignatureOverrides(required, implementation)) {
                    continue;
                }
                bool covered = std::any_of(result.bridges.begin(), result.bridges.end(), [&](auto const &existing) {
                    return SameMethodRole(required, existing.requirement) &&
                           required->Function()->Id()->Name() == existing.requirement->Function()->Id()->Name() &&
                           checker::RuntimeSignatureOverrides(checker::RuntimeSignature(required), existing.Header());
                });
                if (!covered) {
                    result.bridges.push_back({required,
                                              {declaration, implementation},
                                              HeaderAnnotations(checker_, required->Function()->Signature())});
                }
            }
        }
    }
    return interfacePlans_.emplace(definition, std::move(result)).first->second;
}

ClassBridgePlan const &BridgePlanner::DeclarationPlan(ObjectType const *type)
{
    auto *node = type->GetDeclNode();
    if (node == nullptr || !node->IsClassDefinition() || node->HasAnyModifier(ir::ModifierFlags::FUNCTIONAL)) {
        return empty_;
    }
    auto *definition = node->AsClassDefinition();
    if (auto found = plans_.find(definition); found != plans_.end()) {
        return found->second;
    }
    // A specialization does not get a new implementation-selection attempt.
    // Select once in the declaration's own parameter environment, then apply
    // the receiver arguments only when exposing its source implementations.
    // Checking has completed class headers and rejected inheritance cycles.
    auto *declaration = type->GetConstOriginalBaseType();
    if (declaration->SuperType() != nullptr) {
        (void)DeclarationPlan(declaration->SuperType());
    }
    if (checker_->IsAnyError()) {
        return empty_;
    }
    auto plan = ComputeClass(declaration);
    if (checker_->IsAnyError()) {
        return empty_;
    }
    return plans_.emplace(definition, std::move(plan)).first->second;
}

static void ValidateRuntimeImplementations(checker::Checker *checker, BridgePlanner &planner,
                                           ClassBridgePlan const &plan)
{
    auto *type = plan.declaration;
    auto const &ancestors = plan.ancestors;
    for (auto *owner : ancestors) {
        if (!owner->IsInterface()) {
            continue;
        }
        for (auto const &[name, member] : owner->InstanceMethods(checker)) {
            (void)name;
            for (auto *required : member->TsType()->AsMethodType()->CallSignatures()) {
                if (IsInstanceEntry(required) &&
                    !CheckRuntimeImplementation(checker, planner, type, {owner, required}, ancestors)) {
                    return;
                }
            }
        }
    }
}

bool MethodBridgesPhase::PerformForProgram(parser::Program *program)
{
    std::vector<ir::ClassDefinition *> definitions;
    std::vector<ir::TSInterfaceDeclaration *> interfaces;
    program->Ast()->IterateRecursively([&definitions, &interfaces](ir::AstNode *node) {
        if (node->IsTSInterfaceDeclaration() && !node->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
            interfaces.push_back(node->AsTSInterfaceDeclaration());
        }
        if (node->IsClassDefinition() &&
            !node->HasAnyModifier(ir::ModifierFlags::DECLARE | ir::ModifierFlags::FUNCTIONAL)) {
            definitions.push_back(node->AsClassDefinition());
        }
    });
    auto *checker = Context()->GetChecker();
    // Diagnose independent source declarations before planning needs complete,
    // valid ancestors. One invalid class must not hide later override errors.
    for (auto *definition : definitions) {
        ValidateRuntimeOverrides(checker, definition->TsType()->AsObjectType());
    }
    if (checker->IsAnyError()) {
        return true;
    }
    BridgePlanner planner(checker);
    // Plan and validate before generating any AST. Imported parent entries and
    // local parent entries now come from the same declaration computation.
    for (auto *definition : definitions) {
        auto const &plan = planner.DeclarationPlan(definition->TsType()->AsObjectType());
        if (checker->IsAnyError()) {
            return true;
        }
        ValidateRuntimeImplementations(checker, planner, plan);
        if (checker->IsAnyError()) {
            return true;
        }
    }
    for (auto *definition : interfaces) {
        auto const &plan = planner.InterfacePlan(definition->TsType()->AsObjectType());
        std::map<ir::ScriptFunction const *, ir::MethodDefinition *> forwarders;
        for (auto const &bridge : plan.bridges) {
            auto *source = bridge.implementation.signature->Function();
            auto found = forwarders.find(source);
            if (found == forwarders.end()) {
                auto *forwarder = CreateForwarder(Context(), definition, bridge.implementation, bridge.implementation);
                if (checker->IsAnyError()) {
                    return true;
                }
                found = forwarders.emplace(source, forwarder).first;
            }
            ForwardingTarget target {{definition->TsType()->AsObjectType(), found->second->Function()->Signature()},
                                     MethodInvocation::VIRTUAL};
            (void)CreateAdapter(Context(), definition, bridge, bridge.requirement->Function()->Id()->Name(), target);
            if (checker->IsAnyError()) {
                return true;
            }
        }
    }
    for (auto *definition : definitions) {
        auto const &plan = planner.DeclarationPlan(definition->TsType()->AsObjectType());
        for (auto const &forwarder : plan.forwarders) {
            (void)CreateForwarder(Context(), definition, forwarder.contract, forwarder.implementation);
            if (checker->IsAnyError()) {
                return true;
            }
        }
        for (auto const &bridge : plan.bridges) {
            std::optional<ForwardingTarget> body;
            if (!bridge.implementation.signature->HasSignatureFlag(SignatureFlags::ABSTRACT) ||
                checker::IsInterfaceDefaultMethod(bridge.implementation.signature)) {
                body = ForwardingTarget {bridge.implementation, bridge.implementation.owner->GetDeclNode() == definition
                                                                    ? MethodInvocation::VIRTUAL
                                                                    : MethodInvocation::DIRECT};
            }
            auto *adapter =
                CreateAdapter(Context(), definition, bridge, bridge.requirement->Function()->Id()->Name(), body);
            if (checker->IsAnyError()) {
                return true;
            }
            auto actual = checker::RuntimeSignature(adapter->Function()->Signature());
            ES2PANDA_ASSERT(checker->IsAnyError() || (checker::RuntimeSignatureOverrides(bridge.Header(), actual) &&
                                                      checker::RuntimeSignatureOverrides(actual, bridge.Header())));
            if (checker->IsAnyError()) {
                return true;
            }
        }
    }
    return true;
}
}  // namespace ark::es2panda::compiler
