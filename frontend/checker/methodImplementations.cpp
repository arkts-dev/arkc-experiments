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

#include "checker/methodImplementations.h"

#include "checker/checker.h"
#include "checker/signatureRelations.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "ir/base/classDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/identifier.h"
#include "ir/ts/tsInterfaceDeclaration.h"

#include <algorithm>

namespace ark::es2panda::checker {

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

static void ReportAmbiguousImplementation(Checker *checker, ObjectType const *type, Signature const *required)
{
    auto *node = type->GetDeclNode();
    auto const &position = node->IsClassDefinition() && node->AsClassDefinition()->Ident() != nullptr
                               ? node->AsClassDefinition()->Ident()->Start()
                               : node->Start();
    checker->LogError(diagnostic::AMBIGUOUS_METHOD_IMPLEMENTATION, {required->Function()->Id()->Name(), type},
                      position);
}

static MethodType *FindInstanceMethods(Checker *checker, ObjectType const *owner, util::StringView name)
{
    auto *member = owner->GetOwnProperty(checker, PropertyType::INSTANCE_METHOD, name);
    return member != nullptr && member->TsType()->IsMethodType() ? member->TsType()->AsMethodType() : nullptr;
}

static Signature const *FindImplementation(Checker *checker, ObjectType const *owner,
                                           Signature const *required, bool recordedOverride,
                                           ObjectType const *implementingType)
{
    auto *methods = FindInstanceMethods(checker, owner, required->Function()->Id()->Name());
    if (methods == nullptr) {
        return nullptr;
    }
    Signature const *selected = nullptr;
    // Implementing an interface is a declaration-level obligation, not an
    // overloaded call. Neither source order nor an already matching runtime
    // header gives one of several satisfying declarations priority. Establish
    // uniqueness before deciding whether an adapter is necessary.
    for (auto *candidate : methods->CallSignatures()) {
        if (!IsInstanceEntry(candidate) || candidate->Owner()->GetDeclNode() != owner->GetDeclNode()) {
            continue;
        }
        if (recordedOverride && !checker->Overrides(candidate->Function(), required->Function())) {
            continue;
        }
        if (MethodCanOverride(checker, required, candidate)) {
            if (selected != nullptr && selected->Function() != candidate->Function()) {
                ReportAmbiguousImplementation(checker, implementingType, required);
                return nullptr;
            }
            selected = candidate;
        }
    }
    return selected;
}

static bool SameImplementation(Checker *checker, Signature const *first, Signature const *second)
{
    if (first->Function() != second->Function()) {
        return false;
    }
    auto *adapted = checker->AdjustForTypeParameters(first, second);
    return adapted != nullptr && SignatureIsIdenticalTo(checker->Relation(), first, adapted);
}

std::optional<MethodDeclaration> MethodImplementations::ClassImplementation(
    ObjectType const *owner, MethodDeclaration const &required)
{
    auto const &plan = Plan(owner);
    auto substitution = BuildApplicationSubstitution(owner);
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

std::optional<MethodDeclaration> MethodImplementations::InheritedImplementation(
    ObjectType const *type, ObjectType const *requiredOwner, Signature const *required,
    std::vector<ObjectType const *> const &ancestors)
{
    auto const before = checker_->SemanticErrorCount();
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
        if (checker_->SemanticErrorCount() != before) {
            return std::nullopt;
        }
    }
    auto methods = MostSpecificInterfaceMethods(checker_, Span<ObjectType const *const>(ancestors),
                                                         requiredOwner, required);
    if (methods.size() == 1) {
        return methods.front();
    }
    if (methods.size() > 1 && !type->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::ABSTRACT)) {
        ReportAmbiguousImplementation(checker_, type, required);
    }
    return std::nullopt;
}

static bool SourceImplementationOverrides(Checker *checker, Signature const *implementation,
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
         !IsDerivedFromDeclaration(implementation->Owner(), base->Owner()->GetDeclNode()))) {
        return false;
    }
    return MethodCanOverride(checker, base, implementation);
}

bool MethodImplementations::SameEntry(Signature const *first, Signature const *second)
{
    if (first->Function()->Id()->Name() != second->Function()->Id()->Name() || !SameMethodRole(first, second)) {
        return false;
    }
    if (first->Kind() == second->Kind()) {
        return RuntimeSignatureIsIdenticalTo(first, second);
    }
    // The plugin supplies hidden inputs only after source checking. These
    // methods cannot override each other but their physical entries may collide.
    mixedEntries_.emplace_back(first, second);
    return false;
}

Signature const *MethodImplementations::FindEntry(ObjectType const *owner, Signature const *required)
{
    auto *methods = FindInstanceMethods(checker_, owner, required->Function()->Id()->Name());
    if (methods == nullptr) {
        return nullptr;
    }
    for (auto *method : methods->CallSignatures()) {
        if (IsInstanceEntry(method) && method->Owner()->GetDeclNode() == owner->GetDeclNode() &&
            SameEntry(method, required)) {
            return method;
        }
    }
    return nullptr;
}

