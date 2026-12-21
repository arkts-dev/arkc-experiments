/*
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

#ifndef ES2PANDA_COMPILER_LOWERING_ETS_FIELD_ACCESSOR_CONSTRUCTION_H
#define ES2PANDA_COMPILER_LOWERING_ETS_FIELD_ACCESSOR_CONSTRUCTION_H

#include <vector>

namespace ark::es2panda {
namespace checker {
class Checker;
class ObjectType;
class Type;
}  // namespace checker
namespace ir {
class ClassDefinition;
class ClassProperty;
class MethodDefinition;
}  // namespace ir
namespace varbinder {
class LocalVariable;
}
namespace compiler {
// The empty body supplies the scope for a constructor built in typed IR.
ir::MethodDefinition *CreateFieldConstructor(checker::Checker *checker, std::vector<ir::ClassProperty *> const &fields);
ir::MethodDefinition *CreateFieldAccessor(checker::Checker *checker, ir::ClassProperty *field, checker::Type *type,
                                          bool setter, checker::ObjectType *storageOwner = nullptr, bool overrides = false);
bool HasInterfaceFieldAccessors(ir::ClassDefinition const *owner, ir::ClassProperty const *field);
void MaterializeInheritedFieldAccessors(checker::Checker *checker, checker::ObjectType *owner,
                                        checker::ObjectType *storageOwner, varbinder::LocalVariable *field, bool getter,
                                        bool setter);
void MaterializeInterfaceFieldAccessors(checker::Checker *checker, checker::ObjectType *owner);
}  // namespace compiler
}  // namespace ark::es2panda

#endif
