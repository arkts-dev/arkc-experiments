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

#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/scopeContext.h"
#include "checker/signatureMatch.h"
#include "checker/typeErasure.h"
#include "checker/typePrinter.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/signature.h"
#include "checker/types/type.h"
#include "checker/types/typeRelation.h"
#include "compiler/tir/build.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/blockStatement.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/typeNode.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/helpers.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <node_api.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <limits>
#include <unordered_map>
#include <unordered_set>
#include <vector>

using namespace ark::es2panda;
using checker::RuntimeType;
using checker::RuntimeTypeQuery;
using checker::Type;
using checker::TypePrinter;

static void *ReadPeer(napi_env env, napi_value value)
{
    napi_valuetype kind;
    if (napi_typeof(env, value, &kind) == napi_ok) {
        if (kind == napi_external) {
            void *pointer = nullptr;
            if (napi_get_value_external(env, value, &pointer) == napi_ok) {
                return pointer;
            }
        } else if (kind == napi_bigint) {
            uint64_t pointer = 0;
            bool lossless = false;
            if (napi_get_value_bigint_uint64(env, value, &pointer, &lossless) == napi_ok && lossless) {
                return reinterpret_cast<void *>(pointer);
            }
        }
    }
    return nullptr;
}

static Type const *ReadType(napi_env env, napi_value value)
{
    auto *type = static_cast<Type const *>(ReadPeer(env, value));
    if (type == nullptr) {
        napi_throw_type_error(env, nullptr, "Expected a live compiler type pointer");
    }
    return type;
}

static varbinder::LocalVariable *Parameter(ir::ScriptFunction *function, void *peer)
{
    for (auto *parameter : function->Params()) {
        if (parameter == peer && parameter->IsParameterExpression()) {
            auto *binding = parameter->AsParameterExpression()->Variable();
            return binding != nullptr && binding->IsLocalVariable() ? binding->AsLocalVariable() : nullptr;
        }
    }
    return nullptr;
}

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

static tir::Value const *AddPosition(tir::ValueBuilder const &values, varbinder::LocalVariable *key, int32_t position,
                                     Type *intType)
{
    return values.Binary(lexer::TokenType::PUNCTUATOR_PLUS, values.Read(key), values.Int32(position), intType);
}

static checker::Signature const *ApplyMethod(checker::Checker *checker, Type *owner, util::StringView name, Type *type)
{
    auto *method = InstanceMethod(checker, owner, name);
    if (method == nullptr || method->TypeParams().size() != 1 || type->IsVoidType() || type->IsNeverType()) {
        return nullptr;
    }
    auto *parameter = method->TypeParams().front()->AsTypeParameter();
    if (!checker->Relation()->IsSubtypeOf(type, parameter->GetConstraintType())) {
        return nullptr;
    }
    checker::Substitution substitution {{parameter, type}};
    return method->ApplyTypeArguments(checker->Relation(), &substitution);
}

// Each frame owns a fixed set of slots. Reuse an existing lambda or create
// it on the first execution of that argument, even in a conditional branch.
struct MemoFrame {
    Type *contextType {};
    int32_t position {};
    varbinder::LocalVariable *context {};
    varbinder::LocalVariable *id {};
    std::vector<bool> tracked;
    int32_t count {};
    std::unordered_set<int32_t> slots;
    varbinder::LocalVariable const *array {};
    Type *element {};
    struct Read {
        ir::CallExpression const *call;
        int32_t key;
    };
    std::vector<Read> reads;

    bool Emit(compiler::FunctionBody const &body, ark::Span<compiler::LocalBinding const> params = {},
              compiler::FunctionBody::ReturnMapper const &map = {}) const
    {
        compiler::FunctionBody::CallReplacements replacements;
        for (auto [call, key] : reads) {
            tir::ValueBuilder values(body.ctx, call);
            auto name = call->Signature()->Function()->Id()->Name();
            auto *value = name == "__key" ? values.Int32(key) : values.Read(body.leading[name == "__id" ? 1 : 0]);
            if (!replacements.emplace(call, value).second) {
                return false;
            }
        }
        return body.EmitSource(params, map, std::move(replacements));
    }

    bool Open(compiler::FunctionBody const &body, Type *owner, tir::Value const *frame)
    {
        auto *checker = body.ctx->GetChecker();
        context = body.leading[0];
        id = body.leading[1];
        auto *getter = InstanceMethod(checker, owner, "lambdas", true);
        if (getter == nullptr) {
            return false;
        }
        auto *type = checker->GetNonNullishType(getter->ReturnType());
        auto *value = body.values.Cast(body.values.VirtualCall(getter, frame), type);
        if (value == nullptr || !type->IsArrayType() || type->HasTypeFlag(checker::TypeFlag::READONLY)) {
            return false;
        }
        auto *slot = type->AsArrayType()->ElementType();
        if (!checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), slot) ||
            !checker->Relation()->IsSubtypeOf(checker->GlobalObjectType(), slot)) {
            return false;
        }
        element = checker->GetNonNullishType(slot);
        array = body.Bind(value);
        return true;
    }

    tir::Value const *Load(tir::ValueBuilder const &values, int32_t slot, tir::Value const *create, Type *type) const
    {
        auto *slots = values.Read(array);
        auto *index = values.Int32(slot);
        auto *hit = values.Element(slots, index);
        auto *miss = values.Element(slots, index, create);
        return values.Cast(values.Coalesce(array->GetScope(), hit, miss, element), type);
    }
};

