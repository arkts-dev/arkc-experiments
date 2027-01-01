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
#include "checker/flowAnalysis.h"
#include "checker/semanticAnalyzerHelpers.h"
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
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "parser/program/program.h"
#include "util/helpers.h"
#include "varbinder/declaration.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <optional>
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
    // until its initialization contract is migrated.
    // Never unwrap a utility, alias or union to extend it: those fields must pass
    // the ordinary write judgment above or supply an explicit initializer.
    return !CHECK_GENERIC_NON_READONLY_PROPERTIES && isNonReadonlyField && type->IsTypeParameter() &&
           !relation->IsDisjointFromUndefined(type);
}

static bool IsTopLevelBinding(ir::AstNode const *node)
{
    return node != nullptr && node->IsClassProperty() && node->AsClassProperty()->IsTopLevelLexicalDecl();
}

static bool PrecedesDeclaration(ir::AstNode const *use, ir::AstNode const *declaration, ir::AstNode const *moduleBody)
{
    auto usePos = use->Start();
    auto declPos = declaration->Start();
    auto *source = usePos.Program();
    auto *target = declPos.Program();
    if (source == target) {
        if (usePos.index >= declPos.index) {
            return false;
        }
    } else if (source == nullptr || target == nullptr || source->ModuleRoot() != target->ModuleRoot() ||
               source->ModuleBodyIndex() >= target->ModuleBodyIndex()) {
        return false;
    }

    // Only syntactically early uses need this walk. User static blocks execute
    // after immediate initializers, even when written before a declaration.
    for (auto *child = use; child != nullptr && child != moduleBody; child = child->Parent()) {
        if (child->Parent() == moduleBody) {
            auto *origin = child->OriginalNode();
            return origin == nullptr || !origin->IsClassStaticBlock();
        }
    }
    return true;
}

// Only a write to the current receiver establishes field initialization. An indirect
// effect may initialize fields, but cannot prove they are safe to read.
static bool MayInitializeFields(ControlFlowGraph::Node const &node, ir::ClassDefinition const *owner, bool isStatic)
{
    auto *source = node.source;
    if (source == nullptr) {
        return false;
    }
    if (source->IsCallExpression()) {
        return !source->AsCallExpression()->IsConstructorCall();
    }
    if (source->IsMemberExpression()) {
        auto *member = source->AsMemberExpression();
        auto *var = member->PropVar();
        if (var == nullptr) {
            return false;
        }
        if (Checker::IsVariableGetterSetter(var)) {
            return true;
        }
        // Access to another class can run its static initializer. A store through
        // an alias of this is possible evidence of a write, never a proof.
        if (var->HasFlag(varbinder::VariableFlags::STATIC)) {
            auto *decl = var->Declaration()->Node();
            return decl != nullptr && decl->Parent() != owner;
        }
        return node.operation == FlowOperation::WRITE && !IsInstanceThis(member->Object());
    }
    // A parameterless allocation, e.g. a parameter default, has no receiver
    // through which to initialize this instance.
    return source->IsNewClassInstanceExpression() &&
           (isStatic || !source->AsNewClassInstanceExpression()->GetArguments().empty());
}

