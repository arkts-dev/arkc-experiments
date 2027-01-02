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

#include "checker/moduleDeclarations.h"

#include "checker/checker.h"
#include "checker/constantOperations.h"
#include "checker/declarations.h"
#include "checker/signatureRelations.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/annotationUsage.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "parser/parser.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/diagnostic.h"
#include "util/importPathManager.h"
#include "varbinder/binder.h"
#include "varbinder/declaration.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <map>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {
namespace {

using Variable = varbinder::Variable;
using Flags = ir::ModifierFlags;
using Exports = std::map<util::StringView, Variable *>;

class ModuleComparison final {
public:
    explicit ModuleComparison(Checker *checker) : checker_(checker) {}

    util::StringView ExportName() const
    {
        return name_;
    }

    bool Matches(parser::Program *implementation, parser::Program *declaration)
    {
        auto *binder = checker_->Binder();
        if (!MatchNames(binder->GetNamedExports(implementation), binder->GetNamedExports(declaration), true)) {
            return false;
        }
        name_ = util::StringView("default");
        if (!MatchBinding(binder->FindDefaultExport(implementation), binder->FindDefaultExport(declaration)) ||
            checker_->IsAnyError()) {
            return false;
        }

        // All nominal origins must be paired before comparing any type.
        // A public field can refer to a class declared later, or to itself.
        TypeRelation relation(checker_, &origins_);
        for (auto [left, right, name] : types_) {
            if (!relation.IsIdenticalTo(left, right)) {
                name_ = name;
                return false;
            }
        }
        for (auto [left, right, name] : signatures_) {
            if (!SignatureIsIdenticalTo(&relation, left, right) || !RuntimeSignatureIsIdenticalTo(left, right)) {
                name_ = name;
                return false;
            }
        }
        return true;
    }

private:
    bool MatchNames(const Exports &left, const Exports &right, bool topLevel = false)
    {
        auto it = right.begin();
        for (auto [name, variable] : left) {
            if (topLevel) {
                name_ = it != right.end() ? std::min(it->first, name) : name;
            }
            if (it == right.end() || it->first != name || !MatchBinding(variable, it->second)) {
                return false;
            }
            ++it;
        }
        if (topLevel && it != right.end()) {
            name_ = it->first;
        }
        return it == right.end();
    }

    bool Pair(const Type *left, const Type *right)
    {
        auto [a, added] = origins_.emplace(left, right);
        if (!added) {
            return a->second == right;
        }
        return origins_.emplace(right, left).second;
    }

    bool CompareType(const Type *left, const Type *right)
    {
        if (left == nullptr || right == nullptr) {
            return left == right;
        }
        types_.push_back({left, right, name_});
        return true;
    }

    bool MatchParameter(Type *left, Type *right)
    {
        if (left == nullptr || right == nullptr || !left->IsTypeParameter() || !right->IsTypeParameter()) {
            return false;
        }
        auto *x = left->AsTypeParameter();
        auto *y = right->AsTypeParameter();
        return Pair(x->GetOriginal(), y->GetOriginal()) && x->GetVariance() == y->GetVariance() &&
               CompareType(x->GetConstraintType(), y->GetConstraintType()) &&
               CompareType(x->GetDefaultType(), y->GetDefaultType());
    }

    bool MatchParameters(const ArenaVector<Type *> &left, const ArenaVector<Type *> &right)
    {
        return std::equal(left.begin(), left.end(), right.begin(), right.end(),
                          [this](auto *a, auto *b) { return MatchParameter(a, b); });
    }

    bool MatchAliases(const ir::TSTypeAliasDeclaration *left, const ir::TSTypeAliasDeclaration *right)
    {
        if (!MatchAnnotations(left, right)) {
            return false;
        }
        auto *a = left->TypeParams();
        auto *b = right->TypeParams();
        if (a == nullptr || b == nullptr) {
            return a == b;
        }
        return std::equal(a->Params().begin(), a->Params().end(), b->Params().begin(), b->Params().end(),
                          [this](auto *x, auto *y) {
                              return MatchParameter(x->Name()->Variable()->TsType(), y->Name()->Variable()->TsType());
                          });
    }