static bool Memoize(compiler::FunctionBody const &body, MemoFrame &cache)
{
    auto *checker = body.ctx->GetChecker();
    auto *context = body.leading[0];
    auto *scope = ApplyMethod(checker, context->TsType(), "scope", checker->MaybeBoxType(body.result));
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
    auto *id = AddPosition(values, body.leading[1], cache.position, checker->GlobalIntType());
    if (cache.tracked.size() != body.parameters.Size()) {
        return false;
    }
    auto count = std::count(cache.tracked.begin(), cache.tracked.end(), true);
    std::array args {id, values.Int32(static_cast<int32_t>(count)), values.Int32(cache.count)};
    auto *open = values.VirtualCall(scope, values.Read(context), {args.data(), args.size()});
    if (open == nullptr) {
        return false;
    }
    auto *frame = values.Read(body.Bind(open));
    std::vector<compiler::LocalBinding> reads;
    // State slots are dense. A skipped parameter keeps its invocation
    // value and contributes neither a dependency nor a slot.
    int32_t index = 0;
    for (auto const &parameter : body.parameters) {
        if (!cache.tracked[reads.size()]) {
            reads.push_back(parameter.input);
            continue;
        }
        auto *method = ApplyMethod(checker, owner, "param", parameter.input.Type());
        if (method == nullptr) {
            return false;
        }
        auto *getter = InstanceMethod(checker, method->ReturnType(), "value", true);
        std::array inputs {values.Int32(index++), parameter.input.Read(values)};
        auto *state = values.VirtualCall(method, frame, {inputs.data(), inputs.size()});
        if (getter == nullptr || state == nullptr) {
            return false;
        }
        reads.push_back({body.Bind(state), getter});
    }
    if (cache.count != 0 && !cache.Open(body, owner, frame)) {
        return false;
    }
    return body.ReturnIf(values.VirtualCall(unchanged, frame), values.VirtualCall(cached, frame)) &&
           cache.Emit(body, {reads.data(), reads.size()}, [&](auto *value) {
               return value == nullptr ? values.VirtualCall(recache, frame)
                                       : values.VirtualCall(recache, frame, {&value, 1});
           });
}

using Sites = std::unordered_map<void const *, ir::AstNode *>;

static Type *MemoContext(public_lib::Context *ctx, ir::ScriptFunction const *fn);

struct MemoEdits {
    std::unordered_map<ir::ScriptFunction const *, MemoFrame> frames;
    std::vector<compiler::CallAdaptation> calls;
    std::vector<compiler::FunctionAdaptation> functions;
    std::unordered_map<ir::Expression const *, compiler::CallbackArgument> callbacks;
};

template <typename F>
static bool ReadArray(napi_env env, napi_value array, F read)
{
    uint32_t length;
    if (napi_get_array_length(env, array, &length) != napi_ok) {
        return false;
    }
    for (uint32_t i = 0; i < length; ++i) {
        napi_value item;
        if (napi_get_element(env, array, i, &item) != napi_ok || !read(item)) {
            return false;
        }
    }
    return true;
}

static bool ReadInt(napi_env env, napi_value value, int32_t &result)
{
    double number;
    if (napi_get_value_double(env, value, &number) != napi_ok || !std::isfinite(number) ||
        std::trunc(number) != number || number < std::numeric_limits<int32_t>::min() ||
        number > std::numeric_limits<int32_t>::max()) {
        return false;
    }
    result = static_cast<int32_t>(number);
    return true;
}

static bool WrapCompute(public_lib::Context *ctx, compiler::CallAdaptation &edit, MemoFrame const *frame, size_t index,
                        int32_t position)
{
    auto *source = edit.call->Arguments()[index];
    auto *type = source->TsType();
    auto *target = edit.call->Signature();
    auto *checker = ctx->GetChecker();
    if (type == nullptr || !type->IsReferenceType() || target == nullptr || index >= target->ArgCount() ||
        !checker->Relation()->IsSubtypeOf(type, target->Params()[index]->TsType())) {
        return false;
    }
    auto *compute = ApplyMethod(checker, frame->contextType, "compute", type);
    if (compute == nullptr || compute->MinArgCount() > 2 || compute->ArgCount() < 2 ||
        !compute->Params()[1]->TsType()->IsArrowType() ||
        !checker->Relation()->IsIdenticalTo(type, compute->ReturnType())) {
        return false;
    }
    auto *factory = compute->Params()[1]->TsType()->AsArrowType();
    auto wrap = [=](auto *create, auto *physical) {
        tir::ValueBuilder values(ctx, source);
        auto *id = AddPosition(values, frame->id, position, checker->GlobalIntType());
        std::array args {id, values.Cast(create, physical)};
        return values.VirtualCall(compute, values.Read(frame->context), {args.data(), args.size()});
    };
    edit.callbacks.emplace_back(index, std::move(wrap), factory);
    return true;
}

