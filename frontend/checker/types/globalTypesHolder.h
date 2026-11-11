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

namespace ark::es2panda::checker {
enum class GlobalTypeId : std::size_t {
    // IDs 0 through 22 are retired.
    BYTE = 23,
    SHORT,
    INT,
    LONG,
    FLOAT,
    DOUBLE,
    CHAR,
    BOOLEAN,
    STRING,
    VOID,
    OBJECT_BUILTIN,
    NULL_TYPE,
    UNDEFINED,
    UNION_UNDEFINED_NULL,
    ANY,
    // ID 38 is retired.
    NEVER = 39,
    UNION_UNDEFINED_NULL_OBJECT,
    BOOLEAN_BUILTIN,
    BYTE_BUILTIN,
    CLASS_BUILTIN,
    CHAR_BUILTIN,
    COMPARABLE_BUILTIN,
    CONSOLE_BUILTIN,
    DATE_BUILTIN,
    DOUBLE_BUILTIN,
    EXCEPTION_BUILTIN,
    FLOAT_BUILTIN,
    FLOATING_BUILTIN,
    INT_BUILTIN,
    INTEGRAL_BUILTIN,
    LONG_BUILTIN,
    NUMERIC_BUILTIN,
    MAP_BUILTIN,
    RECORD_BUILTIN,
    ERROR_BUILTIN,
    RUNTIME_BUILTIN,
    RUNTIME_LINKER_BUILTIN,
    SET_BUILTIN,
    SHORT_BUILTIN,
    STACK_TRACE_ELEMENT_BUILTIN,
    STACK_TRACE_BUILTIN,
    ARRAY_INDEX_OUT_OF_BOUNDS_ERROR_BUILTIN,
    ARITHMETIC_ERROR_BUILTIN,
    CLASS_CAST_ERROR_BUILTIN,
    ASSERTION_ERROR_BUILTIN,
    DIVIDE_BY_ZERO_ERROR_BUILTIN,
    NULL_POINTER_ERROR_BUILTIN,
    UNCAUGHT_EXCEPTION_ERROR_BUILTIN,
    STRING_BUILTIN,
    STRING_BUILDER_BUILTIN,
    TYPE_BUILTIN,
    TYPES_BUILTIN,
    PROMISE_BUILTIN,
    FUNCTION_BUILTIN,
    ITERABLE_BUILTIN,
    ITERATOR_BUILTIN,
    ITERATOR_RESULT_BUILTIN,
    REGEXP_BUILTIN,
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
    BIG_INT,
    ARRAY,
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
    FUNCTION16_CLASS,
    FUNCTIONN_CLASS,

    LAMBDA0_CLASS,
    LAMBDA1_CLASS,
    LAMBDA2_CLASS,
    LAMBDA3_CLASS,
    LAMBDA4_CLASS,
    LAMBDA5_CLASS,
    LAMBDA6_CLASS,
    LAMBDA7_CLASS,
    LAMBDA8_CLASS,
    LAMBDA9_CLASS,
    LAMBDA10_CLASS,
    LAMBDA11_CLASS,
    LAMBDA12_CLASS,
    LAMBDA13_CLASS,
    LAMBDA14_CLASS,
    LAMBDA15_CLASS,
    LAMBDA16_CLASS,
    LAMBDAN_CLASS,

    FUNCTIONR0_CLASS,
    FUNCTIONR1_CLASS,
    FUNCTIONR2_CLASS,
    FUNCTIONR3_CLASS,
    FUNCTIONR4_CLASS,
    FUNCTIONR5_CLASS,
    FUNCTIONR6_CLASS,
    FUNCTIONR7_CLASS,
    FUNCTIONR8_CLASS,
    FUNCTIONR9_CLASS,
    FUNCTIONR10_CLASS,
    FUNCTIONR11_CLASS,
    FUNCTIONR12_CLASS,
    FUNCTIONR13_CLASS,
    FUNCTIONR14_CLASS,
    FUNCTIONR15_CLASS,
    FUNCTIONR16_CLASS,

    LAMBDAR0_CLASS,
    LAMBDAR1_CLASS,
    LAMBDAR2_CLASS,
    LAMBDAR3_CLASS,
    LAMBDAR4_CLASS,
    LAMBDAR5_CLASS,
    LAMBDAR6_CLASS,
    LAMBDAR7_CLASS,
    LAMBDAR8_CLASS,
    LAMBDAR9_CLASS,
    LAMBDAR10_CLASS,
    LAMBDAR11_CLASS,
    LAMBDAR12_CLASS,
    LAMBDAR13_CLASS,
    LAMBDAR14_CLASS,
    LAMBDAR15_CLASS,
    LAMBDAR16_CLASS,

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
    TUPLE16_CLASS,
    TUPLEN_CLASS,

    TYPE_ERROR,

    COUNT,
};

using ExtensionAccessorMap = ArenaUnorderedMap<util::StringView, ArenaUnorderedMap<checker::ObjectType *, Signature *>>;

class GlobalTypesHolder final {
public:
    explicit GlobalTypesHolder(ArenaAllocator *allocator);
    ~GlobalTypesHolder() = default;
    NO_COPY_SEMANTIC(GlobalTypesHolder);
    NO_MOVE_SEMANTIC(GlobalTypesHolder);

