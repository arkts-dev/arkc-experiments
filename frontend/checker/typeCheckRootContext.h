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

#ifndef ES2PANDA_CHECKER_TYPE_CHECK_ROOT_CONTEXT_H
#define ES2PANDA_CHECKER_TYPE_CHECK_ROOT_CONTEXT_H

#include "checker/checkerContext.h"
#include "checker/semanticAnalyzer.h"
#include "checker/typeExpansionContext.h"
#include "checker/types/type.h"

#include <array>
#include <memory>
#include <mutex>
#include <unordered_map>
#include <vector>

namespace ark::es2panda::parser {
class Program;
}
namespace ark::es2panda::varbinder {
class Scope;
}
namespace ark::es2panda::checker {
class TypeRelation;
class FunctionBodyCheck;
class AliasTargetConstruction;

struct PendingObjectHeader {
    ObjectType *source;
    ObjectType *result;
    Substitution substitution;
};

struct ConstraintCheckRecord {
    const ArenaVector<Type *> *typeParams;
    Substitution substitution;
    lexer::SourcePosition position;
    std::vector<lexer::SourcePosition> parameterPositions {};
};

// Owns the current checking execution. Deferred constraints still span
// declarations; recursive return assumptions belong to the active body stack. Recheck
// discards this execution state without retaining earlier checkers.
// Shared type/query storage is owned separately by GlobalTypeContext.
class TypeCheckRootContext final {
public:
    TypeCheckRootContext(Checker *checker, ArenaAllocator *allocator);
    ~TypeCheckRootContext();
    NO_COPY_SEMANTIC(TypeCheckRootContext);
    NO_MOVE_SEMANTIC(TypeCheckRootContext);

private:
    friend class Checker;
    friend class ScopeContext;
    friend class TypeStackElement;
    friend class FunctionBodyCheck;
    friend class AliasTargetConstruction;
    friend void ConstructObjectHeader(Checker *, ObjectType *, ObjectType *, Substitution const &);
    friend void CompleteObjectHeaderApplications(Checker *, ObjectType *);
    friend class SavedCheckerContext;

    void ResetExecution(Checker *checker);
    enum UtilityType : std::uint_fast8_t { READONLY = 0U, REQUIRED, AWAITED, RETURN_TYPE, TOTAL };

    bool checkingSource_ {false};
    SemanticAnalyzer analyzer_;
    std::unique_ptr<TypeRelation> relation_;
    TypeExpansionContext expansion_;
    parser::Program *program_ {};
    varbinder::Scope *scope_ {};
    std::unordered_map<const void *, Type *> typeStack_;
    std::vector<PendingObjectHeader> pendingObjectHeaders_;
    FunctionBodyCheck *bodyCheck_ {nullptr};
    AliasTargetConstruction *aliasTargetConstruction_ {nullptr};
    std::vector<Type const *> apparentTypesInProgress_;
    std::array<std::unordered_map<Type *, Type *>, static_cast<std::size_t>(UtilityType::TOTAL)> cachedUtilityTypes_ {};
    std::vector<ConstraintCheckRecord> pendingConstraintCheckRecords_ {};
    size_t constraintCheckScopesCount_ {0};
    std::recursive_mutex mtx_;
};
}  // namespace ark::es2panda::checker

#endif
