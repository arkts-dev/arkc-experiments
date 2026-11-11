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

#include "globalTypesHolder.h"

#include "checker/types/typeError.h"
#include "checker/types/ets/byteType.h"
#include "checker/types/ets/charType.h"
#include "checker/types/ets/doubleType.h"
#include "checker/types/ets/floatType.h"
#include "checker/types/ets/intType.h"
#include "checker/types/ets/longType.h"
#include "checker/types/ets/shortType.h"
#include "checker/types/ets/booleanType.h"
#include "checker/types/ets/stringType.h"
#include "checker/types/ets/bigIntType.h"
#include "checker/types/ets/voidType.h"
#include "checker/types/ets/nullishTypes.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/anyType.h"
#include "checker/types/ets/neverType.h"
#include "util/helpers.h"

namespace ark::es2panda::checker {

void GlobalTypesHolder::AddEscompatLayer()
{
    //  escompat layer
    builtinNameMappings_.emplace("Array", GlobalTypeId::ARRAY_BUILTIN);
    builtinNameMappings_.emplace("ReadonlyArray", GlobalTypeId::READONLY_ARRAY);
    builtinNameMappings_.emplace("Date", GlobalTypeId::DATE_BUILTIN);
    builtinNameMappings_.emplace("Error", GlobalTypeId::ERROR_BUILTIN);
    builtinNameMappings_.emplace("DivideByZeroError", GlobalTypeId::DIVIDE_BY_ZERO_ERROR_BUILTIN);
    builtinNameMappings_.emplace("NullPointerError", GlobalTypeId::NULL_POINTER_ERROR_BUILTIN);
    builtinNameMappings_.emplace("UncaughtExceptionError", GlobalTypeId::UNCAUGHT_EXCEPTION_ERROR_BUILTIN);
    builtinNameMappings_.emplace("Map", GlobalTypeId::MAP_BUILTIN);
    builtinNameMappings_.emplace("Record", GlobalTypeId::RECORD_BUILTIN);
    builtinNameMappings_.emplace("RegExp", GlobalTypeId::REGEXP_BUILTIN);
    builtinNameMappings_.emplace("Set", GlobalTypeId::SET_BUILTIN);
}

void GlobalTypesHolder::AddFunctionTypes(ArenaAllocator *allocator)
{
    auto addTypes = [this, allocator](const std::string &name, GlobalTypeId from, GlobalTypeId to) {
        for (size_t id = static_cast<size_t>(from), nargs = 0; id <= static_cast<size_t>(to); id++, nargs++) {
            builtinNameMappings_.emplace(util::UString(name, allocator).Append(std::to_string(nargs)).View(),
                                         static_cast<GlobalTypeId>(id));
        }
    };

    addTypes("Function", GlobalTypeId::FUNCTION0_CLASS, GlobalTypeId::FUNCTION16_CLASS);
    addTypes("Lambda", GlobalTypeId::LAMBDA0_CLASS, GlobalTypeId::LAMBDA16_CLASS);

    addTypes("FunctionR", GlobalTypeId::FUNCTIONR0_CLASS, GlobalTypeId::FUNCTIONR16_CLASS);
    addTypes("LambdaR", GlobalTypeId::LAMBDAR0_CLASS, GlobalTypeId::LAMBDAR16_CLASS);

    builtinNameMappings_.emplace("FunctionN", GlobalTypeId::FUNCTIONN_CLASS);
    builtinNameMappings_.emplace("LambdaN", GlobalTypeId::LAMBDAN_CLASS);
}

void GlobalTypesHolder::AddTupleTypes(ArenaAllocator *allocator)
{
    auto addTypes = [this, allocator](const std::string &name, GlobalTypeId from, GlobalTypeId to) {
        for (size_t id = static_cast<size_t>(from), nargs = 0; id <= static_cast<size_t>(to); id++, nargs++) {
            builtinNameMappings_.emplace(util::UString(name + std::to_string(nargs), allocator).View(),
                                         static_cast<GlobalTypeId>(id));
        }
    };

    addTypes("Tuple", GlobalTypeId::TUPLE0_CLASS, GlobalTypeId::TUPLE16_CLASS);
    builtinNameMappings_.emplace("TupleN", GlobalTypeId::TUPLEN_CLASS);
}

void GlobalTypesHolder::AddEtsSpecificTypes(ArenaAllocator *allocator)
{
    //  specific types
    globalTypes_[static_cast<size_t>(GlobalTypeId::BYTE)] = allocator->New<ByteType>();
    globalTypes_[static_cast<size_t>(GlobalTypeId::SHORT)] = allocator->New<ShortType>();
    globalTypes_[static_cast<size_t>(GlobalTypeId::INT)] = allocator->New<IntType>();
    globalTypes_[static_cast<size_t>(GlobalTypeId::LONG)] = allocator->New<LongType>();
    globalTypes_[static_cast<size_t>(GlobalTypeId::FLOAT)] = allocator->New<FloatType>();
    globalTypes_[static_cast<size_t>(GlobalTypeId::DOUBLE)] = allocator->New<DoubleType>();
    globalTypes_[static_cast<size_t>(GlobalTypeId::CHAR)] = allocator->New<CharType>();
    globalTypes_[static_cast<size_t>(GlobalTypeId::BOOLEAN)] = allocator->New<BooleanType>();
    globalTypes_[static_cast<size_t>(GlobalTypeId::VOID)] = allocator->New<VoidType>();
    globalTypes_[static_cast<size_t>(GlobalTypeId::NULL_TYPE)] = allocator->New<NullType>();
    globalTypes_[static_cast<size_t>(GlobalTypeId::UNDEFINED)] = allocator->New<UndefinedType>();
    globalTypes_[static_cast<size_t>(GlobalTypeId::TYPE_ERROR)] = allocator->New<TypeError>();
    globalTypes_[static_cast<size_t>(GlobalTypeId::ANY)] = allocator->New<AnyType>();
    globalTypes_[static_cast<size_t>(GlobalTypeId::NEVER)] = allocator->New<NeverType>();
}

void GlobalTypesHolder::AddEtsSpecificBuiltinTypes()
{
    builtinNameMappings_.emplace("Any", GlobalTypeId::ANY);
    builtinNameMappings_.emplace("Boolean", GlobalTypeId::BOOLEAN_BUILTIN);
    builtinNameMappings_.emplace("Byte", GlobalTypeId::BYTE_BUILTIN);
    builtinNameMappings_.emplace("Char", GlobalTypeId::CHAR_BUILTIN);
    builtinNameMappings_.emplace("Class", GlobalTypeId::CLASS_BUILTIN);
    builtinNameMappings_.emplace("Comparable", GlobalTypeId::COMPARABLE_BUILTIN);
    builtinNameMappings_.emplace("Console", GlobalTypeId::CONSOLE_BUILTIN);
    builtinNameMappings_.emplace("Double", GlobalTypeId::DOUBLE_BUILTIN);
    builtinNameMappings_.emplace("Exception", GlobalTypeId::EXCEPTION_BUILTIN);
    builtinNameMappings_.emplace("Float", GlobalTypeId::FLOAT_BUILTIN);
    builtinNameMappings_.emplace("Floating", GlobalTypeId::FLOATING_BUILTIN);
    builtinNameMappings_.emplace("Int", GlobalTypeId::INT_BUILTIN);
    builtinNameMappings_.emplace("Integral", GlobalTypeId::INTEGRAL_BUILTIN);
    builtinNameMappings_.emplace("Long", GlobalTypeId::LONG_BUILTIN);
    builtinNameMappings_.emplace("Numeric", GlobalTypeId::NUMERIC_BUILTIN);
    builtinNameMappings_.emplace("Object", GlobalTypeId::OBJECT_BUILTIN);
    builtinNameMappings_.emplace("Runtime", GlobalTypeId::RUNTIME_BUILTIN);
    builtinNameMappings_.emplace("RuntimeLinker", GlobalTypeId::RUNTIME_LINKER_BUILTIN);
    builtinNameMappings_.emplace("Short", GlobalTypeId::SHORT_BUILTIN);
    builtinNameMappings_.emplace("StackTraceElement", GlobalTypeId::STACK_TRACE_ELEMENT_BUILTIN);
    builtinNameMappings_.emplace("StackTrace", GlobalTypeId::STACK_TRACE_BUILTIN);
    builtinNameMappings_.emplace("ArrayIndexOutOfBoundsError", GlobalTypeId::ARRAY_INDEX_OUT_OF_BOUNDS_ERROR_BUILTIN);
    builtinNameMappings_.emplace("ArithmeticError", GlobalTypeId::ARITHMETIC_ERROR_BUILTIN);
    builtinNameMappings_.emplace("ClassCastError", GlobalTypeId::CLASS_CAST_ERROR_BUILTIN);
    builtinNameMappings_.emplace("String", GlobalTypeId::STRING_BUILTIN);
    builtinNameMappings_.emplace("BigInt", GlobalTypeId::BIG_INT_BUILTIN);
    builtinNameMappings_.emplace("StringBuilder", GlobalTypeId::STRING_BUILDER_BUILTIN);
    builtinNameMappings_.emplace("Type", GlobalTypeId::TYPE_BUILTIN);
    builtinNameMappings_.emplace("Types", GlobalTypeId::TYPES_BUILTIN);
    builtinNameMappings_.emplace("Promise", GlobalTypeId::PROMISE_BUILTIN);
    builtinNameMappings_.emplace("Function", GlobalTypeId::FUNCTION_BUILTIN);
    builtinNameMappings_.emplace("Iterable", GlobalTypeId::ITERABLE_BUILTIN);
    builtinNameMappings_.emplace("Iterator", GlobalTypeId::ITERATOR_BUILTIN);
    builtinNameMappings_.emplace("IteratorResult", GlobalTypeId::ITERATOR_RESULT_BUILTIN);
    builtinNameMappings_.emplace("Box", GlobalTypeId::BOX_BUILTIN);
    builtinNameMappings_.emplace("BooleanBox", GlobalTypeId::BOOLEAN_BOX_BUILTIN);
    builtinNameMappings_.emplace("ByteBox", GlobalTypeId::BYTE_BOX_BUILTIN);
    builtinNameMappings_.emplace("CharBox", GlobalTypeId::CHAR_BOX_BUILTIN);
    builtinNameMappings_.emplace("ShortBox", GlobalTypeId::SHORT_BOX_BUILTIN);
    builtinNameMappings_.emplace("IntBox", GlobalTypeId::INT_BOX_BUILTIN);
    builtinNameMappings_.emplace("LongBox", GlobalTypeId::LONG_BOX_BUILTIN);
    builtinNameMappings_.emplace("FloatBox", GlobalTypeId::FLOAT_BOX_BUILTIN);
    builtinNameMappings_.emplace("DoubleBox", GlobalTypeId::DOUBLE_BOX_BUILTIN);
}

GlobalTypesHolder::GlobalTypesHolder(ArenaAllocator *allocator)
    : allocator_(allocator),
      builtinNameMappings_(allocator->Adapter()),
      extensionGetterMaps_(allocator->Adapter()),
      extensionSetterMaps_(allocator->Adapter())
{
    //  specific types
    AddEtsSpecificTypes(allocator);

    AddEtsSpecificBuiltinTypes();

    //  escompat layer
    AddEscompatLayer();

    builtinNameMappings_.emplace("TYPE ERROR", GlobalTypeId::TYPE_ERROR);

    // Function types
    AddFunctionTypes(allocator);

    // Tuple types
    AddTupleTypes(allocator);
}

Type *GlobalTypesHolder::GlobalByteType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::BYTE));
}

