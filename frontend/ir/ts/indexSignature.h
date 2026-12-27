/**
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_IR_TS_INDEX_SIGNATURE_H
#define ES2PANDA_IR_TS_INDEX_SIGNATURE_H

#include "ir/astNode.h"
#include "ir/visitor/AstVisitor.h"
#include "util/ustring.h"

namespace ark::es2panda::ir {

class IndexSignature final : public AstNode {
public:
    explicit IndexSignature(util::StringView name, TypeNode *key, TypeNode *value)
        : AstNode(AstNodeType::INDEX_SIGNATURE), name_(name), key_(key), value_(value)
    {
    }

    NO_COPY_SEMANTIC(IndexSignature);
    NO_MOVE_SEMANTIC(IndexSignature);

    util::StringView Name() const
    {
        return name_;
    }

    TypeNode *KeyType() const
    {
        return key_;
    }

    TypeNode *ValueType() const
    {
        return value_;
    }

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(AstDumper *dumper) const override;
    void Dump(SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *visitor) override
    {
        visitor->Accept(this);
    }

private:
    util::StringView name_;
    TypeNode *key_;
    TypeNode *value_;
};
}  // namespace ark::es2panda::ir

#endif
