# Copyright (c) 2026 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

ets_native_test_helper(ani_test_proxy_invoke
    CPP_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/proxy_invoke_test.cpp
    ETS_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/proxy_invoke_test.ets
    ETS_GTEST_ABC_PATH "ANI_GTEST_ABC_PATH"
    VERIFY_SOURCES true
)

# These VM cases require separate compilation against earlier interface views.
set(proxy_complex_modes int-cpp int-irtoc)
if(PANDA_LLVM_INTERPRETER)
    list(APPEND proxy_complex_modes int-llvmirtoc)
endif()
if(PANDA_COMPILER_ENABLE)
    list(APPEND proxy_complex_modes jit)
    if(NOT CMAKE_CROSSCOMPILING)
        list(APPEND proxy_complex_modes aot)
        if(PANDA_LLVM_AOT)
            list(APPEND proxy_complex_modes llvmaot)
        endif()
    endif()
    if(PANDA_TARGET_ARM64)
        list(APPEND proxy_complex_modes jit-osr)
    endif()
endif()
add_ets_project_test(ets_proxy_complex_tests
    "${CMAKE_CURRENT_SOURCE_DIR}/ProxyComplexTests" "${CMAKE_CURRENT_BINARY_DIR}/ProxyComplexTests"
    "@entry.ProxyComplexTests.ETSGLOBAL::main" caller
    RUNTIME_PROJECTS contracts implementation OPT_LEVEL 2 MODES ${proxy_complex_modes})