Type *GlobalTypesHolder::GlobalShortType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::SHORT));
}

Type *GlobalTypesHolder::GlobalIntType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::INT));
}

Type *GlobalTypesHolder::GlobalLongType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::LONG));
}

Type *GlobalTypesHolder::GlobalFloatType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::FLOAT));
}

Type *GlobalTypesHolder::GlobalDoubleType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::DOUBLE));
}

Type *GlobalTypesHolder::GlobalCharType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::CHAR));
}

Type *GlobalTypesHolder::GlobalBooleanType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::BOOLEAN));
}

Type *GlobalTypesHolder::GlobalStringLiteralType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::STRING));
}

Type *GlobalTypesHolder::GlobalVoidType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::VOID));
}

Type *GlobalTypesHolder::GlobalObjectType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::OBJECT_BUILTIN));
}

Type *GlobalTypesHolder::GlobalNullType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::NULL_TYPE));
}

Type *GlobalTypesHolder::GlobalUndefinedType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::UNDEFINED));
}

Type *GlobalTypesHolder::GlobalAnyType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::ANY));
}

Type *GlobalTypesHolder::GlobalNeverType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::NEVER));
}

Type *GlobalTypesHolder::GlobalUnionUndefinedNullObject()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::UNION_UNDEFINED_NULL_OBJECT));
}

