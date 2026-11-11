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

#ifndef ES2PANDA_COMPILER_CORE_CONTROL_FLOW_CONTEXT_H
#define ES2PANDA_COMPILER_CORE_CONTROL_FLOW_CONTEXT_H

#include "util/ustring.h"
#include "compiler/core/labelTarget.h"
#include "compiler/core/labelPair.h"

namespace ark::es2panda::ir {
class TryStatement;
class LabelledStatement;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::compiler {
class CodeGen;
class CatchTable;

class ControlFlowContext {
public:
    NO_COPY_SEMANTIC(ControlFlowContext);
    NO_MOVE_SEMANTIC(ControlFlowContext);
    ~ControlFlowContext();

    void *operator new(size_t) = delete;
    void *operator new[](size_t) = delete;

    virtual bool HasTryCatch() const
    {
        return false;
    }

    ControlFlowContext *Prev()
    {
        return prev_;
    }

    const ControlFlowContext *Prev() const
    {
        return prev_;
    }

    const LabelTarget &Target() const
    {
        return target_;
    }

protected:
    explicit ControlFlowContext(CodeGen *cg, LabelTarget target);

    LabelTarget &Target()
    {
        return target_;
    }

    CodeGen *Cg() const
    {
        return cg_;
    }

private:
    CodeGen *cg_;
    LabelTarget target_;
    ControlFlowContext *prev_ {};
};

class LabelContext : public ControlFlowContext {
public:
    explicit LabelContext(CodeGen *cg, LabelTarget target) : ControlFlowContext(cg, target) {}
    explicit LabelContext(CodeGen *cg, const ir::LabelledStatement *labelledStmt);
    NO_COPY_SEMANTIC(LabelContext);
    NO_MOVE_SEMANTIC(LabelContext);
    ~LabelContext();

private:
    Label *label_ {};
    const ir::LabelledStatement *labelledStmt_ {};
};

class ETSCatchContext : public ControlFlowContext {
public:
    NO_COPY_SEMANTIC(ETSCatchContext);
    NO_MOVE_SEMANTIC(ETSCatchContext);
    ~ETSCatchContext() = default;

    SArenaVector<const CatchTable *> GetETSCatchTable() const
    {
        return catchTables_;
    }

    bool HasTryCatch() const override
    {
        return true;
    }

    CatchTable *AddNewCathTable(util::StringView assemblerType);
    CatchTable *AddNewCathTable(util::StringView assemblerType, LabelPair tryLabelPair);

protected:
    explicit ETSCatchContext(CodeGen *cg, SArenaAllocator *allocator)
        : ControlFlowContext(cg, {}), catchTables_(allocator->Adapter())
    {
    }

private:
    SArenaVector<const CatchTable *> catchTables_;
};

class ETSTryContext : public ETSCatchContext {
public:
    explicit ETSTryContext(CodeGen *cg, SArenaAllocator *allocator, const ir::TryStatement *tryStmt,
                           bool hasFinalizer = true)
        : ETSCatchContext(cg, allocator), tryStmt_(tryStmt), hasFinalizer_(hasFinalizer)

    {
    }

    explicit ETSTryContext(CodeGen *cg, SArenaAllocator *allocator) : ETSCatchContext(cg, allocator) {}

    NO_COPY_SEMANTIC(ETSTryContext);
    NO_MOVE_SEMANTIC(ETSTryContext);
    ~ETSTryContext() = default;

    void EmitFinalizer(LabelPair trycatchLabelPair,
                       const ArenaVector<std::pair<compiler::LabelPair, const ir::Statement *>> &finalizerInsertions);
    void EmitFinalizerInsertion(ETSGen *etsg, compiler::LabelPair labelPair, const ir::Statement *statement);

private:
    const ir::TryStatement *tryStmt_ {};
    const bool hasFinalizer_ {};
};

}  // namespace ark::es2panda::compiler

#endif
