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

#ifndef ES2PANDA_VARBINDER_RECORDTABLE_H
#define ES2PANDA_VARBINDER_RECORDTABLE_H

#include "util/es2pandaMacros.h"
#include "util/ustring.h"

namespace ark::es2panda::ir {
class AnnotationDeclaration;
class ClassDefinition;
class TSInterfaceDeclaration;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::varbinder {
class RecordTable final {
public:
    explicit RecordTable(ArenaAllocator *allocator)
        : classes_(allocator->Adapter()), interfaces_(allocator->Adapter()), annotations_(allocator->Adapter())
    {
    }

    NO_COPY_SEMANTIC(RecordTable);
    NO_MOVE_SEMANTIC(RecordTable);

    const ArenaSet<ir::ClassDefinition *> &ClassDefinitions() const
    {
        return classes_;
    }

    const ArenaSet<ir::TSInterfaceDeclaration *> &InterfaceDeclarations() const
    {
        return interfaces_;
    }

    const ArenaSet<ir::AnnotationDeclaration *> &AnnotationDeclarations() const
    {
        return annotations_;
    }

    void Clear()
    {
        classes_.clear();
        interfaces_.clear();
        annotations_.clear();
    }

private:
    friend class Binder;
    ArenaSet<ir::ClassDefinition *> classes_;
    ArenaSet<ir::TSInterfaceDeclaration *> interfaces_;
    ArenaSet<ir::AnnotationDeclaration *> annotations_;
};
}  // namespace ark::es2panda::varbinder

#endif  // ES2PANDA_VARBINDER_RECORDTABLE_H