Type *GlobalTypesHolder::GlobalUnionUndefinedNull()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::UNION_UNDEFINED_NULL));
}

Type *GlobalTypesHolder::GlobalBooleanBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::BOOLEAN_BUILTIN));
}

Type *GlobalTypesHolder::GlobalByteBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::BYTE_BUILTIN));
}

Type *GlobalTypesHolder::GlobalClassBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::CLASS_BUILTIN));
}

Type *GlobalTypesHolder::GlobalCharBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::CHAR_BUILTIN));
}

Type *GlobalTypesHolder::GlobalComparableBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::COMPARABLE_BUILTIN));
}

Type *GlobalTypesHolder::GlobalConsoleBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::CONSOLE_BUILTIN));
}

Type *GlobalTypesHolder::GlobalDoubleBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::DOUBLE_BUILTIN));
}

Type *GlobalTypesHolder::GlobalExceptionBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::EXCEPTION_BUILTIN));
}

Type *GlobalTypesHolder::GlobalFloatBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::FLOAT_BUILTIN));
}

Type *GlobalTypesHolder::GlobalFloatingBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::FLOATING_BUILTIN));
}

Type *GlobalTypesHolder::GlobalIntegerBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::INT_BUILTIN));
}

Type *GlobalTypesHolder::GlobalIntegralBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::INTEGRAL_BUILTIN));
}