static bool ReadWrapped(napi_env env, public_lib::Context *ctx, napi_value recipe, compiler::CallAdaptation &edit,
                        MemoEdits &edits)
{
    napi_value wrapped;
    if (napi_get_named_property(env, recipe, "wrapped", &wrapped) != napi_ok) {
        return false;
    }
    auto it = edits.frames.find(edit.inputOwner);
    return ReadArray(env, wrapped, [&](napi_value entry) {
        napi_value item;
        uint32_t length;
        int32_t index;
        int32_t slot;
        auto const &args = edit.call->Arguments();
        if (it == edits.frames.end() || napi_get_array_length(env, entry, &length) != napi_ok ||
            napi_get_element(env, entry, 0, &item) != napi_ok || !ReadInt(env, item, index) || index < 0 ||
            static_cast<size_t>(index) >= args.size() || napi_get_element(env, entry, 1, &item) != napi_ok ||
            !ReadInt(env, item, slot)) {
            return false;
        }
        // Both forms reserve a slot in the frame. Only an arrow stores its
        // closure there. A deferred expression gets its own compute ID.
        auto *frame = &it->second;
        if (slot < 0 || slot >= frame->count || !frame->slots.insert(slot).second) {
            return false;
        }
        auto *source = args[index];
        if (!source->IsArrowFunctionExpression()) {
            int32_t position;
            return length == 3 && napi_get_element(env, entry, 2, &item) == napi_ok && ReadInt(env, item, position) &&
                   WrapCompute(ctx, edit, frame, static_cast<size_t>(index), position);
        }
        auto wrap = [=](auto *create, auto *physical) { return frame->Load({ctx, source}, slot, create, physical); };
        auto callback = edits.callbacks.find(source);
        if (callback != edits.callbacks.end()) {
            if (callback->second.wrap) {
                return false;
            }
            callback->second.wrap = std::move(wrap);
        } else {
            edit.callbacks.emplace_back(static_cast<size_t>(index), std::move(wrap));
        }
        return length == 2;
    });
}

static bool ReadInternals(napi_env env, Sites const &sites, napi_value recipe, ir::ScriptFunction const *fn,
                          MemoFrame &frame)
{
    napi_value reads;
    if (napi_get_named_property(env, recipe, "reads", &reads) != napi_ok) {
        return false;
    }
    return ReadArray(env, reads, [&](napi_value read) {
        napi_value site;
        uint32_t length;
        if (napi_get_array_length(env, read, &length) != napi_ok || napi_get_element(env, read, 0, &site) != napi_ok) {
            return false;
        }
        auto it = sites.find(ReadPeer(env, site));
        if (it == sites.end() || !it->second->IsCallExpression()) {
            return false;
        }
        auto *call = it->second->AsCallExpression();
        auto *target = call->Signature();
        if (util::Helpers::GetContainingFunction(call) != fn || target == nullptr || !target->HasFunction() ||
            target->Function()->Id() == nullptr || target->Function()->Scope() == nullptr || !target->Owner()) {
            return false;
        }
        auto *owner = target->Function()->Scope()->DeclaringProgram();
        if (owner == nullptr || owner->ModuleName() != "arkui.incremental.runtime.internals" ||
            owner->GlobalClass() != target->Owner()->GetDeclNode()) {
            return false;
        }
        auto name = target->Function()->Id()->Name();
        int32_t key = 0;
        if (name == "__key") {
            napi_value value;
            if (length != 2 || napi_get_element(env, read, 1, &value) != napi_ok || !ReadInt(env, value, key)) {
                return false;
            }
        } else if (length != 1 || (name != "__id" && name != "__context")) {
            return false;
        }
        frame.reads.push_back({call, key});
        return true;
    });
}

