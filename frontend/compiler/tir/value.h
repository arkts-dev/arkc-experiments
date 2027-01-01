/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_TIR_VALUE_H
#define ES2PANDA_COMPILER_TIR_VALUE_H

#include "checker/types/nullishDomain.h"
#include "compiler/tir/call.h"
#include "generated/tokenType.h"
#include "libarkbase/compat/macros.h"
#include "util/eheap.h"
#include "util/ustring.h"

#include <cstdint>
#include <optional>
#include <string_view>
#include <utility>
#include <variant>
#include <vector>

namespace ark::es2panda::checker {
class ArrowType;
class Checker;
struct InstanceofCheck;
class ObjectType;
class TypeRelation;
}

namespace ark::es2panda::compiler {
struct BodyBuilder;
}

namespace ark::es2panda::ir {
class BlockStatement;
class ClassProperty;
class ObjectExpression;
class ScriptFunction;
}

namespace ark::es2panda::lexer {
class Number;
}

namespace ark::es2panda::public_lib {
struct Context;
}

namespace ark::es2panda::varbinder {
class LocalVariable;
class Scope;
class Variable;
}

namespace ark::es2panda::tir {

// Builders own mutable blocks and operations until publication. A Body or
// Value owns a read-only graph. Binder slots, scopes and syntax retain their
// external identities across passes. Value::Type() records the use-site type.
struct Value;

struct EntryLayout {
    explicit EntryLayout(ArenaVector<varbinder::LocalVariable *> slots) : leading(std::move(slots)) {}

    ArenaVector<varbinder::LocalVariable *> const leading;
    checker::Signature const *Apply(checker::Signature const *signature) const;
};

struct Constant {
    struct ClassToken {
        util::StringView name;
    };

    checker::Type const *type;
    // The type distinguishes null from undefined and selects numeric width.
    std::variant<std::monostate, bool, char16_t, int64_t, double, util::StringView, checker::Type const *, ClassToken>
        data;

    static std::optional<Constant> ReflectedType(checker::Checker const *checker, ir::CallExpression const *call);
    static Constant Number(checker::Type const *type, lexer::Number const &number);
};

// The local's storage layout is selected before its default is lowered.
struct DefaultValue {
    checker::Type const *type;
};

// Undefined stored before a reference slot has been initialized.
// The source checker and the runtime read checks govern its use.
struct UninitializedReference {
    checker::Type const *type;
};

struct Trap {
    checker::Type const *type;
};

// Lowered once the input's representation is known. A cast can require
// an arity test even when the VM already knows the carrier.
struct ReferenceGuard {
    struct Arity {
        Span<size_t const> accepted;
        Span<checker::Type const *const> alternatives;
    };

    checker::Type const *source;
    checker::Type const *target;
    checker::Type const *carrier;
    Arity const *arity;
    bool rejectsUndefined;
    bool throwOnSuccess;
};

struct LocalRead {
    varbinder::LocalVariable const *variable;
    // Unboxing rebuilds a plain read if the slot changes representation.
    // A flow refinement can require an additional check.
    checker::Type const *refinement {};
    ReferenceGuard const *guard {};
};

bool NeedsReadGuard(checker::TypeRelation *relation, checker::Type const *carrier, checker::Type const *result);
// The physical source of a required runtime check, or null when the load is sufficient.
checker::Type const *ErasureGuardSource(checker::TypeRelation *relation, checker::Type const *carrier,
                                        checker::Type const *result);
checker::Type const *ArrayGuardSource(checker::TypeRelation *relation, checker::Type const *array,
                                      checker::Type const *result);

struct LocalWrite {
    varbinder::LocalVariable const *variable;
    Value const *value;
    // A postfix update yields the value read before the write.
    bool postfix {};
};

// A field override initializes the inherited slot. Substitution changes
// the type exposed at the use site. The storage declaration stays the same.
ir::ClassProperty const *FieldStorage(varbinder::Variable const *field);

// One physical layout per defining slot. The declaration is retained for
// dependency tracking and verification. Reads and writes share the layout.
struct FieldLayout {
    ir::ClassProperty const *declaration;
    checker::ObjectType const *owner;
    util::StringView name;
    checker::Type const *storage;
    checker::Type const *declared;
    bool isStatic;
    bool definite;
    bool readonly;