Type *GlobalTypesHolder::GlobalLongBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::LONG_BUILTIN));
}

Type *GlobalTypesHolder::GlobalNumericBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::NUMERIC_BUILTIN));
}

Type *GlobalTypesHolder::GlobalMapBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::MAP_BUILTIN));
}

Type *GlobalTypesHolder::GlobalRecordBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::RECORD_BUILTIN));
}

Type *GlobalTypesHolder::GlobalErrorBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::ERROR_BUILTIN));
}

Type *GlobalTypesHolder::GlobalRuntimeBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::RUNTIME_BUILTIN));
}

Type *GlobalTypesHolder::GlobalSetBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::SET_BUILTIN));
}

Type *GlobalTypesHolder::GlobalShortBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::SHORT_BUILTIN));
}

Type *GlobalTypesHolder::GlobalStackTraceElementBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::STACK_TRACE_ELEMENT_BUILTIN));
}

Type *GlobalTypesHolder::GlobalStackTraceBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::STACK_TRACE_BUILTIN));
}

Type *GlobalTypesHolder::GlobalArrayIndexOutOfBoundsErrorBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::ARRAY_INDEX_OUT_OF_BOUNDS_ERROR_BUILTIN));
}

Type *GlobalTypesHolder::GlobalArithmeticErrorBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::ARITHMETIC_ERROR_BUILTIN));
}

Type *GlobalTypesHolder::GlobalClassCastErrorBuiltinType() const noexcept
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::CLASS_CAST_ERROR_BUILTIN));
}

Type *GlobalTypesHolder::GlobalAssertionErrorBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::ASSERTION_ERROR_BUILTIN));
}

Type *GlobalTypesHolder::GlobalDivideByZeroErrorBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::DIVIDE_BY_ZERO_ERROR_BUILTIN));
}

Type *GlobalTypesHolder::GlobalNullPointerErrorBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::NULL_POINTER_ERROR_BUILTIN));
}

Type *GlobalTypesHolder::GlobalUncaughtExceptionErrorBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::UNCAUGHT_EXCEPTION_ERROR_BUILTIN));
}

Type *GlobalTypesHolder::GlobalStringBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::STRING_BUILTIN));
}

Type *GlobalTypesHolder::GlobalBigIntBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::BIG_INT_BUILTIN));
}

Type *GlobalTypesHolder::GlobalBigIntLiteralType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::BIG_INT));
}

Type *GlobalTypesHolder::GlobalStringBuilderBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::STRING_BUILDER_BUILTIN));
}

Type *GlobalTypesHolder::GlobalTypeBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::TYPE_BUILTIN));
}

Type *GlobalTypesHolder::GlobalTypesBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::TYPES_BUILTIN));
}

Type *GlobalTypesHolder::GlobalPromiseBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::PROMISE_BUILTIN));
}

Type *GlobalTypesHolder::GlobalFunctionBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::FUNCTION_BUILTIN));
}

Type *GlobalTypesHolder::GlobalIterableBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::ITERABLE_BUILTIN));
}

Type *GlobalTypesHolder::GlobalIteratorBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::ITERATOR_BUILTIN));
}

Type *GlobalTypesHolder::GlobalIteratorResultBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::ITERATOR_RESULT_BUILTIN));
}

Type *GlobalTypesHolder::GlobalRegExpBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::REGEXP_BUILTIN));
}

Type *GlobalTypesHolder::GlobalArrayBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::ARRAY_BUILTIN));
}

Type *GlobalTypesHolder::GlobalReadonlyArray()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::READONLY_ARRAY));
}

