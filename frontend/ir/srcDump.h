/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd. All rights reserved.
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

#ifndef ES2PANDA_IR_SRCDUMP_H
#define ES2PANDA_IR_SRCDUMP_H

#include "ir/astNode.h"

#include <map>
#include <unordered_set>

namespace ark::es2panda::public_lib {
struct Context;
}  // namespace ark::es2panda::public_lib

namespace ark::es2panda::parser {
class Program;
}

namespace ark::es2panda::ir {

class SrcDumper;

struct DeclarationRange {
    std::string name;
    uint32_t start;
    uint32_t end;
    // One past the last entry in a namespace, zero for a leaf.
    uint32_t subtreeEnd;
    bool exported;
    bool record;
    bool defaultExport;
};

struct DeclarationIndex {
    struct Clause {
        uint32_t start;
        uint32_t request;
    };
    struct Binding {
        uint32_t clause;
        std::string_view imported;
    };
    struct Bindings {
        std::vector<Clause> clauses;
        std::map<std::string_view, Binding> names;
    };
    std::vector<DeclarationRange> members;
    Bindings imports;
    Bindings forwards;
};

class Declgen final {
public:
    explicit Declgen(public_lib::Context *ctx) : ctx_ {ctx} {}

    std::string Generate(parser::Program &program, DeclarationIndex *index = nullptr);
    void Reference(const Identifier *use);
    void Dump(SrcDumper *dumper, const checker::Type *type, const AstNode *site);
    void CollectImport(const ir::ImportDeclaration *import);

private:
    std::string TypeName(const AstNode *site, const AstNode *decl, std::string_view name);
    std::string Header(const parser::Program &program, DeclarationIndex *index) const;

    public_lib::Context *ctx_;
    std::vector<const ir::ImportDeclaration *> imports_;
    std::unordered_set<std::string> referencedNames_;
    std::unordered_set<const ImportDeclaration *> referencedModules_;
};

class SrcDumper final {
public:
    static std::string DumpEtsSrc(const AstNode *classInstance);
    explicit SrcDumper(Declgen *dg = nullptr);

    void Add(std::string_view str);
    void Add(char ch);
    void Add(int8_t i);
    void Add(int16_t i);
    void Add(int32_t i);
    void Add(int64_t l);
    void Add(float f);
    void Add(double d);

    std::string Str() const;

    void IncrIndent();
    void DecrIndent();
    void Endl(size_t num = 1);

    bool IsDeclgen() const;
    Declgen *GetDeclgen() const;

    void DumpDeclaration(const AstNode *node);
    uint32_t Offset();
    void IndexBindings(uint32_t start, Span<AstNode *const> names);

    void SetDefaultExport() noexcept;
    [[nodiscard]] bool HasDefaultExport() const noexcept;

private:
    friend class Declgen;
    void DumpExports(parser::Program &program);
    void DumpWildcardExports(parser::Program &program);

    std::stringstream ss_;
    DeclarationIndex *index_ {};
    std::string indent_;

    /* declgen-specific: */
    Declgen *dg_;

    // Flag to avoid duplicate default export declarations
    bool hasDefaultExport_ = false;
};

}  // namespace ark::es2panda::ir

#endif  // ES2PANDA_IR_SRCDUMP_H
