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

#ifndef ES2PANDA_PLUGIN_API_H
#define ES2PANDA_PLUGIN_API_H

#include "callable.h"

#include <cstdint>
#include <functional>
#include <initializer_list>
#include <string>
#include <vector>

namespace ark::es2panda::public_lib {
struct Context;
}

namespace ark::es2panda::plugin {

// Borrowed for a hook invocation. Its representation is private to the compiler.
using Context = public_lib::Context;

// Parsed hook. RequireModule loads one provider for the plugin without
// adding names to source. ImportNames creates explicit source bindings.
[[nodiscard]] bool RegisterCallableKind(Context *context, CallableKind const &kind);
[[nodiscard]] bool RequireModule(Context *context, bool (*select)(std::string_view), std::string_view locator);
[[nodiscard]] bool ImportNames(Context *context, bool (*select)(std::string_view), std::string_view from,
                               std::initializer_list<std::string_view> names);
void Fail(Context *context, std::string_view message);

namespace detail {
struct Access;
template <class View, class Native>
struct Link;
struct Build;
struct Plan;

// A handle and its borrowed strings are valid only in the originating compilation.
// Copying a handle preserves identity. Default construction represents
// absence. Test an optional result before querying it.
template <class Tag>
class Handle {
public:
    explicit operator bool() const noexcept
    {
        return id_ != nullptr;
    }

    friend bool operator==(Tag left, Tag right) noexcept
    {
        return left.id_ == right.id_;
    }

    struct Hash {
        size_t operator()(Tag key) const noexcept
        {
            return std::hash<const void *> {}(key.id_);
        }
    };

private:
    template <class View, class Native>
    friend struct Link;
    const void *id_ {};
};
}  // namespace detail

class Type final : public detail::Handle<Type> {
public:
    bool IsReference() const;
    bool IsFunction() const;
    Type MutableArrayElement() const;
};

class Method final : public detail::Handle<Method> {
public:
    Type Result() const;
    Type ParameterType(size_t index) const;
};

class Local final : public detail::Handle<Local> {
public:
    Type GetType() const;
};

class Value final : public detail::Handle<Value> {};

// A read is a local or a property of that local. Forwarding a captured
// parameter also preserves its original write operation.
class Binding final {
public:
    Binding() = default;
    Binding(Local storage, Method getter = {}) : storage_(storage), getter_(getter) {}

    explicit operator bool() const noexcept
    {
        return static_cast<bool>(storage_);
    }

    Type GetType() const;

private:
    friend struct detail::Access;
    Local storage_;
    Method getter_;
    Method setter_;
};

class Parameter final : public detail::Handle<Parameter> {
public:
    std::string_view Name() const;
    bool HasAnnotation(AnnotationMatch match) const;
    Local Storage() const;
};

class Function final : public detail::Handle<Function> {
public:
    CallableKind const *Kind() const;
    bool HasAnnotation(AnnotationMatch match) const;
    bool OwnerHasAnnotation(AnnotationMatch match) const;
    Local DispatchReceiver() const;
    size_t ParameterCount() const;
    Parameter ParameterAt(size_t index) const;
};

class Argument final : public detail::Handle<Argument> {
public:
    Type GetType() const;
    bool IsLambda() const;
    bool IsObjectLiteral() const;
    Argument WithoutCast() const;
};

class Call final : public detail::Handle<Call> {
public:
    CallableKind const *Kind() const;
    QualifiedName TopLevelTarget() const;
    // Visit source arguments in evaluation order with the selected formal, if any.
    // The last flag refers to the declaration, including an omitted default.
    void ForEachArgument(std::function<void(Argument, Parameter, bool last)> const &visit) const;
};

class Module final : public detail::Handle<Module> {
public:
    std::string_view Name() const;
    std::string FileName() const;
    // Preorder. Only functions with checked bodies and calls with selected targets.
    void Visit(std::function<void(Function)> const &function, std::function<void(Call)> const &call) const;
};

// Queries shared by registration and deferred body construction. A method
// lookup requires a single instance method. Specialization checks the bound.
class Types {
public:
    Type Int() const;
    bool IsInt(Type type) const;
    Type Box(Type type) const;
    Type NonNullish(Type type) const;
    bool IsSubtype(Type type, Type base) const;
    bool Identical(Type left, Type right) const;
    Type Object() const;
    Type Undefined() const;
    Method Getter(Type owner, std::string_view name) const;
    Method InstanceMethod(Type owner, std::string_view name) const;
    Method Specialize(Method method, Type argument) const;

private:
    friend struct detail::Access;
    explicit Types(Context *ctx) : context_(ctx) {}
    Context *context_;
};

// Builders are borrowed for the duration of a callback. Each operation creates
// an immutable value at the current source location. An invalid operation returns
// an empty handle or false. Propagate failure from the callback.
// Values and newly bound locals belong to the body under construction.
class Values {
public:
    Values(Values const &) = delete;
    Values &operator=(Values const &) = delete;

