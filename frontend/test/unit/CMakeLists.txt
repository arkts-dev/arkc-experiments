# Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

if(NOT PANDA_REGRESSION_TESTS)
    return()
endif()

add_subdirectory(declgen)
add_subdirectory(arktsconfig-parser)
add_subdirectory(annotations)
add_subdirectory(relative_path)
add_subdirectory(source_file_message)
add_subdirectory(reg_allocator)
add_subdirectory(filepath)
add_subdirectory(relative_file_path_alias)

ets2panda_add_gtest(es2panda_astdumper_tests
    CPP_SOURCES ast_dumper_test.cpp
)

ets2panda_add_gtest(es2panda_name_mangling_tests
    CPP_SOURCES name_mangling_test.cpp
)

ets2panda_add_gtest(es2panda_name_mangling_disasm_tests
    CPP_SOURCES name_mangling_disasm_test.cpp
)

ets2panda_add_gtest(es2panda_union_normalization_tests_1
    CPP_SOURCES union_normalization_test_1.cpp
)
ets2panda_add_gtest(es2panda_union_normalization_tests_2
    CPP_SOURCES union_normalization_test_2.cpp
)

ets2panda_add_gtest(es2panda_global_object_type_tests
    CPP_SOURCES
        controlFlow_test.cpp
        globalObjectType_test.cpp
        loweredNodeContext_test.cpp
        methodBridge_test.cpp
        publicApiRegression_test.cpp
        source_judgment_test.cpp
)

ets2panda_add_gtest(es2panda_union_emit_standard_test
    CPP_SOURCES union_emit_test.cpp
)

ets2panda_add_gtest(es2panda_any_object_emit_test
    CPP_SOURCES any_object_emit_test.cpp
)

if (PANDA_TARGET_LINUX AND PANDA_TARGET_64)
    # ets2panda_add_gtest(sizeof_node_tests #31974
    #     CPP_SOURCES sizeof_node_test.cpp
    # )
endif()

# NOTE: es2panda_rest_parameter_flag test runs a lot of time on qemu, so let's disable it
if (NOT PANDA_QEMU_BUILD)
    ets2panda_add_gtest(es2panda_rest_parameter_flag
        # Both flag fixtures use AsmTest's process memory initialization.
        # CheckerTest executables own a different initialization lifecycle.
        CPP_SOURCES
            methodBridgeFlag_test.cpp
            rest_parameter_flag_test.cpp
    )
    ets2panda_add_gtest(es2panda_extern_flag_tests
        CPP_SOURCES extern_flag_test.cpp
    )
endif()

if (PANDA_TARGET_LINUX AND NOT PANDA_TARGET_MOBILE)
    # NOTE(dkofanov): test manifests unspecified behavior ('CreateDeclarationFile')
    # ets2panda_add_gtest(es2panda_import_path_manager_tests
    #    CPP_SOURCES import_path_manager_linux_test.cpp
    # )
endif()


add_subdirectory(ets_specific_optimizer)
