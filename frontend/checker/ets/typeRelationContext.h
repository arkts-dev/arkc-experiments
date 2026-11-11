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

#ifndef ES2PANDA_COMPILER_CHECKER_ETS_TYPE_RELATION_CONTEXT_H
#define ES2PANDA_COMPILER_CHECKER_ETS_TYPE_RELATION_CONTEXT_H

#include "checker/ETSchecker.h"
#include "checker/types/type.h"
#include "checker/types/typeRelation.h"
#include "checker/types/ets/etsTupleType.h"
#include "ir/expression.h"

namespace ark::es2panda::checker {
class ETSChecker;

// A conversion context owns its result. Nested checks restore the caller's query state;
// conversion effects on the expression itself deliberately survive this scope.
class TypeRelationContext {
public:
    TypeRelationContext(TypeRelation *relation, ir::Expression *node, TypeRelationFlag flags)
        : relation_(relation), flags_(relation->flags_), result_(relation->result_), node_(relation->node_)
    {
        relation_->node_ = node;
        relation_->flags_ = flags;
        relation_->Result(false);
    }

    ~TypeRelationContext()
    {
        relation_->node_ = node_;
        relation_->flags_ = flags_;
        relation_->result_ = result_;
    }

    NO_COPY_SEMANTIC(TypeRelationContext);
    NO_MOVE_SEMANTIC(TypeRelationContext);

private:
    TypeRelation *relation_;
    TypeRelationFlag flags_;
    RelationResult result_;
    ir::Expression *node_;
};

class AssignmentContext {
public:
    AssignmentContext(TypeRelation *relation, ir::Expression *node, Type *source, Type *target,
                      const lexer::SourcePosition &pos, std::optional<util::DiagnosticWithParams> diag = std::nullopt,
                      TypeRelationFlag flags = TypeRelationFlag::NONE);

    bool IsAssignable() const
    {
        return assignable_;
    }

private:
    bool assignable_ {false};
};

class InvocationContext {
public:
    InvocationContext(TypeRelation *relation, ir::Expression *node, Type *source, Type *target,
                      const lexer::SourcePosition &pos, const std::optional<util::DiagnosticWithParams> &diag,
                      TypeRelationFlag initialFlags = TypeRelationFlag::NONE);

    bool IsInvocable() const
    {
        return invocable_;
    }

    bool HasError() const
    {
        return !invocable_;
    }

private:
    bool invocable_ {false};
};

class ConstraintCheckScope {
public:
    explicit ConstraintCheckScope(ETSChecker *checker) : checker_(checker), isheld_(true)
    {
        size_t &counter = checker_->ConstraintCheckScopesCount();
        ES2PANDA_ASSERT(counter != 0 || checker_->PendingConstraintCheckRecords().empty());
        counter++;
    }

    ~ConstraintCheckScope()
    {
        if (isheld_) {
            Unlock();
        }
    }

    void TryCheckConstraints();

    NO_COPY_SEMANTIC(ConstraintCheckScope);
    NO_MOVE_SEMANTIC(ConstraintCheckScope);

private:
    bool Unlock()
    {
        ES2PANDA_ASSERT(isheld_);
        isheld_ = false;
        return --checker_->ConstraintCheckScopesCount() == 0;
    }

    ETSChecker *checker_;
    bool isheld_ {};
};

class InstantiationContext {
public:
    InstantiationContext(ETSChecker *checker, ETSObjectType *type, ir::TSTypeParameterInstantiation *typeArgs,
                         const lexer::SourcePosition &pos)
        : checker_(checker)
    {
        if (ValidateTypeArguments(type, typeArgs, pos)) {
            return;
        }
        InstantiateType(type, typeArgs);
    }

    InstantiationContext(ETSChecker *checker, ETSObjectType *type, ArenaVector<Type *> &&typeArgs,
                         const lexer::SourcePosition &pos)
        : checker_(checker)
    {
        if (type->HasObjectFlag(ETSObjectFlags::ENUM)) {
            return;
        }
        InstantiateType(type, std::move(typeArgs), pos);
    }

    Type *Result()
    {
        return result_;
    }

private:
    bool ValidateTypeArguments(ETSObjectType *type, ir::TSTypeParameterInstantiation *typeArgs,
                               const lexer::SourcePosition &pos);

    void InstantiateType(ETSObjectType *type, ir::TSTypeParameterInstantiation *typeArgs);

    void InstantiateType(ETSObjectType *type, ArenaVector<Type *> &&typeArgTypes, const lexer::SourcePosition &pos);
    void InstantiateType(ETSObjectType *type, Substitution &&substitution, const lexer::SourcePosition &pos);
    util::StringView GetHashFromTypeArguments(ArenaVector<Type *> &typeArgTypes);

    ETSChecker *checker_;
    Type *result_ {};
};

}  // namespace ark::es2panda::checker

#endif
