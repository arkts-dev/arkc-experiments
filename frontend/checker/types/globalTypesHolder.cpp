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
#include "checker/typeContext.h"
#include "generated/signatures.h"

#include "checker/types/typeError.h"
#include "checker/types/ets/byteType.h"
#include "checker/types/ets/charType.h"
#include "checker/types/ets/doubleType.h"
#include "checker/types/ets/floatType.h"
#include "checker/types/ets/intType.h"
#include "checker/types/ets/longType.h"
#include "checker/types/ets/shortType.h"
#include "checker/types/ets/booleanType.h"
#include "checker/types/ets/voidType.h"
#include "checker/types/ets/nullishTypes.h"
#include "checker/types/ets/anyType.h"
#include "checker/types/ets/neverType.h"
#include "util/helpers.h"

namespace ark::es2panda::checker {

void GlobalTypesHolder::AddFunctionTypes(ArenaAllocator *allocator)
{
    auto addTypes = [this, allocator](const std::string &name, GlobalTypeId from, GlobalTypeId to) {
        for (size_t id = static_cast<size_t>(from), nargs = 0; id <= static_cast<size_t>(to); id++, nargs++) {
            builtinNameMappings_.emplace(util::UString(name, allocator).Append(std::to_string(nargs)).View(),
                                         static_cast<GlobalTypeId>(id));
        }
    };

    addTypes("std.core.Function", GlobalTypeId::FUNCTION0_CLASS, GlobalTypeId::FUNCTION16_CLASS);
    addTypes("std.core.Lambda", GlobalTypeId::LAMBDA0_CLASS, GlobalTypeId::LAMBDA16_CLASS);

    addTypes("std.core.FunctionR", GlobalTypeId::FUNCTIONR0_CLASS, GlobalTypeId::FUNCTIONR16_CLASS);
    addTypes("std.core.LambdaR", GlobalTypeId::LAMBDAR0_CLASS, GlobalTypeId::LAMBDAR16_CLASS);

    builtinNameMappings_.emplace("std.core.FunctionN", GlobalTypeId::FUNCTIONN_CLASS);
    builtinNameMappings_.emplace("std.core.LambdaN", GlobalTypeId::LAMBDAN_CLASS);
}

void GlobalTypesHolder::AddTupleTypes(ArenaAllocator *allocator)
{
    auto addTypes = [this, allocator](const std::string &name, GlobalTypeId from, GlobalTypeId to) {
        for (size_t id = static_cast<size_t>(from), nargs = 0; id <= static_cast<size_t>(to); id++, nargs++) {
            builtinNameMappings_.emplace(util::UString(name + std::to_string(nargs), allocator).View(),
                                         static_cast<GlobalTypeId>(id));
        }
    };

    addTypes("std.core.Tuple", GlobalTypeId::TUPLE0_CLASS, GlobalTypeId::TUPLE16_CLASS);
    builtinNameMappings_.emplace("std.core.TupleN", GlobalTypeId::TUPLEN_CLASS);
}

void GlobalTypesHolder::AddEtsSpecificTypes(const GlobalTypeContext &types, ArenaAllocator *allocator)
{
    //  specific types
    globalTypes_[static_cast<size_t>(GlobalTypeId::BYTE)] = allocator->New<ByteType>(types);
    globalTypes_[static_cast<size_t>(GlobalTypeId::SHORT)] = allocator->New<ShortType>(types);
    globalTypes_[static_cast<size_t>(GlobalTypeId::INT)] = allocator->New<IntType>(types);
    globalTypes_[static_cast<size_t>(GlobalTypeId::LONG)] = allocator->New<LongType>(types);
    globalTypes_[static_cast<size_t>(GlobalTypeId::FLOAT)] = allocator->New<FloatType>(types);
    globalTypes_[static_cast<size_t>(GlobalTypeId::DOUBLE)] = allocator->New<DoubleType>(types);
    globalTypes_[static_cast<size_t>(GlobalTypeId::CHAR)] = allocator->New<CharType>(types);
    globalTypes_[static_cast<size_t>(GlobalTypeId::BOOLEAN)] = allocator->New<BooleanType>(types);
    globalTypes_[static_cast<size_t>(GlobalTypeId::VOID)] = allocator->New<VoidType>(types);
    globalTypes_[static_cast<size_t>(GlobalTypeId::NULL_TYPE)] = allocator->New<NullType>(types);
    globalTypes_[static_cast<size_t>(GlobalTypeId::UNDEFINED)] = allocator->New<UndefinedType>(types);
    globalTypes_[static_cast<size_t>(GlobalTypeId::TYPE_ERROR)] = allocator->New<TypeError>(types);
    globalTypes_[static_cast<size_t>(GlobalTypeId::ANY)] = allocator->New<AnyType>(types);
    globalTypes_[static_cast<size_t>(GlobalTypeId::NEVER)] = allocator->New<NeverType>(types);
}

void GlobalTypesHolder::AddEtsSpecificBuiltinTypes()
{
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_ARRAY, GlobalTypeId::ARRAY_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::STD_CORE_READONLYARRAY, GlobalTypeId::READONLY_ARRAY);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_ERROR, GlobalTypeId::ERROR_BUILTIN);
    // Nullish assertions emit this constructor without a source call to resolve.
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_NULLPOINTER_ERROR,
                                 GlobalTypeId::NULL_POINTER_ERROR_BUILTIN);
    builtinNameMappings_.emplace("std.core.Map", GlobalTypeId::MAP_BUILTIN);
    builtinNameMappings_.emplace("std.core.Record", GlobalTypeId::RECORD_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_BOOLEAN, GlobalTypeId::BOOLEAN_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_BYTE, GlobalTypeId::BYTE_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_CHAR, GlobalTypeId::CHAR_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_CLASS, GlobalTypeId::CLASS_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_DOUBLE, GlobalTypeId::DOUBLE_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_FLOAT, GlobalTypeId::FLOAT_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_INT, GlobalTypeId::INT_BUILTIN);
    builtinNameMappings_.emplace("std.core.Integral", GlobalTypeId::INTEGRAL_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_LONG, GlobalTypeId::LONG_BUILTIN);
    builtinNameMappings_.emplace("std.core.Numeric", GlobalTypeId::NUMERIC_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_OBJECT, GlobalTypeId::OBJECT_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_SHORT, GlobalTypeId::SHORT_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_STRING, GlobalTypeId::STRING_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_BIGINT, GlobalTypeId::BIG_INT_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_STRING_BUILDER, GlobalTypeId::STRING_BUILDER_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_PROMISE, GlobalTypeId::PROMISE_BUILTIN);
    builtinNameMappings_.emplace("std.core.Function", GlobalTypeId::FUNCTION_BUILTIN);
    builtinNameMappings_.emplace("std.core.Iterable", GlobalTypeId::ITERABLE_BUILTIN);
    builtinNameMappings_.emplace("std.core.Iterator", GlobalTypeId::ITERATOR_BUILTIN);
    builtinNameMappings_.emplace("std.core.IteratorResult", GlobalTypeId::ITERATOR_RESULT_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_BOX, GlobalTypeId::BOX_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_BOOLEAN_BOX, GlobalTypeId::BOOLEAN_BOX_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_BYTE_BOX, GlobalTypeId::BYTE_BOX_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_CHAR_BOX, GlobalTypeId::CHAR_BOX_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_SHORT_BOX, GlobalTypeId::SHORT_BOX_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_INT_BOX, GlobalTypeId::INT_BOX_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_LONG_BOX, GlobalTypeId::LONG_BOX_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_FLOAT_BOX, GlobalTypeId::FLOAT_BOX_BUILTIN);
    builtinNameMappings_.emplace(compiler::Signatures::BUILTIN_DOUBLE_BOX, GlobalTypeId::DOUBLE_BOX_BUILTIN);
}

