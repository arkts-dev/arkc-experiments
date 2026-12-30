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

#include "es2panda.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "ir/srcDump.h"
#include "spreadElement.h"

namespace ark::es2panda::ir {
SpreadElement::SpreadElement([[maybe_unused]] Tag const tag, SpreadElement const &other,
                             ArenaAllocator *const allocator)
    : Expression(other)
{
    resolvedSpreadKind_ = other.resolvedSpreadKind_;
    resolvedSpreadSourceType_ = other.resolvedSpreadSourceType_;
    resolvedSpreadElementType_ = other.resolvedSpreadElementType_;
    iterator_ = other.iterator_;

    argument_ = other.argument_->Clone(allocator, this)->AsExpression();
}

SpreadElement *SpreadElement::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const clone = allocator->New<SpreadElement>(Tag {}, *this, allocator);
    ES2PANDA_ASSERT(clone != nullptr);
    if (parent != nullptr) {
        clone->SetParent(parent);
    }
    return clone;
}

bool SpreadElement::ConvertibleToRest(bool isDeclaration, bool allowPattern)
{
    bool convResult = true;

    switch (argument_->Type()) {
        case AstNodeType::ARRAY_EXPRESSION: {
            convResult = allowPattern && argument_->AsArrayExpression()->ConvertibleToArrayPattern();
            break;
        }
        case AstNodeType::OBJECT_EXPRESSION: {
            convResult = allowPattern && argument_->AsObjectExpression()->ConvertibleToObjectPattern();
            break;
        }
        case AstNodeType::META_PROPERTY_EXPRESSION:
        case AstNodeType::CHAIN_EXPRESSION:
        case AstNodeType::ASSIGNMENT_EXPRESSION: {
            convResult = false;
            break;
        }
        case AstNodeType::MEMBER_EXPRESSION: {
            convResult = !isDeclaration;
            break;
        }
        default: {
            break;
        }
    }

    SetType(AstNodeType::REST_ELEMENT);
    return convResult;
}

void SpreadElement::TransformChildren(const NodeTransformer &cb)
{
    if (auto *transformedNode = cb(argument_); argument_ != transformedNode) {
        argument_->SetTransformedNode(transformedNode);
        ReplaceChild(argument_, transformedNode->AsExpression());
    }
}

void SpreadElement::Iterate(const NodeTraverser &cb) const
{
    cb(argument_);
}

void SpreadElement::Dump(ir::AstDumper *dumper) const
{
    dumper->Add(
        {{"type", (Type() == AstNodeType::SPREAD_ELEMENT) ? "SpreadElement" : "RestElement"}, {"argument", argument_}});
}

void SpreadElement::Dump(ir::SrcDumper *dumper) const
{
    dumper->Add("...");
    argument_->Dump(dumper);
}

std::string SpreadElement::ToString() const
{
    auto str = Argument()->ToString();
    if (str == INVALID_EXPRESSION) {
        return str;
    }

    return "..." + str;
}
}  // namespace ark::es2panda::ir
