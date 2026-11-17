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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES_TYPE_RELATION_H
#define ES2PANDA_COMPILER_CHECKER_TYPES_TYPE_RELATION_H

#include <functional>
#include <utility>
#include <vector>
#include "libarkbase/utils/hash.h"
#include "util/eheap.h"

namespace ark::es2panda::ir {
class Expression;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::checker {
class Signature;
class Type;
class Checker;
class ObjectType;
class UnionType;

enum class AssignmentKind { REJECTED, ACCEPTED, AMBIGUOUS };

struct AssignmentResult {
    AssignmentResult(AssignmentKind value) : kind(value) {}

    AssignmentKind kind;
    // Enum source types whose values are required by this accepted conversion.
    std::vector<Type *> enumValues;
};

class TypeRelation final {
public:
    explicit TypeRelation(Checker *checker)
        : checker_(checker), identicalResults_(Allocator()->Adapter()), assignableResults_(Allocator()->Adapter()),
          supertypeResults_(Allocator()->Adapter()), identicalRelationStack_(Allocator()->Adapter()) {}

    const Checker *GetChecker() const
    {
        return checker_;
    }

    Checker *GetChecker()
    {
        return checker_;
    }

    //  NOTE: special overloading to be used mainly in AstCompiler where types and nodes are 'const'.
    //  Unfortunately now we cannot have only a single method with 'const Types *' because it affects
    //  a lot of non-const references... :(((
    bool IsIdenticalTo(Type const *source, Type const *target)
    {
        return IsIdenticalTo(const_cast<Type *>(source), const_cast<Type *>(target));
    }
    bool IsIdenticalTo(Type *source, Type *target);
    AssignmentResult Assign(Type *source, Type *target);
    bool IsAssignableTo(Type *source, Type *target)
    {
        return Assign(source, target).kind == AssignmentKind::ACCEPTED;
    }
    enum class CastResult { INVALID, AMBIGUOUS, TRIVIAL, CHECKED, UNCHECKED };
    static bool CastAccepted(CastResult result)
    {
        return result == CastResult::TRIVIAL || result == CastResult::CHECKED || result == CastResult::UNCHECKED;
    }
    CastResult Cast(Type *source, Type *target);
    bool CanCompareReferences(Type *first, Type *second);
    bool IsSupertypeOf(Type const *super, Type const *sub)
    {
        return IsSupertypeOf(const_cast<Type *>(super), const_cast<Type *>(sub));
    }
    bool IsSupertypeOf(Type *super, Type *sub);
    bool IsReadonlyTypeOf(Type *source, Type *target);

    // Erased runtime class compatibility, never evidence of source generic variance.
    bool IsRuntimeIdenticalTo(Type const *first, Type const *second);
    bool IsRuntimeSupertypeOf(Type const *super, Type const *sub);

    ArenaAllocator *Allocator();

    friend class CastingContext;
    friend class Type;
    friend bool CheckTypeParameterConstraints(TypeRelation *, ArenaVector<Type *> const &, ArenaVector<Type *> const &);

private:
    AssignmentResult CheckImplicitConversion(Type *source, Type *target);
    bool CheckSubtype(Type *super, Type *sub);
    bool CheckObjectSubtype(Type *super, ObjectType *sub);
    class CacheScope;
    void PreventCaching() const;
    bool CanCrossPrimitiveReferenceBoundary(Type *super, Type *sub);

    using TypePair = std::pair<Type const *, Type const *>;
    struct TypePairHash {
        size_t operator()(TypePair const &types) const
        {
            return ark::MergeHashes(std::hash<Type const *> {}(types.first), std::hash<Type const *> {}(types.second));
        }
    };
    using Cache = ArenaUnorderedMap<TypePair, bool, TypePairHash>;
    bool IsIdenticalRelationInProgress(TypePair types) const;

    CacheScope *cacheScope_ {nullptr};
    Checker *checker_;
    Cache identicalResults_;
    Cache assignableResults_;
    Cache supertypeResults_;
    // Active identity obligations stay separate from completed cache entries.
    ArenaVector<TypePair> identicalRelationStack_;
};
}  // namespace ark::es2panda::checker

#endif /* TYPESCRIPT_TYPES_TYPE_RELATION_H */