    static FieldLayout From(ir::ClassProperty const *slot);
    bool Matches(varbinder::Variable const *variable) const;
};

struct Field {
    // Checked static reads request an initialization check unless the use
    // already performs it. Unboxing drops checks on primitive storage.
    enum class ReadCheck { NONE, STATIC_INITIALIZATION, DEFINITE_ASSIGNMENT };

    // Absent only for a static slot. The binding identifies its defining owner.
    Value const *receiver;
    varbinder::LocalVariable const *variable;
    // A direct read of the declared field follows its storage through
    // unboxing. An applied receiver may supply a distinct use-site type.
    checker::Type const *type {};
    ReadCheck readCheck {ReadCheck::NONE};
    bool checkInitialization {};
    ReferenceGuard const *guard {};
    FieldLayout const *layout {};

    ReadCheck RequiredCheck(checker::TypeRelation *relation) const;
    checker::Type const *ReadCarrier() const;
};

checker::Type const *ArrayElementType(checker::Checker const *checker, checker::Type const *array);

// The fill expression is evaluated once, before allocation, even for
// zero elements. No fill means the storage keeps its default values.
struct ArrayAllocation {
    // Internal storage allocation can leave reference slots uninitialized
    // while the following operations populate the result.
    enum class Kind { CONSTRUCT, RAW };

    checker::Type const *type;
    Value const *length;
    Value const *fill;
    Kind kind {Kind::CONSTRUCT};
};

struct ArrayLiteral {
    checker::Type const *type;
    ArenaVector<Value const *> elements;
};

struct ArrayRead {
    ReferenceGuard const *guard {};
    bool checkUndefined {};
};

struct ArrayAccess {
    struct Length {};

    struct Element {
        Value const *index;
        ArrayRead checks {};
    };

    // Visit receiver, index and value in order, then store and yield the
    // converted input. A checked BigInt assignment supplies an explicit copy.
    struct Store {
        Value const *index;
        Value const *value;
    };

    Value const *receiver;
    checker::Type const *arrayType;
    checker::Type const *type;
    std::variant<Length, Element, Store> operation;

    static bool IsIndexType(checker::Type const *type);
};

// Evaluate the source once and construct fresh storage. The element binding
// is local to the conversion executed after each checked read.
struct ArrayCopy {
    struct Calls {
        CallSite length;
        CallSite element;
    };

    Value const *input;
    checker::Type const *type;
    varbinder::LocalVariable *element;
    Value const *converted;
    // Only copies from an indexed object need virtual length and element calls.
    Calls const *calls {};
    // A fixed array may have a wider runtime element descriptor.
    ArrayRead checks {};
};

struct Arithmetic {
    lexer::TokenType op;
    Value const *left;
    Value const *right;
    checker::Type const *type;

    static lexer::TokenType UpdateOperator(lexer::TokenType op);
    static bool Supports(lexer::TokenType op, checker::Type const *type);
};

// Interpolation converts each part immediately. In a chain of additions
// the first pair is evaluated before either operand is converted.
enum class StringOperation : uint8_t { INTERPOLATION, ADDITION };

struct StringConcat {
    ArenaVector<Value const *> parts;
    checker::Type const *type;
    StringOperation operation;
    Span<bool const> objectReceivers {};
};

struct InstanceOf {
    Value const *operand;
    checker::Type const *target;
    checker::Type const *type;
    checker::InstanceofCheck const *check {};
};

struct TypeOf {
    Value const *operand;
    checker::Type const *type;
};

struct Unary {
    lexer::TokenType op;
    Value const *operand;
    checker::Type const *type;

    static bool Supports(lexer::TokenType op, checker::Type const *type);
};

struct StringConversion {
    Value const *operand;
    checker::Type const *parameter;
    checker::Type const *type;
    bool objectReceiver {};
};

struct Await {
    Value const *operand;
    checker::Type const *type;
    ReferenceGuard const *guard {};
};

struct NonNull {
    Value const *operand;
    checker::Type const *type;
    checker::NullishDomain domain {};
};

struct Cast {
    // Source assertions use the emitted operand type. Other casts also
    // represent required checks at erased or otherwise unchecked boundaries.
    enum class Mode { REQUIRED, SOURCE_ASSERTION };