    bool MatchOverloads(const ArenaVector<const Signature *> &left, const ArenaVector<const Signature *> &right)
    {
        constexpr auto VISIBLE = SignatureFlags::PROTECTED | SignatureFlags::STATIC | SignatureFlags::ABSTRACT |
                                 SignatureFlags::FINAL | SignatureFlags::THIS_RETURN_TYPE |
                                 SignatureFlags::EXTENSION_FUNCTION | SignatureFlags::GETTER_OR_SETTER;
        auto visible = [](const Signature *sig) { return !sig->HasSignatureFlag(SignatureFlags::PRIVATE); };
        auto it = right.begin();
        for (auto *x : left) {
            if (!visible(x)) {
                continue;
            }
            it = std::find_if(it, right.end(), visible);
            if (it == right.end()) {
                return false;
            }
            auto *y = *it++;
            if ((x->Flags() & VISIBLE) != (y->Flags() & VISIBLE) || x->MinArgCount() != y->MinArgCount() ||
                !MatchParameters(x->TypeParams(), y->TypeParams())) {
                return false;
            }
            if (x->HasFunction() != y->HasFunction() ||
                (x->HasFunction() && !MatchFunction(x->Function(), y->Function()))) {
                return false;
            }
            signatures_.push_back({x, y, name_});
        }
        return std::none_of(it, right.end(), visible);
    }

    Exports Members(const ObjectType::PropertyMap &properties, bool isNamespace)
    {
        Exports members;
        for (auto [name, var] : properties) {
            auto *node = var->Declaration()->Node();
            if (isNamespace && !ir::IsExported(node)) {
                continue;
            }
            if (node->IsMethodDefinition()) {
                auto *method = node->AsMethodDefinition();
                if (method->IsConstructor() || method->Function()->IsStaticBlock()) {
                    continue;
                }
                const auto &overloads = method->Overloads();
                if (method->HasAnyModifier(Flags::PRIVATE) &&
                    std::all_of(overloads.begin(), overloads.end(),
                                [](auto *overload) { return overload->HasAnyModifier(Flags::PRIVATE); })) {
                    continue;
                }
            } else if (node->HasAnyModifier(Flags::PRIVATE)) {
                continue;
            }
            members.emplace(name, var);
        }
        return members;
    }

    static bool SameConstant(const constant::Value &left, const constant::Value &right)
    {
        if (left.index() != right.index()) {
            return false;
        }
        if (auto *number = std::get_if<lexer::Number>(&left)) {
            return constant::Compare(lexer::TokenType::PUNCTUATOR_EQUAL, *number, std::get<lexer::Number>(right));
        }
        if (auto *name = std::get_if<util::StringView>(&left)) {
            return *name == std::get<util::StringView>(right);
        }
        if (auto *flag = std::get_if<bool>(&left)) {
            return *flag == std::get<bool>(right);
        }
        if (auto *ch = std::get_if<char16_t>(&left)) {
            return *ch == std::get<char16_t>(right);
        }
        return false;
    }

    bool MatchEnumerators(const ir::TSEnumDeclaration *left, const ir::TSEnumDeclaration *right)
    {
        auto same = [this](const ir::AstNode *a, const ir::AstNode *b) {
            auto *x = a->AsTSEnumMember();
            auto *y = b->AsTSEnumMember();
            if (x->Name() != y->Name() || x->Init() == nullptr || y->Init() == nullptr) {
                return false;
            }
            // Runtime initializers publish no compile-time constant.
            auto source = checker_->ConstantValue(x->Init());
            auto declared = checker_->ConstantValue(y->Init());
            return source && declared ? SameConstant(*source, *declared) : !source && !declared;
        };
        return std::equal(left->Members().begin(), left->Members().end(), right->Members().begin(),
                          right->Members().end(), same);
    }

    bool MatchArgument(const ir::Expression *left, const ir::Expression *right)
    {
        if (left == nullptr || right == nullptr) {
            return left == right;
        }
        if (left->IsArrayExpression() && right->IsArrayExpression()) {
            auto &a = left->AsArrayExpression()->Elements();
            auto &b = right->AsArrayExpression()->Elements();
            return std::equal(a.begin(), a.end(), b.begin(), b.end(),
                              [this](auto *x, auto *y) { return MatchArgument(x, y); });
        }
        auto x = checker_->Constants().Annotation(left);
        auto y = checker_->Constants().Annotation(right);
        return x && y && SameConstant(*x, *y);
    }