MethodBridge const *MethodImplementations::FindBridge(DeclarationPlan const &plan, Signature const *required)
{
    auto it = std::find_if(plan.bridges.begin(), plan.bridges.end(), [this, required](auto const &bridge) {
        return SameEntry(bridge.requirement, required);
    });
    return it != plan.bridges.end() ? &*it : nullptr;
}

void MethodImplementations::CheckEntry(DeclarationPlan &plan, ObjectType const *type, MethodDeclaration const &required,
                                       MethodDeclaration const &implementation,
                                       std::vector<ObjectType const *> const &ancestors)
{
    auto *entry = required.signature;
    auto *target = implementation.signature;
    auto conflict = [&](ObjectType const *owner) {
        auto *node = type->GetDeclNode();
        auto const &position = node->IsClassDefinition() && node->AsClassDefinition()->Ident() != nullptr
                                   ? node->AsClassDefinition()->Ident()->Start()
                                   : node->Start();
        checker_->LogError(diagnostic::BRIDGE_MEMBER_CONFLICT, {entry->Function()->Id()->Name(), owner}, position);
    };
    if (auto *existing = FindBridge(plan, entry)) {
        if (!SameImplementation(checker_, existing->implementation.signature, target)) {
            conflict(type);
        }
        return;
    }
    if (auto *own = FindEntry(type, entry)) {
        if (own->Function() != target->Function()) {
            conflict(type);
        }
        return;
    }

    // A class entry takes precedence over every interface default. A bridge
    // must not redirect an unrelated inherited overload with the same erasure.
    bool shadowsClassEntry = false;
    for (auto *base = type->SuperType(); base != nullptr; base = base->SuperType()) {
        if (auto *source = FindEntry(base, entry)) {
            if (source->Function() == target->Function()) {
                return;
            }
            if (source->IsFinal() || !SourceImplementationOverrides(checker_, target, source)) {
                conflict(base);
                return;
            }
            shadowsClassEntry = true;
            break;
        }
        if (auto *bridge = FindBridge(Plan(base), entry)) {
            auto substitution = BuildApplicationSubstitution(base);
            auto *inherited = bridge->implementation.signature->Substitute(checker_->Relation(), &substitution);
            if (!SourceImplementationOverrides(checker_, target, inherited)) {
                conflict(base);
                return;
            }
            if (!inherited->HasSignatureFlag(SignatureFlags::ABSTRACT)) {
                // The inherited bridge invokes its target virtually. Any
                // override of that target supplies its own exact entry.
                return;
            }
            shadowsClassEntry = true;
            break;
        }
    }

    if (implementation.owner->IsInterface() && !type->IsInterface()) {
        return;
    }
    // The subinterface itself adapts its overridden entries. A class which
    // implements the specialized method inherits that virtual dispatch too.
    if (!shadowsClassEntry && !type->IsInterface() && required.owner->IsInterface()) {
        auto methods = MostSpecificInterfaceMethods(checker_, Span<ObjectType const *const>(ancestors),
                                                              required.owner, entry);
        if (methods.size() == 1 && FindBridge(Plan(methods.front().owner), entry) != nullptr &&
            MethodCanOverride(checker_, methods.front().signature, target)) {
            return;
        }
    }
    for (auto *ancestor : ancestors) {
        if (!ancestor->IsInterface()) {
            continue;
        }
        auto *source = FindEntry(ancestor, entry);
        if (source != nullptr && !MethodCanOverride(checker_, source, target)) {
            conflict(ancestor);
            return;
        }
    }
    plan.bridges.push_back({entry, implementation});
}

// Emitted class methods must not replace ancestor methods that they do not
// override in the source hierarchy. This includes unrelated applied parameters
// as well as different method-binder counts; checking counts alone misses a
// class parameter whose erased bound accepts more than the symbolic type.
// Fixed/rest declarations can also lower to the same parameter slots.
void MethodImplementations::ValidateRuntimeOverrides(ObjectType const *type,
                                                      std::vector<ObjectType const *> const &ancestors,
                                                      bool accessorsOnly)
{
    for (auto const &[name, member] : type->InstanceMethods(checker_)) {
        for (auto *signature : member->TsType()->AsMethodType()->CallSignatures()) {
            if (!IsInstanceEntry(signature) || signature->Owner()->GetDeclNode() != type->GetDeclNode() ||
                (accessorsOnly && !signature->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER))) {
                continue;
            }
            for (auto *ancestor : ancestors) {
                auto *base = FindEntry(ancestor, signature);
                if (base != nullptr && !SourceImplementationOverrides(checker_, signature, base)) {
                    checker_->LogError(diagnostic::RUNTIME_OVERRIDE_CONFLICT, {name, type},
                                       signature->Function()->Id()->Start());
                    break;
                }
            }
        }
    }
}

