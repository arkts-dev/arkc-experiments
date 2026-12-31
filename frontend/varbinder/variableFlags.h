/**
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_SCOPES_VARIABLE_FLAGS_H
#define ES2PANDA_COMPILER_SCOPES_VARIABLE_FLAGS_H

#include "util/enumbitops.h"

#include <cstdint>

namespace ark::es2panda::varbinder {
// CC-OFFNXT(G.PRE.06) solid logic
// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define DECLARATION_KINDS(_)                 \
    _(VAR, VarDecl)                          \
    _(LET, LetDecl)                          \
    _(CONST, ConstDecl)                      \
    _(READONLY, ReadonlyDecl)                \
    _(FUNC, FunctionDecl)                    \
    _(PARAM, ParameterDecl)                  \
    _(IMPORT, ImportDecl)                    \
    _(ANNOTATIONDECL, AnnotationDecl)        \
    _(ANNOTATIONUSAGE, AnnotationUsage)      \
    _(INTRINSIC_TYPE, IntrinsicTypeDecl)      \
    _(TYPE_ALIAS, TypeAliasDecl)             \
    _(NAMESPACE, ModuleNamespaceDecl)        \
    _(INTERFACE, InterfaceDecl)              \
    _(ENUM_LITERAL, EnumLiteralDecl)         \
    _(TYPE_PARAMETER, TypeParameterDecl)     \
    _(CLASS, ClassDecl)

enum class DeclType {
    NONE,
// CC-OFFNXT(G.PRE.02) name part
// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define DECLARE_TYPES(decl_kind, class_name) decl_kind,
    DECLARATION_KINDS(DECLARE_TYPES)
#undef DECLARE_TYPES
};

// CC-OFFNXT(G.PRE.06) solid logic
// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define SCOPE_TYPES(_)                            \
    _(PARAM, ParamScope)                          \
    _(CATCH_PARAM, CatchParamScope)               \
    _(FUNCTION_PARAM, FunctionParamScope)         \
    _(CATCH, CatchScope)                          \
    _(CLASS, ClassScope)                          \
    _(ANNOTATION, AnnotationScope)                \
    _(ANNOTATIONPARAMSCOPE, AnnotationParamScope) \
    _(LOCAL, LocalScope)                          \
    _(LOOP, LoopScope)                            \
    _(LOOP_DECL, LoopDeclarationScope)            \
    _(FUNCTION, FunctionScope)                    \
    _(GLOBAL, GlobalScope)

enum class ScopeType {
// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define GEN_SCOPE_TYPES(type, class_name) type,
    SCOPE_TYPES(GEN_SCOPE_TYPES)
#undef GEN_SCOPE_TYPES
};

using ENUMBITOPS_OPERATORS;

enum class ResolveBindingOptions : uint32_t {
    BINDINGS = 1U << 0U,
    VARIABLES = 1U << 1U,
    METHODS = 1U << 2U,
    DECLARATION = 1U << 3U,
    STATIC_VARIABLES = 1U << 4U,
    STATIC_METHODS = 1U << 5U,
    STATIC_DECLARATION = 1U << 6U,
    TYPE_ALIASES = 1U << 7U,
    ALL_VARIABLES = VARIABLES | STATIC_VARIABLES,
    ALL_METHOD = METHODS | STATIC_METHODS,
    ALL_DECLARATION = DECLARATION | STATIC_DECLARATION,
    ALL_STATIC = STATIC_VARIABLES | STATIC_METHODS | STATIC_DECLARATION,
    ALL_NON_STATIC = VARIABLES | METHODS | DECLARATION,

    LAST = TYPE_ALIASES,
    ALL = (LAST << 1U) - 1U,
};

enum class VariableFlags : uint32_t {
    NONE = 0U,
    PROPERTY = 1U << 0U,
    METHOD = 1U << 1U,
    TYPE_ALIAS = 1U << 2U,
    INTERFACE = 1U << 3U,
    ENUM_LITERAL = 1U << 4U,
    READONLY = 1U << 5U,
    TYPE = 1U << 6U,
    TYPE_PARAMETER = 1U << 7U,
    STATIC = 1U << 8U,
    CLASS = 1U << 9U,
    PUBLIC = 1U << 10U,
    PROTECTED = 1U << 11U,
    PRIVATE = 1U << 12U,
    SYNTHETIC = 1U << 13U,
    LOCAL = 1U << 14U,
    PER_ITERATION = 1U << 15U,
    LEXICAL_VAR = 1U << 16U,
    VAR = 1U << 17U,
    INITIALIZED = 1U << 18U,
    BUILTIN_TYPE = 1U << 19U,
    CAPTURED_MODIFIED = 1U << 20U,
    ANNOTATIONDECL = 1U << 21U,
    ANNOTATIONUSAGE = 1U << 22U,
    NAMESPACE = 1U << 23U,
    INIT_IN_STATIC_BLOCK = 1U << 24U,

    CLASS_OR_INTERFACE = CLASS | INTERFACE,
    CLASS_OR_INTERFACE_OR_ENUM = CLASS_OR_INTERFACE | ENUM_LITERAL,
};

}  // namespace ark::es2panda::varbinder

namespace enumbitops {

template <>
struct IsAllowedType<ark::es2panda::varbinder::ResolveBindingOptions> final : std::true_type {};

template <>
struct IsAllowedType<ark::es2panda::varbinder::VariableFlags> final : std::true_type {};

}  // namespace enumbitops

#endif
