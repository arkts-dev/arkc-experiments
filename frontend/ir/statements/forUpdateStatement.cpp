/**
 * Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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

#include "util/helpers.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "forUpdateStatement.h"

#include "ir/astDump.h"
#include "ir/srcDump.h"

namespace ark::es2panda::ir {
void ForUpdateStatement::TransformChildren(const NodeTransformer &cb)
{
    if (init_ != nullptr) {
        init_ = cb(init_);
    }
    if (test_ != nullptr) {
        test_ = cb(test_)->AsExpression();
    }
    if (update_ != nullptr) {
        update_ = cb(update_)->AsExpression();
    }
    body_ = cb(body_)->AsStatement();
}

void ForUpdateStatement::Iterate(const NodeTraverser &cb) const
{
    if (init_ != nullptr) {
        cb(init_);
    }
    if (test_ != nullptr) {
        cb(test_);
    }
    if (update_ != nullptr) {
        cb(update_);
    }

    cb(body_);
}

void ForUpdateStatement::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ForUpdateStatement"},
                 {"init", AstDumper::Nullish(init_)},
                 {"test", AstDumper::Nullish(test_)},
                 {"update", AstDumper::Nullish(update_)},
                 {"body", body_}});
}

void ForUpdateStatement::Dump(ir::SrcDumper *dumper) const
{
    dumper->Add("for ");
    dumper->Add("(");
    if (init_ != nullptr) {
        init_->Dump(dumper);
    }
    dumper->Add(";");
    if (test_ != nullptr) {
        test_->Dump(dumper);
    }
    dumper->Add(";");
    if (update_ != nullptr) {
        update_->Dump(dumper);
    }
    dumper->Add(") ");
    dumper->Add("{");
    if (body_ != nullptr) {
        dumper->IncrIndent();
        dumper->Endl();
        body_->Dump(dumper);
        dumper->DecrIndent();
        dumper->Endl();
    }
    dumper->Add("}");
}

ForUpdateStatement *ForUpdateStatement::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    ir::AstNode *init = nullptr;
    if (init_ != nullptr) {
        init = init_->Clone(allocator, nullptr);
    }

    ir::Expression *test = nullptr;
    if (test_ != nullptr) {
        test = test_->Clone(allocator, nullptr)->AsExpression();
    }

    ir::Expression *update = nullptr;
    if (update_ != nullptr) {
        update = update_->Clone(allocator, nullptr)->AsExpression();
    }
    auto *const body = body_->Clone(allocator, nullptr)->AsStatement();
    auto *const clone = util::NodeAllocator::ForceSetParent<ForUpdateStatement>(allocator, init, test, update, body);

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(Range());
    ES2PANDA_ASSERT(clone->Scope() == nullptr);
    return clone;
}
}  // namespace ark::es2panda::ir
