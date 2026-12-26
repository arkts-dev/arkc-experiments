/*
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

#include "memo.h"

#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/scopeContext.h"
#include "checker/signatureMatch.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/signature.h"
#include "checker/types/type.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/defaultParametersLowering.h"
#include "compiler/tir/build.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/functionType.h"
#include "ir/ets/module.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/resolvedImportDeclaration.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/module/importSpecifier.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/typeNode.h"
#include "parser/parser.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/helpers.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <array>
#include <memory>
#include <openssl/sha.h>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

using namespace ark::es2panda;
using checker::Type;
namespace memo {

namespace {
constexpr size_t PREFIX_SIZE = 2;

template <class Node>
bool Has(Node const *node, std::string_view name)
{
    if (!node->HasAnnotations()) {
        return false;
    }
    for (auto *usage : node->Annotations()) {
        auto *id = usage->GetBaseName();
        auto *binding = id == nullptr ? nullptr : id->Variable();
        auto *decl = binding == nullptr ? nullptr : binding->Declaration()->Node();
        if (decl == nullptr || !decl->IsAnnotationDeclaration() || decl->Program() == nullptr) {
            continue;
        }
        auto origin = decl->Program()->ModuleName();
        auto label = decl->AsAnnotationDeclaration()->GetBaseName()->Name().Mutf8();
        if (label == "Builder" && name == "memo" && origin.find("arkui.") == 0) {
            return true;
        }
        if (origin != "arkui.incremental.runtime.annotations" && origin != "@koalaui.runtime") {
            continue;
        }
        if (label == name || (label == "Memo" && name == "memo") ||
            (label == "MemoIntrinsic" && name == "memo_intrinsic") ||
            (label == "MemoEntry" && name == "memo_entry") || (label == "MemoStable" && name == "memo_stable") ||
            (label == "MemoSkip" && name == "memo_skip") || (label == "MemoWrap" && name == "memo_wrap")) {
            return true;
        }
    }
    return false;
}

template <class Node>
bool Annotated(Node const *node)
{
    return Has(node, "memo") || Has(node, "memo_intrinsic");
}

// An annotation on a parameter or field applies to its outer callback only.
// The optional union and the local created for a default preserve that contract.
bool IsMemo(ir::AstNode const *node)
{
    auto *parent = node->Parent();
    if (node->IsScriptFunction()) {
        auto *function = node->AsScriptFunction();
        // Accessors keep their ordinary ABI. Their annotation describes the
        // callback returned by the getter or accepted by the setter.
        return !function->IsGetterOrSetter() &&
               (Annotated(function) || (parent != nullptr && parent->IsArrowFunctionExpression() &&
                                        Annotated(parent->AsArrowFunctionExpression())));
    }
    if (!node->IsFunctionType() && !node->IsTypeReference()) {
        return false;
    }
    if (node->IsFunctionType() ? Annotated(node->AsFunctionType()) : Annotated(node->AsTypeReference())) {
        return true;
    }
    while (parent != nullptr && (parent->IsIdentifier() || parent->IsUnionType() || parent->IsVariableDeclarator())) {
        parent = parent->Parent();
    }
    if (parent == nullptr) {
        return false;
    }
    if (auto *original = compiler::ParameterForDefaultInitializer(parent)) {
        parent = original;
    }
    if (parent->IsParameterExpression()) {
        if (Annotated(parent->AsParameterExpression())) {
            return true;
        }
        auto *owner = parent->Parent();
        return owner != nullptr && owner->IsScriptFunction() && owner->AsScriptFunction()->IsSetter() &&
               Annotated(owner->AsScriptFunction());
    }
    return (parent->IsScriptFunction() && parent->AsScriptFunction()->IsGetter() &&
            Annotated(parent->AsScriptFunction())) ||
           (parent->IsClassProperty() && Annotated(parent->AsClassProperty())) ||
           (parent->IsTSTypeAliasDeclaration() && Annotated(parent->AsTSTypeAliasDeclaration())) ||
           (parent->IsVariableDeclaration() && Annotated(parent->AsVariableDeclaration()));
}

const checker::CallableKind MEMO {"memo", PREFIX_SIZE, IsMemo};

bool Skip(parser::Program const *program)
{
    auto name = program->ModuleName();
    if (name.empty()) {
        return true;
    }
    for (auto prefix : {"@koalaui/compat", "@koalaui.compat", "@koalaui/common", "@koalaui.common",
                        "@koalaui/harness", "@koalaui.harness", "@koalaui/runtime", "@koalaui.runtime",
                        "arkui.incremental.runtime", "arkui.stateManagement.internals",
                        "arkui.stateManagement.index", "arkui.stateManagement.runtime"}) {
        if (name.find(prefix) == 0) {
            return true;
        }
    }
    return false;
}

void ImportState(public_lib::Context *ctx, parser::Program *program, std::string_view module)
{
    auto *allocator = ctx->Allocator();
    ArenaVector<ir::AstNode *> specifiers(allocator->Adapter());
    for (auto name : {"__memo_context_type", "__memo_id_type"}) {
        auto *local = ctx->AllocNode<ir::Identifier>(util::StringView(name), allocator);
        auto *external = ctx->AllocNode<ir::Identifier>(util::StringView(name), allocator);
        specifiers.push_back(ctx->AllocNode<ir::ImportSpecifier>(external, local));
    }
    auto path = util::UString(module, allocator).View();
    auto *source = ctx->AllocNode<ir::StringLiteral>(path);
    source->SetRange(program->Ast()->Range());
    auto *declaration = ctx->parser->BuildImportDeclaration(ir::ImportKinds::ALL, std::move(specifiers), source, program);
    declaration->SetParent(program->Ast());
    declaration->SetRange(source->Range());
    auto &statements = program->Ast()->StatementsForUpdates();
    statements.insert(statements.begin(), declaration);
}

// The runtime uses the first 28 bits of this digest as a positional ID.
// The counter is shared across files in a driver invocation.
class Positions {
public:
    explicit Positions(parser::Program const *program) : file_(program->FileNameWithExtension().Utf8()) {}

    int32_t Next(std::string_view name = {}) const
    {
        static thread_local uint32_t counter = 0;
        std::string key = "memo call uniqid" + file_;
        key.append(name);
        auto index = counter++;
        for (size_t i = 0; i < sizeof(index); ++i) {
            key.push_back(static_cast<char>(index & 0xffU));
            index >>= 8U;
        }
        std::array<unsigned char, SHA_DIGEST_LENGTH> digest {};
        SHA1(reinterpret_cast<unsigned char const *>(key.data()), key.size(), digest.data());
        return (digest[0] << 20U) | (digest[1] << 12U) | (digest[2] << 4U) | (digest[3] >> 4U);
    }

private:
    std::string file_;
};

static checker::Signature const *InstanceMethod(checker::Checker *checker, Type *owner, util::StringView name,
                                                bool getter = false)
{
    if (!owner->IsObjectType()) {
        return nullptr;
    }
    auto *member = owner->AsObjectType()->GetOwnProperty(checker, checker::PropertyType::INSTANCE_METHOD, name);
    if (member == nullptr) {
        return nullptr;
    }
    // A property read returns the getter's result. The generated call needs
    // the applied getter signature itself.
    if (member->TsType() == nullptr) {
        checker->GetTypeOfVariable(member);
    }
    auto *type = member->TsType();
    if (type == nullptr || !type->IsMethodType()) {
        return nullptr;
    }
    if (getter) {
        return checker::ResolveOrdinaryGetter(checker, type->AsMethodType(), member->Declaration()->Node()->Start());
    }
    auto const &methods = type->AsMethodType()->CallSignatures();
    if (methods.size() != 1 || methods.front()->HasSignatureFlag(checker::SignatureFlags::GETTER)) {
        return nullptr;
    }
    return methods.front();
}

static tir::Value const *AddPosition(tir::ValueBuilder const &values, varbinder::LocalVariable *key, int32_t position)
{
    return values.CreateAdd(values.CreateRead(key), values.CreateInt32(position));
}

// A checked method and its type arguments live in the compilation's type
// domain. Reuse an application only for those exact immutable inputs.
struct Runtime {
    using Applications = std::unordered_map<Type const *, checker::Signature const *>;
    std::unordered_map<checker::Signature const *, Applications> methods;

    checker::Signature const *Apply(checker::Checker *checker, Type *owner, util::StringView name, Type *type)
    {
        auto *method = InstanceMethod(checker, owner, name);
        if (method == nullptr || method->TypeParams().size() != 1 || type->IsVoidType() || type->IsNeverType()) {
            return nullptr;
        }
        auto &applied = methods[method];
        if (auto it = applied.find(type); it != applied.end()) {
            return it->second;
        }
        auto *parameter = method->TypeParams().front()->AsTypeParameter();
        if (!checker->Relation()->IsSubtypeOf(type, parameter->GetConstraintType())) {
            return nullptr;
        }
        checker::Substitution substitution {{parameter, type}};
        auto *target = method->ApplyTypeArguments(checker->Relation(), &substitution);
        applied.emplace(type, target);
        return target;
    }
};

// Each frame owns a fixed set of slots. Reuse an existing lambda or create
// it on the first execution of that argument, even in a conditional branch.
struct MemoFrame {
    Type *contextType {};
    int32_t position {};
    bool cached {};
    std::vector<bool> tracked;
    int32_t count {};
    varbinder::LocalVariable *receiver {};
    Type *element {};

    varbinder::LocalVariable *Open(compiler::FunctionBody const &body, Type *owner, tir::Value const *frame)
    {
        auto *checker = body.ctx->GetChecker();
        auto *getter = InstanceMethod(checker, owner, "lambdas", true);
        if (getter == nullptr) {
            return nullptr;
        }
        auto *type = checker->GetNonNullishType(getter->ReturnType());
        auto *slots = body.values.CreateVirtualCall(getter, frame);
        auto *value = body.values.CreateCast(slots, type);
        if (value == nullptr || !type->IsArrayType() || type->HasTypeFlag(checker::TypeFlag::READONLY)) {
            return nullptr;
        }
        auto *slot = type->AsArrayType()->ElementType();
        if (!checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), slot) ||
            !checker->Relation()->IsSubtypeOf(checker->GlobalObjectType(), slot)) {
            return nullptr;
        }
        element = checker->GetNonNullishType(slot);
        return body.Bind(value);
    }

    tir::Value const *Load(tir::ValueBuilder const &values, varbinder::LocalVariable *array, int32_t slot,
                           tir::Value const *create, Type *type) const
    {
        auto *slots = values.CreateRead(array);
        auto *index = values.CreateInt32(slot);
        auto *hit = values.CreateElement(slots, index);
        auto *miss = values.CreateElement(slots, index, create);
        auto *cached = values.CreateCoalesce(array->GetScope(), hit, miss, element);
        return values.CreateCast(cached, type);
    }
};

static bool Memoize(compiler::FunctionBody const &body, MemoFrame &cache, Runtime &runtime)
{
    auto *checker = body.ctx->GetChecker();
    if (body.leading.Size() != PREFIX_SIZE) {
        return false;
    }
    auto *context = body.leading[0];
    auto *scope = runtime.Apply(checker, context->TsType(), "scope", checker->MaybeBoxType(body.result));
    if (scope == nullptr) {
        return false;
    }
    auto *owner = scope->ReturnType();
    auto *unchanged = InstanceMethod(checker, owner, "unchanged", true);
    auto *cached = InstanceMethod(checker, owner, "cached", true);
    auto *recache = InstanceMethod(checker, owner, "recache");
    if (unchanged == nullptr || cached == nullptr || recache == nullptr) {
        return false;
    }
    auto const &values = body.values;
    auto *id = AddPosition(values, body.leading[1], cache.position);
    if (cache.tracked.size() != body.parameters.Size()) {
        return false;
    }
    auto count = std::count(cache.tracked.begin(), cache.tracked.end(), true) + (cache.receiver != nullptr);
    std::array args {id, values.CreateInt32(static_cast<int32_t>(count)), values.CreateInt32(cache.count)};
    auto *open = values.CreateVirtualCall(scope, values.CreateRead(context), {args.data(), args.size()});
    if (open == nullptr) {
        return false;
    }
    auto *frame = values.CreateRead(body.Bind(open));
    std::vector<compiler::LocalBinding> reads;
    reads.reserve(body.parameters.Size());
    // State slots are dense. A skipped parameter keeps its invocation
    // value and contributes neither a dependency nor a slot.
    int32_t index = 0;
    auto track = [&](compiler::LocalBinding input) -> compiler::LocalBinding {
        auto *method = runtime.Apply(checker, owner, "param", input.Type());
        if (method == nullptr) {
            return {};
        }
        auto *getter = InstanceMethod(checker, method->ReturnType(), "value", true);
        std::array inputs {values.CreateInt32(index++), input.Read(values)};
        auto *state = values.CreateVirtualCall(method, frame, {inputs.data(), inputs.size()});
        return getter == nullptr || state == nullptr ? compiler::LocalBinding {} :
                                                       compiler::LocalBinding {body.Bind(state), getter};
    };
    if (cache.receiver != nullptr && !body.BindReceiver(track({cache.receiver}))) {
        return false;
    }
    for (auto const &parameter : body.parameters) {
        auto read = cache.tracked[reads.size()] ? track(parameter.input) : parameter.input;
        if (read.slot == nullptr) {
            return false;
        }
        reads.push_back(read);
    }
    std::array<varbinder::LocalVariable *, PREFIX_SIZE + 1U> inputs {context, body.leading[1]};
    if (cache.count != 0) {
        inputs[PREFIX_SIZE] = cache.Open(body, owner, frame);
        if (inputs[PREFIX_SIZE] == nullptr) {
            return false;
        }
    }
    if (!body.ReturnIf(values.CreateVirtualCall(unchanged, frame), values.CreateVirtualCall(cached, frame))) {
        return false;
    }
    // A reassigned argument keeps invocation-local storage. Subscribe to its
    // initial value on a cache miss, before the first possible assignment.
    for (size_t i = 0; i < reads.size(); ++i) {
        if (body.parameters[i].written && cache.tracked[i]) {
            if (!body.Evaluate(reads[i].Read(values))) {
                return false;
            }
            reads[i] = body.parameters[i].input;
        }
    }
    return body.EmitSource({reads.data(), reads.size()},
                           [&](auto *value) {
                               return value == nullptr ? values.CreateVirtualCall(recache, frame)
                                                       : values.CreateVirtualCall(recache, frame, {&value, 1});
                           },
                           {inputs.data(), cache.count == 0 ? PREFIX_SIZE : inputs.size()});
}

static Type *MemoContext(public_lib::Context *ctx, parser::Program *program)
{
    auto *checker = ctx->GetChecker();
    varbinder::GlobalScopeContext global(checker->Binder(), program);
    checker::ScopeContext scope(checker, program->GlobalScope());
    auto getType = [&](util::StringView name) -> Type * {
        auto *binding = program->GlobalScope()->FindLocal(name, varbinder::ResolveBindingOptions::ALL);
        if (binding == nullptr) {
            return nullptr;
        }
        auto *type = checker->GetTypeOfVariable(binding);
        return type != nullptr && type->IsTypeAliasType() ? type->AsTypeAliasType()->GetTargetType() : type;
    };
    auto *key = getType("__memo_id_type");
    auto *context = getType("__memo_context_type");
    return key != nullptr && checker->MaybeUnboxType(key) == checker->GlobalIntType() && context != nullptr &&
                   context->IsReferenceType()
               ? context
               : nullptr;
}

using Transforms = compiler::BodyTransforms;
using Frame = std::shared_ptr<MemoFrame>;

bool Track(ir::ParameterExpression const *param, bool last, bool trackContent)
{
    return !Has(param, "memo_skip") && (trackContent || !last || param->Ident()->Name() != "content");
}

bool IsInternal(checker::Signature const *signature)
{
    if (!signature->HasFunction() || signature->Function()->Scope() == nullptr || signature->Owner() == nullptr) {
        return false;
    }
    auto *owner = signature->Function()->Scope()->DeclaringProgram();
    if (owner == nullptr || owner->ModuleName() != "arkui.incremental.runtime.internals" ||
        owner->GlobalClass() != signature->Owner()->GetDeclNode()) {
        return false;
    }
    auto name = signature->Function()->Id()->Name();
    return name == "__key" || name == "__id" || name == "__context";
}

bool WrapCompute(public_lib::Context *ctx, Runtime &runtime, Transforms &transforms, Frame const &frame,
                 ir::Expression *source, int32_t position)
{
    auto *type = source->TsType();
    auto *checker = ctx->GetChecker();
    auto *compute = runtime.Apply(checker, frame->contextType, "compute", type);
    if (compute == nullptr || compute->MinArgCount() > 2 || compute->ArgCount() < 2 ||
        !compute->Params()[1]->TsType()->IsArrowType() ||
        !checker->Relation()->IsIdenticalTo(type, compute->ReturnType())) {
        return false;
    }
    auto *factory = compute->Params()[1]->TsType()->AsArrowType();
    auto wrap = [=](Transforms::Inputs inputs, auto *create) -> tir::Value const * {
        if (inputs.Size() < PREFIX_SIZE) {
            return nullptr;
        }
        tir::ValueBuilder values(ctx, source);
        auto *id = AddPosition(values, inputs[1], position);
        std::array args {id, values.CreateCast(create, factory)};
        return values.CreateVirtualCall(compute, values.CreateRead(inputs[0]), {args.data(), args.size()});
    };
    return transforms.arguments.emplace(source, Transforms::Argument {wrap, factory}).second;
}

struct Module {
    public_lib::Context *ctx;
    Transforms &transforms;
    std::shared_ptr<Runtime> runtime;
    Type *state;
    bool trackContent;
    Positions positions;
    std::unordered_map<ir::ScriptFunction const *, Frame> frames {};
    std::vector<Frame> cached {};

    bool Entry(ir::ScriptFunction const *fn)
    {
        auto *checker = ctx->GetChecker();
        if (fn->Signature()->Kind() != nullptr) {
            checker->LogTypeError("A memo entry cannot also take implicit arguments", fn->Start());
            return false;
        }
        varbinder::LocalVariable *context = nullptr;
        varbinder::LocalVariable *id = nullptr;
        for (auto *param : fn->Params()) {
            auto *variable = param->AsParameterExpression()->Variable()->AsLocalVariable();
            if (variable->Name() == "__memo_context") {
                context = variable;
            } else if (variable->Name() == "__memo_id") {
                id = variable;
            }
        }
        auto *relation = checker->Relation();
        if (context == nullptr || !relation->IsSubtypeOf(context->TsType(), state)) {
            checker->LogTypeError("A memo entry requires __memo_context of type __memo_context_type", fn->Start());
            return false;
        }
        if (id == nullptr || !checker->MaybeUnboxType(id->TsType())->IsIntType()) {
            checker->LogTypeError("A memo entry requires __memo_id of type int", fn->Start());
            return false;
        }
        transforms.explicitInputs[fn] = {context, id};
        return true;
    }

    bool Function(ir::ScriptFunction const *fn)
    {
        if (fn->Signature() == nullptr || fn->Body() == nullptr) {
            return true;
        }
        bool entry = Has(fn, "memo_entry");
        if (!entry && fn->Signature()->Kind() != &MEMO) {
            return true;
        }
        if (state == nullptr) {
            ctx->GetChecker()->LogTypeError("Missing memo context or ID type", fn->Start());
            return false;
        }
        if (entry && !Entry(fn)) {
            return false;
        }
        auto frame = std::make_shared<MemoFrame>();
        frames.emplace(fn, frame);
        frame->contextType = state;
        if (entry || Has(fn, "memo_intrinsic")) {
            transforms.bodies.emplace(
                fn, [](auto const &body) { return body.leading.Size() == PREFIX_SIZE && body.EmitSource(); });
            return true;
        }

        if (!fn->IsArrow() && !fn->HasReceiver()) {
            auto *owner = util::Helpers::GetContainingClassDefinition(fn);
            if (owner != nullptr && !Has(owner, "memo_stable")) {
                frame->receiver = compiler::LexicalReceiver(fn);
            }
        }
        for (auto *param : fn->Params()) {
            frame->tracked.push_back(Track(param->AsParameterExpression(), param == fn->Params().back(), trackContent));
        }
        auto *signature = fn->Signature();
        frame->tracked.resize(signature->ArgCount() + static_cast<size_t>(signature->HasRestParameter()), true);
        frame->cached = true;
        cached.push_back(frame);
        transforms.bodies.emplace(
            fn, [frame, runtime = runtime](auto const &body) { return Memoize(body, *frame, *runtime); });
        return true;
    }

    Frame Enclosing(ir::CallExpression const *call)
    {
        // The enclosing call has already registered its lazy arguments in
        // preorder. Only thunks that use the hidden inputs must capture them.
        for (ir::AstNode const *node = call; node != nullptr; node = node->Parent()) {
            if (transforms.IsThunk(node)) {
                transforms.capturesInputs.insert(node);
            }
            if (!node->IsScriptFunction()) {
                continue;
            }
            auto *fn = node->AsScriptFunction();
            if (auto it = frames.find(fn); it != frames.end()) {
                return it->second;
            }
            if (!fn->IsArrow()) {
                break;
            }
            transforms.capturesInputs.insert(fn);
        }
        ctx->GetChecker()->LogTypeError("A memo call requires an enclosing memo function or entry", call->Start());
        return nullptr;
    }

    bool Arguments(ir::CallExpression *call, checker::Signature const *target, Frame const &frame)
    {
        std::vector<ir::Expression *> wrapped;
        auto consider = [&](ir::Expression *arg, size_t index) {
            auto *decl = index < target->ArgCount() ? target->Params()[index]->Declaration()->Node() : nullptr;
            auto *param = decl != nullptr && decl->IsParameterExpression() ? decl->AsParameterExpression() : nullptr;
            if (param != nullptr && !Track(param, index + 1U == target->ArgCount(), trackContent)) {
                return;
            }
            auto *value = arg->IsTSAsExpression() ? arg->AsTSAsExpression()->Expr() : arg;
            if (value->IsArrowFunctionExpression() || value->IsObjectExpression() ||
                (param != nullptr && Has(param, "memo_wrap"))) {
                wrapped.push_back(arg);
            }
        };
        size_t index = ir::GetExtensionReceiver(call) != nullptr || call->Factory() != nullptr ? 1U : 0U;
        for (auto *arg : call->Arguments()) {
            consider(arg, index++);
        }
        if (auto *trailing = call->TrailingLambda()) {
            consider(trailing, target->ArgCount() - 1U);
        }
        frame->count += static_cast<int32_t>(wrapped.size());
        auto slot = frame->count;
        for (auto *arg : wrapped) {
            --slot;
            if (arg->IsArrowFunctionExpression() && frame->cached) {
                auto wrap = [context = ctx, frame, slot, arg](Transforms::Inputs inputs, auto *create) {
                    return inputs.Size() <= PREFIX_SIZE
                               ? nullptr
                               : frame->Load({context, arg}, inputs[PREFIX_SIZE], slot, create, arg->TsType());
                };
                transforms.arguments.emplace(arg, Transforms::Argument {wrap});
            } else if (!WrapCompute(ctx, *runtime, transforms, frame, arg, positions.Next())) {
                return false;
            }
        }
        return true;
    }

    bool Run(parser::Program *program)
    {
        bool valid = true;
        std::vector<ir::CallExpression *> intrinsics;
        std::vector<std::pair<ir::CallExpression *, checker::Signature const *>> calls;
        program->Ast()->IterateRecursively([&](ir::AstNode *node) {
            if (node->IsScriptFunction()) {
                valid &= Function(node->AsScriptFunction());
            } else if (node->IsCallExpression()) {
                auto *call = node->AsCallExpression();
                if (call->Signature() != nullptr && IsInternal(call->Signature())) {
                    intrinsics.push_back(call);
                }
                auto *target = call->ArrowView() != nullptr ? call->ArrowView()->ArrowSignature() : call->Signature();
                if (target != nullptr && target->Kind() == &MEMO) {
                    calls.emplace_back(call, target);
                }
            }
        });
        if (!valid) {
            return false;
        }
        // The ABI assigns keys before scopes, then visits calls in source order.
        for (auto *call : intrinsics) {
            auto name = call->Signature()->Function()->Id()->Name();
            auto key = name == "__key" ? positions.Next("__key") : 0;
            transforms.replacements.emplace(
                call, [context = ctx, call, name, key](Transforms::Inputs inputs) -> tir::Value const * {
                    if (inputs.Size() < PREFIX_SIZE) {
                        return nullptr;
                    }
                    tir::ValueBuilder values(context, call);
                    if (name == "__key") {
                        return values.CreateInt32(key);
                    }
                    return values.CreateRead(inputs[name == "__id" ? 1 : 0]);
                });
        }
        for (auto const &frame : cached) {
            frame->position = positions.Next();
        }
        for (auto const &[call, target] : calls) {
            auto frame = Enclosing(call);
            if (!frame || !Arguments(call, target, frame)) {
                return false;
            }
            auto position = positions.Next();
            transforms.calls.emplace(call, [context = ctx, call = call, position](Transforms::Inputs inputs) {
                if (inputs.Size() < PREFIX_SIZE) {
                    return std::vector<tir::Value const *> {};
                }
                tir::ValueBuilder values(context, call);
                auto *id = AddPosition(values, inputs[1], position);
                return std::vector<tir::Value const *> {values.CreateRead(inputs[0]), id};
            });
        }
        for (auto *call : intrinsics) {
            if (!Enclosing(call)) {
                return false;
            }
        }
        return true;
    }
};
}  // namespace

void Parse(public_lib::Context *ctx, std::string_view module)
{
    ctx->callableKinds.push_back(&MEMO);
    if (module.empty()) {
        return;
    }
    std::vector<parser::Program *> programs;
    compiler::ProgramsToBeEmittedSelector::Apply(ctx, [&](parser::Program *program) {
        if (!Skip(program)) {
            programs.push_back(program);
        }
        return true;
    });
    for (auto *program : programs) {
        ImportState(ctx, program, module);
    }
    if (!programs.empty()) {
        ctx->parser->ParseSources();
    }
}

bool Lower(public_lib::Context *ctx, bool trackContent)
{
    // Runtime modules already import their own dependencies. They can still
    // define explicit entries and call callbacks with a memo signature.
    Type *state = nullptr;
    std::vector<parser::Program *> programs;
    compiler::ProgramsToBeEmittedSelector::Apply(ctx, [&](parser::Program *program) {
        programs.push_back(program);
        if (state == nullptr && (!Skip(program) || program->ModuleName() == "arkui.incremental.runtime.state")) {
            state = MemoContext(ctx, program);
        }
        return true;
    });
    if (state == nullptr) {
        ctx->parserProgram->GetExternalDecls()->Visit([&](auto *program) {
            if (state == nullptr && program->ModuleName() == "arkui.incremental.runtime.state") {
                state = MemoContext(ctx, program);
            }
        });
    }
    auto transforms = std::make_shared<Transforms>();
    if (state != nullptr) {
        transforms->prefixes.emplace(&MEMO, std::vector<Type *> {state, ctx->GetChecker()->GlobalIntType()});
    }
    auto runtime = std::make_shared<Runtime>();
    for (auto *program : programs) {
        if (!Module {ctx, *transforms, runtime, state, trackContent, Positions(program)}.Run(program)) {
            return false;
        }
    }
    return compiler::RegisterTransforms(ctx, std::move(transforms));
}
}  // namespace memo

extern "C" void memo_AfterParse(es2panda_Context *context)
{
    memo::Parse(reinterpret_cast<public_lib::Context *>(context), "arkui.incremental.runtime.state");
}

extern "C" void memo_AfterCheck(es2panda_Context *context)
{
    auto *ctx = reinterpret_cast<public_lib::Context *>(context);
    if (!memo::Lower(ctx, false)) {
        ctx->errorMessage = "Failed to lower memo callables";
        ctx->state = ES2PANDA_STATE_ERROR;
    }
}
