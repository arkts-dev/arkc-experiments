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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES_GLOBAL_TYPES_HOLDER_H
#define ES2PANDA_COMPILER_CHECKER_TYPES_GLOBAL_TYPES_HOLDER_H

#include "checker/types/type.h"
#include "util/ustring.h"

namespace ark::es2panda::checker {
enum class GlobalTypeId : std::size_t {
    BYTE,
    SHORT,
    INT,
    LONG,
    FLOAT,
    DOUBLE,
    CHAR,
    BOOLEAN,
    VOID,
    OBJECT_BUILTIN,
    NULL_TYPE,
    UNDEFINED,
    UNION_UNDEFINED_NULL,
    ANY,
    NEVER,
    BOOLEAN_BUILTIN,
    BYTE_BUILTIN,
    CLASS_BUILTIN,
    CHAR_BUILTIN,
    DOUBLE_BUILTIN,
    FLOAT_BUILTIN,
    INT_BUILTIN,
    INTEGRAL_BUILTIN,
    LONG_BUILTIN,
    NUMERIC_BUILTIN,
    MAP_BUILTIN,
    ERROR_BUILTIN,
    THROWABLE_BUILTIN,
    SHORT_BUILTIN,
    NULL_POINTER_ERROR_BUILTIN,
    RANGE_ERROR_BUILTIN,
    STRING_BUILTIN,
    STRING_BUILDER_BUILTIN,
    PROMISE_BUILTIN,
    FUNCTION_BUILTIN,
    ITERABLE_BUILTIN,
    ITERATOR_BUILTIN,
    ITERATOR_RESULT_BUILTIN,
    ARRAY_BUILTIN,
    BOX_BUILTIN,
    BOOLEAN_BOX_BUILTIN,
    BYTE_BOX_BUILTIN,
    CHAR_BOX_BUILTIN,
    SHORT_BOX_BUILTIN,
    INT_BOX_BUILTIN,
    LONG_BOX_BUILTIN,
    FLOAT_BOX_BUILTIN,
    DOUBLE_BOX_BUILTIN,
    BIG_INT_BUILTIN,
    READONLY_ARRAY,

    FUNCTION0_CLASS,
    FUNCTION1_CLASS,
    FUNCTION2_CLASS,
    FUNCTION3_CLASS,
    FUNCTION4_CLASS,
    FUNCTION5_CLASS,
    FUNCTION6_CLASS,
    FUNCTION7_CLASS,
    FUNCTION8_CLASS,
    FUNCTION9_CLASS,
    FUNCTION10_CLASS,
    FUNCTION11_CLASS,
    FUNCTION12_CLASS,
    FUNCTION13_CLASS,
    FUNCTION14_CLASS,
    FUNCTION15_CLASS,
    FUNCTIONN_CLASS,

    TUPLE0_CLASS,
    TUPLE1_CLASS,
    TUPLE2_CLASS,
    TUPLE3_CLASS,
    TUPLE4_CLASS,
    TUPLE5_CLASS,
    TUPLE6_CLASS,
    TUPLE7_CLASS,
    TUPLE8_CLASS,
    TUPLE9_CLASS,
    TUPLE10_CLASS,
    TUPLE11_CLASS,
    TUPLE12_CLASS,
    TUPLE13_CLASS,
    TUPLE14_CLASS,
    TUPLE15_CLASS,

    TYPE_ERROR,

    COUNT,
};

class GlobalTypesHolder final {
public:
    explicit GlobalTypesHolder(const GlobalTypeContext &types);
    ~GlobalTypesHolder() = default;
    NO_COPY_SEMANTIC(GlobalTypesHolder);
    NO_MOVE_SEMANTIC(GlobalTypesHolder);

    //  specific types
    Type *GlobalByteType();
    Type *GlobalShortType();
    Type *GlobalIntType();
    Type *GlobalLongType();
    Type *GlobalFloatType();
    Type *GlobalDoubleType();
    Type *GlobalCharType();
    Type *GlobalBooleanType();
    Type *GlobalVoidType();
    Type *GlobalObjectType();
    Type *GlobalNullType();
    Type *GlobalUndefinedType();
    Type *GlobalAnyType();
    Type *GlobalNeverType();
    Type *GlobalUnionUndefinedNull();
    Type *GlobalBooleanBuiltinType();
    Type *GlobalByteBuiltinType();
    Type *GlobalClassBuiltinType();
    Type *GlobalCharBuiltinType();
    Type *GlobalDoubleBuiltinType();
    Type *GlobalFloatBuiltinType();
    Type *GlobalIntegerBuiltinType();
    Type *GlobalIntegralBuiltinType();
    Type *GlobalLongBuiltinType();
    Type *GlobalNumericBuiltinType();
    Type *GlobalThrowableBuiltinType();
    Type *GlobalRangeErrorBuiltinType();
    Type *GlobalShortBuiltinType();
    Type *GlobalStringBuiltinType();
    Type *GlobalBigIntBuiltinType();
    Type *GlobalStringBuilderBuiltinType();
    Type *GlobalPromiseBuiltinType();
    Type *GlobalFunctionBuiltinType();
    Type *GlobalIterableBuiltinType();
    Type *GlobalIteratorBuiltinType();
    Type *GlobalIteratorResultBuiltinType();
    Type *GlobalBoxBuiltinType();
    Type *GlobalBooleanBoxBuiltinType();
    Type *GlobalByteBoxBuiltinType();
    Type *GlobalCharBoxBuiltinType();
    Type *GlobalShortBoxBuiltinType();
    Type *GlobalIntBoxBuiltinType();
    Type *GlobalLongBoxBuiltinType();
    Type *GlobalFloatBoxBuiltinType();
    Type *GlobalDoubleBoxBuiltinType();

    [[nodiscard]] Type *GlobalFunctionBuiltinType(size_t arity) const noexcept;
    static constexpr size_t FUNCTION_N_ARITY =
        static_cast<size_t>(GlobalTypeId::FUNCTIONN_CLASS) - static_cast<size_t>(GlobalTypeId::FUNCTION0_CLASS);

    // Tuple types
    [[nodiscard]] Type *GlobalTupleBuiltinType(size_t nargs) const noexcept;
    static constexpr size_t MAX_TUPLE_SIZE =
        static_cast<size_t>(GlobalTypeId::TUPLE15_CLASS) - static_cast<size_t>(GlobalTypeId::TUPLE0_CLASS);

    Type *GlobalArrayBuiltinType();
    Type *GlobalReadonlyArrayBuiltinType();
    Type *GlobalMapBuiltinType();

    Type *GlobalTypeError();


    using Holder = std::array<Type *, static_cast<size_t>(GlobalTypeId::COUNT)>;

    Type *SetIfAbsent(GlobalTypeId id, Type *type);

    const Holder &GlobalTypes() const
    {
        return globalTypes_;
    }

    std::optional<GlobalTypeId> NameToId(util::StringView name) const
    {
        if (auto it = builtinNameMappings_.find(name); it != builtinNameMappings_.end()) {
            return it->second;
        }
        return std::nullopt;
    }

private:
    void AddEtsSpecificTypes(const GlobalTypeContext &types, ArenaAllocator *allocator);
    void AddEtsSpecificBuiltinTypes();
    void AddNumberedTypes(ArenaAllocator *allocator);

    Holder globalTypes_ {};
    const GlobalTypeContext &types_;
    ArenaMap<util::StringView, GlobalTypeId> builtinNameMappings_;
};
}  // namespace ark::es2panda::checker

#endif /* ES2PANDA_COMPILER_CHECKER_TYPES_TS_GLOBAL_TYPES_HOLDER_H */
