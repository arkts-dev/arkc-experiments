/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_IR_ANNOTATION_ALLOWED_H
#define ES2PANDA_IR_ANNOTATION_ALLOWED_H

#include "ir/statements/annotationUsage.h"

#include <utility>

namespace ark::es2panda::ir {

struct AnnotationList {
    ArenaVector<AnnotationUsage *> annotations;
};

template <typename T, typename Storage = AnnotationList>
class AnnotationAllowed : public T {
public:
    AnnotationAllowed() = delete;
    ~AnnotationAllowed() override = default;

    NO_COPY_OPERATOR(AnnotationAllowed);
    NO_MOVE_SEMANTIC(AnnotationAllowed);

    [[nodiscard]] bool HasAnnotations() const noexcept
    {
        return storage_ != nullptr && !storage_->annotations.empty();
    }

    void EmplaceAnnotation(AnnotationUsage *source)
    {
        source->SetParent(this);
        AnnotationsForUpdate().push_back(source);
    }

    void ClearAnnotations()
    {
        if (storage_ != nullptr) {
            for (auto *annotation : storage_->annotations) {
                this->DetachChild(annotation);
            }
            storage_->annotations.clear();
        }
    }

    void TransformAnnotations(const NodeTransformer &cb)
    {
        if (storage_ != nullptr) {
            for (auto *&annotation : storage_->annotations) {
                annotation = cb(annotation)->AsAnnotationUsage();
            }
        }
    }

    void IterateAnnotations(const NodeTraverser &cb) const
    {
        if (HasAnnotations()) {
            for (auto *anno : VectorIterationGuard(storage_->annotations)) {
                cb(anno);
            }
        }
    }

    void DumpAnnotations(ir::SrcDumper *dumper) const
    {
        for (auto *anno : Annotations()) {
            anno->Dump(dumper);
        }
    }

    [[nodiscard]] ArenaVector<ir::AnnotationUsage *> &AnnotationsForUpdate()
    {
        return EnsureStorage().annotations;
    }

    [[nodiscard]] ArenaVector<ir::AnnotationUsage *> const &Annotations() const
    {
        static const ArenaVector<AnnotationUsage *> empty;
        return storage_ != nullptr ? storage_->annotations : empty;
    }

    void SetAnnotations(ArenaVector<ir::AnnotationUsage *> &&annotationList)
    {
        if (annotationList.empty()) {
            ClearAnnotations();
            return;
        }
        this->ReplaceChildren(AnnotationsForUpdate(), std::move(annotationList));
    }

    void SetAnnotations(ArenaVector<ir::AnnotationUsage *> const &annotationList)
    {
        if (annotationList.empty()) {
            ClearAnnotations();
            return;
        }
        auto &annotations = AnnotationsForUpdate();
        if (&annotations == &annotationList) {
            return;
        }
        ArenaAllocator allocator;
        ClearAnnotations();
        annotations.reserve(annotationList.size());
        for (auto *annotation : annotationList) {
            annotations.emplace_back(annotation->Clone(&allocator, this));
        }
    }

protected:
    Storage &EnsureStorage()
    {
        if (storage_ == nullptr) {
            storage_ = ArenaAllocator::New<Storage>();
        }
        return *storage_;
    }

    Storage const *GetStorage() const noexcept
    {
        return storage_;
    }

    explicit AnnotationAllowed(Expression const &other, ArenaAllocator *) : T(other) {}
    explicit AnnotationAllowed(AstNodeType const type, ArenaAllocator *) : T(type) {}
    explicit AnnotationAllowed(AstNodeType const type, ArenaVector<AnnotationUsage *> &&annotations, ArenaAllocator *)
        : T(type)
    {
        SetAnnotations(std::move(annotations));
    }
    explicit AnnotationAllowed(AstNodeType const type, TypeNode *typeAnnotation, ArenaAllocator *)
        : T(type, typeAnnotation)
    {
    }
    explicit AnnotationAllowed(AstNodeType const type, ModifierFlags const flags, ArenaAllocator *) : T(type, flags) {}
    explicit AnnotationAllowed(AstNodeType const type, Expression *const key, Expression *const value,
                               ModifierFlags const modifiers, ArenaAllocator *const allocator, bool const isComputed)
        : T(type, key, value, modifiers, allocator, isComputed)
    {
    }
    explicit AnnotationAllowed(ArenaAllocator *const allocator, ArenaVector<Statement *> &&statementList)
        : T(allocator, std::move(statementList))
    {
    }

    AnnotationAllowed(AnnotationAllowed const &other) : T(static_cast<T const &>(other))
    {
        SetAnnotations(other.Annotations());
    }

private:
    EPtr<Storage> storage_ {};
};
}  // namespace ark::es2panda::ir

#endif