    Value const *operand;
    checker::Type const *type;
    Mode mode {Mode::REQUIRED};
    ReferenceGuard const *guard {};
};

// The receiver, if any, is the first input. Inputs are evaluated once in order.
// Absent trailing optional slots supply undefined. A rest slot already has its container.
struct Call {
    CallSite site;
    ArenaVector<Value const *> inputs;
    bool primitiveCast {};
};

std::string_view BigIntOperator(lexer::TokenType op);

struct BigIntToDouble {
    Value const *operand;
    checker::Type const *type;
};

struct Comparison {
    lexer::TokenType op;
    Value const *left;
    Value const *right;
    checker::Type const *type;

    static bool Supports(lexer::TokenType op, checker::Type const *type);
    static bool IsOrdered(lexer::TokenType op);
};

struct Condition {
    enum class Kind { TRUTHY, IS_NOT_NULLISH };

    struct Predicate {
        Kind kind;
        Value const *operand;
        checker::NullishDomain domain {};
    };

    struct Logical {
        enum class Op { AND, OR };
        Op op;
        Condition const *left;
        Condition const *right;
    };

    ir::AstNode const *origin;
    std::variant<Predicate, Comparison, Logical> operation;
    bool negated {};

    bool NeverCompletes() const;
};

struct Conditional {
    Condition condition;
    Value const *consequent;
    Value const *alternate;
    checker::Type const *type;
};

struct Evaluate {
    Value const *value;
    // Without a destination the value is still evaluated, including any
    // runtime check at the read or call that produced it.
    // A local destination introduces the binding. Generated locals have
    // the same identity and lifetime rules without a source declaration.
    // Keep an uncommon field destination out of every Statement.
    std::variant<std::monostate, varbinder::LocalVariable *, Field const *> destination {};

    static Evaluate StoreField(ArenaAllocator *allocator, Value const *input, Field const &field)
    {
        return {input, allocator->New<Field>(field)};
    }

    Field const *FieldDestination() const
    {
        auto *slot = std::get_if<Field const *>(&destination);
        return slot == nullptr ? nullptr : *slot;
    }
};

struct FinalizerPath {
    FinalizerPath const *outer;
};

struct Return {
    Return(ir::AstNode const *source, Value const *operand) : origin(source), value(operand) {}

    ir::AstNode const *origin;
    Value const *value;

    FinalizerPath const *ReplacedOn() const
    {
        return replacedOn_;
    }

private:
    friend struct compiler::BodyBuilder;
    // The checker can prove replacement for just one path through a
    // conditional finalizer. Only checked construction can record that fact.
    FinalizerPath const *replacedOn_ {};
};

struct Throw {
    ir::AstNode const *origin;
    Value const *value;
};

struct InitializeField {
    ir::ClassProperty *field;
    Value const *value;  // Lowering fills in any default that requires a store.
    FieldLayout const *layout {};
    bool hasInitializer {value != nullptr};
};

struct Block;
struct If;
struct Labelled;
struct Loop;
struct Switch;
struct Try;

// One arena identity per region, shared by its checked and physical forms.
// Synthetic regions can have identical source locations.
struct JumpTarget final {};

struct Jump {
    enum class Kind { BREAK, CONTINUE };
    ir::AstNode const *origin;
    JumpTarget const *target;
    Kind kind;
};

using Statement = std::variant<Evaluate, Return, Throw, InitializeField, Block const *, If const *, Labelled const *,
                               Loop const *, Switch const *, Try const *, Jump>;

bool FallsThrough(Statement const &statement);

struct Block {
    // Generated regions can introduce temporaries without entering a source scope.
    varbinder::Scope *scope;
    ArenaVector<Statement> statements;