GlobalTypesHolder::GlobalTypesHolder(const GlobalTypeContext &types)
    : types_(types), builtinNameMappings_(types.Allocator()->Adapter())
{
    auto *allocator = types.Allocator();
    //  specific types
    AddEtsSpecificTypes(types, allocator);

    AddEtsSpecificBuiltinTypes();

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

Type *GlobalTypesHolder::GlobalDoubleBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::DOUBLE_BUILTIN));
}

Type *GlobalTypesHolder::GlobalFloatBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::FLOAT_BUILTIN));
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

Type *GlobalTypesHolder::GlobalShortBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::SHORT_BUILTIN));
}

Type *GlobalTypesHolder::GlobalStringBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::STRING_BUILTIN));
}

Type *GlobalTypesHolder::GlobalBigIntBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::BIG_INT_BUILTIN));
}

Type *GlobalTypesHolder::GlobalStringBuilderBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::STRING_BUILDER_BUILTIN));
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

Type *GlobalTypesHolder::GlobalArrayBuiltinType()
{
    return globalTypes_.at(static_cast<size_t>(GlobalTypeId::ARRAY_BUILTIN));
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

Type *GlobalTypesHolder::SetIfAbsent(GlobalTypeId id, Type *type)
{
    types_.CheckType(type);
    auto &slot = globalTypes_.at(static_cast<size_t>(id));
    if (slot == nullptr) {
        slot = type;
    }
    return slot;
}

void GlobalTypesHolder::InitializeBuiltin(const util::StringView name, Type *type)
{
    types_.CheckType(type);
    const auto typeId = builtinNameMappings_.find(name);
    if (typeId == builtinNameMappings_.end()) {
        LOG(DEBUG, ES2PANDA) << "Did not find '" << name << "' builtin in GlobalTypesHolder, it should be added.";
        return;
    }
    globalTypes_.at(static_cast<size_t>(typeId->second)) = type;
}

}  // namespace ark::es2panda::checker
