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

#include "checker/checker.h"
#include "checker/controlFlow.h"
#include "checker/ets/definiteAssignment.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/typeRelation.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "parser/program/program.h"
#include "util/helpers.h"
#include "varbinder/binder.h"
#include "varbinder/declaration.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <optional>
#include <queue>
#include <tuple>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {
namespace {

// Immutable, shared word trees make point snapshots cheap. A transfer replaces
// only the path to a changed word; unchanged subtrees keep their identity. The
// tree height follows the highest occupied word, not the number of AST points.
class InitializationSet final {
    struct Node;
    using Link = std::shared_ptr<Node const>;
    struct Node final {
        Node(Link leftChild, Link rightChild, uint64_t value)
            : left(std::move(leftChild)), right(std::move(rightChild)), word(value)
        {
        }
        Link const left;
        Link const right;
        uint64_t const word;
    };

public:
    void RemoveFrom(size_t bits)
    {
        if (bits == 0) {
            root_.reset();
            height_ = 0;
            return;
        }
        if (bits >= WORD_BITS * (size_t {1} << height_)) {
            return;  // Sparse absent words already contain no facts to remove.
        }
        root_ = Trim(root_, height_, (bits + WORD_BITS - 1U) / WORD_BITS);
        if (bits % WORD_BITS != 0) {
            root_ = Update(root_, height_, bits / WORD_BITS, (uint64_t {1} << (bits % WORD_BITS)) - 1U, 0);
        }
        Normalize();
    }

    void Incl(int bit)
    {
        if (bit < 0 || IsMember(bit)) {
            return;
        }
        auto index = static_cast<size_t>(bit);
        auto word = index / WORD_BITS;
        while (word >= (size_t {1} << height_)) {
            root_ = Branch(root_, nullptr);
            ++height_;
        }
        root_ = Update(root_, height_, word, ~uint64_t {0}, uint64_t {1} << (index % WORD_BITS));
    }

    void Excl(int bit)
    {
        if (!IsMember(bit)) {
            return;
        }
        auto index = static_cast<size_t>(bit);
        root_ = Update(root_, height_, index / WORD_BITS, ~(uint64_t {1} << (index % WORD_BITS)), 0);
        Normalize();
    }

    bool IsMember(int bit) const
    {
        if (bit < 0) {
            return false;
        }
        auto index = static_cast<size_t>(bit);
        auto word = index / WORD_BITS;
        if (word >= (size_t {1} << height_)) {
            return false;
        }
        auto *node = root_.get();
        for (auto height = height_; height != 0 && node != nullptr; --height) {
            node = ((word >> (height - 1U)) & 1U) != 0 ? node->right.get() : node->left.get();
        }
        return node != nullptr && (node->word & (uint64_t {1} << (index % WORD_BITS))) != 0;
    }

    void InclRange(int first, int last)
    {
        for (int bit = std::max(first, 0); bit < last; ++bit) {
            Incl(bit);
        }
    }

    void AndSet(InitializationSet const &other)
    {
        auto left = root_;
        auto right = other.root_;
        auto leftHeight = height_;
        auto rightHeight = other.height_;
        // Every bit outside the smaller tree's extent is absent there.
        while (left != nullptr && leftHeight > rightHeight) {
            left = left->left;
            --leftHeight;
        }
        while (right != nullptr && rightHeight > leftHeight) {
            right = right->left;
            --rightHeight;
        }
        height_ = std::min(leftHeight, rightHeight);
        root_ = Intersect(left, right, height_);
        Normalize();
    }

    bool operator==(InitializationSet const &other) const
    {
        return height_ == other.height_ && Equal(root_, other.root_, height_);
    }

private:
    static constexpr size_t WORD_BITS = 64U;

    static Link Branch(Link left, Link right)
    {
        return left == nullptr && right == nullptr ? nullptr
                                                   : std::make_shared<Node>(std::move(left), std::move(right), 0);
    }

    static Link Update(Link const &node, unsigned height, size_t word, uint64_t keep, uint64_t add)
    {
        if (height == 0) {
            auto previous = node == nullptr ? 0 : node->word;
            auto value = (previous & keep) | add;
            return value == previous ? node : value == 0 ? nullptr : std::make_shared<Node>(nullptr, nullptr, value);
        }
        auto left = node == nullptr ? nullptr : node->left;
        auto right = node == nullptr ? nullptr : node->right;
        if (((word >> (height - 1U)) & 1U) == 0) {
            left = Update(left, height - 1U, word, keep, add);
        } else {
            right = Update(right, height - 1U, word, keep, add);
        }
        return node != nullptr && left == node->left && right == node->right
                   ? node
                   : Branch(std::move(left), std::move(right));
    }

    static Link Trim(Link const &node, unsigned height, size_t words)
    {
        if (node == nullptr || words == 0) {
            return nullptr;
        }
        if (words >= (size_t {1} << height)) {
            return node;
        }
        auto half = size_t {1} << (height - 1U);
        auto left = Trim(node->left, height - 1U, std::min(words, half));
        auto right = words <= half ? nullptr : Trim(node->right, height - 1U, words - half);
        return left == node->left && right == node->right ? node : Branch(std::move(left), std::move(right));
    }

    static Link Intersect(Link const &left, Link const &right, unsigned height)
    {
        if (left == right || left == nullptr || right == nullptr) {
            return left == right ? left : nullptr;
        }
        if (height == 0) {
            auto value = left->word & right->word;
            return value == left->word    ? left
                   : value == right->word ? right
                   : value == 0           ? nullptr
                                          : std::make_shared<Node>(nullptr, nullptr, value);
        }
        auto low = Intersect(left->left, right->left, height - 1U);
        auto high = Intersect(left->right, right->right, height - 1U);
        if (low == left->left && high == left->right) {
            return left;
        }
        if (low == right->left && high == right->right) {
            return right;
        }
        return Branch(std::move(low), std::move(high));
    }

    static bool Equal(Link const &left, Link const &right, unsigned height)
    {
        if (left == right || left == nullptr || right == nullptr) {
            return left == right;
        }
        return height == 0
                   ? left->word == right->word
                   : Equal(left->left, right->left, height - 1U) && Equal(left->right, right->right, height - 1U);
    }

    void Normalize()
    {
        while (root_ != nullptr && height_ != 0 && root_->right == nullptr) {
            auto next = root_->left;
            root_ = std::move(next);
            --height_;
        }
        if (root_ == nullptr) {
            height_ = 0;
        }
    }