    bool FallsThrough() const;
};

// The block evaluates the operands in order and owns the temporary locals.
// Its result is evaluated only along the normal continuation.
struct Sequence {
    explicit Sequence(ArenaAllocator *allocator, varbinder::Scope *scope = nullptr)
        : code {scope, ArenaVector<Statement>(allocator->Adapter())}
    {
    }

    Block code;
    Value const *result {};
};

// Retain the checked inputs in the scope that will evaluate them.
struct ObjectLiteral {
    struct Property {
        util::StringView name;
        Value const *input;
        ir::AstNode const *origin;
        checker::Type const *view;
        // An absent target is a member of the implementation being generated.
        std::variant<std::monostate, varbinder::LocalVariable const *, checker::Signature const *> target;
    };
    // Capture the storage itself so sibling closures and methods share writes.
    struct Capture {
        util::StringView name;
        // Implicit inputs have no source variable and follow the named captures.
        varbinder::Variable *source;
        varbinder::LocalVariable const *storage;
        checker::Signature const *getter;
        checker::Signature const *setter;
    };
    // A delegate is a constructor input evaluated at its property position.
    // The method reads the saved function on every invocation.
    struct Delegate {
        util::StringView field;
        checker::ArrowType *type;
        ir::Expression *origin;
    };
    struct Method {
        util::StringView name;
        std::variant<ir::ScriptFunction *, Delegate> implementation;
    };
    struct Methods {
        ir::ObjectExpression const *syntax;
        varbinder::Scope *scope;
        ArenaVector<Method> members;
        ArenaVector<Capture> captures;
    };
    checker::ObjectType const *type;
    varbinder::Scope *scope;
    ArenaVector<Property> properties;
    Methods const *methods;
};

// A checked arrow remains at its evaluation point while compiling the group.
// Unboxing uses the generated constructor at this evaluation point.
struct ClosureAllocation {
    checker::Type const *type;
};

struct Value {
private:
    friend class ValueBuilder;

    // A value and its concrete operation occupy one allocation. Only Storage<Op>
    // can construct the corresponding tag. The variant keeps visitors exhaustive.
    template <class Op>
    struct Storage;

    template <class Op>
    struct Tag {
    };

    template <class... Ops>
    using Kinds = std::variant<Tag<Ops>...>;

    template <class... Cases>
    struct Visitor : Cases... {
        using Cases::operator()...;
    };

    using Kind = Kinds<LocalRead, LocalWrite, Field, ArrayAllocation, ArrayLiteral, ArrayAccess, ArrayCopy, Constant,
                       DefaultValue, UninitializedReference, Trap, Arithmetic, Unary, BigIntToDouble, InstanceOf,
                       TypeOf, StringConversion, Await, NonNull, Cast, Call, Conditional, Sequence, ObjectLiteral,
                       ClosureAllocation, StringConcat>;

    Value(ir::AstNode const *node, Kind kind, checker::Type const *type) : origin(node), kind_(kind), type_(type) {}

    template <class Op>
    Op const &Payload(Tag<Op>) const
    {
        return static_cast<Storage<Op> const *>(this)->operation;
    }

public:
    NO_COPY_SEMANTIC(Value);
    NO_MOVE_SEMANTIC(Value);

    ir::AstNode const *const origin;

    template <class Op>
    bool Is() const
    {
        return std::holds_alternative<Tag<Op>>(kind_);
    }

    template <class Op>
    Op const *GetIf() const
    {
        return Is<Op>() ? &Payload(Tag<Op> {}) : nullptr;
    }

    template <class Op>
    Op const &As() const
    {
        return Payload(std::get<Tag<Op>>(kind_));
    }

    template <class... Cases>
    decltype(auto) Visit(Cases... cases) const
    {
        auto visitor = Visitor<Cases...> {std::move(cases)...};
        return std::visit([&](auto tag) -> decltype(auto) { return visitor(Payload(tag)); }, kind_);
    }

    checker::Type const *Type() const
    {
        return type_;
    }

private:
    Kind const kind_;
    // Keep the checked type when unboxing later changes a binding's storage.
    EPtr<checker::Type const> const type_;
};

template <class Op>
struct Value::Storage final : Value {
    template <class Input>
    Storage(ir::AstNode const *node, checker::Type const *type, Input &&input)
        : Value(node, Tag<Op> {}, type), operation(std::forward<Input>(input))
    {
    }