class AssignmentAnalysis final {
public:
    AssignmentAnalysis(Checker *checker, ControlFlowGraphs *graphs) : checker_(checker), graphs_(graphs) {}
    void Analyze(ir::AstNode const *node, ir::AstNode const *moduleBody = nullptr);

private:
    void AnalyzeNode(ir::AstNode const *node, ir::AstNode const *moduleBody = nullptr);
    void AnalyzeGraph(ir::AstNode const *root, ir::AstNode const *moduleBody = nullptr);
    void AnalyzeNestedFunction(ir::AstNode const *source, ir::AstNode const *moduleBody = nullptr);
    void AnalyzeClassDef(ir::ClassDefinition const *definition);
    // A definite omission in any constructor takes precedence over a possible omission.
    using MissingFields = std::map<InitializationSlot, bool>;
    void ProcessClassDefStaticFields(ir::ClassDefinition const *definition, MissingFields &missing);
    void CollectMissingFields(MissingFields &missing, bool isStatic);
    void AnalyzeMethodDef(ir::MethodDefinition const *method, MissingFields &missing);
    void AnalyzeId(ir::Identifier const *identifier, ir::AstNode const *moduleBody);
    void Warning(diagnostic::DiagnosticKind const &kind, util::DiagnosticMessageParams const &params,
                 lexer::SourcePosition const &position);
    bool Trackable(ir::AstNode const *node) const;
    void NewVar(ir::AstNode const *node);
    void LetInit(ir::AstNode const *node);
    void CheckInit(ir::AstNode const *node, ir::AstNode const *moduleBody);
    InitializationSlot GetSlot(ir::AstNode const *node) const;
    util::StringView GetVariableType(ir::AstNode const *node) const;
    util::StringView GetVariableName(ir::AstNode const *node) const;
    lexer::SourcePosition GetVariablePosition(ir::AstNode const *node) const;
    ir::AstNode const *GetDeclaringNode(ir::AstNode const *node);
    bool VariableHasDefaultValue(ir::AstNode const *node);
    bool ShouldSkipRegularInitCheck(ir::AstNode const *node, ir::AstNode const *declaration);
    bool ShouldReportRegularUseBeforeInit(InitializationSlot slot) const;
    void ReportUseBeforeInit(ir::AstNode const *node, ir::AstNode const *declaration);

    Checker *checker_;
    ControlFlowGraphs *graphs_;
    Set inits_;
    Set uninits_;
    std::vector<ir::AstNode const *> varDecls_;
    ir::ClassDefinition const *classDef_ {};
    int classFirstAdr_ {};
    int firstAdr_ {};
    int nextAdr_ {};
    bool indirectInit_ {};
    BindingSlotMap slots_;
    bool inStaticFieldInit_ {false};
};

void AssignmentAnalysis::Analyze(ir::AstNode const *node, ir::AstNode const *moduleBody)
{
    node->Iterate([&](auto *child) { AnalyzeNode(child, moduleBody); });
}

void AssignmentAnalysis::AnalyzeNode(ir::AstNode const *node, ir::AstNode const *moduleBody)
{
    if (node->IsClassDefinition()) {
        auto savedInits = inits_;
        auto savedUninits = uninits_;
        AnalyzeClassDef(node->AsClassDefinition());
        inits_ = std::move(savedInits);
        uninits_ = std::move(savedUninits);
    } else if (node->IsClassDeclaration() || node->IsStructDeclaration()) {
        Analyze(node, moduleBody);
    } else if (node->IsScriptFunction() || node->IsArrowFunctionExpression()) {
        AnalyzeNestedFunction(node, moduleBody);
    } else if (node->IsExpression() || node->IsStatement()) {
        AnalyzeGraph(node, moduleBody);
    } else {
        Analyze(node, moduleBody);
    }
}

