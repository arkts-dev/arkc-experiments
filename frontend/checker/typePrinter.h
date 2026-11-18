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

#ifndef ES2PANDA_CHECKER_TYPE_PRINTER_H
#define ES2PANDA_CHECKER_TYPE_PRINTER_H
#include <sstream>
#include <string>
namespace ark::es2panda::checker {
class Type;
class Signature;
class ArrayType;
class AwaitedType;
class ExtensionFuncHelperType;
class FunctionType;
class NonNullishType;
class ObjectType;
class ReadonlyType;
class ResizableArrayType;
class ReturnTypeUtilityType;
class StringType;
class TupleType;
class TypeAliasType;
class TypeParameter;
class UnionType;
// Source and diagnostic rendering; never an identity or backend representation key.
class TypePrinter final {
public:
    static void Print(Type const *type, std::stringstream &ss);
    static std::string ToString(Type const *type);
    static void Print(Signature const *signature, std::stringstream &ss, bool printAsMethod = false);
    static std::string ToString(Signature const *signature);

private:
    static void PrintArrayType(ArrayType const *type, std::stringstream &ss);
    static void PrintAwaitedType(AwaitedType const *type, std::stringstream &ss);
    static void PrintExtensionFuncHelperType(ExtensionFuncHelperType const *type, std::stringstream &ss);
    static void PrintFunctionType(FunctionType const *type, std::stringstream &ss);
    static void PrintNonNullishType(NonNullishType const *type, std::stringstream &ss);
    static void PrintObjectType(ObjectType const *type, std::stringstream &ss);
    static void PrintReadonlyType(ReadonlyType const *type, std::stringstream &ss);
    static void PrintResizableArrayType(ResizableArrayType const *type, std::stringstream &ss);
    static void PrintReturnTypeUtilityType(ReturnTypeUtilityType const *type, std::stringstream &ss);
    static void PrintStringType(StringType const *type, std::stringstream &ss);
    static void PrintTupleType(TupleType const *type, std::stringstream &ss);
    static void PrintTypeAliasType(TypeAliasType const *type, std::stringstream &ss);
    static void PrintTypeParameter(TypeParameter const *type, std::stringstream &ss);
    static void PrintUnionType(UnionType const *type, std::stringstream &ss);
};
}  // namespace ark::es2panda::checker
#endif
