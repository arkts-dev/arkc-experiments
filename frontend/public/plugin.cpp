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

#include "public/include/arkts/plugin.h"

#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/scopeContext.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/tir/build.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/ets/parameterExpression.h"
#include "ir/module/importDeclaration.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/module/importSpecifier.h"
#include "ir/ts/tsAsExpression.h"
#include "libarkbase/utils/small_vector.h"
#include "parser/parser.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/diagnosticEngine.h"
#include "util/helpers.h"
#include "util/importPathManager.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <memory>
#include <utility>

namespace ark::es2panda::plugin {
namespace detail {

// Only this translation unit knows what each public identity denotes.
template <class View, class Native>
struct Link {
    static View Wrap(Native const *value)
    {
        View view;
        view.id_ = value;
        return view;
    }

    static Native *Get(View view)
    {
        return static_cast<Native *>(const_cast<void *>(view.id_));
    }
};

struct Build {
    compiler::BodyTransforms::Site const &site;
    compiler::FunctionBody const *body {};
    bool started {};
    bool emitted {};
};

struct Plan {
    public_lib::Context *context;
    compiler::BodyTransforms &transforms;
};

using Locals = Link<Local, varbinder::LocalVariable>;
using Methods = Link<Method, checker::Signature const>;

struct Access {
    static Binding Wrap(compiler::LocalBinding input)
    {
        Binding binding;
        binding.storage_ = Locals::Wrap(input.slot);
        binding.getter_ = Methods::Wrap(input.getter);
        binding.setter_ = Methods::Wrap(input.setter);
        return binding;
    }

    static compiler::LocalBinding Unwrap(Binding binding)
    {
        return {Locals::Get(binding.storage_), Methods::Get(binding.getter_), Methods::Get(binding.setter_)};
    }

    static Values At(Build &build)
    {
        return Values(build);
    }

    static Body InBody(Build &build)
    {
        return Body(build);
    }

