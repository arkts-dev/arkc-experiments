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
#include "ir/ets/module.h"
#include "parser/program/program.h"

#include <algorithm>

namespace ark::es2panda::checker {
std::string TypePrinter::Render(Type const *type)
{
    std::stringstream ss;
    PrintImpl(type, ss);
    return ss.str();
}

std::string TypePrinter::Render(Signature const *signature, bool printAsMethod)
{
    std::stringstream ss;
    if (auto *kind = signature->Kind()) {
        ss << "@" << kind->name << " ";
    }
    PrintImpl(signature, ss, printAsMethod);
    return ss.str();
}

void TypePrinter::PrintName(std::string_view name, ir::AstNode const *decl, std::stringstream &ss)
{
    if (resolve_ != nullptr && *resolve_) {
        ss << (*resolve_)(name, decl);
        return;
    }
    if (names_ == nullptr) {
        ss << name;
        return;
    }
    auto [it, inserted] = names_->declarations.try_emplace(name, Names::Origin {decl});
    auto &origin = it->second;
    if (inserted || (!origin.ambiguous && origin.declaration == decl)) {
        ss << name;
        return;
    }
    origin.ambiguous = true;
    names_->ambiguous = true;
    if (decl == nullptr) {
        ss << name << " (built-in)";
        return;
    }
    if (decl->IsTSTypeParameter()) {
        auto pos = decl->AsTSTypeParameter()->Name()->Start();
        ss << name;
        if (auto *program = pos.Program()) {
            auto loc = pos.ToLocation();
            ss << " (" << program->FileNameWithExtension() << ":" << loc.line << ":" << loc.col << ")";
        }
        return;
    }

    for (auto *owner = decl->Parent(); owner != nullptr; owner = owner->Parent()) {
        if (owner->IsClassDefinition()) {
            ss << owner->AsClassDefinition()->InternalName() << ".";
            break;
        }
        if (owner->IsProgram()) {
            ss << owner->AsModule()->Program()->ModuleName() << ".";
            break;
        }
    }
    ss << name;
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
            auto *signature = type->AsArrowType()->ArrowSignature();
            if (auto *kind = signature->Kind()) {
                ss << "@" << kind->name << " ";
            }
            ss << "(";
            PrintImpl(signature, ss);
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
        if (type->IsResizableArrayType()) {
            PrintResizableArrayType(type->AsResizableArrayType(), ss);
            return;
        }
        if (type->IsObjectType()) {
            PrintObjectType(type->AsObjectType(), ss);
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
            PrintName(compiler::Signatures::ANY_TYPE_NAME, nullptr, ss);
            return;
        }
        if (type->IsBooleanType()) {
            PrintName("boolean", nullptr, ss);
            return;
        }
        if (type->IsByteType()) {
            PrintName("byte", nullptr, ss);
            return;
        }
        if (type->IsCharType()) {
            PrintName("char", nullptr, ss);
            return;
        }
        if (type->IsDoubleType()) {
            PrintName("double", nullptr, ss);
            return;
        }
        if (type->IsFloatType()) {
            PrintName("float", nullptr, ss);
            return;
        }
        if (type->IsIntType()) {
            PrintName("int", nullptr, ss);
            return;
        }
        if (type->IsLongType()) {
            PrintName("long", nullptr, ss);
            return;
        }
        if (type->IsNeverType()) {
            PrintName(compiler::Signatures::BUILTIN_NEVER_CLASS, nullptr, ss);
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
            PrintName("short", nullptr, ss);
            return;
        }
        if (type->IsVoidType()) {
            PrintName("void", nullptr, ss);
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
    PrintName(type->IsValueArray() ? compiler::Signatures::VALUE_ARRAY_TYPE_NAME
                                   : compiler::Signatures::FIXED_ARRAY_TYPE_NAME,
              nullptr, ss);
    ss << "<";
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
    PrintName(compiler::Signatures::AWAITED_TYPE_NAME, nullptr, ss);
    ss << "<";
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
        PrintName(compiler::Signatures::NON_NULLABLE_TYPE_NAME, nullptr, ss);
        ss << "<";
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
    PrintName(type->Name().Utf8(), type->GetDeclNode(), ss);
    if (type->TypeArguments().empty()) {
        return;
    }
    ss << "<";
    for (auto argument = type->TypeArguments().begin(); argument != type->TypeArguments().end(); ++argument) {
        if (argument != type->TypeArguments().begin()) {
            ss << ",";
        }
        PrintImpl(*argument, ss);
    }
    ss << ">";
}

void TypePrinter::PrintResizableArrayType(ResizableArrayType const *type, std::stringstream &ss)
{
    if (type->ElementType() != nullptr) {
        if (type->HasTypeFlag(TypeFlag::READONLY)) {
            ss << "readonly ";
        }
        PrintName("Array", type->GetDeclNode(), ss);
        ss << "<";
        PrintImpl(type->ElementType(), ss);
        ss << ">";
    }
}
void TypePrinter::PrintReturnTypeUtilityType(ReturnTypeUtilityType const *type, std::stringstream &ss)
{
    PrintName(compiler::Signatures::RETURN_TYPE_TYPE_NAME, nullptr, ss);
    ss << "<";
    PrintImpl(type->GetUnderlying(), ss);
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

    PrintName(type->TypeName().Utf8(), type->GetDeclNode(), ss);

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
    PrintName(type->Name().Utf8(), type->GetDeclNode(), ss);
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
    size_t pidx = 0;

    for (auto it = signature->Params().begin(); it != signature->Params().end(); it++) {
        ss << (!signature->HasFunction()
                   ? "p" + std::to_string(pidx + 1)
                   : (!(*it)->Name().StartsWith(compiler::GENSYM_CORE) ? (*it)->Name().Utf8() : compiler::DUMMY_ID));

        if (pidx >= signature->MinArgCount()) {
            ss << "?";
        }

        ss << ": ";

        PrintImpl((*it)->TsType(), ss);
        ++pidx;

        if (std::next(it) != signature->Params().end()) {
            ss << ", ";
        }
    }

    if (signature->RestVar() != nullptr) {
        if (!signature->Params().empty()) {
            ss << ", ";
        }

        ss << "...";
        ss << (!signature->HasFunction()                                         ? "p" + std::to_string(pidx + 1)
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