static bool ReadAdaptation(napi_env env, public_lib::Context *ctx, Sites const &sites, napi_value recipe,
                           MemoEdits &edits)
{
    auto peer = [&](char const *key) -> void * {
        napi_value value;
        return napi_get_named_property(env, recipe, key, &value) == napi_ok ? ReadPeer(env, value) : nullptr;
    };
    auto it = sites.find(peer("caller"));
    if (it == sites.end() || !it->second->IsScriptFunction()) {
        return false;
    }
    auto *function = it->second->AsScriptFunction();
    if (function->Scope() == nullptr || function->Scope()->DeclaringProgram() != peer("program") ||
        function->Body() == nullptr || function->Signature() == nullptr ||
        (!function->IsArrow() && !function->Signature()->HasSignatureFlag(checker::SignatureFlags::STATIC))) {
        return false;
    }
    napi_value number;
    bool intrinsic;
    int32_t offset = 0;
    if (napi_has_named_property(env, recipe, "intrinsic", &intrinsic) != napi_ok ||
        (!intrinsic &&
         (napi_get_named_property(env, recipe, "position", &number) != napi_ok || !ReadInt(env, number, offset)))) {
        return false;
    }
    auto *intType = ctx->GetChecker()->GlobalIntType();
    bool hasCall;
    if (napi_has_named_property(env, recipe, "call", &hasCall) != napi_ok || (intrinsic && hasCall)) {
        return false;
    }
    auto readFrame = [&](ir::ScriptFunction const *fn, Type *type) -> MemoFrame * {
        auto [it, inserted] = edits.frames.try_emplace(fn);
        auto &frame = it->second;
        if (!inserted || type == nullptr || !ReadInternals(env, sites, recipe, fn, frame) ||
            napi_get_named_property(env, recipe, "lambdaCount", &number) != napi_ok ||
            !ReadInt(env, number, frame.count) || frame.count < 0) {
            return nullptr;
        }
        napi_value tracked;
        if (napi_get_named_property(env, recipe, "tracked", &tracked) != napi_ok ||
            !ReadArray(env, tracked, [&](auto item) {
                bool track;
                if (napi_get_value_bool(env, item, &track) != napi_ok) {
                    return false;
                }
                frame.tracked.push_back(track);
                return true;
            })) {
            return nullptr;
        }
        frame.contextType = type;
        frame.position = offset;
        return &frame;
    };
    if (!hasCall) {
        auto *frame = readFrame(function, MemoContext(ctx, function));
        if (frame == nullptr) {
            return false;
        }
        edits.functions.push_back({function, {frame->contextType, intType}, [frame, intrinsic](auto const &body) {
                                       return intrinsic ? frame->Emit(body) : Memoize(body, *frame);
                                   }});
        return true;
    }
    auto site = sites.find(peer("call"));
    if (site == sites.end() || !site->second->IsCallExpression()) {
        return false;
    }
    auto *call = site->second->AsCallExpression();
    bool nested = util::Helpers::GetContainingFunction(call) != function;
    if (nested &&
        (edits.frames.count(function) == 0 || peer("callback") != nullptr || peer("contextParameter") != nullptr)) {
        return false;
    }
    auto *contextPeer = peer("contextParameter");
    auto *keyPeer = peer("idParameter");
    auto *context = Parameter(function, contextPeer);
    auto *key = Parameter(function, keyPeer);
    if ((contextPeer != nullptr || keyPeer != nullptr) &&
        (context == nullptr || key == nullptr || context == key || context->TsType() == nullptr ||
         !context->TsType()->IsReferenceType() || key->TsType() == nullptr ||
         ctx->GetChecker()->MaybeUnboxType(key->TsType()) != intType)) {
        return false;
    }
    if (auto *callback = peer("callback"); callback != nullptr) {
        auto const &args = call->Arguments();
        auto it = std::find(args.begin(), args.end(), callback);
        if (it == args.end() || !(*it)->IsArrowFunctionExpression()) {
            return false;
        }
        // A callback receives the context of the selected declaration. A
        // more specific caller context cannot narrow that input contract.
        auto *target = call->Signature();
        if (target == nullptr || !target->HasFunction() || target->Function()->Signature() == nullptr ||
            target->Function()->Scope() == nullptr) {
            return false;
        }
        Type *type;
        if (context == nullptr) {
            type = MemoContext(ctx, target->Function());
        } else {
            auto const &params = target->Function()->Signature()->Params();
            if (params.size() < 2 || params[0]->Name() != "__memo_context" || params[1]->Name() != "__memo_id" ||
                ctx->GetChecker()->MaybeUnboxType(params[1]->TsType()) != intType) {
                return false;
            }
            type = params[0]->TsType();
        }
        auto *frame = readFrame((*it)->AsArrowFunctionExpression()->Function(), type);
        if (frame == nullptr) {
            return false;
        }
        compiler::CallbackArgument adaptation {static_cast<size_t>(it - args.begin()),
                                               {type, intType},
                                               [frame](auto const &body) { return Memoize(body, *frame); }};
        if (context == nullptr) {
            return edits.callbacks.emplace(*it, std::move(adaptation)).second;
        }
        edits.calls.push_back({function, call, {}, {std::move(adaptation)}});
    } else {
        auto inputs = [=](auto leading) -> compiler::CallAdaptation::Inputs {
            // An entry supplies its own context and ID. A memo function
            // receives both in its projected signature, including lifted bodies.
            auto *receiver = context;
            auto *base = key;
            if (context == nullptr) {
                if (leading.Size() != 2) {
                    return {};
                }
                receiver = leading[0];
                base = leading[1];
            } else if (!leading.Empty()) {
                return {};
            }
            tir::ValueBuilder values(ctx, call);
            return {{receiver->TsType(), values.Read(receiver)}, {intType, AddPosition(values, base, offset, intType)}};
        };
        edits.calls.push_back({function, call, std::move(inputs), {}});
        // A nested ordinary arrow can capture the hidden parameters.
        // Cached arguments additionally require the enclosing cache array.
        return ReadWrapped(env, ctx, recipe, edits.calls.back(), edits) &&
               (!nested || edits.calls.back().callbacks.empty());
    }
    return true;
}

