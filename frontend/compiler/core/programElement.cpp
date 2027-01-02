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

#include "compiler/core/programElement.h"

#include "assembler/assembly-function.h"

#include <utility>

#include "compiler/core/emissionBoundary.h"

namespace ark::es2panda::compiler {
ProgramElement::ProgramElement() = default;
ProgramElement::~ProgramElement() = default;

pandasm::Function *ProgramElement::SetFunction(pandasm::Function function)
{
    function_ = std::make_unique<pandasm::Function>(std::move(function));
    return function_.get();
}
}  // namespace ark::es2panda::compiler
