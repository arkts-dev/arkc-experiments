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

#include "checker/types/typeRelation.h"

namespace ark::es2panda::checker {
class Checker;

// A conversion context owns its result. Nested checks restore the caller's query state;
// conversion effects on the expression itself deliberately survive this scope.
class TypeRelationContext final {
public:
    TypeRelationContext(TypeRelation *relation, ir::Expression *node, TypeRelationFlag flags);
    ~TypeRelationContext();

    NO_COPY_SEMANTIC(TypeRelationContext);
    NO_MOVE_SEMANTIC(TypeRelationContext);

private:
    TypeRelation *relation_;
    TypeRelationFlag flags_;
    RelationResult result_;
    ir::Expression *node_;
};

class AssignmentContext final {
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

class InvocationContext final {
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
    explicit ConstraintCheckScope(Checker *checker);
    ~ConstraintCheckScope();

    void TryCheckConstraints();

    NO_COPY_SEMANTIC(ConstraintCheckScope);
    NO_MOVE_SEMANTIC(ConstraintCheckScope);

private:
    Checker *checker_;
    bool isheld_ {};
};

}  // namespace ark::es2panda::checker

#endif