    Link root_;
    unsigned height_ {};
};

using Set = InitializationSet;
using InitializationSlot = int;
using BindingSlotMap = std::unordered_map<varbinder::Variable const *, InitializationSlot>;

static varbinder::Variable *GetBoundVariable(ir::AstNode const *node)
{
    if (node->IsIdentifier()) {
        return node->AsIdentifier()->Variable();
    }
    if (node->IsClassProperty()) {
        auto *identifier = node->AsClassProperty()->Id();
        ES2PANDA_ASSERT(identifier != nullptr);
        return identifier->Variable();
    }
    if (node->IsVariableDeclarator() && node->AsVariableDeclarator()->Id()->IsIdentifier()) {
        return node->AsVariableDeclarator()->Id()->AsIdentifier()->Variable();
    }
    return nullptr;
}

// Slots are stable throughout a graph, including disjoint lexical blocks and
// recurrent declaration executions. Reclaiming a body erases its map entries as
// well as its vector suffix; restoring just an index leaves stale aliases.
class InitializationSlots final {
public:
    InitializationSlots(BindingSlotMap &map, std::vector<ir::AstNode const *> &declarations, int &next,
                        Set &initialized, Set &unassigned)
        : map_(map),
          declarations_(declarations),
          next_(next),
          initialized_(initialized),
          unassigned_(unassigned),
          first_(next)
    {
    }
    ~InitializationSlots()
    {
        for (size_t i = static_cast<size_t>(first_); i < declarations_.size(); ++i) {
            map_.erase(GetBoundVariable(declarations_[i]));
        }
        declarations_.resize(static_cast<size_t>(first_));
        next_ = first_;
        initialized_.RemoveFrom(first_);
        unassigned_.RemoveFrom(first_);
    }
    NO_COPY_SEMANTIC(InitializationSlots);
    NO_MOVE_SEMANTIC(InitializationSlots);

private:
    BindingSlotMap &map_;
    std::vector<ir::AstNode const *> &declarations_;
    int &next_;
    Set &initialized_;
    Set &unassigned_;
    int const first_;
};

static constexpr InitializationSlot INVALID_SLOT = -1;
static constexpr bool CHECK_ALL_PROPERTIES = true;
static constexpr bool CHECK_GENERIC_NON_READONLY_PROPERTIES = false;

template <typename... Ts>
struct ScopeGuard final {
    // NOLINTBEGIN(misc-non-private-member-variables-in-classes)
    std::tuple<Ts...> values;
    std::tuple<Ts &...> refs;
    // NOLINTEND(misc-non-private-member-variables-in-classes)

    explicit ScopeGuard(Ts &...ts) : values(ts...), refs(ts...) {}
    ~ScopeGuard()
    {
        refs = values;
    }

