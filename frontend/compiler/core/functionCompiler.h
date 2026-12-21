/**
 * Copyright (c) 2021 - 2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_CORE_FUNCTION_H
#define ES2PANDA_COMPILER_CORE_FUNCTION_H

namespace ark::es2panda::tir {
struct Body;
}  // namespace ark::es2panda::tir

namespace ark::es2panda::compiler {
class CodeGen;

class FunctionCompiler final {
public:
    FunctionCompiler() = delete;

    static void Compile(CodeGen *etsg, tir::Body const *body);
};
}  // namespace ark::es2panda::compiler

#endif
