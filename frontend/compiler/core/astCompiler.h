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

#ifndef ES2PANDA_COMPILER_CORE_ASTCOMPILER_H
#define ES2PANDA_COMPILER_CORE_ASTCOMPILER_H

#include "ir/astNodeForwards.h"
#include "libarkbase/macros.h"
#include "util/eheap.h"
#include "util/ustring.h"

namespace ark::es2panda::checker {
class Signature;
class Type;
}

namespace ark::es2panda::compiler {
class CodeGen;

class VReg;

class AstCompiler final {
public:
    void Compile(const ir::AstNode *node) const;

public:
    AstCompiler()
    {
        cg_ = nullptr;
    }
    ~AstCompiler() = default;
    NO_COPY_SEMANTIC(AstCompiler);
    NO_MOVE_SEMANTIC(AstCompiler);
    /* CC-OFFNXT(G.PRE.02,G.PRE.09) name part*/
    // NOLINTNEXTLINE(cppcoreguidelines-macro-usage)

    /* CC-OFFNXT(G.PRE.02,G.PRE.09) name part*/
    // NOLINTNEXTLINE(cppcoreguidelines-macro-usage)

    void SetCodeGen(CodeGen *cg)
    {
        cg_ = cg;
    }

private:
    CodeGen *GetCodeGen() const
    {
        return cg_;
    }

private:
    CodeGen *cg_;

public:
/* CC-OFFNXT(G.PRE.02,G.PRE.09) name part*/
// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define DECLARE_COMPILER_COMPILE_METHOD(_, nodeType) void Compile(const ir::nodeType *node) const;
    ACTIVE_AST_NODE_MAPPING(DECLARE_COMPILER_COMPILE_METHOD)
#undef DECLARE_COMPILER_COMPILE_METHOD
/* CC-OFFNXT(G.PRE.02,G.PRE.09) name part*/
// NOLINTNEXTLINE(cppcoreguidelines-macro-usage)
#define DECLARE_COMPILER_COMPILE_METHOD(_, __, nodeType, ___) void Compile(const ir::nodeType *node) const;
    AST_NODE_REINTERPRET_MAPPING(DECLARE_COMPILER_COMPILE_METHOD)
#undef DECLARE_COMPILER_COMPILE_METHOD

private:
    void CompileCastPrimitives(const ir::Expression *expr, checker::Type const *targetType) const;
    void CompileCast(const ir::TSAsExpression *expr, checker::Type const *targetType) const;
    void EmitCall(const ir::CallExpression *expr, compiler::VReg &calleeReg, checker::Signature const *signature) const;
    bool HandleArrayTypeLengthProperty(const ir::MemberExpression *expr, CodeGen *etsg) const;
    bool HandleTopLevelGetter(const ir::Identifier *expr, CodeGen *etsg) const;
    bool HandleStaticProperties(const ir::MemberExpression *expr, CodeGen *etsg) const;
    void CompileArrayCreation(const ir::ArrayExpression *expr) const;
    void CompileTupleCreation(const ir::ArrayExpression *tupleInitializer) const;

    static bool CompileComputed(compiler::CodeGen *etsg, const ir::MemberExpression *expr);
};

// Invalid or already lowered nodes must never reach this stage.
#define DEFINE_UNREACHABLE_COMPILE(Node)                                          \
    inline void AstCompiler::Compile([[maybe_unused]] const ir::Node *node) const \
    {                                                                             \
        ES2PANDA_UNREACHABLE();                                                   \
    }

DEFINE_UNREACHABLE_COMPILE(ClassDefinition)
DEFINE_UNREACHABLE_COMPILE(ClassStaticBlock)
DEFINE_UNREACHABLE_COMPILE(MethodDefinition)
DEFINE_UNREACHABLE_COMPILE(OverloadDeclaration)
DEFINE_UNREACHABLE_COMPILE(Property)
DEFINE_UNREACHABLE_COMPILE(ScriptFunction)
DEFINE_UNREACHABLE_COMPILE(SpreadElement)
DEFINE_UNREACHABLE_COMPILE(Module)

DEFINE_UNREACHABLE_COMPILE(ResolvedImportDeclaration)
DEFINE_UNREACHABLE_COMPILE(PackageDeclaration)
DEFINE_UNREACHABLE_COMPILE(GenericInstantiatedNode)
DEFINE_UNREACHABLE_COMPILE(PrimitiveType)
DEFINE_UNREACHABLE_COMPILE(StructDeclaration)
DEFINE_UNREACHABLE_COMPILE(NonNullishTypeNode)
DEFINE_UNREACHABLE_COMPILE(NullType)
DEFINE_UNREACHABLE_COMPILE(UndefinedType)
DEFINE_UNREACHABLE_COMPILE(StringLiteralType)
DEFINE_UNREACHABLE_COMPILE(UnionType)
DEFINE_UNREACHABLE_COMPILE(KeyofType)
DEFINE_UNREACHABLE_COMPILE(ArrowFunctionExpression)
DEFINE_UNREACHABLE_COMPILE(ChainExpression)

DEFINE_UNREACHABLE_COMPILE(Destructuring)
DEFINE_UNREACHABLE_COMPILE(FunctionExpression)
DEFINE_UNREACHABLE_COMPILE(OmittedExpression)
DEFINE_UNREACHABLE_COMPILE(BrokenTypeNode)
DEFINE_UNREACHABLE_COMPILE(UpdateExpression)
DEFINE_UNREACHABLE_COMPILE(YieldExpression)

DEFINE_UNREACHABLE_COMPILE(ExportNamedDeclaration)
DEFINE_UNREACHABLE_COMPILE(ExportSpecifier)
DEFINE_UNREACHABLE_COMPILE(ImportDeclaration)
DEFINE_UNREACHABLE_COMPILE(ImportDefaultSpecifier)
DEFINE_UNREACHABLE_COMPILE(ImportNamespaceSpecifier)
DEFINE_UNREACHABLE_COMPILE(ImportSpecifier)
DEFINE_UNREACHABLE_COMPILE(ForInStatement)
DEFINE_UNREACHABLE_COMPILE(FunctionDeclaration)
DEFINE_UNREACHABLE_COMPILE(SwitchCaseStatement)
DEFINE_UNREACHABLE_COMPILE(TSClassImplements)
DEFINE_UNREACHABLE_COMPILE(TSEnumMember)
DEFINE_UNREACHABLE_COMPILE(TSInterfaceBody)
DEFINE_UNREACHABLE_COMPILE(TSInterfaceHeritage)
DEFINE_UNREACHABLE_COMPILE(TSModuleBlock)
DEFINE_UNREACHABLE_COMPILE(TSModuleDeclaration)
DEFINE_UNREACHABLE_COMPILE(TSThisType)
DEFINE_UNREACHABLE_COMPILE(TSTypeAssertion)
DEFINE_UNREACHABLE_COMPILE(TSTypeParameter)
DEFINE_UNREACHABLE_COMPILE(TSTypeParameterDeclaration)
DEFINE_UNREACHABLE_COMPILE(TSTypeParameterInstantiation)
DEFINE_UNREACHABLE_COMPILE(DummyNode)
DEFINE_UNREACHABLE_COMPILE(TSEnumDeclaration)
DEFINE_UNREACHABLE_COMPILE(NewArrayInstanceExpression)

#undef DEFINE_UNREACHABLE_COMPILE
}  // namespace ark::es2panda::compiler

#endif  // ES2PANDA_COMPILER_CORE_ASTCOMPILER_H