// Declaration identities from the checked plugin. Only dereference a node
// reached through the current compilation, never a peer supplied by JS.
struct MemoSignatures {
    struct Consumer {
        std::vector<size_t> slots;
        bool hasMemoPrefix {};
    };

    std::unordered_set<void const *> changed;
    std::unordered_set<void const *> references;
    std::unordered_map<void const *, Consumer> consumers;

    bool ChangesType(ir::AstNode const *root) const
    {
        std::unordered_set<ir::AstNode const *> seen;
        auto visit = [&](auto &self, ir::AstNode const *node) -> bool {
            if (node == nullptr || !seen.insert(node).second) {
                return false;
            }
            if (changed.count(node)) {
                return true;
            }
            if (node->IsIdentifier()) {
                auto *var = node->AsIdentifier()->Variable();
                auto *decl = var != nullptr && var->Declaration() != nullptr ? var->Declaration()->Node() : nullptr;
                if (decl != nullptr && decl->IsTSTypeAliasDeclaration()) {
                    return self(self, decl->AsTSTypeAliasDeclaration()->TypeAnnotation());
                }
            }
            bool found = false;
            node->Iterate([&](auto *child) { found = found || self(self, child); });
            return found;
        };
        return visit(visit, root);
    }

    bool Changes(ir::ScriptFunction const *fn) const
    {
        return changed.count(fn) || ChangesType(fn->ReturnTypeAnnotation()) ||
               std::any_of(fn->Params().begin(), fn->Params().end(),
                           [&](auto *param) { return ChangesType(param->AsParameterExpression()->TypeAnnotation()); });
    }

    bool Changes(checker::Signature const *signature) const
    {
        if (signature == nullptr || !signature->HasFunction()) {
            return false;
        }
        auto *fn = signature->Function();
        // An inferred function value need not have an annotated arrow in
        // its header. Its representation can depend on a provider body.
        return Changes(fn) || (fn->ReturnTypeAnnotation() == nullptr &&
                               signature->HasSignatureFlag(checker::SignatureFlags::INFERRED_RETURN_TYPE) &&
                               signature->ReturnType()->IsArrowType());
    }

    bool Changes(checker::AccessorResolution const *accessors) const
    {
        return accessors != nullptr && (Changes(accessors->Getter()) || Changes(accessors->Setter()));
    }

    bool Changes(ir::MethodDefinition const *method) const
    {
        auto const &overloads = method->Overloads();
        return Changes(method->Function()) || std::any_of(overloads.begin(), overloads.end(), [&](auto *overload) {
                   return Changes(overload->Function());
               });
    }

    bool Changes(checker::SignatureMatch const *match) const
    {
        return match == nullptr || Changes(match->applied);
    }

    bool Changes(varbinder::Variable const *var) const
    {
        auto *decl = var != nullptr && var->Declaration() != nullptr ? var->Declaration()->Node() : nullptr;
        if (decl == nullptr) {
            return false;
        }
        if (decl->IsMethodDefinition()) {
            return Changes(decl->AsMethodDefinition());
        }
        if (decl->IsClassProperty()) {
            auto *type = decl->AsClassProperty()->TypeAnnotation();
            return type == nullptr ? var->TsType() != nullptr && var->TsType()->IsArrowType() : ChangesType(type);
        }
        return decl->IsTSTypeAliasDeclaration() && ChangesType(decl);
    }
};

static bool ReadSignatures(napi_env env, napi_value value, MemoSignatures &signatures)
{
    auto read = [&](char const *name, auto &set) {
        napi_value items;
        return napi_get_named_property(env, value, name, &items) == napi_ok && ReadArray(env, items, [&](auto item) {
                   auto *peer = ReadPeer(env, item);
                   return peer != nullptr && set.insert(peer).second;
               });
    };
    napi_value consumers;
    return read("changed", signatures.changed) && read("references", signatures.references) &&
           napi_get_named_property(env, value, "consumers", &consumers) == napi_ok &&
           ReadArray(env, consumers, [&](auto pair) {
               napi_value fn;
               napi_value slots;
               napi_value prefix;
               if (napi_get_element(env, pair, 0, &fn) != napi_ok ||
                   napi_get_element(env, pair, 1, &slots) != napi_ok ||
                   napi_get_element(env, pair, 2, &prefix) != napi_ok) {
                   return false;
               }
               auto *peer = ReadPeer(env, fn);
               if (!signatures.changed.count(peer)) {
                   return false;
               }
               auto [it, inserted] = signatures.consumers.try_emplace(peer);
               auto &entry = it->second;
               return inserted && napi_get_value_bool(env, prefix, &entry.hasMemoPrefix) == napi_ok &&
                      ReadArray(env, slots, [&](auto item) {
                          int32_t slot;
                          if (!ReadInt(env, item, slot) || slot < 0) {
                              return false;
                          }
                          entry.slots.push_back(static_cast<size_t>(slot));
                          return true;
                      });
           });
}

