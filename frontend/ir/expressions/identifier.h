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

#ifndef ES2PANDA_IR_EXPRESSION_IDENTIFIER_H
#define ES2PANDA_IR_EXPRESSION_IDENTIFIER_H

#include "es2panda.h"
#include "ir/expression.h"
#include "util/ustring.h"

namespace ark::es2panda::checker {
class AccessorResolution;
}

namespace ark::es2panda::ir {

// The parent edge determines how a spelling is interpreted. Only a value reference
// participates in expression evaluation, data flow and closure capture.
enum class IdentifierRole : uint8_t { BINDING, VALUE, TYPE_NAME, ANNOTATION_NAME, SELECTOR, IMPORT_EXPORT, LABEL };

class Identifier final : public AnnotatedExpression {
private:
    struct Tag final {};
    using LookupField = TypeField::NextField<uint64_t, 1U>;

public:
    NO_COPY_SEMANTIC(Identifier);
    NO_MOVE_SEMANTIC(Identifier);

    // Lowered language operations can name a prelude declaration before scopes exist.
    enum class Lookup : uint8_t { LEXICAL, PRELUDE };

    explicit Identifier(ArenaAllocator *const allocator);
    explicit Identifier(util::StringView name, ArenaAllocator *allocator, Lookup lookup = Lookup::LEXICAL);
    explicit Identifier(util::StringView const name, TypeNode *const typeAnnotation, ArenaAllocator *const allocator);
    explicit Identifier(Tag tag, Identifier const &other, ArenaAllocator *allocator);

    [[nodiscard]] Lookup LookupOrigin() const noexcept
    {
        return static_cast<Lookup>(LookupField::Decode(bitFields_));
    }

    [[nodiscard]] const util::StringView &Name() const noexcept
    {
        return name_;
    }

    checker::AccessorResolution const *Accessors() const noexcept
    {
        return accessors_;
    }

    void SetAccessors(checker::AccessorResolution const *accessors) noexcept
    {
        accessors_ = accessors;
    }

    [[nodiscard]] bool IsErrorPlaceHolder() const noexcept
    {
        return name_ == ERROR_LITERAL;
    }

    [[nodiscard]] IdentifierRole Role() const noexcept;

    [[nodiscard]] bool IsValueReference() const noexcept
    {
        return Role() == IdentifierRole::VALUE;
    }

    [[nodiscard]] bool IsAnnotationName() const noexcept
    {
        return Role() == IdentifierRole::ANNOTATION_NAME;
    }

    [[nodiscard]] bool IsReceiver() const noexcept;

    [[nodiscard]] Identifier *Clone(ArenaAllocator *allocator, AstNode *parent) override;

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    std::string ToString() const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

private:
    EPtr<checker::AccessorResolution const> accessors_ {nullptr};
    util::StringView const name_;
};
}  // namespace ark::es2panda::ir

#endif
