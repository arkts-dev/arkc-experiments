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

#ifndef ES2PANDA_CHECKER_METHOD_IMPLEMENTATIONS_H
#define ES2PANDA_CHECKER_METHOD_IMPLEMENTATIONS_H

#include "checker/declarations.h"

#include <optional>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {

struct MethodBridge final {
    Signature const *requirement;
    MethodDeclaration implementation;
};

// An application specializes the binding chosen for its declaration. It
// cannot select a different overload after substituting type arguments.
class MethodImplementations final {
public:
    explicit MethodImplementations(Checker *checker) : checker_(checker) {}

    void ExpectFieldAccessors(ObjectType const *owner);
    void Check(ObjectType const *type);
    void FinishSourceChecks();

    const std::vector<MethodBridge> &Bridges(ObjectType const *type) const;

    using EntryPair = std::pair<Signature const *, Signature const *>;
    std::vector<EntryPair> TakeMixedEntries()
    {
        return std::exchange(mixedEntries_, {});
    }

private:
    struct Binding final {
        MethodDeclaration requirement;
        MethodDeclaration implementation;
    };

    struct DeclarationPlan final {
        std::vector<Binding> bindings;
        std::vector<MethodBridge> bridges;
        bool awaitsAccessors {false};
    };

    DeclarationPlan const &Plan(ObjectType const *receiver);
    std::optional<MethodDeclaration> ClassImplementation(ObjectType const *owner, MethodDeclaration const &required);
    std::optional<MethodDeclaration> InheritedImplementation(ObjectType const *type, ObjectType const *requiredOwner,
                                                             Signature const *required,
                                                             std::vector<ObjectType const *> const &ancestors);
    void CheckEntry(DeclarationPlan &plan, ObjectType const *type, MethodDeclaration const &required,
                    MethodDeclaration const &implementation, std::vector<ObjectType const *> const &ancestors);

    bool SameEntry(Signature const *first, Signature const *second);
    Signature const *FindEntry(ObjectType const *owner, Signature const *required);
    MethodBridge const *FindBridge(DeclarationPlan const &plan, Signature const *required);
    void ValidateRuntimeOverrides(ObjectType const *type, std::vector<ObjectType const *> const &ancestors,
                                  bool accessorsOnly);

    Checker *const checker_;
    std::unordered_map<ir::AstNode const *, DeclarationPlan> plans_;
    std::unordered_set<ir::AstNode const *> fields_;
    std::vector<EntryPair> mixedEntries_;
    DeclarationPlan const empty_ {};
};

}  // namespace ark::es2panda::checker

#endif
