/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_LOWERING_LOOP_BODY_H
#define ES2PANDA_COMPILER_LOWERING_LOOP_BODY_H

namespace ark::es2panda::ir {
class Statement;
}
namespace ark::es2panda::varbinder {
class Binder;
class Scope;
class Variable;
}  // namespace ark::es2panda::varbinder
namespace ark::es2panda::compiler {

// Transfer checked source into a generated loop without clearing its types.
// The generated header must already be bound and checked in newScope.
void BindTransferredLoopBody(varbinder::Binder *binder, ir::Statement *body, varbinder::Scope *newScope,
                             varbinder::Variable const *replacedBinding = nullptr);

}  // namespace ark::es2panda::compiler

#endif
