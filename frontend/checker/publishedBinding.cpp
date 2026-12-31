/**
 * Copyright (c) 2027 Huawei Device Co., Ltd.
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

#include "checker/publishedBinding.h"

#include "checker/checker.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeParameter.h"
#include "generated/diagnostic.h"
#include "ir/astNode.h"
#include "parser/program/program.h"
#include "public/include/arkts/callable.h"
#include "schemaMetadataGenerated.h"
#include "varbinder/declaration.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <unordered_map>

namespace ark::es2panda::checker {

BindingOrigin OriginOf(varbinder::Variable *binding)
{
    auto *decl = binding->Declaration();
    auto kind = static_cast<uint8_t>(decl->Type());
    if (decl->IsModuleNamespaceDecl()) {
        auto *target = decl->AsModuleNamespaceDecl()->Target();
        if (target != nullptr) {
            return {target->ModuleName(), {}, kind};
        }
    }
    return {binding->GetScope()->DeclaringProgram()->ModuleName(), binding->Name().Utf8(), kind};
}

namespace {
// Parameter names and local import spellings do not identify an overload.
// Use nominal origins and type parameter positions. Erasure alone would
// conflate e.g. Array<A> and Array<B> after a provider replacement.
class SignatureKey final {
public:
    static std::string Build(const Signature *signature)
    {
        SignatureKey key(signature->Domain());
        key.Append(signature);
        return std::move(key.key_);
    }

private:
    explicit SignatureKey(const GlobalTypeContext &types) : runtime_(types) {}

    void Name(std::string_view text)
    {
        key_ += std::to_string(text.size());
        key_ += ':';
        key_ += text;
    }

    void Append(const Signature *signature)
    {
        const auto depth = parameters_.size();
        key_ += '<';
        for (auto *parameter : signature->TypeParams()) {
            parameters_.push_back(parameter->AsTypeParameter()->GetOriginal());
        }
        for (auto *param : signature->TypeParams()) {
            Append(param->AsTypeParameter()->GetConstraintType());
            Append(param->AsTypeParameter()->GetDefaultType());
        }
        key_ += '>';
        if (signature->Kind() != nullptr) {
            Name(signature->Kind()->name);
        }
        if (signature->IsExtensionFunction()) {
            key_ += 'e';
        }
        key_ += std::to_string(signature->MinArgCount());
        key_ += '(';
        for (auto *param : signature->Params()) {
            Append(param->TsType());
        }
        if (signature->HasRestParameter()) {
            key_ += '*';
            Append(signature->RestVar()->TsType());
        }
        key_ += ')';
        Append(signature->ReturnType());
        parameters_.resize(depth);
    }

    void Append(const Type *type)
    {
        if (type == nullptr) {
            key_ += '-';
            return;
        }
        auto cycle = std::find(active_.begin(), active_.end(), type);
        if (cycle != active_.end()) {
            key_ += '@' + std::to_string(cycle - active_.begin()) + ';';
            return;
        }
        active_.push_back(type);
        key_ += std::to_string(static_cast<uint64_t>(type->TypeFlags()));
        key_ += '[';
        if (type->IsTypeParameter()) {
            auto *param = type->AsTypeParameter()->GetOriginal();
            const auto it = std::find(parameters_.begin(), parameters_.end(), param);
            key_ += std::to_string(it - parameters_.begin());
        } else if (type->IsArrowType()) {
            Append(type->AsArrowType()->ArrowSignature());
        } else if (type->IsObjectType()) {
            auto name = std::string(runtime_.Get(type).name.Utf8());
            std::replace(name.begin(), name.end(), '/', '.');
            Name(name);
            for (auto *argument : type->AsObjectType()->TypeArguments()) {
                Append(argument);
            }
        } else if (type->IsArrayType()) {
            key_ += type->AsArrayType()->IsValueArray() ? 'v' : 'f';
            Append(type->AsArrayType()->ElementType());
        } else {
            type->Iterate([this](auto *child) { Append(child); });
        }
        key_ += ']';
        active_.pop_back();
    }

    RuntimeTypeQuery runtime_;
    std::vector<const TypeParameter *> parameters_;
    std::vector<const Type *> active_;
    std::string key_;
};
}  // namespace

std::vector<std::string> PublishedSignatures(Checker *checker, varbinder::Variable *binding)
{
    std::vector<std::string> result;
    if (binding->Declaration()->IsFunctionDecl()) {
        auto *type = checker->GetTypeOfVariable(binding);
        if (type->IsMethodType()) {
            for (auto *signature : type->AsMethodType()->CallSignatures()) {
                result.push_back(SignatureKey::Build(signature));
            }
        }
    }
    return result;
}

varbinder::Variable *Checker::PublishedBinding(const Metadata::ReExport *published, varbinder::Variable *target)
{
    if (published == nullptr || target == nullptr) {
        return target;
    }
    auto origin = OriginOf(target);
    if (origin.module != published->provider()->string_view() || origin.local != published->local()->string_view() ||
        origin.kind != published->kind()) {
        return nullptr;
    }
    if (published->signatures() == nullptr) {
        return target;
    }
    if (!target->IsLocalVariable() || !target->Declaration()->IsFunctionDecl()) {
        return nullptr;
    }
    // A client may also import the provider directly. Keep its full method
    // group intact and resolve the re-export's view on first semantic use.
    auto *original = target->AsLocalVariable()->Original();
    auto [first, end] = publishedMethods_.equal_range(original);
    for (auto it = first; it != end; ++it) {
        auto *record = it->second.record;
        auto *a = record->signatures();
        auto *b = published->signatures();
        if (record == published || std::equal(a->begin(), a->end(), b->begin(), b->end(), [](auto *x, auto *y) {
                return x->string_view() == y->string_view();
            })) {
            return it->second.view;
        }
    }
    auto *view = Allocator()->New<varbinder::LocalVariable>(original);
    publishedMethods_.emplace(original, PublishedMethod {published, view});
    return view;
}

Type *Checker::PublishedMethodType(varbinder::Variable *binding, Type *group)
{
    auto [first, end] = publishedMethods_.equal_range(binding->AsLocalVariable()->Original());
    auto it = std::find_if(first, end, [binding](const auto &entry) { return entry.second.view == binding; });
    if (it == end || !group->IsMethodType()) {
        return group;
    }
    const auto *record = it->second.record;
    auto *method = group->AsMethodType();
    std::unordered_map<std::string, const Signature *> available;
    for (auto *signature : method->CallSignatures()) {
        available.emplace(SignatureKey::Build(signature), signature);
    }
    ArenaVector<const Signature *> selected(Allocator()->Adapter());
    for (auto *key : *record->signatures()) {
        auto found = available.find(key->str());
        if (found == available.end()) {
            LogError(diagnostic::MISSING_REEXPORTED_OVERLOAD,
                     {record->provider()->string_view(), record->local()->string_view(), record->name()->string_view()},
                     binding->Declaration()->Node()->Start());
            return binding->SetTsType(GlobalTypeError());
        }
        selected.push_back(found->second);
        available.erase(found);
    }
    return binding->SetTsType(method->WithSignatures(std::move(selected)));
}
}  // namespace ark::es2panda::checker