    DEFAULT_COPY_SEMANTIC(ScopeGuard);
    DEFAULT_MOVE_SEMANTIC(ScopeGuard);
};

enum class CtorCallKind : uint8_t { NONE, THIS_CALL, SUPER_CALL };

static bool IsStaticClassProperty(const ir::AstNode *node)
{
    return node->IsClassProperty() && node->HasAnyModifier(ir::ModifierFlags::STATIC);
}

static bool ShouldAnalyzeStaticFieldInitializer(const ir::ClassProperty *prop)
{
    return prop->Value() != nullptr && !prop->IsTopLevelLexicalDecl();
}

static bool IsStaticInitNode(const ir::AstNode *node)
{
    return node->IsClassStaticBlock() ||
           (node->HasAnyModifier(ir::ModifierFlags::STATIC) && node->IsMethodDefinition() &&
            node->AsMethodDefinition()->Key()->AsIdentifier()->Name().Is(compiler::Signatures::INIT_METHOD));
}

static bool IsNamespaceInitializerBlockMethod(const ir::AstNode *node)
{
    return node->HasAnyModifier(ir::ModifierFlags::STATIC) && node->IsMethodDefinition() &&
           node->AsMethodDefinition()->Key()->AsIdentifier()->Name().StartsWith(
               compiler::Signatures::INITIALIZER_BLOCK_INIT);
}

static std::string Capitalize(const util::StringView &str)
{
    if (str.Empty()) {
        return "";
    }
    std::string ret(str.Utf8());
    ret[0] = std::toupper(ret[0]);
    return ret;
}

static CtorCallKind GetCtorCallKind(const ir::Statement *stmt)
{
    if (!stmt->IsExpressionStatement()) {
        return CtorCallKind::NONE;
    }

    auto *expr = stmt->AsExpressionStatement()->GetExpression();
    if (!expr->IsCallExpression()) {
        return CtorCallKind::NONE;
    }

    auto *callee = expr->AsCallExpression()->Callee();
    if (callee->IsThisExpression()) {
        return CtorCallKind::THIS_CALL;
    }
    if (callee->IsSuperExpression()) {
        return CtorCallKind::SUPER_CALL;
    }
    return CtorCallKind::NONE;
}

static bool IsInitialConstructor(const ir::AstNode *node)
{
    if (!node->IsMethodDefinition() || !node->AsMethodDefinition()->IsConstructor()) {
        return false;
    }

    const auto methodDef = node->AsMethodDefinition();
    ES2PANDA_ASSERT(methodDef != nullptr);
    if (methodDef->Function()->Body() == nullptr || methodDef->Function()->IsExternal()) {
        return false;
    }

    const auto &stmts = methodDef->Function()->Body()->AsBlockStatement()->Statements();
    auto firstCtorCallIt = std::find_if(stmts.begin(), stmts.end(), [](const ir::Statement *stmt) {
        return GetCtorCallKind(stmt) != CtorCallKind::NONE;
    });
    if (firstCtorCallIt == stmts.end()) {
        return true;
    }

    return GetCtorCallKind(*firstCtorCallIt) != CtorCallKind::THIS_CALL;
}

static ir::AstNode const *OwnerDef(const ir::AstNode *node)
{
    return util::Helpers::GetContainingClassDefinition(node);
}

static const ir::AstNode *CheckInterfaceProp(const ark::es2panda::ir::AstNode *const node,
                                             const ir::ClassDefinition *classDef)
{
    const util::StringView targetName = node->IsMethodDefinition()
                                            ? node->AsMethodDefinition()->Key()->AsIdentifier()->Name()
                                            : node->AsClassProperty()->Key()->AsIdentifier()->Name();
    for (const auto it : classDef->Body()) {
        // Check if there is corresponding class property in the same class.
        if (it->IsClassProperty() && !it->HasAnyModifier(ir::ModifierFlags::STATIC)) {
            const auto *prop = it->AsClassProperty();
            auto *propIdentifier = prop->Key()->AsIdentifier();
            if (propIdentifier->Name().Is(std::string(targetName.Utf8()))) {
                // Use property node as declNode to ensure obtaining InitializationSlot and add it to inits.
                return prop;
            }
        }
    }
    return nullptr;
}

static bool IsDefaultValueType(TypeRelation *relation, const Type *type, bool isNonReadonlyField)
{
    if (type == nullptr) {
        return false;
    }

    ES2PANDA_ASSERT(!type->IsPrimitiveType());

    bool boxedPrimitive = (type->IsObjectType() && type->AsObjectType()->IsBoxedPrimitive());
    if (boxedPrimitive || relation->IsIdenticalTo(type, relation->GetChecker()->GlobalNullType())) {
        return true;
    }

    // Default initialization writes an actual undefined value. A nullable
    // upper bound is not permission to write that value to an unknown binder
    // or a deferred utility. Keep this distinct from read-side exclusion.
    if (relation->IsSubtypeOf(relation->GetChecker()->GlobalUndefinedType(), type))
        return true;
    // LEGACY unchecked field-initialization policy, controlled by the existing
    // CHECK_GENERIC_NON_READONLY_PROPERTIES switch. A raw mutable T field can
    // still receive the VM's undefined default even though an arbitrary T may
    // exclude that value. This exemption is not an Undefined <: T proof, and a
    // nullable upper bound does not make the write sound for every instantiation.
    // Keep this historical constructor/field policy outside the source relation
    // until its initialization contract is migrated. For example Either<L, R>
    // declares protected L and R fields and each subclass initializes only one.
    // Removing the exemption requires changing that storage and protected API.
    // Never unwrap a utility, alias or union to extend it: those fields must pass
    // the ordinary write judgment above or supply an explicit initializer.
    return !CHECK_GENERIC_NON_READONLY_PROPERTIES && isNonReadonlyField && type->IsTypeParameter() &&
           !relation->IsDisjointFromUndefined(type);
}

static bool IsDeclaredBefore(const ir::AstNode *declNode, const ir::AstNode *node)
{
    return declNode->Start().Program() == node->Start().Program() && declNode->Start().index < node->Start().index;
}

static bool CanUseDefaultValueAtCurrentPoint(const ir::AstNode *declNode, const ir::AstNode *node,
                                             const ir::AstNode *currentTopLevelDecl)
{
    if (declNode == currentTopLevelDecl) {
        return false;
    }

    if (currentTopLevelDecl == nullptr || !declNode->IsClassProperty() || !currentTopLevelDecl->IsClassProperty()) {
        return true;
    }

    const auto *declProp = declNode->AsClassProperty();
    const auto *currentProp = currentTopLevelDecl->AsClassProperty();
    if (!declProp->IsTopLevelLexicalDecl() || !currentProp->IsTopLevelLexicalDecl()) {
        return true;
    }

    return IsDeclaredBefore(declNode, node);
}

static bool ShouldReportTopLevelAssignmentTargetUseBeforeInit(const ir::AstNode *declNode,
                                                              const ir::AstNode *currentTopLevelDecl,
                                                              const ir::AstNode *target)
{
    if (declNode == nullptr || currentTopLevelDecl == nullptr || !declNode->IsClassProperty() ||
        !currentTopLevelDecl->IsClassProperty()) {
        return false;
    }

    const auto *declProp = declNode->AsClassProperty();
    const auto *currentProp = currentTopLevelDecl->AsClassProperty();
    return declProp->IsTopLevelLexicalDecl() && currentProp->IsTopLevelLexicalDecl() &&
           !IsDeclaredBefore(declNode, target);
}

// LEGACY declaration policy remains separate from graph propagation. Field
// default exemptions, constructor ownership, inherited readonly declarations and
// accessor-to-field projection below retain their historical admission rules.
// They are not proofs supplied by the source type relation. The graph replaces
// only the execution-edge reconstruction and arbitrary AST revisit schedule.
class AssignmentAnalysis final {
public:
    AssignmentAnalysis(Checker *checker, ControlFlowGraphs *graphs) : checker_(checker), graphs_(graphs) {}
    void Analyze(ir::AstNode const *node);

private:
    void AnalyzeNodes(ir::AstNode const *node, ir::AstNode const *initializer = nullptr);
    void AnalyzeNode(ir::AstNode const *node, ir::AstNode const *initializer = nullptr);
    void AnalyzeGraph(ir::AstNode const *root, ir::AstNode const *initializer = nullptr);
    void AnalyzeNestedFunction(ir::AstNode const *source, ir::AstNode const *initializer = nullptr);
    ir::AstNode const *EnclosingInitializer(ir::AstNode const *source, ir::AstNode const *root,
                                            ir::AstNode const *fallback);
    void AnalyzeClassDef(ir::ClassDefinition const *definition);
    void ProcessClassDefStaticFields(ir::ClassDefinition const *definition);
    void CheckAnonymousClassCtor(ir::ClassDefinition const *definition);
    void AnalyzeMethodDef(ir::MethodDefinition const *method);
    void AnalyzeId(ir::Identifier const *identifier, ir::AstNode const *initializer = nullptr);
    void Warning(diagnostic::DiagnosticKind const &kind, util::DiagnosticMessageParams const &params,
                 lexer::SourcePosition const &position);
    bool Trackable(ir::AstNode const *node) const;
    void NewVar(ir::AstNode const *node);
    void LetInit(ir::AstNode const *node);
    void CheckInit(ir::AstNode const *node, ir::AstNode const *initializer = nullptr);
    InitializationSlot GetSlot(ir::AstNode const *node) const;
    util::StringView GetVariableType(ir::AstNode const *node) const;
    util::StringView GetVariableName(ir::AstNode const *node) const;
    lexer::SourcePosition GetVariablePosition(ir::AstNode const *node) const;
    ir::AstNode const *GetDeclaringNode(ir::AstNode const *node);
    bool VariableHasDefaultValue(ir::AstNode const *node);
    bool CheckStaticFieldInit(ir::AstNode const *node, ir::AstNode const *declaration, InitializationSlot slot);
    bool CheckClassProperty(ir::AstNode const *node, ir::AstNode const *declaration);
    bool IsTopLevelDeclInitAssignment(ir::AssignmentExpression const *assignment, ir::AstNode const *declaration) const;
    bool ReportTopLevelDeclInitViolationIfNeeded(ir::AstNode const *node, ir::AstNode const *declaration,
                                                 ir::AstNode const *initializer, InitializationSlot slot);
    bool ShouldSkipRegularInitCheck(ir::AstNode const *node, ir::AstNode const *declaration, InitializationSlot slot,
                                    ir::AstNode const *initializer);
    bool ShouldReportRegularUseBeforeInit(InitializationSlot slot) const;
    void CheckInheritedReadonlyAssignment(ir::AstNode const *node, ir::AstNode const *declaration);
    void ReportUseBeforeInit(ir::AstNode const *node, ir::AstNode const *declaration);