    void AddEscompatLayer();
    void AddEtsSpecificTypes(ArenaAllocator *allocator);
    void AddEtsSpecificBuiltinTypes();
    void AddFunctionTypes(ArenaAllocator *allocator);
    void AddTupleTypes(ArenaAllocator *allocator);

    //  specific types
    Type *GlobalByteType();
    Type *GlobalShortType();
    Type *GlobalIntType();
    Type *GlobalLongType();
    Type *GlobalFloatType();
    Type *GlobalDoubleType();
    Type *GlobalCharType();
    Type *GlobalBooleanType();
    Type *GlobalStringLiteralType();
    Type *GlobalVoidType();
    Type *GlobalObjectType();
    Type *GlobalNullType();
    Type *GlobalUndefinedType();
    Type *GlobalAnyType();
    Type *GlobalNeverType();
    Type *GlobalUnionUndefinedNull();
    Type *GlobalUnionUndefinedNullObject();
    Type *GlobalBooleanBuiltinType();
    Type *GlobalByteBuiltinType();
    Type *GlobalClassBuiltinType();
    Type *GlobalCharBuiltinType();
    Type *GlobalComparableBuiltinType();
    Type *GlobalConsoleBuiltinType();
    Type *GlobalDoubleBuiltinType();
    Type *GlobalExceptionBuiltinType();
    Type *GlobalFloatBuiltinType();
    Type *GlobalFloatingBuiltinType();
    Type *GlobalIntegerBuiltinType();
    Type *GlobalIntegralBuiltinType();
    Type *GlobalLongBuiltinType();
    Type *GlobalNumericBuiltinType();
    Type *GlobalErrorBuiltinType();
    Type *GlobalRuntimeBuiltinType();
    Type *GlobalShortBuiltinType();
    Type *GlobalStackTraceElementBuiltinType();
    Type *GlobalStackTraceBuiltinType();
    Type *GlobalArrayIndexOutOfBoundsErrorBuiltinType();
    Type *GlobalArithmeticErrorBuiltinType();
    [[nodiscard]] Type *GlobalClassCastErrorBuiltinType() const noexcept;
    Type *GlobalStringBuiltinType();
    Type *GlobalBigIntBuiltinType();
    Type *GlobalBigIntLiteralType();
    Type *GlobalStringBuilderBuiltinType();
    Type *GlobalTypeBuiltinType();
    Type *GlobalTypesBuiltinType();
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

    // Functional types
    size_t VariadicFunctionTypeThreshold();
    Type *GlobalFunctionBuiltinType(size_t nargs, bool hasRest);
    Type *GlobalLambdaBuiltinType(size_t nargs, bool hasRest);

    // Tuple types
    [[nodiscard]] Type *GlobalTupleBuiltinType(size_t nargs) const noexcept;
    [[nodiscard]] size_t VariadicTupleTypeThreshold() const noexcept;

    //  escompat layer
    Type *GlobalArrayBuiltinType();
    Type *GlobalReadonlyArray();
    Type *GlobalAssertionErrorBuiltinType();
    Type *GlobalDivideByZeroErrorBuiltinType();
    Type *GlobalNullPointerErrorBuiltinType();
    Type *GlobalUncaughtExceptionErrorBuiltinType();
    Type *GlobalMapBuiltinType();
    Type *GlobalRecordBuiltinType();
    Type *GlobalRegExpBuiltinType();
    Type *GlobalSetBuiltinType();

    Type *GlobalTypeError();

    void InitializeBuiltin(util::StringView name, Type *type);

    using Holder = std::array<Type *, static_cast<size_t>(GlobalTypeId::COUNT)>;

    Holder &GlobalTypes()
    {
        return globalTypes_;
    }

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

    Signature *FindExtensionSetterInMap(util::StringView name, ObjectType *type)
    {
        return FindExtensionAccessorInMap(name, type, extensionSetterMaps_);
    }

    Signature *FindExtensionGetterInMap(util::StringView name, ObjectType *type)
    {
        return FindExtensionAccessorInMap(name, type, extensionGetterMaps_);
    }

    void InsertExtensionSetterToMap(util::StringView name, ObjectType *type, Signature *sig)
    {
        InsertExtensionAccessorToMap(name, type, sig, extensionSetterMaps_);
    }

    void InsertExtensionGetterToMap(util::StringView name, ObjectType *type, Signature *sig)
    {
        InsertExtensionAccessorToMap(name, type, sig, extensionGetterMaps_);
    }

private:
    Signature *FindExtensionAccessorInMap(util::StringView name, ObjectType *type, ExtensionAccessorMap &maps) const;
    void InsertExtensionAccessorToMap(util::StringView name, ObjectType *type, Signature *sig,
                                      ExtensionAccessorMap &maps);

    Holder globalTypes_ {};
    ArenaAllocator *allocator_;
    ArenaMap<util::StringView, GlobalTypeId> builtinNameMappings_;
    ExtensionAccessorMap extensionGetterMaps_;
    ExtensionAccessorMap extensionSetterMaps_;
};
}  // namespace ark::es2panda::checker

#endif /* ES2PANDA_COMPILER_CHECKER_TYPES_TS_GLOBAL_TYPES_HOLDER_H */
