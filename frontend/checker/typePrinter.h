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
#include <functional>
#include <sstream>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace ark::es2panda::ir {
class AstNode;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::checker {
class Type;
class Signature;
class ArrayType;
class AwaitedType;
class ExtensionFuncHelperType;
class DifferenceType;
class ObjectType;
class ResizableArrayType;
class ReturnTypeUtilityType;
class TupleType;
class TypeAliasType;
class TypeParameter;
class UnionType;
// Source and diagnostic rendering; never an identity or backend representation key.
class TypePrinter final {
public:
    // A compiler-supplied type has no source declaration.
    using NameResolver = std::function<std::string(std::string_view, ir::AstNode const *)>;

    static std::string ToString(Type const *type, const NameResolver &resolve = {})
    {
        TypePrinter printer;
        printer.resolve_ = &resolve;
        return printer.Render(type);
    }

    // Render all arguments together. Only a diagnostic with a name collision needs a second pass.
    template <class Format>
    static auto ForDiagnostic(Format format)
    {
        Names names;
        TypePrinter printer;
        printer.names_ = &names;
        auto result = format(printer);
        if (names.ambiguous) {
            return format(printer);
        }
        return result;
    }

    std::string Render(Type const *type);
    std::string Render(Signature const *signature, bool printAsMethod = false);

private:
    struct Names {
        struct Origin {
            ir::AstNode const *declaration;
            bool ambiguous {};
        };
        std::unordered_map<std::string_view, Origin> declarations;
        bool ambiguous {};
    };

    Names *names_ {};
    const NameResolver *resolve_ {};
    void PrintName(std::string_view name, ir::AstNode const *decl, std::stringstream &ss);
    void PrintImpl(Type const *type, std::stringstream &ss);
    void PrintImpl(Signature const *signature, std::stringstream &ss, bool printAsMethod = false);
    std::vector<Type const *> active_;

    void PrintArrayType(ArrayType const *type, std::stringstream &ss);
    void PrintAwaitedType(AwaitedType const *type, std::stringstream &ss);
    void PrintExtensionFuncHelperType(ExtensionFuncHelperType const *type, std::stringstream &ss);
    void PrintDifferenceType(DifferenceType const *type, std::stringstream &ss);
    void PrintObjectType(ObjectType const *type, std::stringstream &ss);
    void PrintResizableArrayType(ResizableArrayType const *type, std::stringstream &ss);
    void PrintReturnTypeUtilityType(ReturnTypeUtilityType const *type, std::stringstream &ss);
    void PrintTupleType(TupleType const *type, std::stringstream &ss);
    void PrintTypeAliasType(TypeAliasType const *type, std::stringstream &ss);
    void PrintTypeParameter(TypeParameter const *type, std::stringstream &ss);
    void PrintUnionType(UnionType const *type, std::stringstream &ss);
};
}  // namespace ark::es2panda::checker
#endif