    Checker *checker_;
    ControlFlowGraphs *graphs_;
    Set inits_;
    Set uninits_;
    std::vector<ir::AstNode const *> varDecls_;
    ir::ClassDefinition const *globalClass_ {};
    ir::ClassDefinition const *classDef_ {};
    int classFirstAdr_ {};
    int firstAdr_ {};
    int nextAdr_ {};
    bool isInitialConstructor_ {};
    BindingSlotMap slots_;
    bool inStaticFieldInit_ {false};
};

void AssignmentAnalysis::Analyze(ir::AstNode const *node)
{
    globalClass_ = checker_->Binder()->Program()->GlobalClass();
    AnalyzeClassDef(globalClass_);
    AnalyzeNodes(node);
}

void AssignmentAnalysis::AnalyzeNodes(ir::AstNode const *node, ir::AstNode const *initializer)
{
    node->Iterate([&](auto *child) { AnalyzeNode(child, initializer); });
}

void AssignmentAnalysis::AnalyzeNode(ir::AstNode const *node, ir::AstNode const *initializer)
{
    if (node->IsClassDefinition()) {
        if (node != globalClass_) {
            auto savedInits = inits_;
            auto savedUninits = uninits_;
            AnalyzeClassDef(node->AsClassDefinition());
            inits_ = std::move(savedInits);
            uninits_ = std::move(savedUninits);
        }
    } else if (node->IsClassDeclaration() || node->IsStructDeclaration()) {
        AnalyzeNodes(node, initializer);
    } else if (node->IsMethodDefinition()) {
        AnalyzeMethodDef(node->AsMethodDefinition());
    } else if (node->IsScriptFunction() || node->IsArrowFunctionExpression()) {
        AnalyzeNestedFunction(node, initializer);
    } else if (node->IsExpression() || node->IsStatement()) {
        AnalyzeGraph(node, initializer);
    } else {
        AnalyzeNodes(node, initializer);
    }
}

ir::AstNode const *AssignmentAnalysis::EnclosingInitializer(ir::AstNode const *source, ir::AstNode const *root,
                                                            ir::AstNode const *fallback)
{
    for (auto *child = source; child != root && child->Parent() != nullptr; child = child->Parent()) {
        auto *parent = child->Parent();
        if (!parent->IsAssignmentExpression() || parent->AsAssignmentExpression()->Right() != child) {
            continue;
        }
        auto *assignment = parent->AsAssignmentExpression();
        auto *declaration = GetDeclaringNode(assignment->Left());
        if (IsTopLevelDeclInitAssignment(assignment, declaration)) {
            return declaration;
        }
    }
    return fallback;
}

void AssignmentAnalysis::AnalyzeNestedFunction(ir::AstNode const *source, ir::AstNode const *initializer)
{
    auto *function = source->IsArrowFunctionExpression() ? source->AsArrowFunctionExpression()->Function()
                     : source->IsMethodDefinition()      ? source->AsMethodDefinition()->Function()
                                                         : source->AsScriptFunction();
    if (function->Body() == nullptr || function->IsProxy()) {
        return;
    }
    auto savedInits = inits_;
    auto savedUninits = uninits_;
    ScopeGuard scope(firstAdr_, isInitialConstructor_);
    isInitialConstructor_ = false;
    firstAdr_ = nextAdr_;
    // LEGACY capture initialization policy checks a closure at its creation
    // input. The recursive assignment allowance is an entry obligation, not a
    // runtime store before the RHS. General delayed initialization obligations
    // and constructor-this escape still require separate call/escape analysis.
    if (source->IsArrowFunctionExpression() && source->Parent() != nullptr &&
        source->Parent()->IsAssignmentExpression()) {
        auto *assignment = source->Parent()->AsAssignmentExpression();
        if (assignment->Right() == source && assignment->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
            if (auto *declaration = GetDeclaringNode(assignment->Left()); declaration != nullptr) {
                inits_.Incl(GetSlot(declaration));
            }
        }
    }
    AnalyzeGraph(function->Body(), initializer);
    inits_ = std::move(savedInits);
    uninits_ = std::move(savedUninits);
}

void AssignmentAnalysis::Warning(const diagnostic::DiagnosticKind &kind, const util::DiagnosticMessageParams &list,
                                 const lexer::SourcePosition &pos)
{
    checker_->LogDiagnostic(kind, list, pos);
}

void AssignmentAnalysis::AnalyzeClassDef(const ir::ClassDefinition *classDef)
{
    // Global initialization seeds the program's later body checks; its slots
    // outlive this class visit. Other class declarations have separate entries
    // and cannot publish validation state into the surrounding body.
    std::optional<InitializationSlots> slots;
    if (classDef != globalClass_) {
        slots.emplace(slots_, varDecls_, nextAdr_, inits_, uninits_);
    }
    ScopeGuard save(firstAdr_, classDef_, classFirstAdr_);

    classDef_ = classDef;
    firstAdr_ = nextAdr_;
    classFirstAdr_ = nextAdr_;

    ProcessClassDefStaticFields(classDef_);

    // define all the instance fields
    for (const auto it : classDef->Body()) {
        if (it->IsClassProperty() && !it->HasAnyModifier(ir::ModifierFlags::STATIC)) {
            const auto prop = it->AsClassProperty();
            NewVar(prop);
            if (prop->Value() != nullptr) {
                LetInit(prop);
            }
        }
    }

    CheckAnonymousClassCtor(classDef_);

    // process all the methods
    std::vector<const ir::AstNode *> methods;
    for (const auto it : classDef->Body()) {
        if (it->IsMethodDefinition()) {
            const auto methodDef = it->AsMethodDefinition();
            if (methodDef->Key()->AsIdentifier()->Name().Is(compiler::Signatures::INIT_METHOD)) {
                // skip the special init method as we have already checked it
                continue;
            }

            methods.push_back(methodDef);

            for (const auto it2 : methodDef->Overloads()) {
                methods.push_back(it2);
            }
        }
    }

    for (const auto it : methods) {
        AnalyzeNode(it);
    }
}

void AssignmentAnalysis::ProcessClassDefStaticFields(const ir::ClassDefinition *classDef)
{
    for (const auto it : classDef->Body()) {
        if (IsStaticClassProperty(it)) {
            NewVar(it->AsClassProperty());
        }
    }

    for (const auto it : classDef->Body()) {
        inStaticFieldInit_ = false;
        if (!IsStaticClassProperty(it)) {
            continue;
        }

        const auto prop = it->AsClassProperty();
        if (!ShouldAnalyzeStaticFieldInitializer(prop)) {
            continue;
        }

        inStaticFieldInit_ = true;
        AnalyzeNode(prop->Value());
        LetInit(prop);
    }
    for (const auto it : classDef->Body()) {
        if (IsStaticInitNode(it)) {
            auto *body = it->IsClassStaticBlock() ? it->AsClassStaticBlock()->Function()->Body()
                                                  : it->AsMethodDefinition()->Function()->Body();
            AnalyzeGraph(body);
        }
    }

    for (const auto it : classDef->Body()) {
        if (IsNamespaceInitializerBlockMethod(it)) {
            auto *body = it->IsClassStaticBlock() ? it->AsClassStaticBlock()->Function()->Body()
                                                  : it->AsMethodDefinition()->Function()->Body();
            AnalyzeGraph(body);
        }
    }
    if (!classDef->IsModule()) {
        for (int i = firstAdr_; i < nextAdr_; i++) {
            const ir::AstNode *var = varDecls_[i];
            if (var->HasAnyModifier(ir::ModifierFlags::STATIC) &&
                (var->HasAnyModifier(ir::ModifierFlags::CONST) || CHECK_ALL_PROPERTIES)) {
                CheckInit(var);
            }
        }
    }
}

void AssignmentAnalysis::CheckAnonymousClassCtor(const ir::ClassDefinition *classDef)
{
    if (classDef == globalClass_) {
        return;
    }

    // NOTE(pantos) anonymous classes of new expressions has no default ctor right now
    // but this feature might be completely removed from the spec...
    bool hasCtor = false;
    for (const auto it : classDef->Body()) {
        if (it->IsMethodDefinition() && it->AsMethodDefinition()->IsConstructor()) {
            hasCtor = true;
            break;
        }
    }
    if (!hasCtor) {
        for (int i = firstAdr_; i < nextAdr_; i++) {
            const ir::AstNode *var = varDecls_[i];
            if (!var->HasAnyModifier(ir::ModifierFlags::STATIC) &&
                (var->HasAnyModifier(ir::ModifierFlags::CONST) || CHECK_ALL_PROPERTIES)) {
                CheckInit(var);
            }
        }
    }
}

void AssignmentAnalysis::AnalyzeMethodDef(const ir::MethodDefinition *methodDef)
{
    auto *func = methodDef->Function();
    ES2PANDA_ASSERT(func != nullptr);
    if (func->Body() == nullptr || func->IsProxy()) {
        return;
    }

    Set initsPrev = inits_;
    Set uninitsPrev = uninits_;

    ScopeGuard save(firstAdr_, isInitialConstructor_);

    isInitialConstructor_ = IsInitialConstructor(methodDef);
    if (!isInitialConstructor_) {
        firstAdr_ = nextAdr_;
    }

    AnalyzeGraph(func->Body());

    if (isInitialConstructor_) {
        for (int i = firstAdr_; i < nextAdr_; i++) {
            const ir::AstNode *var = varDecls_[i];
            if (!var->HasAnyModifier(ir::ModifierFlags::STATIC) &&
                (var->HasAnyModifier(ir::ModifierFlags::CONST) || CHECK_ALL_PROPERTIES)) {
                CheckInit(var);
            }
        }
    }

    inits_ = std::move(initsPrev);
    uninits_ = std::move(uninitsPrev);
}

void AssignmentAnalysis::AnalyzeId(const ir::Identifier *id, const ir::AstNode *currentTopLevelDecl)
{
    if (id->Parent()->IsProperty() && id->Parent()->AsProperty()->Key() == id &&
        id->Parent()->Parent()->IsObjectExpression()) {
        return;  // inside ObjectExpression
    }

    if (id->Parent()->IsBinaryExpression()) {
        const ir::BinaryExpression *binExpr = id->Parent()->AsBinaryExpression();
        if ((binExpr->OperatorType() == lexer::TokenType::PUNCTUATOR_EQUAL ||
             binExpr->OperatorType() == lexer::TokenType::PUNCTUATOR_NOT_EQUAL) &&
            (binExpr->Left()->IsNullLiteral() || binExpr->Right()->IsNullLiteral() ||
             binExpr->Left()->IsUndefinedLiteral() || binExpr->Right()->IsUndefinedLiteral())) {
            return;  // null/undefined comparison with == or != operators (e.g. in assert statement)
        }
    }

    if (id->Parent()->IsMemberExpression()) {
        const ir::MemberExpression *membExpr = id->Parent()->AsMemberExpression();
        if (id == membExpr->Property() && !membExpr->Object()->IsThisExpression() &&
            membExpr->HasMemberKind(ir::MemberExpressionKind::PROPERTY_ACCESS)) {
            return;  // something.property
        }
    }

    CheckInit(id, currentTopLevelDecl);
}

util::StringView AssignmentAnalysis::GetVariableType(const ir::AstNode *node) const
{
    switch (node->Type()) {
        case ir::AstNodeType::CLASS_PROPERTY:
            if (node->AsClassProperty()->Parent() == globalClass_) {
                return "variable";
            } else {
                return "property";
            }
        case ir::AstNodeType::VARIABLE_DECLARATOR:
        case ir::AstNodeType::IDENTIFIER:
            return "variable";
        default:
            ES2PANDA_UNREACHABLE();
    }
}

util::StringView AssignmentAnalysis::GetVariableName(const ir::AstNode *node) const
{
    switch (node->Type()) {
        case ir::AstNodeType::CLASS_PROPERTY: {
            const ir::Identifier *identifier = node->AsClassProperty()->Id();
            ES2PANDA_ASSERT(identifier != nullptr);
            return identifier->Name();
        }
        case ir::AstNodeType::VARIABLE_DECLARATOR:
            return node->AsVariableDeclarator()->Id()->AsIdentifier()->Name();
        case ir::AstNodeType::IDENTIFIER:
            return node->AsIdentifier()->Name();
        default:
            ES2PANDA_UNREACHABLE();
    }
}

lexer::SourcePosition AssignmentAnalysis::GetVariablePosition(const ir::AstNode *node) const
{
    switch (node->Type()) {
        case ir::AstNodeType::CLASS_PROPERTY:
            return node->AsClassProperty()->Key()->Start();
        case ir::AstNodeType::VARIABLE_DECLARATOR:
        default:
            return node->Start();
    }
}

InitializationSlot AssignmentAnalysis::GetSlot(const ir::AstNode *node) const
{
    auto res = slots_.find(GetBoundVariable(node));
    if (res != slots_.end()) {
        return res->second;
    }
    return INVALID_SLOT;
}

bool AssignmentAnalysis::Trackable(const ir::AstNode *node) const
{
    switch (node->Type()) {
        case ir::AstNodeType::CLASS_PROPERTY:
        case ir::AstNodeType::VARIABLE_DECLARATOR:
            return true;
        case ir::AstNodeType::IDENTIFIER: {
            auto *variable = GetBoundVariable(node);
            return variable != nullptr && variable->Declaration()->Node()->IsDestructuring();
        }
        default:
            return false;
    }
}

void AssignmentAnalysis::NewVar(const ir::AstNode *node)
{
    if (!Trackable(node)) {
        return;
    }

    if (GetSlot(node) != INVALID_SLOT) {
        return;
    }

    auto ownerDef = OwnerDef(node);
    if (ownerDef != classDef_ && ownerDef != globalClass_) {
        return;
    }

    ES2PANDA_ASSERT(GetBoundVariable(node) != nullptr);
    slots_[GetBoundVariable(node)] = nextAdr_;
    ES2PANDA_ASSERT(varDecls_.size() == static_cast<size_t>(nextAdr_));
    varDecls_.push_back(node);
    inits_.Excl(nextAdr_);
    uninits_.Incl(nextAdr_);
    ++nextAdr_;
}

const ir::AstNode *AssignmentAnalysis::GetDeclaringNode(const ir::AstNode *node)
{
    if (node->IsClassProperty() || node->IsVariableDeclarator()) {
        return node;
    }

    const ir::AstNode *ret = nullptr;

    if (node->IsMemberExpression()) {
        const ir::MemberExpression *membExpr = node->AsMemberExpression();
        if (membExpr->PropVar() != nullptr) {
            if (membExpr->PropVar()->Declaration() != nullptr) {
                ret = membExpr->PropVar()->Declaration()->Node();
            }
        }
    } else if (node->IsIdentifier()) {
        if (auto slot = GetSlot(node); slot != INVALID_SLOT) {
            return varDecls_[slot];
        }
        if (auto *const variable = node->Variable(); variable != nullptr) {
            ret = variable->Declaration()->Node();
        }
    }

    if (ret != nullptr) {
        if (ret->IsIdentifier() && ret->Parent()->IsVariableDeclarator() &&
            ret == ret->Parent()->AsVariableDeclarator()->Id()) {
            ret = ret->Parent();
        }
    }

    if (ret != nullptr) {
        // if declNode is a getter/setter method, actual node initialized should be a class proterty node.
        if ((ret->Modifiers() & ir::ModifierFlags::GETTER_SETTER) != 0U) {
            if (const auto *interfaceProp = CheckInterfaceProp(ret, classDef_); interfaceProp != nullptr) {
                ret = interfaceProp;
            }
        }
    }

    return ret;
}

bool AssignmentAnalysis::VariableHasDefaultValue(const ir::AstNode *node)
{
    ES2PANDA_ASSERT(node != nullptr);

    const checker::Type *type = nullptr;
    bool isNonReadonlyField = false;

    if (node->IsClassProperty()) {
        type = node->AsClassProperty()->TsType();
        isNonReadonlyField =
            !node->HasAnyModifier(ir::ModifierFlags::READONLY);  // NOTE(pantos) readonly is true, const is not set?
    } else if (node->IsVariableDeclarator() || node->IsIdentifier()) {
        varbinder::Variable *variable = GetBoundVariable(node);
        ES2PANDA_ASSERT(variable != nullptr);
        type = variable->TsType();
    } else {
        ES2PANDA_UNREACHABLE();
    }
    return IsDefaultValueType(checker_->Relation(), type, isNonReadonlyField);
}

void AssignmentAnalysis::LetInit(const ir::AstNode *node)
{
    const ir::AstNode *declNode = GetDeclaringNode(node);

    if (declNode == nullptr || declNode->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        return;
    }

    InitializationSlot adr = GetSlot(declNode);
    if (adr == INVALID_SLOT) {
        return;
    }

    auto ownerDef = OwnerDef(declNode);
    if (ownerDef != classDef_) {
        CheckInheritedReadonlyAssignment(node, declNode);
        return;
    }

    if (node != declNode && declNode->HasAnyModifier(ir::ModifierFlags::CONST)) {
        // check reassignment of readonly properties
        util::StringView type = GetVariableType(declNode);
        util::StringView name = GetVariableName(declNode);
        const lexer::SourcePosition pos = GetVariablePosition(node);

        auto uninit = [this](InitializationSlot a) { uninits_.Excl(a); };

        if (classDef_ == globalClass_ || (adr < classFirstAdr_ || adr >= firstAdr_)) {
            if (declNode->IsClassProperty() && classDef_ != declNode->Parent()) {
                Warning(diagnostic::ASSIGN_TO_READONLY, {name}, pos);
            } else if (!uninits_.IsMember(adr)) {
                Warning(diagnostic::MAYBE_REASSIGNED, {Capitalize(type).c_str(), name}, pos);
            } else {
                uninit(adr);
            }
        }
    }

    inits_.Incl(adr);
}

bool AssignmentAnalysis::CheckStaticFieldInit(const ir::AstNode *node, const ir::AstNode *declNode,
                                              InitializationSlot adr)
{
    if (node == nullptr || declNode == nullptr) {
        return true;
    }

    if (!inStaticFieldInit_) {
        return true;
    }

    if (!node->IsMemberExpression()) {
        return true;
    }

    if (declNode->Parent() != classDef_) {
        return true;
    }

    if (inits_.IsMember(adr)) {
        return true;
    }

    util::StringView type = GetVariableType(declNode);
    util::StringView name = GetVariableName(declNode);
    const lexer::SourcePosition pos = GetVariablePosition(node);

    checker_->LogError(diagnostic::USE_BEFORE_INIT, {Capitalize(type), name}, pos);

    return false;
}

bool AssignmentAnalysis::CheckClassProperty(const ir::AstNode *node, const ir::AstNode *declNode)
{
    if (declNode->IsClassProperty()) {
        if (!CHECK_ALL_PROPERTIES && !declNode->HasAnyModifier(ir::ModifierFlags::CONST)) {
            // non readonly property
            return false;
        }

        if (node->HasAnyModifier(ir::ModifierFlags::DEFINITE) || node->HasAnyModifier(ir::ModifierFlags::OVERRIDE)) {
            return false;
        }

        if (declNode->AsClassProperty()->IsImmediateInit()) {
            if (!declNode->AsClassProperty()->IsTopLevelLexicalDecl()) {
                return false;
            }
        }
    }
    return true;
}

void AssignmentAnalysis::CheckInheritedReadonlyAssignment(const ir::AstNode *node, const ir::AstNode *declNode)
{
    if (node == declNode) {
        return;
    }

    if (!declNode->HasAnyModifier(ir::ModifierFlags::READONLY)) {
        return;
    }

    if (!declNode->IsClassProperty()) {
        return;
    }

    if (classDef_ == declNode->Parent()) {
        return;
    }

    InitializationSlot adr = GetSlot(declNode);
    util::StringView name = GetVariableName(declNode);
    const lexer::SourcePosition pos = GetVariablePosition(node);

    if (inits_.IsMember(adr)) {
        checker_->LogError(diagnostic::FIELD_REASSIGNMENT, {"readonly", name}, pos);
    } else {
        checker_->LogError(diagnostic::FIELD_ASSIGN_TO_READONLY, {name}, pos);
    }
}

bool AssignmentAnalysis::IsTopLevelDeclInitAssignment(const ir::AssignmentExpression *assignExpr,
                                                      const ir::AstNode *declNode) const
{
    if (assignExpr->OperatorType() != lexer::TokenType::PUNCTUATOR_SUBSTITUTION || declNode == nullptr ||
        !declNode->IsClassProperty()) {
        return false;
    }

    const auto *declProp = declNode->AsClassProperty();
    if (!declProp->IsTopLevelLexicalDecl()) {
        return false;
    }

    const auto *exprStmt = assignExpr->Parent();
    if (exprStmt == nullptr || !exprStmt->IsExpressionStatement()) {
        return false;
    }

    return exprStmt->Start().Program() == declNode->Start().Program() &&
           exprStmt->Start().index == declNode->Start().index &&
           exprStmt->End().Program() == declNode->End().Program() && exprStmt->End().index == declNode->End().index;
}

bool AssignmentAnalysis::ReportTopLevelDeclInitViolationIfNeeded(const ir::AstNode *node, const ir::AstNode *declNode,
                                                                 const ir::AstNode *currentTopLevelDecl,
                                                                 InitializationSlot adr)
{
    if (currentTopLevelDecl == nullptr || !declNode->IsClassProperty() || !currentTopLevelDecl->IsClassProperty()) {
        return false;
    }

    const auto *declProp = declNode->AsClassProperty();
    const auto *currentProp = currentTopLevelDecl->AsClassProperty();
    if (!declProp->IsTopLevelLexicalDecl() || !currentProp->IsTopLevelLexicalDecl()) {
        return false;
    }

    if (declNode->Start().Program() != currentTopLevelDecl->Start().Program()) {
        return false;
    }

    if (!inits_.IsMember(adr)) {
        ReportUseBeforeInit(node, declNode);
        return true;
    }

    return false;
}

bool AssignmentAnalysis::ShouldSkipRegularInitCheck(const ir::AstNode *node, const ir::AstNode *declNode,
                                                    InitializationSlot adr, const ir::AstNode *currentTopLevelDecl)
{
    if (!CheckStaticFieldInit(node, declNode, adr)) {
        return true;
    }

    // Field defaults retain their legacy constructor/storage policy. A local
    // default is an execution event in the graph, never a type-based exemption
    // from definite initialization: another switch entry can skip its declaration.
    if (declNode->IsClassProperty() && VariableHasDefaultValue(declNode) &&
        CanUseDefaultValueAtCurrentPoint(declNode, node, currentTopLevelDecl)) {
        return true;
    }

    if (ReportTopLevelDeclInitViolationIfNeeded(node, declNode, currentTopLevelDecl, adr)) {
        return true;
    }

    if (OwnerDef(declNode) != classDef_) {
        return true;
    }

    return !CheckClassProperty(node, declNode);
}

bool AssignmentAnalysis::ShouldReportRegularUseBeforeInit(InitializationSlot adr) const
{
    const bool inCurrentInitRange = adr < classFirstAdr_ || adr >= firstAdr_;
    const bool inGlobalClass = classDef_ == globalClass_;
    return (inGlobalClass || inCurrentInitRange) && !inits_.IsMember(adr);
}

void AssignmentAnalysis::ReportUseBeforeInit(const ir::AstNode *node, const ir::AstNode *declNode)
{
    util::StringView type = GetVariableType(declNode);
    util::StringView name = GetVariableName(declNode);
    const lexer::SourcePosition pos = GetVariablePosition(node);

    if (node->IsClassProperty()) {
        checker_->LogError(diagnostic::PROPERTY_MAYBE_MISSING_INIT, {name}, pos);
    } else {
        checker_->LogError(diagnostic::USE_BEFORE_INIT, {Capitalize(type), name}, pos);
    }
}

void AssignmentAnalysis::CheckInit(const ir::AstNode *node, const ir::AstNode *currentTopLevelDecl)
{
    const ir::AstNode *declNode = GetDeclaringNode(node);
    if (declNode == nullptr || declNode->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        return;
    }

    InitializationSlot adr = GetSlot(declNode);
    if (adr == INVALID_SLOT) {
        return;
    }

    if (ShouldSkipRegularInitCheck(node, declNode, adr, currentTopLevelDecl)) {
        return;
    }

    if (!ShouldReportRegularUseBeforeInit(adr)) {
        return;
    }

    ReportUseBeforeInit(node, declNode);
}

// Iterative DFS avoids a native stack proportional to the number of points in
// a flat source body. Reverse successor visitation retains source branch order
// in the resulting reverse postorder, including loop bodies before exits.
static std::vector<size_t> FlowOrder(ControlFlowGraph const &graph)
{
    std::vector<bool> seen(graph.Nodes().size());
    std::vector<std::pair<FlowPoint, size_t>> stack;
    std::vector<FlowPoint> postorder;
    stack.emplace_back(graph.Entry(), graph.Nodes()[graph.Entry()].successors.size());
    seen[graph.Entry()] = true;
    while (!stack.empty()) {
        auto &frame = stack.back();
        if (frame.second == 0) {
            postorder.push_back(frame.first);
            stack.pop_back();
            continue;
        }
        auto successor = graph.Nodes()[frame.first].successors[--frame.second];
        if (!seen[successor]) {
            seen[successor] = true;
            stack.emplace_back(successor, graph.Nodes()[successor].successors.size());
        }
    }
    std::vector<size_t> rank(graph.Nodes().size(), graph.Nodes().size());
    size_t index = 0;
    for (auto point = postorder.rbegin(); point != postorder.rend(); ++point) {
        rank[*point] = index++;
    }
    return rank;
}

void AssignmentAnalysis::AnalyzeGraph(ir::AstNode const *root, ir::AstNode const *currentTopLevelDecl)
{
    if (root == nullptr) {
        return;
    }
    auto const &graph = graphs_->For(root);
    InitializationSlots slots(slots_, varDecls_, nextAdr_, inits_, uninits_);
    for (auto const &node : graph.Nodes()) {
        if (node.operation == FlowOperation::DECLARATION) {
            NewVar(node.source);
        }
    }
    struct State final {
        Set initialized;
        Set unassigned;
        bool operator==(State const &other) const
        {
            return initialized == other.initialized && unassigned == other.unassigned;
        }
    };
    std::vector<std::optional<State>> inputs(graph.Nodes().size());
    inputs[graph.Entry()] = State {inits_, uninits_};
    // The finite meet domain converges independently of order. Prioritizing
    // reverse postorder avoids sending each changing backedge input through all
    // later loops in a long source body before its own header has stabilized.
    auto rank = FlowOrder(graph);
    auto compare = [&rank](FlowPoint left, FlowPoint right) { return rank[left] > rank[right]; };
    std::priority_queue<FlowPoint, std::vector<FlowPoint>, decltype(compare)> work(compare);
    work.push(graph.Entry());
    std::vector<bool> queued(graph.Nodes().size());
    queued[graph.Entry()] = true;
    while (!work.empty()) {
        auto point = work.top();
        work.pop();
        queued[point] = false;
        auto output = *inputs[point];
        auto const &operation = graph.Nodes()[point];
        if (operation.operation == FlowOperation::DECLARATION || operation.operation == FlowOperation::WRITE) {
            auto *declaration = GetDeclaringNode(operation.source);
            auto slot = declaration != nullptr ? GetSlot(declaration) : INVALID_SLOT;
            if (operation.operation == FlowOperation::DECLARATION) {
                output.initialized.Excl(slot);
                output.unassigned.Incl(slot);
            } else {
                output.initialized.Incl(slot);
                output.unassigned.Excl(slot);
            }
        } else if (operation.operation == FlowOperation::DEFAULT_INITIALIZATION &&
                   VariableHasDefaultValue(operation.source)) {
            auto *declaration = GetDeclaringNode(operation.source);
            auto slot = declaration != nullptr ? GetSlot(declaration) : INVALID_SLOT;
            // A readable default does not consume the legacy allowance for an
            // explicit deferred initialization. Keep that separate assignment
            // policy unchanged while locating the default at its actual store.
            output.initialized.Incl(slot);
        }
        for (auto successor : operation.successors) {
            bool changed;
            if (!inputs[successor].has_value()) {
                inputs[successor] = output;
                changed = true;
            } else {
                auto joined = *inputs[successor];
                joined.initialized.AndSet(output.initialized);
                joined.unassigned.AndSet(output.unassigned);
                changed = !(joined == *inputs[successor]);
                if (changed) {
                    inputs[successor] = std::move(joined);
                }
            }
            if (changed && !queued[successor]) {
                queued[successor] = true;
                work.push(successor);
            }
        }
    }

    // Several finalizer continuations can execute the same source read/store.
    // Diagnose the join of their converged inputs once, not the order in which
    // graph instances happened to be built or reached by the worklist.
    using DiagnosticKey = std::pair<ir::AstNode const *, FlowOperation>;
    auto compareSource = [](DiagnosticKey const &left, DiagnosticKey const &right) {
        return left.first == right.first ? left.second < right.second
                                         : std::less<ir::AstNode const *> {}(left.first, right.first);
    };
    std::map<DiagnosticKey, State, decltype(compareSource)> diagnostics(compareSource);
    std::optional<State> exits;
    auto join = [](State &left, State const &right) {
        left.initialized.AndSet(right.initialized);
        left.unassigned.AndSet(right.unassigned);
    };
    auto exit = [&](State const &state) {
        if (exits.has_value()) {
            join(*exits, state);
        } else {
            exits = state;
        }
    };
    for (FlowPoint point = 0; point < graph.Nodes().size(); ++point) {
        if (!inputs[point].has_value()) {
            continue;
        }
        auto const &node = graph.Nodes()[point];
        if (point == graph.NormalExit() || node.operation == FlowOperation::RETURN_EXIT) {
            exit(*inputs[point]);
        }
        if (node.operation == FlowOperation::READ || node.operation == FlowOperation::WRITE ||
            node.operation == FlowOperation::FUNCTION || node.operation == FlowOperation::CLASS) {
            auto [found, inserted] = diagnostics.emplace(std::make_pair(node.source, node.operation), *inputs[point]);
            if (!inserted) {
                join(found->second, *inputs[point]);
            }
        }
    }
    // Syntax order makes diagnostics and nested-body scheduling deterministic.
    std::vector<decltype(diagnostics)::value_type const *> ordered;
    for (auto const &entry : diagnostics) {
        ordered.push_back(&entry);
    }
    std::stable_sort(ordered.begin(), ordered.end(), [](auto *left, auto *right) {
        return left->first.first->Start().index < right->first.first->Start().index;
    });
    for (auto *entry : ordered) {
        auto *source = entry->first.first;
        auto operation = entry->first.second;
        inits_ = entry->second.initialized;
        uninits_ = entry->second.unassigned;
        auto *initializer = EnclosingInitializer(source, root, currentTopLevelDecl);
        if (operation == FlowOperation::READ) {
            if (source->IsIdentifier()) {
                AnalyzeId(source->AsIdentifier(), initializer);
            } else if (inStaticFieldInit_ ||
                       (source->IsMemberExpression() && source->AsMemberExpression()->Object()->IsThisExpression())) {
                CheckInit(source, initializer);
            }
        } else if (operation == FlowOperation::WRITE) {
            auto *declaration = GetDeclaringNode(source);
            if (ShouldReportTopLevelAssignmentTargetUseBeforeInit(declaration, initializer, source)) {
                ReportUseBeforeInit(source, declaration);
            }
            LetInit(source);
        } else if (operation == FlowOperation::FUNCTION) {
            AnalyzeNestedFunction(source, initializer);
        } else {
            AnalyzeNode(source, initializer);
        }
    }
    // Dead enclosing syntax still contains independent function entries. Its
    // captures impose no executable incoming initialization obligation here.
    std::unordered_set<ir::AstNode const *> deadDefinitions;
    for (auto const &node : graph.Nodes()) {
        if ((node.operation != FlowOperation::FUNCTION && node.operation != FlowOperation::CLASS) ||
            diagnostics.find({node.source, node.operation}) != diagnostics.end() ||
            !deadDefinitions.insert(node.source).second) {
            continue;
        }
        inits_.InclRange(0, nextAdr_);
        uninits_.InclRange(0, nextAdr_);
        if (node.operation == FlowOperation::FUNCTION) {
            AnalyzeNestedFunction(node.source);
        } else {
            AnalyzeNode(node.source);
        }
    }
    if (exits.has_value()) {
        inits_ = std::move(exits->initialized);
        uninits_ = std::move(exits->unassigned);
    } else {
        inits_.InclRange(0, nextAdr_);
        uninits_.InclRange(0, nextAdr_);
    }
}

}  // namespace

void CheckDefiniteAssignment(Checker *checker, ControlFlowGraphs *graphs, ir::AstNode const *root)
{
    AssignmentAnalysis(checker, graphs).Analyze(root);
}
}  // namespace ark::es2panda::checker