Type *GlobalTypesHolder::GlobalBoxBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::BOX_BUILTIN));
}

Type *GlobalTypesHolder::GlobalBooleanBoxBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::BOOLEAN_BOX_BUILTIN));
}

Type *GlobalTypesHolder::GlobalByteBoxBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::BYTE_BOX_BUILTIN));
}

Type *GlobalTypesHolder::GlobalCharBoxBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::CHAR_BOX_BUILTIN));
}

Type *GlobalTypesHolder::GlobalShortBoxBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::SHORT_BOX_BUILTIN));
}

Type *GlobalTypesHolder::GlobalIntBoxBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::INT_BOX_BUILTIN));
}

Type *GlobalTypesHolder::GlobalLongBoxBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::LONG_BOX_BUILTIN));
}

Type *GlobalTypesHolder::GlobalFloatBoxBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::FLOAT_BOX_BUILTIN));
}

Type *GlobalTypesHolder::GlobalDoubleBoxBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::DOUBLE_BOX_BUILTIN));
}

size_t GlobalTypesHolder::VariadicFunctionTypeThreshold()
{
    return static_cast<size_t>(GlobalTypeId::FUNCTIONN_CLASS) - static_cast<size_t>(GlobalTypeId::FUNCTION0_CLASS);
}

Type *GlobalTypesHolder::GlobalFunctionBuiltinType(size_t nargs, bool hasRest)
{
    if (nargs < VariadicFunctionTypeThreshold()) {
        auto base = hasRest ? GlobalTypeId::FUNCTIONR0_CLASS : GlobalTypeId::FUNCTION0_CLASS;
        return globalTypes_.at(static_cast<size_t>(base) + nargs);
    }
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::FUNCTIONN_CLASS));
}

Type *GlobalTypesHolder::GlobalLambdaBuiltinType(size_t nargs, bool hasRest)
{
    if (nargs < VariadicFunctionTypeThreshold()) {
        auto base = hasRest ? GlobalTypeId::LAMBDAR0_CLASS : GlobalTypeId::LAMBDA0_CLASS;
        return globalTypes_.at(static_cast<size_t>(base) + nargs);
    }
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::LAMBDAN_CLASS));
}

size_t GlobalTypesHolder::VariadicTupleTypeThreshold() const noexcept
{
    return static_cast<size_t>(GlobalTypeId::TUPLEN_CLASS) - static_cast<size_t>(GlobalTypeId::TUPLE0_CLASS) - 1U;
}

Type *GlobalTypesHolder::GlobalTupleBuiltinType(size_t const nargs) const noexcept
{
    const auto tupleClassIdPos = nargs <= VariadicTupleTypeThreshold()
                                     ? static_cast<size_t>(GlobalTypeId::TUPLE0_CLASS) + nargs
                                     : static_cast<size_t>(GlobalTypeId::TUPLEN_CLASS);
    return globalTypes_.at(tupleClassIdPos);
}

Type *GlobalTypesHolder::GlobalTypeError()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::TYPE_ERROR));
}

void GlobalTypesHolder::InitializeBuiltin(const util::StringView name, Type *type)
{
    const auto typeId = builtinNameMappings_.find(name);
    if (typeId == builtinNameMappings_.end()) {
        LOG(DEBUG, ES2PANDA) << "Did not find '" << name << "' builtin in GlobalTypesHolder, it should be added.";
        return;
    }
    globalTypes_.at(static_cast<size_t>(typeId->second)) = type;
}

Signature *GlobalTypesHolder::FindExtensionAccessorInMap(util::StringView name, ObjectType *type,
                                                         ExtensionAccessorMap &maps) const
{
    auto it = maps.find(name);
    if (it == maps.end()) {
        return nullptr;
    }

    auto targetSig = it->second.find(type);
    if (targetSig != it->second.end()) {
        return targetSig->second;
    }

    return nullptr;
}

void GlobalTypesHolder::InsertExtensionAccessorToMap(util::StringView name, ObjectType *type, Signature *sig,
                                                     ExtensionAccessorMap &maps)
{
    auto it = maps.find(name);
    if (it == maps.end()) {
        ArenaUnorderedMap<ObjectType *, Signature *> newSigMap(allocator_->Adapter());
        newSigMap.emplace(type, sig);
        maps.emplace(name, newSigMap);
        return;
    }

    auto targetMap = it->second;
    targetMap.emplace(type, sig);
}
}  // namespace ark::es2panda::checker
