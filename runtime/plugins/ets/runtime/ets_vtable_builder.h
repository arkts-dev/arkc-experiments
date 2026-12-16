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

#ifndef PANDA_PLUGINS_ETS_RUNTIME_ETS_VTABLE_BUILDER_H_
#define PANDA_PLUGINS_ETS_RUNTIME_ETS_VTABLE_BUILDER_H_

#include "runtime/include/vtable_builder_base.h"

namespace ark::ets {

struct EtsVTableOverridePred {
    bool operator()(const MethodInfo *base, const MethodInfo *derv) const
    {
        if (LIKELY(base->IsPublic() || base->IsProtected())) {
            return true;
        }
        if (UNLIKELY(base->IsPrivate())) {
            return false;
        }
        return IsInSamePackage(*base, *derv);
    }

    static bool IsInSamePackage(const MethodInfo &info1, const MethodInfo &info2);
};

class EtsVTableBuilder final : public VTableBuilderBase<false, EtsVTableOverridePred> {
public:
    explicit EtsVTableBuilder(ClassLinkerErrorHandler *errHandler) : VTableBuilderBase(errHandler) {}

private:
    bool ProcessProxyClassMethod(const MethodInfo *info) override;
    bool ProcessDefaultMethod(ITable itable, size_t itableIdx, MethodInfo *info) override;
    void ResolveInterfaceMethodsHook(ITable itable, size_t superItableSize) override;

    std::optional<size_t> FindClassMethod(const MethodInfo *info);
    std::optional<IfaceMethodDispatch> ResolveDefault(ITable itable, size_t superItableSize, Method *method);

    using Methods = InternalArenaVector<Method *>;
    using Declarations = InternalArenaVector<std::pair<Method *, bool>>;
    InternalArenaUnorderedMap<uint32_t, Declarations *> interfaceMethods_ {allocator_};
    Methods candidates_ {allocator_};
};

}  // namespace ark::ets

#endif  // PANDA_PLUGINS_ETS_RUNTIME_ETS_VTABLE_BUILDER_H_