    template <class T>
    bool MatchAnnotationFields(T *left, T *right)
    {
        checker_->Analyzer().CheckNode(left);
        checker_->Analyzer().CheckNode(right);
        const auto &others = right->Properties();
        if (checker_->IsAnyError() || left->Properties().size() != others.size()) {
            return false;
        }
        for (auto *prop : left->Properties()) {
            auto *field = prop->AsClassProperty();
            auto it = std::find_if(others.begin(), others.end(), [field](auto *other) {
                return field->Id()->Name() == other->AsClassProperty()->Id()->Name();
            });
            if (it == others.end()) {
                return false;
            }
            auto *peer = (*it)->AsClassProperty();
            if (!CompareType(field->TsType(), peer->TsType()) || !MatchArgument(field->Value(), peer->Value())) {
                return false;
            }
        }
        return true;
    }

    bool MatchAnnotation(ir::AnnotationUsage *left, ir::AnnotationUsage *right)
    {
        auto *x = ResolveAnnotationDeclaration(checker_, left);
        auto *y = ResolveAnnotationDeclaration(checker_, right);
        return x != nullptr && y != nullptr && x->InternalName() == y->InternalName() &&
               MatchAnnotationFields(left, right);
    }

    template <class T>
    bool MatchAnnotations(const T *left, const T *right)
    {
        auto &a = left->Annotations();
        auto &b = right->Annotations();
        return std::equal(a.begin(), a.end(), b.begin(), b.end(),
                          [this](auto *x, auto *y) { return MatchAnnotation(x, y); });
    }

    bool MatchFunction(const ir::ScriptFunction *left, const ir::ScriptFunction *right)
    {
        auto &a = left->Params();
        auto &b = right->Params();
        return MatchAnnotations(left, right) &&
               std::equal(a.begin(), a.end(), b.begin(), b.end(), [this](auto *x, auto *y) {
                   return MatchAnnotations(x->AsParameterExpression(), y->AsParameterExpression());
               });
    }

    bool MatchClass(ObjectType *left, ObjectType *right)
    {
        if (!Pair(left->GetOriginalBaseType(), right->GetOriginalBaseType()) ||
            !MatchParameters(left->TypeArguments(), right->TypeArguments()) ||
            !CompareType(left->SuperType(), right->SuperType())) {
            return false;
        }
        auto *first = left->GetDeclNode();
        auto *second = right->GetDeclNode();
        if (first->IsClassDefinition()) {
            auto *a = first->AsClassDefinition();
            auto *b = second->AsClassDefinition();
            if (!MatchAnnotations(a, b) || a->InternalName() != b->InternalName() ||
                a->IsEnumTransformed() != b->IsEnumTransformed() ||
                a->IsNamespaceTransformed() != b->IsNamespaceTransformed()) {
                return false;
            }
            if (a->IsEnumTransformed() && !MatchEnumerators(a->OrigEnumDecl(), b->OrigEnumDecl())) {
                return false;
            }
        }
        if (first->IsTSInterfaceDeclaration() &&
            (first->AsTSInterfaceDeclaration()->InternalName() != second->AsTSInterfaceDeclaration()->InternalName() ||
             !MatchAnnotations(first->AsTSInterfaceDeclaration(), second->AsTSInterfaceDeclaration()))) {
            return false;
        }
        auto bases = left->Interfaces();
        auto other = right->Interfaces();
        if (!std::equal(bases.begin(), bases.end(), other.begin(), other.end(),
                        [this](auto *a, auto *b) { return CompareType(a, b); })) {
            return false;
        }
        const auto *node = left->GetDeclNode();
        bool ns = node->IsClassDefinition() && node->AsClassDefinition()->IsNamespaceTransformed();
        for (auto get : {&ObjectType::InstanceFields, &ObjectType::StaticFields, &ObjectType::InstanceMethods,
                         &ObjectType::StaticMethods, &ObjectType::InstanceDecls, &ObjectType::StaticDecls}) {
            if (!MatchNames(Members((left->*get)(checker_), ns), Members((right->*get)(checker_), ns))) {
                return false;
            }
        }
        return MatchOverloads(left->ConstructSignatures(checker_), right->ConstructSignatures(checker_));
    }