void AssignmentAnalysis::AnalyzeNestedFunction(ir::AstNode const *source, ir::AstNode const *moduleBody)
{
    auto *function = source->IsArrowFunctionExpression() ? source->AsArrowFunctionExpression()->Function()
                     : source->IsMethodDefinition()      ? source->AsMethodDefinition()->Function()
                                                         : source->AsScriptFunction();
    if (function->Body() == nullptr || function->IsProxy()) {
        return;
    }
    auto savedInits = inits_;
    auto savedUninits = uninits_;
    ScopeGuard scope(firstAdr_, indirectInit_);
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
    AnalyzeGraph(function->Body(), moduleBody);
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
    InitializationSlots slots(slots_, varDecls_, nextAdr_, inits_, uninits_);
    ScopeGuard save(firstAdr_, classDef_, classFirstAdr_, indirectInit_, inStaticFieldInit_);

    classDef_ = classDef;
    firstAdr_ = nextAdr_;
    classFirstAdr_ = nextAdr_;

    MissingFields missing;
    indirectInit_ = false;
    ProcessClassDefStaticFields(classDef_, missing);
    inStaticFieldInit_ = false;
    indirectInit_ = false;

    // define all the instance fields
    for (const auto it : classDef->Body()) {
        if (it->IsClassProperty() && !it->HasAnyModifier(ir::ModifierFlags::STATIC)) {
            const auto prop = it->AsClassProperty();
            NewVar(prop);
            if (prop->Value() != nullptr || classDef->IsLiteralClass()) {
                LetInit(prop);
            }
        }
    }

    bool hasConstructor = false;
    for (auto *element : classDef->Body()) {
        if (!element->IsMethodDefinition() || IsStaticInitNode(element)) {
            continue;
        }
        auto *method = element->AsMethodDefinition();
        hasConstructor |= method->IsConstructor();
        AnalyzeMethodDef(method, missing);
        for (auto *overload : method->Overloads()) {
            AnalyzeMethodDef(overload, missing);
        }
    }
    if (!hasConstructor && !classDef->IsGlobal()) {
        CollectMissingFields(missing, false);
    }
    for (auto [slot, definite] : missing) {
        auto *field = varDecls_[slot]->AsClassProperty();
        auto name = field->Id()->Name();
        auto pos = field->Id()->Start();
        bool overrides = field->BasePropertyVar() != nullptr;
        if (definite) {
            checker_->LogError(overrides ? diagnostic::UNINITIALIZED_OVERRIDDEN_FIELD : diagnostic::UNINITIALIZED_FIELD,
                               {name}, pos);
        } else {
            Warning(overrides ? diagnostic::POSSIBLY_UNINITIALIZED_OVERRIDE : diagnostic::POSSIBLY_UNINITIALIZED_FIELD,
                    {name}, pos);
        }
    }
}

