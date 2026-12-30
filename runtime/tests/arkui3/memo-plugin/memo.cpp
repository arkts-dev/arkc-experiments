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

#include <arkts/plugin.h>

#include <algorithm>
#include <array>
#include <cstdlib>
#include <iostream>
#include <memory>
#include <openssl/sha.h>
#include <string>
#include <unordered_map>
#include <vector>

namespace memo {
namespace {
namespace api = ark::es2panda::plugin;
using api::Binding;
using api::Body;
using api::Call;
using api::Function;
using api::Local;
using api::Method;
using api::QualifiedName;
using api::Type;
using api::Value;
using api::Values;

constexpr size_t PREFIX_SIZE = 2;
constexpr std::string_view STATE_MODULE = "arkui.incremental.runtime.state";

bool Matches(QualifiedName annotation, std::string_view source, std::string_view sdk)
{
    return (annotation.module == "arkui.incremental.runtime.annotations" ||
            annotation.module == "arkui.incremental.annotation" || annotation.module == "@koalaui.runtime") &&
           (annotation.name == source || annotation.name == sdk);
}

bool IsIntrinsic(QualifiedName annotation)
{
    return Matches(annotation, "memo_intrinsic", "MemoIntrinsic");
}

bool IsMemo(QualifiedName annotation)
{
    return Matches(annotation, "memo", "Memo") || IsIntrinsic(annotation) ||
           (annotation.module == "arkui.component.builder" && annotation.name == "Builder");
}

bool IsEntry(QualifiedName annotation)
{
    return Matches(annotation, "memo_entry", "MemoEntry");
}

bool IsStable(QualifiedName annotation)
{
    return Matches(annotation, "memo_stable", "MemoStable");
}

bool Track(api::Parameter param, bool last, bool trackContent)
{
    auto skip = [](QualifiedName annotation) { return Matches(annotation, "memo_skip", "MemoSkip"); };
    return !param.HasAnnotation(skip) && (trackContent || !last || param.Name() != "content");
}

const api::CallableKind MEMO {"memo", PREFIX_SIZE, IsMemo};

bool Skip(std::string_view name)
{
    if (name.empty()) {
        return true;
    }
    for (std::string_view prefix :
         {"@koalaui/compat", "@koalaui.compat", "@koalaui/common", "@koalaui.common", "@koalaui/harness",
          "@koalaui.harness", "@koalaui/runtime", "@koalaui.runtime", "arkui.incremental.runtime",
          "arkui.stateManagement.internals", "arkui.stateManagement.index", "arkui.stateManagement.runtime"}) {
        if (name == prefix || (name.size() > prefix.size() && name.substr(0, prefix.size()) == prefix &&
                               (name[prefix.size()] == '.' || name[prefix.size()] == '/'))) {
            return true;
        }
    }
    return false;
}

// The runtime uses the first 28 bits of this digest as a positional ID.
// The counter is shared across files in a driver invocation.
class Positions {
public:
    explicit Positions(api::Module module) : file_(module.FileName()) {}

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

Value AddPosition(Values const &values, int32_t position)
{
    return values.AddInt32(values.Read({values.Input(1)}), values.Int32(position));
}

struct Runtime {
    explicit Runtime(api::Types queries) : types(queries) {}

    api::Types types;
    using Applications = std::unordered_map<Type, Method, Type::Hash>;
    std::unordered_map<Method, Applications, Method::Hash> methods;

    Method Apply(Type owner, std::string_view name, Type argument)
    {
        auto method = types.InstanceMethod(owner, name);
        if (!method) {
            return {};
        }
        auto &applied = methods[method];
        if (auto it = applied.find(argument); it != applied.end()) {
            return it->second;
        }
        auto target = types.Specialize(method, argument);
        applied.emplace(argument, target);
        return target;
    }
};

// Each frame owns a fixed set of slots. Reuse an existing lambda or create
// it on the first execution of that argument, even in a conditional branch.
struct MemoFrame {
    int32_t position {};
    bool cached {};
    std::vector<bool> tracked;
    int32_t count {};
    Local receiver;
    Type element;