static Type *MemoContext(public_lib::Context *ctx, ir::ScriptFunction const *fn)
{
    auto *checker = ctx->GetChecker();
    auto *program = fn->Scope()->DeclaringProgram();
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

class MemoPlan {
public:
    MemoPlan(public_lib::Context *ctx, MemoSignatures const &signatures, MemoEdits &edits)
        : ctx_(ctx), signatures_(signatures), edits_(edits)
    {
    }

    bool Apply()
    {
        for (auto const &[function, frame] : edits_.frames) {
            if (frame.slots.size() != static_cast<size_t>(frame.count)) {
                return false;
            }
        }
        for (auto &edit : edits_.calls) {
            if (!planned_.emplace(edit.call, &edit).second) {
                return false;
            }
        }
        if (!compiler::ProgramsToBeEmittedSelector::Apply(ctx_,
                                                          [&](parser::Program *program) {
                                                              return !program->Ast()->IsAnyChild(
                                                                  [&](auto *node) { return !Accept(node); });
                                                          }) ||
            !edits_.callbacks.empty()) {
            return false;
        }
        if (references_.empty() && edits_.calls.empty() && edits_.functions.empty()) {
            return true;
        }
        return compiler::AdaptEntries(ctx_, {edits_.calls.data(), edits_.calls.size()},
                                      {edits_.functions.data(), edits_.functions.size()},
                                      {references_.data(), references_.size()});
    }

private:
    // A client may implement a changed method without ever invoking it.
    // Follow actual bases, including non-exported ancestors of re-exports.
    bool AcceptBase(checker::ObjectType const *base)
    {
        if (base == nullptr || !bases_.insert(base).second) {
            return true;
        }
        if (!base->IsHeaderComplete()) {
            return false;
        }
        auto *decl = base->GetDeclNode();
        auto changed = [&](auto *member) {
            // Static members have no override slots. Check their selected
            // declarations at each use, including uses through a subclass.
            if (member->HasAnyModifier(ir::ModifierFlags::STATIC)) {
                return false;
            }
            if (member->IsClassProperty()) {
                return signatures_.ChangesType(member->AsClassProperty()->TypeAnnotation());
            }
            return member->IsMethodDefinition() && signatures_.Changes(member->AsMethodDefinition());
        };
        if (decl->IsClassDefinition()) {
            auto const &body = decl->AsClassDefinition()->Body();
            if (std::any_of(body.begin(), body.end(), changed)) {
                return false;
            }
        } else if (decl->IsTSInterfaceDeclaration()) {
            auto const &body = decl->AsTSInterfaceDeclaration()->Body()->Body();
            if (std::any_of(body.begin(), body.end(), changed)) {
                return false;
            }
        }
        return AcceptBases(base);
    }

    bool AcceptBases(checker::ObjectType const *type)
    {
        return AcceptBase(type->SuperType()) && std::all_of(type->Interfaces().begin(), type->Interfaces().end(),
                                                            [&](auto *interface) { return AcceptBase(interface); });
    }

    bool ProjectMemoCallbacks(compiler::CallAdaptation &edit, ir::ScriptFunction const *consumer,
                              parser::Program const *owner, std::vector<size_t> const &indices)
    {
        auto *call = edit.call;
        auto *context = MemoContext(ctx_, consumer);
        auto *checker = ctx_->GetChecker();
        auto frame = edits_.frames.find(edit.inputOwner);
        if (!call->Callee()->IsIdentifier() || context == nullptr ||
            (!owner->GetImportInfo().ReferencesABC() &&
             (frame == edits_.frames.end() ||
              !checker->Relation()->IsIdenticalTo(context, frame->second.contextType)))) {
            return false;
        }
        for (auto index : indices) {
            auto *arg = index < call->Arguments().size() ? call->Arguments()[index] : nullptr;
            auto callback = edits_.callbacks.extract(arg);
            if (callback.empty()) {
                edit.callbacks.emplace_back(index, std::vector<Type *> {context, checker->GlobalIntType()}, nullptr);
            } else {
                edit.callbacks.push_back(std::move(callback.mapped()));
            }
        }
        accepted_.insert(call->Callee());
        return true;
    }

    bool AcceptCall(ir::CallExpression *call)
    {
        if (call->ArrowView() != nullptr) {
            // Its callee is checked as a value below, including its storage
            // declaration. A memo invocation is itself an owned edit.
            return true;
        }
        auto *signature = call->Signature();
        if (signature == nullptr || !signature->HasFunction()) {
            return false;
        }
        auto *consumer = signature->Function();
        auto planned = planned_.find(call);
        auto *owner = consumer->Scope() == nullptr ? nullptr : consumer->Scope()->DeclaringProgram();
        auto it = signatures_.consumers.find(consumer);
        if (it != signatures_.consumers.end() && it->second.hasMemoPrefix) {
            return planned != planned_.end() && planned->second->inputs && owner != nullptr &&
                   ProjectMemoCallbacks(*planned->second, consumer, owner, it->second.slots);
        }
        if (planned != planned_.end() && owner != nullptr &&
            (ctx_->IsCompilationInput(owner) || owner->GetImportInfo().ReferencesABC())) {
            // The compiler requires the projected implementation in the batch
            // or verifies its complete prototype against the imported ABC.
            accepted_.insert(call->Callee());
            return true;
        }
        if (it == signatures_.consumers.end()) {
            if (!signatures_.Changes(signature)) {
                return true;
            }
            if (planned == planned_.end() || !signatures_.references.count(consumer) ||
                !call->Callee()->IsIdentifier() || consumer->Scope() == nullptr) {
                return false;
            }
            auto frame = edits_.frames.find(planned->second->inputOwner);
            auto *context = MemoContext(ctx_, consumer);
            if (frame == edits_.frames.end() || context == nullptr ||
                !ctx_->GetChecker()->Relation()->IsIdenticalTo(context, frame->second.contextType)) {
                return false;
            }
            accepted_.insert(call->Callee());
            return true;
        }
        if (!call->Callee()->IsIdentifier() || consumer->Scope() == nullptr) {
            return false;
        }
        auto *context = MemoContext(ctx_, consumer);
        if (context == nullptr) {
            return false;
        }
        accepted_.insert(call->Callee());
        for (auto index : it->second.slots) {
            auto *arg = index < call->Arguments().size() ? call->Arguments()[index] : nullptr;
            auto callback = edits_.callbacks.extract(arg);
            if (!callback.empty()) {
                references_.push_back({call, std::move(callback.mapped())});
                continue;
            }
            if (arg == nullptr || !arg->IsIdentifier() || arg->TsType() == nullptr || !arg->TsType()->IsArrowType()) {
                return false;
            }
            auto *binding = arg->TsType()->AsArrowType()->ArrowSignature()->OwnerVar();
            auto *decl =
                binding != nullptr && binding->Declaration() != nullptr ? binding->Declaration()->Node() : nullptr;
            if (decl == nullptr || !decl->IsMethodDefinition()) {
                return false;
            }
            auto *target = decl->AsMethodDefinition()->Function();
            auto frame = edits_.frames.find(target);
            if (frame == edits_.frames.end() && (!signatures_.references.count(target) || target->Scope() == nullptr)) {
                return false;
            }
            auto *actual = frame != edits_.frames.end() ? frame->second.contextType : MemoContext(ctx_, target);
            if (actual == nullptr || !ctx_->GetChecker()->Relation()->IsIdenticalTo(actual, context)) {
                return false;
            }
            accepted_.insert(arg);
            references_.push_back({call, {index, {context, ctx_->GetChecker()->GlobalIntType()}, {}}});
        }
        return true;
    }

    bool Accept(ir::AstNode *node)
    {
        if ((node->IsClassDefinition() && !node->AsClassDefinition()->IsGlobal()) || node->IsTSInterfaceDeclaration()) {
            auto *type = node->AsTyped()->TsType();
            return type != nullptr && type->IsObjectType() && AcceptBases(type->AsObjectType());
        }
        if (node->IsCallExpression()) {
            return AcceptCall(node->AsCallExpression());
        }
        if (node->IsIdentifier() && node->AsIdentifier()->IsReference()) {
            auto *id = node->AsIdentifier();
            return node->Parent()->IsImportSpecifier() || accepted_.count(node) ||
                   (!signatures_.Changes(id->Variable()) && !signatures_.Changes(id->Accessors()));
        }
        if (node->IsMemberExpression()) {
            auto *member = node->AsMemberExpression();
            for (auto const &[receiver, binding] : member->GetComponentTypeMemberAccessors()) {
                if (std::visit([&](auto *selected) { return signatures_.Changes(selected); }, binding)) {
                    return false;
                }
            }
            return !signatures_.Changes(member->PropVar()) && !signatures_.Changes(member->Accessors());
        }
        if (node->IsNewClassInstanceExpression()) {
            auto *allocation = node->AsNewClassInstanceExpression();
            if (allocation->TsType() != nullptr && allocation->TsType()->IsArrayType()) {
                // Array allocation has no constructor entry to project.
                return !signatures_.ChangesType(allocation->GetTypeRef());
            }
            auto *signature = allocation->Signature();
            return signature != nullptr && signature->HasFunction() && !signatures_.Changes(signature);
        }
        if (node->IsProperty()) {
            auto const &target = node->AsProperty()->InitTarget();
            if (auto *setter = std::get_if<checker::Signature const *>(&target)) {
                return *setter != nullptr && (*setter)->HasFunction() && !signatures_.Changes(*setter);
            }
            auto *field = std::get_if<varbinder::LocalVariable *>(&target);
            return field == nullptr || !signatures_.Changes(*field);
        }
        return true;
    }

    public_lib::Context *ctx_;
    MemoSignatures const &signatures_;
    MemoEdits &edits_;
    std::unordered_map<ir::CallExpression const *, compiler::CallAdaptation *> planned_;
    std::unordered_set<checker::ObjectType const *> bases_;
    std::unordered_set<ir::AstNode const *> accepted_;
    std::vector<compiler::ReferenceArgument> references_;
};

static napi_value ApplyMemoPlan(napi_env env, napi_callback_info info)
{
    size_t argc = 3;
    napi_value args[3];
    MemoSignatures signatures;
    uint32_t count;
    if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc != 3 ||
        napi_get_array_length(env, args[1], &count) != napi_ok || !ReadSignatures(env, args[2], signatures)) {
        napi_throw_type_error(env, nullptr, "Expected compiler context, edits and memo signatures");
        return nullptr;
    }
    auto *ctx = static_cast<public_lib::Context *>(ReadPeer(env, args[0]));
    if (ctx == nullptr || ctx->state != ES2PANDA_STATE_CHECKED || ctx->allocator == nullptr) {
        napi_throw_type_error(env, nullptr, "Expected a checked compiler context");
        return nullptr;
    }

    // Treat node handles as identities. Only follow nodes reached through the
    // current compilation and its checked parameter and call bindings.
    Sites sites;
    compiler::ProgramsToBeEmittedSelector::Apply(ctx, [&](parser::Program *program) {
        program->Ast()->IterateRecursively([&](ir::AstNode *node) {
            if (node->IsScriptFunction() || node->IsCallExpression()) {
                sites.emplace(node, node);
            }
        });
        return true;
    });
    MemoEdits edits;
    uint32_t i = 0;
    for (; i < count; ++i) {
        napi_value recipe;
        if (napi_get_element(env, args[1], i, &recipe) != napi_ok || !ReadAdaptation(env, ctx, sites, recipe, edits)) {
            break;
        }
    }
    for (auto &edit : edits.functions) {
        signatures.changed.insert(edit.function);
        if (auto it = signatures.consumers.find(edit.function); it != signatures.consumers.end()) {
            auto const &slots = it->second.slots;
            edit.callbackSlots = {slots.data(), slots.size()};
        }
    }
    bool installed = i == count && MemoPlan(ctx, signatures, edits).Apply();
    if (ctx->GetChecker()->IsAnyError()) {
        napi_throw_error(env, nullptr, "Failed to generate a memo implementation");
        return nullptr;
    }
    napi_value result;
    napi_get_boolean(env, installed, &result);
    return result;
}

