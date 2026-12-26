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

template <typename T>
class AnnotationAllowed : public T {
public:
    AnnotationAllowed() = delete;
    ~AnnotationAllowed() override = default;

    NO_COPY_OPERATOR(AnnotationAllowed);
    NO_MOVE_SEMANTIC(AnnotationAllowed);

    [[nodiscard]] bool HasAnnotations() const noexcept
    {
        return annotations_ != nullptr && !annotations_->empty();
    }

    void EmplaceAnnotation(AnnotationUsage *source)
    {
        source->SetParent(this);
        AnnotationsForUpdate().push_back(source);
    }

    void ClearAnnotations()
    {
        if (annotations_ != nullptr) {
            annotations_->clear();
        }
    }

    void TransformAnnotations(const NodeTransformer &cb)
    {
        auto *node = AstNode::AsMutable<AnnotationAllowed<T>>();
        if (node->annotations_ != nullptr && !node->annotations_->empty()) {
            auto &annotations = *node->annotations_;
            for (size_t ix = 0; ix < annotations.size(); ix++) {
                if (auto *transformedNode = cb(annotations[ix]); annotations[ix] != transformedNode) {
                    annotations[ix]->SetTransformedNode(transformedNode);
                    transformedNode->SetParent(this);
                    annotations[ix] = transformedNode->AsAnnotationUsage();
                }
            }
        }
    }

    void IterateAnnotations(const NodeTraverser &cb) const
    {
        auto *node = AstNode::AsMutable<AnnotationAllowed<T>>();
        if (node->annotations_ != nullptr && !node->annotations_->empty()) {
            auto &annotations = *node->annotations_;
            for (auto *anno : VectorIterationGuard(annotations)) {
                cb(anno);
            }
        }
    }

    void DumpAnnotations(ir::SrcDumper *dumper) const
    {
        auto *node = AstNode::AsMutable<AnnotationAllowed<T>>();
        if (node->annotations_ != nullptr && !node->annotations_->empty()) {
            auto &annotations = *node->annotations_;
            for (auto *anno : annotations) {
                anno->Dump(dumper);
            }
        }
    }

    [[nodiscard]] ArenaVector<ir::AnnotationUsage *> &AnnotationsForUpdate()
    {
        if (annotations_ == nullptr) {
            annotations_ = ArenaAllocator::New<ArenaVector<AnnotationUsage *>>();
        }
        return *annotations_;
    }

    // The generated C getter uses the non-const overload and returns a snapshot.
    [[nodiscard]] ArenaVector<ir::AnnotationUsage *> const &Annotations()
    {
        return std::as_const(*this).Annotations();
    }

    [[nodiscard]] ArenaVector<ir::AnnotationUsage *> const &Annotations() const
    {
        static const ArenaVector<AnnotationUsage *> empty;
        return annotations_ != nullptr ? *annotations_ : empty;
    }

    void SetAnnotations(ArenaVector<ir::AnnotationUsage *> &&annotationList)
    {
        if (annotationList.empty()) {
            ClearAnnotations();
            return;
        }
        auto &annotations = AnnotationsForUpdate();
        annotations = std::move(annotationList);
        for (auto *annotation : annotations) {
            annotation->SetParent(this);
        }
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
        annotations.clear();
        annotations.reserve(annotationList.size());
        for (auto *annotation : annotationList) {
            annotations.emplace_back(annotation->Clone(&allocator, this));
        }
    }

protected:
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
    EPtr<ArenaVector<AnnotationUsage *>> annotations_ = nullptr;
};
}  // namespace ark::es2panda::ir

#endif