    Local Open(Body const &body, api::Types const &types, Type owner, Value frame)
    {
        auto getter = types.Getter(owner, "lambdas");
        auto array = types.NonNullish(getter.Result());
        auto slot = array.MutableArrayElement();
        if (!types.IsSubtype(types.Undefined(), slot) || !types.IsSubtype(types.Object(), slot)) {
            return {};
        }
        element = types.NonNullish(slot);
        return body.Bind(body.Cast(body.Invoke(getter, frame), array));
    }

    Value Load(Values const &values, int32_t slot, Value create, Type type) const
    {
        auto slots = values.Read({values.Input(PREFIX_SIZE)});
        auto index = values.Int32(slot);
        auto hit = values.LoadElement(slots, index);
        auto miss = values.StoreElement(slots, index, create);
        return values.Cast(values.Coalesce(hit, miss, element), type);
    }
};

bool Memoize(Body const &body, MemoFrame &cache, Runtime &runtime)
{
    if (body.InputCount() != PREFIX_SIZE || cache.tracked.size() != body.ParameterCount()) {
        return false;
    }
    auto context = body.Input(0);
    auto scope = runtime.Apply(context.GetType(), "scope", runtime.types.Box(body.Result()));
    auto owner = scope.Result();
    auto unchanged = runtime.types.Getter(owner, "unchanged");
    auto cached = runtime.types.Getter(owner, "cached");
    auto recache = runtime.types.InstanceMethod(owner, "recache");
    if (!scope || !unchanged || !cached || !recache) {
        return false;
    }
    auto id = AddPosition(body, cache.position);
    auto count = std::count(cache.tracked.begin(), cache.tracked.end(), true) + static_cast<bool>(cache.receiver);
    auto open = body.Invoke(scope, body.Read({context}),
                            {id, body.Int32(static_cast<int32_t>(count)), body.Int32(cache.count)});
    auto frame = body.Read({body.Bind(open)});
    if (!frame) {
        return false;
    }
    // A skipped parameter keeps its invocation value and contributes no slot.
    int32_t index = 0;
    auto track = [&](Binding input) -> Binding {
        auto method = runtime.Apply(owner, "param", input.GetType());
        auto getter = runtime.types.Getter(method.Result(), "value");
        if (!getter) {
            return {};
        }
        auto state = body.Invoke(method, frame, {body.Int32(index++), body.Read(input)});
        return {body.Bind(state), getter};
    };
    if (cache.receiver && !body.BindReceiver(track({cache.receiver}))) {
        return false;
    }
    std::vector<Binding> reads;
    reads.reserve(body.ParameterCount());
    for (size_t i = 0; i < body.ParameterCount(); ++i) {
        auto input = body.ParameterAt(i);
        auto read = cache.tracked[i] ? track(input) : input;
        if (!read) {
            return false;
        }
        reads.push_back(read);
    }
    Local slots;
    if (cache.count != 0) {
        slots = cache.Open(body, runtime.types, owner, frame);
        if (!slots) {
            return false;
        }
    }
    if (!body.ReturnIf(body.Invoke(unchanged, frame), body.Invoke(cached, frame))) {
        return false;
    }
    // A reassigned argument keeps invocation-local storage. Subscribe to its
    // initial value on a cache miss, before the first possible assignment.
    for (size_t i = 0; i < reads.size(); ++i) {
        if (body.IsWritten(i) && cache.tracked[i]) {
            if (!body.Evaluate(body.Read(reads[i]))) {
                return false;
            }
            reads[i] = body.ParameterAt(i);
        }
    }
    auto save = [&](Value result) {
        return result ? body.Invoke(recache, frame, {result}) : body.Invoke(recache, frame);
    };
    return slots ? body.EmitSource(reads, save, {context, body.Input(1), slots}) : body.EmitSource(reads, save);
}

using Frame = std::shared_ptr<MemoFrame>;

bool EmitEntry(Body const &body)
{
    return body.InputCount() == PREFIX_SIZE && body.EmitSource();
}

struct ModuleLowering {
    api::Transforms &plan;
    std::shared_ptr<Runtime> runtime;
    Type state;
    bool trackContent;
    Positions positions;
    std::unordered_map<Function, Frame, Function::Hash> frames {};
    std::vector<Frame> cached {};