static napi_value Render(napi_env env, napi_callback_info info)
{
    size_t argc = 2;
    napi_value args[2];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc != 2) {
        napi_throw_type_error(env, nullptr, "Expected type and rendering mode");
        return nullptr;
    }
    auto *type = ReadType(env, args[0]);
    if (type == nullptr)
        return nullptr;
    uint32_t mode = 0;
    if (napi_get_value_uint32(env, args[1], &mode) != napi_ok)
        return nullptr;
    try {
        std::string text;
        if (mode < 2) {
            text = TypePrinter::ToString(type);
        } else {
            auto const &view = RuntimeTypeQuery(type->Domain()).Get(type);
            auto const &base = view.kind == RuntimeType::Kind::ARRAY ? *view.members[0] : view;
            text = (mode == 3 ? base.name : view.name).Utf8();
        }
        napi_value result;
        napi_create_string_utf8(env, text.data(), text.size(), &result);
        return result;
    } catch (std::exception const &error) {
        napi_throw_error(env, nullptr, error.what());
        return nullptr;
    }
}

static napi_value Rank(napi_env env, napi_callback_info info)
{
    size_t argc = 1;
    napi_value arg;
    napi_get_cb_info(env, info, &argc, &arg, nullptr, nullptr);
    if (argc != 1) {
        napi_throw_type_error(env, nullptr, "Expected type");
        return nullptr;
    }
    auto *type = ReadType(env, arg);
    if (type == nullptr)
        return nullptr;
    napi_value result;
    napi_create_uint32(env, RuntimeTypeQuery(type->Domain()).Get(type).rank, &result);
    return result;
}

static napi_value Init(napi_env env, napi_value exports)
{
    napi_property_descriptor properties[] = {
        {"applyMemoPlan", nullptr, ApplyMemoPlan, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"render", nullptr, Render, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"rank", nullptr, Rank, nullptr, nullptr, nullptr, napi_default, nullptr}};
    napi_define_properties(env, exports, sizeof(properties) / sizeof(properties[0]), properties);
    return exports;
}
NAPI_MODULE(NODE_GYP_MODULE_NAME, Init)
