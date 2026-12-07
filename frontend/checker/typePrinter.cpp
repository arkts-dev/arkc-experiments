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

#include "checker/typePrinter.h"
#include "checker/types/ets/awaitedType.h"
#include "checker/types/ets/extensionFuncHelperType.h"
#include "checker/types/ets/intersectionType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/returnTypeUtilityType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/types.h"
#include "checker/types/signature.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "generated/tokenType.h"

#include <algorithm>

namespace ark::es2panda::checker {
std::string TypePrinter::ToString(Type const *type)
{
    std::stringstream ss;
    Print(type, ss);
    return ss.str();
}
std::string TypePrinter::ToString(Signature const *signature)
{
    std::stringstream ss;
    Print(signature, ss);
    return ss.str();
}
void TypePrinter::Print(Type const *type, std::stringstream &ss)
{
    TypePrinter {}.PrintImpl(type, ss);
}

void TypePrinter::Print(Signature const *signature, std::stringstream &ss, bool printAsMethod)
{
    TypePrinter {}.PrintImpl(signature, ss, printAsMethod);
}

void TypePrinter::PrintImpl(Type const *type, std::stringstream &ss)
{
    if (std::find(active_.begin(), active_.end(), type) != active_.end()) {
        ss << "...";
        return;
    }
    active_.push_back(type);
    auto print = [&]() {
        if (type->IsTypeError()) {
            ss << ERROR_TYPE;
            return;
        }
        if (type->IsArrayType()) {
            PrintArrayType(type->AsArrayType(), ss);
            return;
        }
        if (type->IsAwaitedType()) {
            PrintAwaitedType(type->AsAwaitedType(), ss);
            return;
        }
        if (type->IsExtensionFuncHelperType()) {
            PrintExtensionFuncHelperType(type->AsExtensionFuncHelperType(), ss);
            return;
        }
        if (type->IsArrowType()) {
            ss << "(";
            PrintImpl(type->AsArrowType()->ArrowSignature(), ss);
            ss << ")";
            return;
        }
        if (type->IsMethodType()) {
            ss << "(";
            PrintImpl(type->AsMethodType()->CallSignatures().front(), ss);
            ss << ")";
            return;
        }
        if (type->IsDifferenceType()) {
            PrintDifferenceType(type->AsDifferenceType(), ss);
            return;
        }
        if (type->IsObjectType() && type->AsObjectType()->GetUtilityProjection() != nullptr) {
            PrintObjectType(type->AsObjectType(), ss);
            return;
        }
        if (type->IsResizableArrayType()) {
            PrintResizableArrayType(type->AsResizableArrayType(), ss);
            return;
        }
        // The family predicates also match nominal builtins. Only literal
        // representations carry literal payloads and use keyword spelling.
        if (type->IsStringType() && type->AsObjectType()->IsStringLiteralType()) {
            PrintStringType(type->AsStringType(), ss);
            return;
        }
        if (type->IsBigIntType() && type->AsObjectType()->SuperType() != nullptr &&
            type->AsObjectType()->SuperType()->IsBigIntType()) {
            ss << "bigint";
            return;
        }
        if (type->IsObjectType()) {
            PrintObjectType(type->AsObjectType(), ss);
            return;
        }
        if (type->IsReadonlyType()) {
            PrintReadonlyType(type->AsReadonlyType(), ss);
            return;
        }
        if (type->IsReturnTypeUtilityType()) {
            PrintReturnTypeUtilityType(type->AsReturnTypeUtilityType(), ss);
            return;
        }
        if (type->IsTupleType()) {
            PrintTupleType(type->AsTupleType(), ss);
            return;
        }
        if (type->IsTypeAliasType()) {
            PrintTypeAliasType(type->AsTypeAliasType(), ss);
            return;
        }
        if (type->IsTypeParameter()) {
            PrintTypeParameter(type->AsTypeParameter(), ss);
            return;
        }
        if (type->IsIntersectionType()) {
            ss << "(";
            bool first = true;
            for (auto *member : type->AsIntersectionType()->ConstituentTypes()) {
                if (!first)
                    ss << " & ";
                bool grouped = member->IsUnionType() || member->IsArrowType();
                if (grouped) {
                    ss << "(";
                }
                PrintImpl(member, ss);
                if (grouped) {
                    ss << ")";
                }
                first = false;
            }
            ss << ")";
            return;
        }
        if (type->IsUnionType()) {
            PrintUnionType(type->AsUnionType(), ss);
            return;
        }
        if (type->IsAnyType()) {
            ss << compiler::Signatures::ANY_TYPE_NAME;
            return;
        }
        if (type->IsBooleanType()) {
            ss << "boolean";
            return;
        }
        if (type->IsByteType()) {
            ss << "byte";
            return;
        }
        if (type->IsCharType()) {
            ss << "char";
            return;
        }
        if (type->IsDoubleType()) {
            ss << "double";
            return;
        }
        if (type->IsFloatType()) {
            ss << "float";
            return;
        }
        if (type->IsIntType()) {
            ss << "int";
            return;
        }
        if (type->IsLongType()) {
            ss << "long";
            return;
        }
        if (type->IsNeverType()) {
            ss << "never";
            return;
        }
        if (type->IsNullType()) {
            ss << "null";
            return;
        }
        if (type->IsUndefinedType()) {
            ss << "undefined";
            return;
        }
        if (type->IsShortType()) {
            ss << "short";
            return;
        }
        if (type->IsVoidType()) {
            ss << "void";
            return;
        }
        if (type->IsWildcardType()) {
            ss << "*";
            return;
        }
        ES2PANDA_UNREACHABLE();
    };
    print();
    active_.pop_back();
}
void TypePrinter::PrintArrayType(ArrayType const *type, std::stringstream &ss)
{
    if (type->HasTypeFlag(TypeFlag::READONLY)) {
        ss << "readonly ";
    }
    ss << (type->IsValueArray() ? "ValueArray<" : "FixedArray<");
    bool needParens = (type->ElementType()->IsUnionType() || type->ElementType()->IsArrowType());
    if (needParens) {
        ss << "(";
    }
    PrintImpl(type->ElementType(), ss);
    if (needParens) {
        ss << ")";
    }
    ss << ">";
}
void TypePrinter::PrintAwaitedType(AwaitedType const *type, std::stringstream &ss)
{
    ss << "Awaited<";
    PrintImpl(type->GetUnderlying(), ss);
    ss << ">";
}
void TypePrinter::PrintExtensionFuncHelperType(ExtensionFuncHelperType const *type, std::stringstream &ss)
{
    PrintImpl(type->classMethodType_, ss);
    ss << " | ";
    PrintImpl(type->extensionFunctionType_, ss);
}
void TypePrinter::PrintDifferenceType(DifferenceType const *type, std::stringstream &ss)
{
    auto *excluded = type->Subtrahend();
    bool nilUnion = excluded->IsUnionType() && excluded->AsUnionType()->ConstituentTypes().size() == 2U &&
                    ((excluded->AsUnionType()->ConstituentTypes()[0]->IsNullType() &&
                      excluded->AsUnionType()->ConstituentTypes()[1]->IsUndefinedType()) ||
                     (excluded->AsUnionType()->ConstituentTypes()[1]->IsNullType() &&
                      excluded->AsUnionType()->ConstituentTypes()[0]->IsUndefinedType()));
    if (nilUnion) {
        ss << "NonNullable<";
        PrintImpl(type->Minuend(), ss);
        ss << ">";
    } else {
        auto printOperand = [&](Type const *operand) {
            bool grouped = operand->IsUnionType() || operand->IsArrowType();
            if (grouped) {
                ss << "(";
            }
            PrintImpl(operand, ss);
            if (grouped) {
                ss << ")";
            }
        };
        ss << "(";
        printOperand(type->Minuend());
        ss << " - ";
        printOperand(excluded);
        ss << ")";
    }
}

void TypePrinter::PrintObjectType(ObjectType const *type, std::stringstream &ss)
{
    bool readonly = type->HasTypeFlag(TypeFlag::READONLY);
    if (readonly) {
        ss << "Readonly<";
    }
    if (auto *projection = type->GetUtilityProjection(); projection != nullptr) {
        if (type->IsPartial() && projection->optional && projection->removeNullish) {
            ss << "Partial<Required<";
            PrintImpl(projection->source, ss);
            ss << ">>";
        } else {
            if (projection->removeNullish)
                ss << "Required<";
            if (type->IsPartial())
                ss << "Partial<";
            PrintImpl(projection->source, ss);
            if (type->IsPartial())
                ss << ">";
            if (projection->removeNullish)
                ss << ">";
        }
    } else {
        if (type->IsPartial()) {
            ss << "Partial<";
            auto *source = type->PartialSourceDeclaration();
            ss << (source->IsClassDefinition() ? source->AsClassDefinition()->Ident()->Name()
                                               : source->AsTSInterfaceDeclaration()->Id()->Name());
        } else {
            ss << type->Name();
        }
        if (!type->TypeArguments().empty()) {
            ss << "<";
            for (auto argument = type->TypeArguments().begin(); argument != type->TypeArguments().end(); ++argument) {
                if (argument != type->TypeArguments().begin())
                    ss << ",";
                PrintImpl(*argument, ss);
            }
            ss << ">";
        }
        if (type->IsPartial())
            ss << ">";
    }
    if (readonly)
        ss << ">";
}
void TypePrinter::PrintReadonlyType(ReadonlyType const *type, std::stringstream &ss)
{
    ss << "Readonly<";
    PrintImpl(type->GetUnderlying(), ss);
    ss << ">";
}
void TypePrinter::PrintResizableArrayType(ResizableArrayType const *type, std::stringstream &ss)
{
    if (type->ElementType() != nullptr) {
        if (type->HasTypeFlag(TypeFlag::READONLY)) {
            ss << "readonly ";
        }
        ss << "Array<";
        PrintImpl(type->ElementType(), ss);
        ss << ">";
    }
}
void TypePrinter::PrintReturnTypeUtilityType(ReturnTypeUtilityType const *type, std::stringstream &ss)
{
    ss << "ReturnType<";
    PrintImpl(type->GetUnderlying(), ss);
    ss << ">";
}
void TypePrinter::PrintStringType(StringType const *type, std::stringstream &ss)
{
    if (type->HasTypeFlag(TypeFlag::READONLY))
        ss << "Readonly<";
    if (type->IsStringLiteralType() && !type->GetValue().Is(ERROR_LITERAL)) {
        ss << "\"" << type->GetValue() << "\"";
    } else {
        ss << lexer::TokenToString(lexer::TokenType::KEYW_STRING);
    }
    if (type->HasTypeFlag(TypeFlag::READONLY))
        ss << ">";
}
void TypePrinter::PrintTupleType(TupleType const *type, std::stringstream &ss)
{
    if (type->HasTypeFlag(TypeFlag::READONLY)) {
        ss << "readonly ";
    }

    ss << "[";

    for (auto it = type->GetTupleTypesList().begin(); it != type->GetTupleTypesList().end(); it++) {
        PrintImpl((*it), ss);

        if (std::next(it) != type->GetTupleTypesList().end()) {
            ss << ", ";
        }
    }

    ss << "]";
}
void TypePrinter::PrintTypeAliasType(TypeAliasType const *type, std::stringstream &ss)
{
    if (!type->IsRecursive() && type->targetType_ != nullptr) {
        PrintImpl(type->targetType_, ss);
        return;
    }

    ss << type->name_;

    auto const &arguments = type->TypeArguments();
    if (!arguments.empty()) {
        ss << compiler::Signatures::GENERIC_BEGIN;
        for (auto arg = arguments.cbegin(); arg != arguments.cend(); ++arg) {
            PrintImpl((*arg), ss);

            if (next(arg) != arguments.cend()) {
                ss << lexer::TokenToString(lexer::TokenType::PUNCTUATOR_COMMA);
            }
        }
        ss << compiler::Signatures::GENERIC_END;
    }
}
void TypePrinter::PrintTypeParameter(TypeParameter const *type, std::stringstream &ss)
{
    ss << type->Name();
}
void TypePrinter::PrintUnionType(UnionType const *type, std::stringstream &ss)
{
    for (auto it = type->ConstituentTypes().begin(); it != type->ConstituentTypes().end(); it++) {
        if ((*it)->IsArrowType()) {
            ss << "(";
        }
        PrintImpl((*it), ss);
        if ((*it)->IsArrowType()) {
            ss << ")";
        }
        if (std::next(it) != type->ConstituentTypes().end()) {
            ss << "|";
        }
    }
}
void TypePrinter::PrintImpl(Signature const *signature, std::stringstream &ss, bool printAsMethod)
{
    if (!signature->TypeParams().empty()) {
        ss << "<";
        for (auto it = signature->TypeParams().begin(); it != signature->TypeParams().end(); ++it) {
            PrintImpl((*it), ss);
            if (std::next(it) != signature->TypeParams().end()) {
                ss << ", ";
            }
        }
        ss << ">";
    }

    ss << "(";
    size_t pidx = 1;

    for (auto it = signature->Params().begin(); it != signature->Params().end(); it++) {
        ss << (!signature->HasFunction()
                   ? "p" + std::to_string(pidx++)
                   : (!(*it)->Name().StartsWith(compiler::GENSYM_CORE) ? (*it)->Name().Utf8() : compiler::DUMMY_ID));

        if ((*it)->HasFlag(varbinder::VariableFlags::OPTIONAL)) {
            ss << "?";
        }

        ss << ": ";

        PrintImpl((*it)->TsType(), ss);

        if (std::next(it) != signature->Params().end()) {
            ss << ", ";
        }
    }

    if (signature->RestVar() != nullptr) {
        if (!signature->Params().empty()) {
            ss << ", ";
        }

        ss << "...";
        ss << (!signature->HasFunction()                                         ? "p" + std::to_string(pidx++)
               : !signature->RestVar()->Name().StartsWith(compiler::GENSYM_CORE) ? signature->RestVar()->Name().Utf8()
                                                                                 : compiler::DUMMY_ID);
        ss << ": ";
        PrintImpl(signature->RestVar()->TsType(), ss);
    }

    ss << ")";

    if (printAsMethod) {
        ss << ": ";
    } else {
        ss << " => ";
    }

    PrintImpl(signature->ReturnType(), ss);
}

}  // namespace ark::es2panda::checker