    bool Entry(Function fn)
    {
        if (fn.Kind() != nullptr) {
            plan.Error(fn, "A memo entry cannot also take implicit arguments.");
            return false;
        }
        Local context;
        Local id;
        for (size_t i = 0; i < fn.ParameterCount(); ++i) {
            auto param = fn.ParameterAt(i);
            if (param.Name() == "__memo_context") {
                context = param.Storage();
            } else if (param.Name() == "__memo_id") {
                id = param.Storage();
            }
        }
        if (!plan.types.IsSubtype(context.GetType(), state)) {
            plan.Error(fn,
                       "A memo entry requires a parameter '__memo_context' of type '__memo_context_type' "
                       "or a subtype.");
            return false;
        }
        if (!plan.types.IsInt(id.GetType())) {
            plan.Error(fn, "A memo entry requires a parameter '__memo_id' of type 'int'.");
            return false;
        }
        return plan.TransformBody(fn, EmitEntry, {context, id});
    }

    bool RegisterBody(Function fn)
    {
        bool entry = fn.HasAnnotation(IsEntry);
        if (!entry && fn.Kind() != &MEMO) {
            return true;
        }
        if (!state) {
            plan.Error(fn,
                       "Memo functions require a reference type '__memo_context_type' "
                       "and an alias '__memo_id_type' for 'int'.");
            return false;
        }
        auto frame = std::make_shared<MemoFrame>();
        frames.emplace(fn, frame);
        if (entry) {
            return Entry(fn);
        }
        if (fn.HasAnnotation(IsIntrinsic)) {
            return plan.TransformBody(fn, EmitEntry);
        }

        if (auto receiver = fn.DispatchReceiver(); receiver && !fn.OwnerHasAnnotation(IsStable)) {
            frame->receiver = receiver;
        }
        for (size_t i = 0; i < fn.ParameterCount(); ++i) {
            auto param = fn.ParameterAt(i);
            frame->tracked.push_back(!param || Track(param, !fn.ParameterAt(i + 1U), trackContent));
        }
        frame->cached = true;
        cached.push_back(frame);
        return plan.TransformBody(
            fn, [frame, runtime = runtime](Body const &body) { return Memoize(body, *frame, *runtime); });
    }

    Frame Enclosing(Call call)
    {
        if (auto it = frames.find(plan.CaptureInputs(call)); it != frames.end()) {
            return it->second;
        }
        plan.Error(call, "A memo call must be inside a memo function or memo entry.");
        return {};
    }

    bool WrapCompute(api::Argument source)
    {
        auto type = source.GetType();
        auto compute = runtime->Apply(state, "compute", type);
        auto factory = compute.ParameterType(1);
        if (!factory.IsFunction() || !plan.types.Identical(type, compute.Result())) {
            return false;
        }
        auto wrap = [compute, factory, position = positions.Next()](Values const &values, Value create) {
            auto id = AddPosition(values, position);
            return values.Invoke(compute, values.Read({values.Input(0)}), {id, values.Cast(create, factory)});
        };
        return plan.TransformArgument(source, wrap, factory);
    }

    bool Arguments(Call call, Frame const &frame)
    {
        std::vector<api::Argument> wrapped;
        call.ForEachArgument([&](api::Argument arg, api::Parameter param, bool last) {
            if (param && !Track(param, last, trackContent)) {
                return;
            }
            auto value = arg.WithoutCast();
            auto wrap = [](QualifiedName annotation) { return Matches(annotation, "memo_wrap", "MemoWrap"); };
            if (value.IsLambda() || value.IsObjectLiteral() || param.HasAnnotation(wrap)) {
                wrapped.push_back(arg);
            }
        });
        // The runtime numbers the slots of one call from right to left.
        frame->count += static_cast<int32_t>(wrapped.size());
        auto slot = frame->count;
        for (auto arg : wrapped) {
            --slot;
            if (arg.IsLambda() && frame->cached) {
                auto load = [frame, slot, type = arg.GetType()](Values const &values, Value create) {
                    return frame->Load(values, slot, create, type);
                };
                if (!plan.TransformArgument(arg, load)) {
                    return false;
                }
            } else if (!WrapCompute(arg)) {
                return false;
            }
        }
        return true;
    }

