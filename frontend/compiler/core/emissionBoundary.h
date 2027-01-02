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

#ifndef ES2PANDA_COMPILER_CORE_EMISSION_BOUNDARY_H
#define ES2PANDA_COMPILER_CORE_EMISSION_BOUNDARY_H

#include <type_traits>

// Include after the implementation's dependencies. Even an indirect include
// must not expose frontend services to instruction selection or record emission.
namespace ark::es2panda {
namespace public_lib {
struct Context;
}
namespace checker {
class Checker;
class GlobalTypeContext;
class TypeRelation;
}
namespace varbinder {
class Binder;
}
namespace parser {
class Parser;
}

namespace {
template <class T, class = void>
constexpr bool IS_DEFINED = false;

template <class T>
constexpr bool IS_DEFINED<T, std::void_t<decltype(sizeof(T))>> = true;

static_assert(!IS_DEFINED<public_lib::Context>);
static_assert(!IS_DEFINED<checker::Checker>);
static_assert(!IS_DEFINED<checker::GlobalTypeContext>);
static_assert(!IS_DEFINED<checker::TypeRelation>);
static_assert(!IS_DEFINED<varbinder::Binder>);
static_assert(!IS_DEFINED<parser::Parser>);
}  // namespace
}  // namespace ark::es2panda

#endif