void MethodImplementations::ExpectFieldAccessors(ObjectType const *owner)
{
    fields_.insert(owner->GetDeclNode());
}

void MethodImplementations::FinishSourceChecks()
{
    fields_.clear();
}

void MethodImplementations::Check(ObjectType const *type)
{
    (void)Plan(type);
}

const std::vector<MethodBridge> &MethodImplementations::Bridges(ObjectType const *type) const
{
    auto const &plan = plans_.at(type->GetConstOriginalBaseType()->GetDeclNode());
    ES2PANDA_ASSERT(!plan.awaitsAccessors);
    return plan.bridges;
}

MethodImplementations::DeclarationPlan const &MethodImplementations::Plan(ObjectType const *receiver)
{
    auto *type = receiver->GetConstOriginalBaseType();
    auto *definition = type->GetDeclNode();
    if (definition == nullptr || (!definition->IsClassDefinition() && !definition->IsTSInterfaceDeclaration())) {
        return empty_;
    }
    auto [entry, inserted] = plans_.try_emplace(definition);
    auto &plan = entry->second;
    if (type->HasObjectFlag(ObjectFlags::GLOBAL)) {
        return plan;  // Modules and namespaces have no instance methods to implement.
    }
    if (!inserted && (!plan.awaitsAccessors || !fields_.empty())) {
        return plan;
    }
    // Accessors can only implement accessors. Defer that part of a class's
    // contract when an implementation is supplied by a field in its hierarchy.
    // A conflict invalidates the plan being built. Other declarations in the same file remain checkable.
    auto const before = checker_->SemanticErrorCount();
    auto ancestors = CollectSupertypes(type);
    bool const accessorsOnly = !inserted;
    auto pending = [this](auto *owner) { return fields_.count(owner->GetDeclNode()) != 0; };
    plan.awaitsAccessors =
        !fields_.empty() && (pending(type) || std::any_of(ancestors.begin(), ancestors.end(), pending));
    if (!definition->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        ValidateRuntimeOverrides(type, ancestors, accessorsOnly);
        if (checker_->SemanticErrorCount() != before) {
            return plan;
        }
    }
    for (auto *owner : ancestors) {
        // Every interface requirement matters, including inherited implementations.
        // A class method can only be overridden by a declaration of the same name.
        auto const &candidates = (owner->IsInterface() ? owner : type)->InstanceMethods(checker_);
        for (auto const &[name, member] : candidates) {
            auto *methods = owner->IsInterface() ? member->TsType()->AsMethodType()
                                                 : FindInstanceMethods(checker_, owner, name);
            if (methods == nullptr) {
                continue;
            }
            for (auto *required : methods->CallSignatures()) {
                bool const accessor = required->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER);
                if ((accessorsOnly && !accessor) || (plan.awaitsAccessors && accessor) || !IsInstanceEntry(required) ||
                    required->Owner()->GetDeclNode() != owner->GetDeclNode()) {
                    continue;
                }
                bool recorded = !owner->IsInterface() && !definition->HasAnyModifier(ir::ModifierFlags::DECLARE);
                std::optional<MethodDeclaration> implementation;
                if (auto *own = FindImplementation(checker_, type, required, recorded, type)) {
                    implementation = MethodDeclaration {type, own};
                } else if (checker_->SemanticErrorCount() == before && owner->IsInterface() && !type->IsInterface()) {
                    implementation = InheritedImplementation(type, owner, required, ancestors);
                }
                if (checker_->SemanticErrorCount() != before) {
                    return plan;
                }
                if (!implementation.has_value() || (!type->IsInterface() && implementation->owner->IsInterface() &&
                                                    !IsInterfaceDefaultMethod(implementation->signature))) {
                    // Opaque superclasses can promise an implementation without
                    // exposing a method body in their declaration file.
                    if (!type->IsInterface() && owner->IsInterface() &&
                        !definition->HasAnyModifier(ir::ModifierFlags::ABSTRACT | ir::ModifierFlags::DECLARE) &&
                        (type->SuperType() == nullptr || !checker_->Relation()->IsSubtypeOf(type->SuperType(), owner))) {
                        checker_->LogError(diagnostic::MISSING_ABSTRACT_METHOD_IMPLEMENTATION,
                                           {type->Name(), name, required, owner->Name()}, definition->Start());
                        return plan;
                    }
                    continue;
                }
                MethodDeclaration contract {owner, required};
                plan.bindings.push_back({contract, *implementation});
                if (implementation->owner->IsInterface() || !SameEntry(required, implementation->signature)) {
                    CheckEntry(plan, type, contract, *implementation, ancestors);
                }
                if (checker_->SemanticErrorCount() != before) {
                    return plan;
                }
            }
        }
    }
    return plan;
}

}  // namespace ark::es2panda::checker