    bool Run(api::Module module)
    {
        bool valid = true;
        std::vector<Call> intrinsics;
        std::vector<Call> calls;
        module.Visit([&](Function fn) { valid &= RegisterBody(fn); },
                     [&](Call call) {
                         auto target = call.TopLevelTarget();
                         if (target.module == "arkui.incremental.runtime.internals" &&
                             (target.name == "__key" || target.name == "__id" || target.name == "__context")) {
                             intrinsics.push_back(call);
                         }
                         if (call.Kind() == &MEMO) {
                             calls.push_back(call);
                         }
                     });
        if (!valid) {
            return false;
        }
        // The ABI assigns keys before scopes, then visits calls in source order.
        for (auto call : intrinsics) {
            auto name = call.TopLevelTarget().name;
            auto key = name == "__key" ? positions.Next("__key") : 0;
            auto replace = [name, key](Values const &values) {
                if (values.InputCount() < PREFIX_SIZE) {
                    return Value {};
                }
                return name == "__key" ? values.Int32(key) : values.Read({values.Input(name == "__id" ? 1 : 0)});
            };
            if (!plan.ReplaceStaticCall(call, replace)) {
                return false;
            }
        }
        for (auto const &frame : cached) {
            frame->position = positions.Next();
        }
        for (auto call : calls) {
            auto frame = Enclosing(call);
            if (!frame || !Arguments(call, frame)) {
                return false;
            }
            auto supply = [position = positions.Next()](Values const &values) {
                return std::vector<Value> {values.Read({values.Input(0)}), AddPosition(values, position)};
            };
            if (!plan.SupplyImplicitArguments(call, supply)) {
                return false;
            }
        }
        // All lazy arguments are now known, including ones containing intrinsics.
        for (auto call : intrinsics) {
            if (!Enclosing(call)) {
                return false;
            }
        }
        return true;
    }
};

Type MemoContext(api::Transforms const &plan, api::Module module)
{
    auto key = plan.LookupType(module, "__memo_id_type");
    auto context = plan.LookupType(module, "__memo_context_type");
    return plan.types.IsInt(key) && context.IsReference() ? context : Type {};
}

std::string_view ContextLocator()
{
    auto *locator = std::getenv("ARKUI3_MEMO_CONTEXT");
    return locator == nullptr ? STATE_MODULE : std::string_view(locator);
}

bool Parse(api::Context *context)
{
    if (!api::RegisterCallableKind(context, MEMO)) {
        return false;
    }
    auto select = [](std::string_view name) { return !Skip(name); };
    auto locator = ContextLocator();
    return locator.empty() || api::RequireModule(context, select, locator);
}

bool Lower(api::Context *context, bool trackContent)
{
    return api::RegisterTransforms(context, [trackContent](api::Transforms &plan) {
        auto modules = plan.Modules();
        auto provider = plan.RequiredModule(ContextLocator());
        if (!provider) {
            // Building the runtime itself needs no extra import.
            for (auto module : modules) {
                if (module.Name() == STATE_MODULE) {
                    provider = module;
                    break;
                }
            }
        }
        if (!provider) {
            provider = plan.FindDependency(STATE_MODULE);
        }
        auto state = MemoContext(plan, provider);
        if (state && !plan.SetImplicitParameters(MEMO, {state, plan.types.Int()})) {
            return false;
        }
        auto runtime = std::make_shared<Runtime>(plan.types);
        for (auto module : modules) {
            ModuleLowering lowering {plan, runtime, state, trackContent, Positions(module)};
            if (!lowering.Run(module)) {
                return false;
            }
        }
        return true;
    });
}

bool Enabled(const char *name)
{
    auto *value = std::getenv(name);
    return value != nullptr && std::string_view(value) == "1";
}
}  // namespace
}  // namespace memo

extern "C" void memo_AfterParse(ark::es2panda::plugin::Context *context)
{
    if (!memo::Parse(context)) {
        ark::es2panda::plugin::Fail(context, "Cannot register the memo callable kind or load its runtime module.");
    }
}

extern "C" void memo_AfterCheck(ark::es2panda::plugin::Context *context)
{
    if (!memo::Lower(context, memo::Enabled("ARKUI3_MEMO_TRACK_CONTENT"))) {
        ark::es2panda::plugin::Fail(context, "Cannot lower memo functions and calls.");
    } else if (memo::Enabled("ARKUI3_MEMO_VERBOSE")) {
        std::cout << "Completed native memo lowering\n";
    }
}