    bool MatchBinding(Variable *left, Variable *right)
    {
        if (left == right) {
            return true;
        }
        if (left == nullptr || right == nullptr) {
            return false;
        }
        auto *a = left->Declaration();
        auto *b = right->Declaration();
        if (a->IsModuleNamespaceDecl() || b->IsModuleNamespaceDecl()) {
            // The local name of a namespace import is not part of the export.
            return a->IsModuleNamespaceDecl() && b->IsModuleNamespaceDecl() &&
                   a->AsModuleNamespaceDecl()->Target() != nullptr &&
                   a->AsModuleNamespaceDecl()->Target() == b->AsModuleNamespaceDecl()->Target();
        }
        auto *x = a->Node();
        auto *y = b->Node();
        if (left->Name() != right->Name() || x == nullptr || y == nullptr || x->Type() != y->Type()) {
            return false;
        }
        auto *lhs = ir::EnclosingModule(x);
        auto *rhs = ir::EnclosingModule(y);
        if (lhs == nullptr || rhs == nullptr || lhs->ModuleName() != rhs->ModuleName()) {
            return false;
        }
        if (a->IsAnnotationDecl()) {
            auto *first = x->AsAnnotationDeclaration();
            auto *second = y->AsAnnotationDeclaration();
            return first->InternalName() == second->InternalName() && MatchAnnotationFields(first, second) &&
                   MatchAnnotations(first, second);
        }
        if (x->IsClassProperty() && x->Parent()->IsClassDefinition() &&
            x->Parent()->AsClassDefinition()->IsLiteralClass() && !x->HasAnyModifier(Flags::STATIC) &&
            x->AsClassProperty()->HasFieldDefault() != y->AsClassProperty()->HasFieldDefault()) {
            return false;
        }
        if (x->IsClassProperty() && !MatchAnnotations(x->AsClassProperty(), y->AsClassProperty())) {
            return false;
        }
        if (x->IsMethodDefinition()) {
            auto *t = BuildMethodSignature(checker_, x->AsMethodDefinition());
            auto *u = BuildMethodSignature(checker_, y->AsMethodDefinition());
            return t->IsMethodType() && u->IsMethodType() &&
                   MatchOverloads(t->AsMethodType()->CallSignatures(), u->AsMethodType()->CallSignatures());
        }
        // Method modifiers belong to each checked signature. The leading
        // method can even be a private overload absent from the declaration.
        constexpr auto VISIBLE = Flags::STATIC | Flags::READONLY | Flags::CONST | Flags::OPTIONAL | Flags::FINAL |
                                 Flags::ABSTRACT | Flags::PROTECTED | Flags::INTERNAL | Flags::LITERAL;
        if ((x->Modifiers() & VISIBLE) != (y->Modifiers() & VISIBLE)) {
            return false;
        }
        auto *t = checker_->GetTypeOfVariable(left);
        auto *u = checker_->GetTypeOfVariable(right);
        if (x->IsClassDefinition() || x->IsTSInterfaceDeclaration()) {
            return t->IsObjectType() && u->IsObjectType() && MatchClass(t->AsObjectType(), u->AsObjectType());
        }
        if (x->IsTSTypeAliasDeclaration() &&
            !MatchAliases(x->AsTSTypeAliasDeclaration(), y->AsTSTypeAliasDeclaration())) {
            return false;
        }
        return CompareType(t, u);
    }

    template <class T>
    struct Pending {
        const T *left;
        const T *right;
        util::StringView name;
    };

    Checker *checker_;
    util::StringView name_;
    TypeRelation::OriginMap origins_;
    std::vector<Pending<Type>> types_;
    std::vector<Pending<Signature>> signatures_;
};

}  // namespace

bool CheckModuleDeclarations(public_lib::Context *context)
{
    auto *paths = context->parser->GetImportPathManager();
    for (const auto &[implementation, contract] : paths->PairedDeclarations()) {
        ModuleComparison comparison(context->GetChecker());
        if (!comparison.Matches(implementation, contract)) {
            if (context->diagnosticEngine->IsAnyError()) {
                return false;
            }
            context->diagnosticEngine->LogDiagnostic(
                diagnostic::MODULE_DECLARATION_MISMATCH,
                util::DiagnosticMessageParams {implementation->ModuleName(), comparison.ExportName(),
                                               implementation->GetImportInfo().TextSource(),
                                               contract->GetImportInfo().TextSource()},
                contract->Ast()->Start());
            return false;
        }
        auto *externals = context->parserProgram->GetExternalDecls();
        auto remove = [declaration = contract](auto &programs) {
            programs.erase(std::remove(programs.begin(), programs.end(), declaration), programs.end());
        };
        if (contract->Is<util::ModuleKind::SOURCE_DECL>()) {
            remove(externals->Get<util::ModuleKind::SOURCE_DECL>());
        } else {
            remove(externals->Get<util::ModuleKind::CACHE_DECL>());
        }
    }
    return true;
}

}  // namespace ark::es2panda::checker