    static Transforms Register(Context *context, Plan &plan)
    {
        return Transforms(Types(context), plan);
    }
};
}  // namespace detail

namespace {
using ModuleRef = detail::Link<Module, parser::Program>;
using Functions = detail::Link<Function, ir::ScriptFunction const>;
using Parameters = detail::Link<Parameter, ir::ParameterExpression const>;
using Calls = detail::Link<Call, ir::CallExpression const>;
using Arguments = detail::Link<Argument, ir::Expression const>;
using TypeRef = detail::Link<Type, checker::Type>;
using ValueRef = detail::Link<Value, tir::Value const>;
using compiler::BodyTransforms;
using detail::Access;
using detail::Build;
using detail::Locals;
using detail::Methods;

bool AtPhase(Context *ctx, public_lib::Stage stage)
{
    return ctx != nullptr && ctx->state == stage;
}

checker::Signature const *Target(ir::CallExpression const *call)
{
    auto *arrow = call->ArrowView();
    return arrow == nullptr ? call->Signature() : arrow->ArrowSignature();
}

varbinder::LocalVariable *FindMethodMember(checker::Checker *checker, Type owner, std::string_view name)
{
    auto *type = TypeRef::Get(owner);
    if (type == nullptr || !type->IsObjectType()) {
        return nullptr;
    }
    auto *member = type->AsObjectType()->GetOwnProperty(checker, checker::PropertyType::INSTANCE_METHOD, name);
    if (member == nullptr) {
        return nullptr;
    }
    // A read may return the getter's result. The binding holds the applied group.
    if (member->TsType() == nullptr) {
        checker->GetTypeOfVariable(member);
    }
    auto *group = member->TsType();
    return group != nullptr && group->IsMethodType() ? member : nullptr;
}
}  // namespace

bool RegisterCallableKind(Context *ctx, CallableKind const &kind)
{
    if (!AtPhase(ctx, public_lib::Stage::PARSED) || kind.name.empty() || kind.matches == nullptr) {
        return false;
    }
    for (auto *existing : ctx->callableKinds) {
        if (existing->name == kind.name) {
            return false;
        }
    }
    ctx->callableKinds.push_back(&kind);
    return true;
}

static std::vector<parser::Program *> SelectedPrograms(Context *ctx, bool (*select)(std::string_view))
{
    std::vector<parser::Program *> programs;
    compiler::ProgramsToBeEmittedSelector::Apply(ctx, [&](parser::Program *program) {
        if (select(program->ModuleName())) {
            programs.push_back(program);
        }
        return true;
    });
    return programs;
}

bool RequireModule(Context *ctx, bool (*select)(std::string_view), std::string_view locator)
{
    if (!AtPhase(ctx, public_lib::Stage::PARSED) || select == nullptr || locator.empty()) {
        return false;
    }
    auto programs = SelectedPrograms(ctx, select);
    if (programs.empty()) {
        return true;
    }
    auto &provider = ctx->pluginModules[std::string(locator)];
    for (auto *program : programs) {
        auto *target = ctx->parser->GetImportPathManager()->LoadDependency(program, locator);
        if (target == nullptr) {
            return false;
        }
        if (provider != nullptr && provider != target) {
            Fail(ctx, "The same plugin dependency resolves to different modules across the compilation inputs.");
            return false;
        }
        provider = target;
    }
    ctx->parser->ParseSources();
    return !ctx->diagnosticEngine->IsAnyError();
}

bool ImportNames(Context *ctx, bool (*select)(std::string_view), std::string_view from,
                 std::initializer_list<std::string_view> names)
{
    if (!AtPhase(ctx, public_lib::Stage::PARSED) || select == nullptr || from.empty() || names.size() == 0 ||
        std::any_of(names.begin(), names.end(), [](std::string_view name) { return name.empty(); })) {
        return false;
    }
    auto programs = SelectedPrograms(ctx, select);
    if (programs.empty()) {
        return true;
    }
    auto *allocator = ctx->Allocator();
    auto path = util::UString(from, allocator).View();
    for (auto *program : programs) {
        ArenaVector<ir::AstNode *> specifiers(allocator->Adapter());
        specifiers.reserve(names.size());
        for (auto name : names) {
            auto spelling = util::UString(name, allocator).View();
            auto *local = ctx->AllocNode<ir::Identifier>(spelling, allocator);
            specifiers.push_back(ctx->AllocNode<ir::ImportSpecifier>(local));
        }
        auto *root = program->Ast();
        auto *source = ctx->AllocNode<ir::StringLiteral>(path);
        source->SetRange(root->Range());
        auto *decl = ctx->parser->BuildImportDeclaration(ir::ImportKinds::ALL, std::move(specifiers), source, program);
        decl->SetParent(root);
        decl->SetRange(root->Range());
        auto &statements = root->StatementsForUpdates();
        statements.insert(statements.begin(), decl);
    }
    ctx->parser->ParseSources();
    return !ctx->diagnosticEngine->IsAnyError();
}

void Fail(Context *ctx, std::string_view message)
{
    if (ctx != nullptr && ctx->state != public_lib::Stage::FAILED) {
        ctx->state = public_lib::Stage::FAILED;
        if (!ctx->diagnosticEngine->IsAnyError()) {
            ctx->diagnosticEngine->LogDiagnostic(diagnostic::PLUGIN_FAILURE, {message});
        }
    }
}

bool Type::IsReference() const
{
    return *this && TypeRef::Get(*this)->IsReferenceType();
}

bool Type::IsFunction() const
{
    return *this && TypeRef::Get(*this)->IsArrowType();
}

Type Type::MutableArrayElement() const
{
    auto *type = TypeRef::Get(*this);
    if (type == nullptr || !type->IsArrayType() || type->HasTypeFlag(checker::TypeFlag::READONLY)) {
        return {};
    }
    return TypeRef::Wrap(type->AsArrayType()->ElementType());
}

Type Method::Result() const
{
    return *this ? TypeRef::Wrap(Methods::Get(*this)->ReturnType()) : Type {};
}

Type Method::ParameterType(size_t index) const
{
    auto *method = Methods::Get(*this);
    return method != nullptr && index < method->ArgCount() ? TypeRef::Wrap(method->Params()[index]->TsType()) : Type {};
}

Type Local::GetType() const
{
    return *this ? TypeRef::Wrap(Locals::Get(*this)->TsType()) : Type {};
}

Type Binding::GetType() const
{
    return getter_ ? getter_.Result() : storage_.GetType();
}

Type Types::Int() const
{
    return TypeRef::Wrap(context_->GetChecker()->GlobalIntType());
}

Type Types::Object() const
{
    return TypeRef::Wrap(context_->GetChecker()->GlobalObjectType());
}

Type Types::Undefined() const
{
    return TypeRef::Wrap(context_->GetChecker()->GlobalUndefinedType());
}

bool Types::IsInt(Type type) const
{
    return type && context_->GetChecker()->MaybeUnboxType(TypeRef::Get(type))->IsIntType();
}

Type Types::Box(Type type) const
{
    return type ? TypeRef::Wrap(context_->GetChecker()->MaybeBoxType(TypeRef::Get(type))) : Type {};
}

Type Types::NonNullish(Type type) const
{
    return type ? TypeRef::Wrap(context_->GetChecker()->GetNonNullishType(TypeRef::Get(type))) : Type {};
}

bool Types::IsSubtype(Type type, Type base) const
{
    return type && base && context_->GetChecker()->Relation()->IsSubtypeOf(TypeRef::Get(type), TypeRef::Get(base));
}

bool Types::Identical(Type left, Type right) const
{
    return left && right && context_->GetChecker()->Relation()->IsIdenticalTo(TypeRef::Get(left), TypeRef::Get(right));
}

Method Types::Getter(Type owner, std::string_view name) const
{
    auto *checker = context_->GetChecker();
    auto *member = FindMethodMember(checker, owner, name);
    if (member == nullptr) {
        return {};
    }
    auto *group = member->TsType()->AsMethodType();
    return Methods::Wrap(checker::ResolveOrdinaryGetter(checker, group, member->Declaration()->Node()->Start()));
}

Method Types::InstanceMethod(Type owner, std::string_view name) const
{
    auto *member = FindMethodMember(context_->GetChecker(), owner, name);
    if (member == nullptr) {
        return {};
    }
    auto *group = member->TsType()->AsMethodType();
    if (group->HasGetter() || group->HasSetter() || group->CallSignatures().size() != 1) {
        return {};
    }
    return Methods::Wrap(group->CallSignatures().front());
}

Method Types::Specialize(Method method, Type argument) const
{
    auto *signature = Methods::Get(method);
    auto *type = TypeRef::Get(argument);
    if (signature == nullptr || signature->TypeParams().size() != 1 || type == nullptr || type->IsVoidType() ||
        type->IsNeverType()) {
        return {};
    }
    auto *parameter = signature->TypeParams().front()->AsTypeParameter();
    auto *relation = context_->GetChecker()->Relation();
    if (!relation->IsSubtypeOf(type, parameter->GetConstraintType())) {
        return {};
    }
    checker::Substitution substitution {{parameter, type}};
    return Methods::Wrap(signature->ApplyTypeArguments(relation, &substitution));
}

std::string_view Parameter::Name() const
{
    return *this ? Parameters::Get(*this)->Ident()->Name().Utf8() : std::string_view {};
}

bool Parameter::HasAnnotation(AnnotationMatch match) const
{
    return *this && match != nullptr && checker::MatchesAnnotation(Parameters::Get(*this)->Annotations(), match);
}

Local Parameter::Storage() const
{
    auto *variable = *this ? Parameters::Get(*this)->Variable() : nullptr;
    return variable != nullptr && variable->IsLocalVariable() ? Locals::Wrap(variable->AsLocalVariable()) : Local {};
}

CallableKind const *Function::Kind() const
{
    return Functions::Get(*this)->Signature()->Kind();
}

bool Function::HasAnnotation(AnnotationMatch match) const
{
    return match != nullptr && checker::MatchesAnnotation(Functions::Get(*this)->Annotations(), match);
}

bool Function::OwnerHasAnnotation(AnnotationMatch match) const
{
    auto *owner = util::Helpers::GetContainingClassDefinition(Functions::Get(*this));
    return owner != nullptr && match != nullptr && checker::MatchesAnnotation(owner->Annotations(), match);
}

Local Function::DispatchReceiver() const
{
    auto *fn = Functions::Get(*this);
    if (fn->IsArrow() || fn->HasReceiver() || util::Helpers::GetContainingClassDefinition(fn) == nullptr) {
        return {};
    }
    return Locals::Wrap(compiler::LexicalReceiver(fn));
}

size_t Function::ParameterCount() const
{
    auto *signature = Functions::Get(*this)->Signature();
    return signature->ArgCount() + static_cast<size_t>(signature->HasRestParameter());
}

Parameter Function::ParameterAt(size_t index) const
{
    auto const &params = Functions::Get(*this)->Params();
    return index < params.size() ? Parameters::Wrap(params[index]->AsParameterExpression()) : Parameter {};
}

Type Argument::GetType() const
{
    return TypeRef::Wrap(Arguments::Get(*this)->TsType());
}

bool Argument::IsLambda() const
{
    return Arguments::Get(*this)->IsArrowFunctionExpression();
}

bool Argument::IsObjectLiteral() const
{
    return Arguments::Get(*this)->IsObjectExpression();
}

Argument Argument::WithoutCast() const
{
    auto *expression = Arguments::Get(*this);
    return expression->IsTSAsExpression() ? Arguments::Wrap(expression->AsTSAsExpression()->Expr()) : *this;
}

CallableKind const *Call::Kind() const
{
    return Target(Calls::Get(*this))->Kind();
}

QualifiedName Call::TopLevelTarget() const
{
    auto *selected = Calls::Get(*this)->Signature();
    if (selected == nullptr || !selected->HasFunction() || selected->Owner() == nullptr) {
        return {};
    }
    auto *function = selected->Function();
    auto *scope = function->Scope();
    auto *module = scope == nullptr ? nullptr : scope->DeclaringProgram();
    if (module == nullptr || function->Id() == nullptr || module->GlobalClass() != selected->Owner()->GetDeclNode()) {
        return {};
    }
    return {module->ModuleName(), function->Id()->Name().Utf8()};
}

void Call::ForEachArgument(std::function<void(Argument, Parameter, bool)> const &visit) const
{
    auto *call = Calls::Get(*this);
    auto *target = Target(call);
    size_t count = target->ArgCount();
    auto argument = [&](ir::Expression const *expr, size_t index) {
        auto *decl = index < count ? target->Params()[index]->Declaration() : nullptr;
        auto *node = decl == nullptr ? nullptr : decl->Node();
        auto *param = node != nullptr && node->IsParameterExpression() ? node->AsParameterExpression() : nullptr;
        visit(Arguments::Wrap(expr), Parameters::Wrap(param), index + 1U == count);
    };
    size_t index = ir::GetExtensionReceiver(call) != nullptr || call->Factory() != nullptr ? 1U : 0U;
    for (auto *arg : call->Arguments()) {
        argument(arg, index++);
    }
    if (auto *trailing = call->TrailingLambda()) {
        argument(trailing, count == 0 ? 0 : count - 1U);
    }
}

std::string_view Module::Name() const
{
    return ModuleRef::Get(*this)->ModuleName();
}

std::string Module::FileName() const
{
    return std::string(ModuleRef::Get(*this)->FileNameWithExtension().Utf8());
}

void Module::Visit(std::function<void(Function)> const &function, std::function<void(Call)> const &call) const
{
    ModuleRef::Get(*this)->Ast()->IterateRecursively([&](ir::AstNode const *node) {
        if (node->IsScriptFunction()) {
            auto *fn = node->AsScriptFunction();
            if (fn->Signature() != nullptr && fn->Body() != nullptr) {
                function(Functions::Wrap(fn));
            }
        } else if (node->IsCallExpression() && Target(node->AsCallExpression()) != nullptr) {
            call(Calls::Wrap(node->AsCallExpression()));
        }
    });
}

size_t Values::InputCount() const
{
    return build_.site.inputs.Size();
}

Local Values::Input(size_t index) const
{
    return index < InputCount() ? Locals::Wrap(build_.site.inputs[index]) : Local {};
}

Value Values::Int32(int32_t value) const
{
    return ValueRef::Wrap(build_.site.values.CreateInt32(value));
}

Value Values::AddInt32(Value left, Value right) const
{
    return ValueRef::Wrap(build_.site.values.CreateAdd(ValueRef::Get(left), ValueRef::Get(right)));
}

Value Values::Read(Binding binding) const
{
    return binding ? ValueRef::Wrap(Access::Unwrap(binding).Read(build_.site.values)) : Value {};
}

Value Values::Cast(Value value, Type type) const
{
    return ValueRef::Wrap(build_.site.values.CreateCast(ValueRef::Get(value), TypeRef::Get(type)));
}

Value Values::Invoke(Method method, Value receiver, std::initializer_list<Value> arguments) const
{
    SmallVector<tir::Value const *, 4U> inputs;
    for (auto argument : arguments) {
        inputs.push_back(ValueRef::Get(argument));
    }
    auto *result = build_.site.values.CreateVirtualCall(Methods::Get(method), ValueRef::Get(receiver),
                                                        {inputs.data(), inputs.size()});
    return ValueRef::Wrap(result);
}

Value Values::LoadElement(Value array, Value index) const
{
    return ValueRef::Wrap(build_.site.values.CreateElement(ValueRef::Get(array), ValueRef::Get(index)));
}

Value Values::StoreElement(Value array, Value index, Value value) const
{
    if (!value) {
        return {};
    }
    return ValueRef::Wrap(
        build_.site.values.CreateElement(ValueRef::Get(array), ValueRef::Get(index), ValueRef::Get(value)));
}

Value Values::Coalesce(Value left, Value right, Type result) const
{
    auto *value = build_.site.values.CreateCoalesce(build_.site.scope, ValueRef::Get(left), ValueRef::Get(right),
                                                    TypeRef::Get(result));
    return ValueRef::Wrap(value);
}

Type Body::Result() const
{
    return TypeRef::Wrap(build_.body->result);
}

size_t Body::ParameterCount() const
{
    return build_.body->parameters.Size();
}

Binding Body::ParameterAt(size_t index) const
{
    if (index >= ParameterCount()) {
        return {};
    }
    return Access::Wrap(build_.body->parameters[index].input);
}

bool Body::IsWritten(size_t index) const
{
    return index < ParameterCount() && build_.body->parameters[index].written;
}

Local Body::Bind(Value initializer) const
{
    return !build_.started && initializer ? Locals::Wrap(build_.body->Bind(ValueRef::Get(initializer))) : Local {};
}

bool Body::BindReceiver(Binding receiver) const
{
    return !build_.started && build_.body->BindReceiver(Access::Unwrap(receiver));
}

bool Body::Evaluate(Value effect) const
{
    return !build_.started && build_.body->Evaluate(ValueRef::Get(effect));
}

bool Body::ReturnIf(Value condition, Value result) const
{
    return !build_.started && build_.body->ReturnIf(ValueRef::Get(condition), ValueRef::Get(result));
}

bool Body::EmitSource(std::vector<Binding> const &reads, std::function<Value(Value)> const &onReturn,
                      std::initializer_list<Local> inputs) const
{
    if (std::exchange(build_.started, true)) {
        return false;
    }
    SmallVector<compiler::LocalBinding, 4U> parameters;
    for (auto binding : reads) {
        parameters.push_back(Access::Unwrap(binding));
    }
    SmallVector<varbinder::LocalVariable *, 4U> slots;
    for (auto input : inputs) {
        if (!input) {
            return false;
        }
        slots.push_back(Locals::Get(input));
    }
    compiler::FunctionBody::ReturnMapper map;
    if (onReturn) {
        map = [&](tir::Value const *source) { return ValueRef::Get(onReturn(ValueRef::Wrap(source))); };
    }
    build_.emitted = build_.body->EmitSource({parameters.data(), parameters.size()}, map, {slots.data(), slots.size()});
    return build_.emitted;
}

std::vector<Module> Transforms::Modules() const
{
    std::vector<Module> modules;
    compiler::ProgramsToBeEmittedSelector::Apply(plan_.context, [&](parser::Program *program) {
        modules.push_back(ModuleRef::Wrap(program));
        return true;
    });
    return modules;
}

Module Transforms::RequiredModule(std::string_view locator) const
{
    const auto &modules = plan_.context->pluginModules;
    auto it = modules.find(std::string(locator));
    return it == modules.end() ? Module {} : ModuleRef::Wrap(it->second);
}

Module Transforms::FindDependency(std::string_view name) const
{
    Module result;
    plan_.context->parserProgram->GetExternalDecls()->Visit([&](auto *program) {
        if (!result && program->ModuleName() == name) {
            result = ModuleRef::Wrap(program);
        }
    });
    return result;
}

Type Transforms::LookupType(Module module, std::string_view name) const
{
    auto *program = ModuleRef::Get(module);
    if (program == nullptr) {
        return {};
    }
    auto *checker = plan_.context->GetChecker();
    varbinder::GlobalScopeContext global(checker->Binder(), program);
    checker::ScopeContext scope(checker, program->GlobalScope());
    auto *binding = checker->Binder()->FindNamedExport(program, name);
    if (binding == nullptr) {
        return {};
    }
    auto *decl = binding->Declaration();
    if (!decl->IsTypeAliasDecl() && !decl->IsClassDecl() && !decl->IsInterfaceDecl() && !decl->IsEnumDecl()) {
        return {};
    }
    auto *type = checker->GetTypeOfVariable(binding);
    return TypeRef::Wrap(type != nullptr && type->IsTypeAliasType() ? type->AsTypeAliasType()->GetTargetType() : type);
}

void Transforms::Error(Function function, std::string_view message) const
{
    plan_.context->diagnosticEngine->LogDiagnostic(diagnostic::PLUGIN_REJECTED_SOURCE, {message},
                                                   Functions::Get(function)->Start());
}

void Transforms::Error(Call call, std::string_view message) const
{
    plan_.context->diagnosticEngine->LogDiagnostic(diagnostic::PLUGIN_REJECTED_SOURCE, {message},
                                                   Calls::Get(call)->Start());
}

bool Transforms::SetImplicitParameters(CallableKind const &kind, std::initializer_list<Type> parameters)
{
    auto const &kinds = plan_.context->callableKinds;
    if (parameters.size() != kind.implicitArguments || std::find(kinds.begin(), kinds.end(), &kind) == kinds.end()) {
        return false;
    }
    std::vector<checker::Type *> prefix;
    for (auto parameter : parameters) {
        if (!parameter) {
            return false;
        }
        prefix.push_back(TypeRef::Get(parameter));
    }
    return plan_.transforms.prefixes.emplace(&kind, std::move(prefix)).second;
}

bool Transforms::TransformBody(Function function, std::function<bool(Body const &)> transform,
                               std::initializer_list<Local> explicitInputs)
{
    if (!function || !transform || (explicitInputs.size() != 0 && function.Kind() != nullptr)) {
        return false;
    }
    auto *fn = Functions::Get(function);
    std::vector<varbinder::LocalVariable *> inputs;
    for (auto input : explicitInputs) {
        if (!input || std::none_of(fn->Params().begin(), fn->Params().end(), [&](auto *param) {
                return param->AsParameterExpression()->Variable() == Locals::Get(input);
            })) {
            return false;
        }
        inputs.push_back(Locals::Get(input));
    }
    auto apply = [transform = std::move(transform)](compiler::FunctionBody const &body) {
        BodyTransforms::Site site {body.values, body.Scope(), body.leading};
        Build build {site, &body};
        return transform(Access::InBody(build)) && build.emitted;
    };
    if (!plan_.transforms.bodies.emplace(fn, std::move(apply)).second) {
        return false;
    }
    if (!inputs.empty()) {
        plan_.transforms.explicitInputs.emplace(fn, std::move(inputs));
    }
    return true;
}

Function Transforms::CaptureInputs(Call call)
{
    auto &transforms = plan_.transforms;
    SmallVector<ir::AstNode const *, 4U> captures;
    for (ir::AstNode const *node = Calls::Get(call); node != nullptr; node = node->Parent()) {
        if (transforms.IsThunk(node)) {
            captures.push_back(node);
        }
        if (!node->IsScriptFunction()) {
            continue;
        }
        auto *fn = node->AsScriptFunction();
        if (transforms.bodies.count(fn) != 0) {
            transforms.capturesInputs.insert(captures.begin(), captures.end());
            return Functions::Wrap(fn);
        }
        if (!fn->IsArrow()) {
            break;
        }
        captures.push_back(fn);
    }
    return {};
}

bool Transforms::SupplyImplicitArguments(Call call, std::function<std::vector<Value>(Values const &)> supply)
{
    if (!call || !supply || call.Kind() == nullptr || plan_.transforms.replacements.count(Calls::Get(call)) != 0) {
        return false;
    }
    auto apply = [supply = std::move(supply)](BodyTransforms::Site const &site,
                                              ArenaVector<tir::Value const *> &inputs) {
        Build build {site};
        for (auto value : supply(Access::At(build))) {
            inputs.push_back(ValueRef::Get(value));
        }
    };
    return plan_.transforms.calls.emplace(Calls::Get(call), std::move(apply)).second;
}

bool Transforms::ReplaceStaticCall(Call call, std::function<Value(Values const &)> replace)
{
    if (!call || !replace || plan_.transforms.calls.count(Calls::Get(call)) != 0) {
        return false;
    }
    auto *source = Calls::Get(call);
    auto *target = source->Signature();
    if (target == nullptr || !target->HasSignatureFlag(checker::SignatureFlags::STATIC) || !target->Params().empty() ||
        !source->Arguments().empty() || source->TrailingLambda() != nullptr) {
        return false;
    }
    auto apply = [replace = std::move(replace)](BodyTransforms::Site const &site) {
        Build build {site};
        return ValueRef::Get(replace(Access::At(build)));
    };
    return plan_.transforms.replacements.emplace(source, std::move(apply)).second;
}

bool Transforms::TransformArgument(Argument argument, std::function<Value(Values const &, Value)> transform,
                                   Type factory)
{
    if (!argument || !transform || (factory && !factory.IsFunction())) {
        return false;
    }
    auto apply = [transform = std::move(transform)](BodyTransforms::Site const &site, tir::Value const *input) {
        Build build {site};
        return ValueRef::Get(transform(Access::At(build), ValueRef::Wrap(input)));
    };
    auto *thunk = factory ? TypeRef::Get(factory)->AsArrowType() : nullptr;
    BodyTransforms::Argument edit {std::move(apply), thunk};
    return plan_.transforms.arguments.emplace(Arguments::Get(argument), std::move(edit)).second;
}

bool RegisterTransforms(Context *ctx, std::function<bool(Transforms &)> const &registerTransforms)
{
    if (!AtPhase(ctx, public_lib::Stage::CHECKED) || !registerTransforms || ctx->bodyTransforms != nullptr) {
        return false;
    }
    auto transforms = std::make_shared<BodyTransforms>();
    detail::Plan plan {ctx, *transforms};
    auto session = Access::Register(ctx, plan);
    return registerTransforms(session) && !ctx->GetChecker()->IsAnyError() &&
           compiler::RegisterTransforms(ctx, std::move(transforms)) && !ctx->GetChecker()->IsAnyError();
}

}  // namespace ark::es2panda::plugin