    Op const operation;
};

// A delegated this() initializes the fields in its target constructor.
// An explicit super() initializes them at the next statement boundary.
struct ConstructorPlan {
    checker::Signature const *implicitBase;
    std::optional<size_t> fieldIndex;
};

ConstructorPlan PlanConstructor(checker::Checker const *checker, ir::ScriptFunction const *function,
                                ir::BlockStatement const *body);

// Source order shared by typed construction and the remaining AST initializer path.
struct StaticInitializerPlan {
    std::vector<ir::ClassProperty *> fields;
    size_t blockIndex;
};

StaticInitializerPlan PlanStaticInitializer(ir::ScriptFunction const *function);

struct Labelled {
    ir::AstNode const *origin;
    JumpTarget const *target;
    Block body;
    bool hasBreak {};
};

struct If {
    Condition condition;
    Block consequent;
    Block alternate;
};

struct Switch {
    struct Case {
        ir::AstNode const *origin;
        // A miss continues the search. An absent test denotes default.
        std::optional<Condition> miss;
        Block body;
    };

    ir::AstNode const *origin;
    JumpTarget const *target;
    varbinder::Scope *scope;
    Evaluate discriminant;
    ArenaVector<Case> cases;
    bool exhaustive;
    bool hasBreak {};

    bool FallsThrough() const;
};

struct Try {
    struct Catch {
        ir::AstNode const *origin;
        varbinder::LocalVariable *binding;
        checker::Type const *type;
        Block body;
    };

    ir::AstNode const *origin;
    Block body;
    ArenaVector<Catch> handlers;
    std::optional<Block> finalizer;
    FinalizerPath const *path {};

    bool FallsThrough() const;
};

struct Loop {
    enum class Test { BEFORE_BODY, AFTER_BODY };
    ir::AstNode const *origin;
    JumpTarget const *target;
    Test test;
    std::optional<Condition> condition;
    Block body;
    Value const *update;
    bool hasBreak {};

    bool FallsThrough() const
    {
        return hasBreak || (condition && !condition->NeverCompletes());
    }
};

// The source stays outside AST lowering while its operations are lowered here.
struct Body {
private:
    struct Entry {
        checker::Signature const *signature {};
        util::StringView name {};
        bool uninhabited {};
    };

public:
    Body(ir::BlockStatement *syntax, Block block) : source(syntax), code(std::move(block)) {}
    Body(ir::BlockStatement *syntax, Block block, Entry entry) : source(syntax), code(std::move(block)), entry_(entry)
    {
    }

    NO_COPY_SEMANTIC(Body);
    NO_MOVE_SEMANTIC(Body);

    // Declarations generated with typed code have no source body to restore.
    ir::BlockStatement *const source;
    Block const code;

    static Body const *Create(public_lib::Context *context, ir::ScriptFunction *function, Block &&code);
    static bool Publish(public_lib::Context *context, ir::ScriptFunction *function, Block &&code);
    bool MatchesEntry(public_lib::Context const *context, ir::ScriptFunction const *function) const;
    bool HasImpossibleEntry() const
    {
        return entry_.uninhabited;
    }

private:
    Entry const entry_ {};
};

void ResolveAllocation(public_lib::Context *context, Value const &allocation, Value const *implementation);
bool HasUninhabitedParameter(checker::TypeRelation *relation, checker::Signature const *signature);
void InstallBody(public_lib::Context *context, ir::ScriptFunction *function, Body const *body);

inline void InstallBody(public_lib::Context *context, ir::ScriptFunction *function, Block &&code)
{
    InstallBody(context, function, Body::Create(context, function, std::move(code)));
}

bool VerifyBody(checker::TypeRelation *relation, ir::ScriptFunction const *function, Block const &code);

inline bool VerifyBody(checker::TypeRelation *relation, ir::ScriptFunction const *function, Body const &body)
{
    return VerifyBody(relation, function, body.code);
}

}  // namespace ark::es2panda::tir

#endif