    size_t InputCount() const;
    Local Input(size_t index) const;
    Value Int32(int32_t value) const;
    Value AddInt32(Value left, Value right) const;
    Value Read(Binding binding) const;
    Value Cast(Value value, Type type) const;
    Value Invoke(Method method, Value receiver, std::initializer_list<Value> arguments = {}) const;
    Value LoadElement(Value array, Value index) const;
    Value StoreElement(Value array, Value index, Value value) const;
    Value Coalesce(Value left, Value right, Type result) const;

protected:
    friend struct detail::Access;
    explicit Values(detail::Build &build) : build_(build) {}
    detail::Build &build_;
};

class Body final : public Values {
public:
    Type Result() const;
    size_t ParameterCount() const;
    Binding ParameterAt(size_t index) const;
    bool IsWritten(size_t index) const;
    Local Bind(Value initializer) const;
    bool BindReceiver(Binding receiver) const;
    bool Evaluate(Value effect) const;
    bool ReturnIf(Value condition, Value result) const;
    // Emit the source exactly once, optionally redirecting parameter reads,
    // mapping source returns and supplying inputs for nested transformations.
    [[nodiscard]] bool EmitSource(std::vector<Binding> const &reads = {},
                                  std::function<Value(Value)> const &onReturn = {},
                                  std::initializer_list<Local> inputs = {}) const;

private:
    friend struct detail::Access;
    explicit Body(detail::Build &build) : Values(build) {}
};

class Transforms final {
public:
    Transforms(Transforms const &) = delete;
    Transforms &operator=(Transforms const &) = delete;

    Types const types;
    std::vector<Module> Modules() const;
    // RequiredModule uses the locator from RequireModule. FindDependency
    // takes the declared name of an already loaded dependency.
    Module RequiredModule(std::string_view locator) const;
    Module FindDependency(std::string_view name) const;
    // A module exposes only its exported types to other modules.
    Type LookupType(Module module, std::string_view name) const;
    void Error(Function function, std::string_view message) const;
    void Error(Call call, std::string_view message) const;

    [[nodiscard]] bool SetImplicitParameters(CallableKind const &kind, std::initializer_list<Type> parameters);
    [[nodiscard]] bool TransformBody(Function function, std::function<bool(Body const &)> transform,
                                     std::initializer_list<Local> explicitInputs = {});
    // Find the nearest transformed body and capture its inputs in intervening
    // lambdas and lazy arguments. Register outer calls before nested ones.
    Function CaptureInputs(Call call);
    [[nodiscard]] bool SupplyImplicitArguments(Call call, std::function<std::vector<Value>(Values const &)> supply);
    // Only parameterless static calls can be replaced without losing operand evaluation.
    [[nodiscard]] bool ReplaceStaticCall(Call call, std::function<Value(Values const &)> replace);
    // Specifying a factory type defers evaluation in a closure of that type.
    [[nodiscard]] bool TransformArgument(Argument argument, std::function<Value(Values const &, Value)> transform,
                                         Type factory = {});

private:
    friend struct detail::Access;
    Transforms(Types queries, detail::Plan &plan) : types(queries), plan_(plan) {}
    detail::Plan &plan_;
};

// Checked hook. The registration callback runs now. The registered operations
// run when the compiler builds typed bodies.
[[nodiscard]] bool RegisterTransforms(Context *context, std::function<bool(Transforms &)> const &registerTransforms);

}  // namespace ark::es2panda::plugin
#endif