void AssignmentAnalysis::ProcessClassDefStaticFields(const ir::ClassDefinition *classDef, MissingFields &missing)
{
    for (const auto it : classDef->Body()) {
        if (IsStaticClassProperty(it)) {
            NewVar(it->AsClassProperty());
        }
    }

    for (const auto it : classDef->Body()) {
        inStaticFieldInit_ = false;
        if (!classDef->IsGlobal() && IsStaticInitNode(it)) {
            inStaticFieldInit_ = true;
            auto *body = it->IsClassStaticBlock() ? it->AsClassStaticBlock()->Function()->Body()
                                                  : it->AsMethodDefinition()->Function()->Body();
            AnalyzeGraph(body, classDef->IsModule() ? body : nullptr);
            continue;
        }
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
    if (classDef->IsGlobal()) {
        inStaticFieldInit_ = false;
        for (const auto it : classDef->Body()) {
            if (IsStaticInitNode(it)) {
                auto *body = it->IsClassStaticBlock() ? it->AsClassStaticBlock()->Function()->Body()
                                                      : it->AsMethodDefinition()->Function()->Body();
                AnalyzeGraph(body, body);
            }
        }
    }

    if (!classDef->IsModule()) {
        CollectMissingFields(missing, true);
    }
}

void AssignmentAnalysis::CollectMissingFields(MissingFields &missing, bool isStatic)
{
    for (int slot = classFirstAdr_; slot < nextAdr_; ++slot) {
        if (inits_.IsMember(slot)) {
            continue;
        }
        auto *field = varDecls_[slot]->AsClassProperty();
        if (IsStaticClassProperty(field) != isStatic ||
            field->HasAnyModifier(ir::ModifierFlags::DECLARE | ir::ModifierFlags::DEFINITE) ||
            (field->IsImmediateInit() && !field->IsTopLevelLexicalDecl())) {
            continue;
        }
        if (field->BasePropertyVar() == nullptr && VariableHasDefaultValue(field)) {
            continue;
        }
        missing[slot] |= !indirectInit_ && uninits_.IsMember(slot);
    }
}

void AssignmentAnalysis::AnalyzeMethodDef(const ir::MethodDefinition *methodDef, MissingFields &missing)
{
    auto *func = methodDef->Function();
    ES2PANDA_ASSERT(func != nullptr);
    if (func->Body() == nullptr || func->IsProxy()) {
        return;
    }

    Set initsPrev = inits_;
    Set uninitsPrev = uninits_;

    ScopeGuard save(firstAdr_, indirectInit_);
    const bool initializes = IsInitialConstructor(methodDef);
    if (!initializes) {
        firstAdr_ = nextAdr_;
    }

    AnalyzeGraph(func->Body());
    if (initializes) {
        CollectMissingFields(missing, false);
    }

    inits_ = std::move(initsPrev);
    uninits_ = std::move(uninitsPrev);
}

void AssignmentAnalysis::AnalyzeId(const ir::Identifier *id, const ir::AstNode *moduleBody)
{
    if (id->Parent()->IsProperty() && id->Parent()->AsProperty()->Key() == id &&
        id->Parent()->Parent()->IsObjectExpression()) {
        return;  // inside ObjectExpression
    }

    if (id->Parent()->IsMemberExpression()) {
        const ir::MemberExpression *membExpr = id->Parent()->AsMemberExpression();
        if (id == membExpr->Property() && !IsInstanceThis(membExpr->Object()) &&
            !membExpr->IsComputed()) {
            return;  // something.property
        }
    }

    CheckInit(id, moduleBody);
}

util::StringView AssignmentAnalysis::GetVariableType(const ir::AstNode *node) const
{
    switch (node->Type()) {
        case ir::AstNodeType::CLASS_PROPERTY:
            if (node->Parent()->IsClassDefinition() && node->Parent()->AsClassDefinition()->IsGlobal()) {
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
            return node->Variable() != nullptr && node->Parent()->IsDestructuring();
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

    if (util::Helpers::GetContainingClassDefinition(node) != classDef_) {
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
                if (ret != nullptr && !ret->HasAnyModifier(ir::ModifierFlags::STATIC) &&
                    !IsInstanceThis(membExpr->Object())) {
                    return nullptr;
                }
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

    if (util::Helpers::GetContainingClassDefinition(declNode) != classDef_) {
        return;
    }

    InitializationSlot adr = GetSlot(declNode);
    if (adr == INVALID_SLOT) {
        return;
    }

    if (node != declNode && declNode->HasAnyModifier(ir::ModifierFlags::CONST)) {
        // check reassignment of readonly properties
        util::StringView type = GetVariableType(declNode);
        util::StringView name = GetVariableName(declNode);
        const lexer::SourcePosition pos = GetVariablePosition(node);

        auto uninit = [this](InitializationSlot a) { uninits_.Excl(a); };

        if ((classDef_ != nullptr && classDef_->IsGlobal()) || (adr < classFirstAdr_ || adr >= firstAdr_)) {
            if (declNode->IsClassProperty() && classDef_ != declNode->Parent()) {
                Warning(diagnostic::READONLY_PROPERTY_WRITE, {name}, pos);
            } else if (!uninits_.IsMember(adr)) {
                Warning(diagnostic::POSSIBLE_REASSIGNMENT, {Capitalize(type).c_str(), name}, pos);
            } else {
                uninit(adr);
            }
        }
    }

    inits_.Incl(adr);
}

bool AssignmentAnalysis::ShouldSkipRegularInitCheck(const ir::AstNode *node, const ir::AstNode *declNode)
{
    if (inStaticFieldInit_ && node->IsMemberExpression() && IsStaticClassProperty(declNode) &&
        declNode->Parent() == classDef_) {
        // An explicit initializer takes effect at its own store. A field without
        // one may already have its language-defined default on block entry.
        return declNode->AsClassProperty()->Value() == nullptr && VariableHasDefaultValue(declNode);
    }

    // Field defaults retain their legacy constructor/storage policy. A local
    // default is an execution event in the graph, never a type-based exemption
    // from definite initialization: another switch entry can skip its declaration.
    if (declNode->IsClassProperty() && VariableHasDefaultValue(declNode)) {
        return true;
    }

    if (util::Helpers::GetContainingClassDefinition(declNode) != classDef_) {
        return true;
    }

    // A definite-assignment assertion exempts the field declaration, never an actual read.
    return declNode->IsClassProperty() && declNode->AsClassProperty()->IsImmediateInit() &&
           !IsTopLevelBinding(declNode);
}

bool AssignmentAnalysis::ShouldReportRegularUseBeforeInit(InitializationSlot adr) const
{
    const bool inCurrentInitRange = adr < classFirstAdr_ || adr >= firstAdr_;
    const bool inGlobalClass = classDef_ != nullptr && classDef_->IsGlobal();
    return (inGlobalClass || inCurrentInitRange) && !inits_.IsMember(adr);
}

void AssignmentAnalysis::ReportUseBeforeInit(const ir::AstNode *node, const ir::AstNode *declNode)
{
    util::StringView type = GetVariableType(declNode);
    util::StringView name = GetVariableName(declNode);
    const lexer::SourcePosition pos = GetVariablePosition(node);

    if (declNode->IsClassProperty() && !IsTopLevelBinding(declNode) &&
        (indirectInit_ || !uninits_.IsMember(GetSlot(declNode)))) {
        Warning(diagnostic::POSSIBLY_UNINITIALIZED_FIELD_READ, {name}, pos);
    } else {
        checker_->LogError(diagnostic::USE_BEFORE_ASSIGNMENT, {Capitalize(type), name}, pos);
    }
}

void AssignmentAnalysis::CheckInit(const ir::AstNode *node, const ir::AstNode *moduleBody)
{
    const ir::AstNode *declNode = GetDeclaringNode(node);
    if (declNode == nullptr || declNode->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        return;
    }

    InitializationSlot adr = GetSlot(declNode);
    if (adr == INVALID_SLOT) {
        return;
    }

    if (moduleBody != nullptr && IsTopLevelBinding(declNode) && declNode->Parent() == classDef_) {
        // An explicit initializer takes effect at its store. An implicit default
        // is readable from the declaration, never from the start of the file.
        if (!inits_.IsMember(adr) &&
            (declNode->AsClassProperty()->IsImmediateInit() || !VariableHasDefaultValue(declNode) ||
             PrecedesDeclaration(node, declNode, moduleBody))) {
            ReportUseBeforeInit(node, declNode);
        }
        return;
    }

    if (ShouldSkipRegularInitCheck(node, declNode)) {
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
void AssignmentAnalysis::AnalyzeGraph(ir::AstNode const *root, ir::AstNode const *moduleBody)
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
        bool indirect;
        bool operator==(State const &other) const
        {
            return indirect == other.indirect && initialized == other.initialized && unassigned == other.unassigned;
        }
    };
    auto join = [](State left, State const &right) {
        left.initialized.AndSet(right.initialized);
        left.unassigned.AndSet(right.unassigned);
        left.indirect |= right.indirect;
        return left;
    };
    auto transfer = [&](FlowPoint point, State &output) {
        auto const &operation = graph.Nodes()[point];
        if (!output.indirect && classDef_ != nullptr && !classDef_->IsGlobal() && firstAdr_ == classFirstAdr_) {
            output.indirect = MayInitializeFields(operation, classDef_, inStaticFieldInit_);
        }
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
        } else if (operation.operation == FlowOperation::UNKNOWN_WRITE) {
            // An unresolved effect may replace the binding, but supplies no
            // proof that initialization occurred on this path.
            auto *declaration = GetDeclaringNode(operation.source);
            auto slot = declaration != nullptr ? GetSlot(declaration) : INVALID_SLOT;
            output.unassigned.Excl(slot);
        } else if (operation.operation == FlowOperation::DEFAULT_INITIALIZATION &&
                   VariableHasDefaultValue(operation.source)) {
            auto *declaration = GetDeclaringNode(operation.source);
            auto slot = declaration != nullptr ? GetSlot(declaration) : INVALID_SLOT;
            // A readable default does not consume the legacy allowance for an
            // explicit deferred initialization. Keep that separate assignment
            // policy unchanged while locating the default at its actual store.
            output.initialized.Incl(slot);
        }
    };
    auto inputs = SolveForward(graph, graph.Entry(), State {inits_, uninits_, indirectInit_}, transfer, join);

    // Several finalizer continuations can execute the same source read/store.
    // Diagnose the join of their converged inputs once, not the order in which
    // graph instances happened to be built or reached by the worklist.
    struct DiagnosticPoint {
        size_t index;
        ir::AstNode const *source;
        FlowOperation operation;
        FlowPoint point;
    };
    std::vector<DiagnosticPoint> diagnostics;
    std::optional<State> exits;
    auto exit = [&](State const &state) {
        exits = exits.has_value() ? join(std::move(*exits), state) : state;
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
            diagnostics.push_back({node.source->Start().index, node.source, node.operation, point});
        }
    }
    // Syntax order makes diagnostics and nested-body scheduling deterministic.
    std::sort(diagnostics.begin(), diagnostics.end(), [](auto const &left, auto const &right) {
        if (left.index != right.index) {
            return left.index < right.index;
        }
        return left.source == right.source ? left.operation < right.operation
                                           : std::less<ir::AstNode const *> {}(left.source, right.source);
    });
    for (auto it = diagnostics.begin(); it != diagnostics.end();) {
        auto *source = it->source;
        auto operation = it->operation;
        auto state = std::move(*inputs[it->point]);
        ++it;
        while (it != diagnostics.end() && it->source == source && it->operation == operation) {
            state = join(std::move(state), *inputs[it->point]);
            ++it;
        }
        inits_ = std::move(state.initialized);
        uninits_ = std::move(state.unassigned);
        indirectInit_ = state.indirect;
        if (operation == FlowOperation::READ) {
            if (source->IsIdentifier()) {
                AnalyzeId(source->AsIdentifier(), moduleBody);
            } else if (inStaticFieldInit_ ||
                       (source->IsMemberExpression() && IsInstanceThis(source->AsMemberExpression()->Object()))) {
                CheckInit(source, moduleBody);
            }
        } else if (operation == FlowOperation::WRITE) {
            auto *declaration = GetDeclaringNode(source);
            if (moduleBody != nullptr && IsTopLevelBinding(declaration) && declaration->Parent() == classDef_ &&
                PrecedesDeclaration(source, declaration, moduleBody)) {
                ReportUseBeforeInit(source, declaration);
            }
            LetInit(source);
        } else if (operation == FlowOperation::FUNCTION) {
            AnalyzeNestedFunction(source, moduleBody);
        } else {
            AnalyzeNode(source, moduleBody);
        }
    }
    // Dead enclosing syntax still contains independent function entries. Its
    // captures impose no executable incoming initialization obligation here.
    std::unordered_set<ir::AstNode const *> deadDefinitions;
    for (FlowPoint point = 0; point < graph.Nodes().size(); ++point) {
        auto const &node = graph.Nodes()[point];
        if ((node.operation != FlowOperation::FUNCTION && node.operation != FlowOperation::CLASS) ||
            graph.IsReachable(point) || !deadDefinitions.insert(node.source).second ||
            graph.IsReachable(node.source, node.operation)) {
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
        indirectInit_ = exits->indirect;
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
