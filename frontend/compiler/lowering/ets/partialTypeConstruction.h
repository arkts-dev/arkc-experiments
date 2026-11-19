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

#ifndef ES2PANDA_COMPILER_LOWERING_PARTIAL_TYPE_CONSTRUCTION_H
#define ES2PANDA_COMPILER_LOWERING_PARTIAL_TYPE_CONSTRUCTION_H

namespace ark::es2panda {
namespace checker {
class Checker;
class Type;
class ObjectType;
}  // namespace checker
namespace ir {
class AstNode;
}
namespace compiler {
// Generated declarations are ordinary syntax. This construction owner binds and
// checks them before returning; no semantic signatures are fabricated here.
checker::Type *BuildPartialTypeDeclaration(checker::Checker *checker, checker::ObjectType *source,
                                           ir::AstNode *declaration);
ir::AstNode *CreateInterfacePropertyBody(checker::Checker *checker, bool setter, bool optional);
}  // namespace compiler
}  // namespace ark::es2panda
#endif
