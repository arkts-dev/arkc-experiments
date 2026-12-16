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

set(suite_target_name ets_debug_session_attach_test_suite)
add_custom_target(${suite_target_name})

# Build native library
set(ani_lib_name ets_debug_session_attach_lib)
panda_add_library(${ani_lib_name} SHARED utils.cpp)
panda_target_include_directories(${ani_lib_name} PRIVATE
    ${PANDA_ETS_PLUGIN_SOURCE}/runtime/ani
    ${PANDA_ROOT}
    ${PANDA_BINARY_ROOT}
)
panda_target_link_libraries(${ani_lib_name}
    ani_interface
    arkruntime
)
panda_add_sanitizers(
    TARGET ${ani_lib_name}
    SANITIZERS ${PANDA_SANITIZERS_LIST}
)

set(ani_lib_dir ${CMAKE_CURRENT_BINARY_DIR}/lib)
file(MAKE_DIRECTORY ${ani_lib_dir})
set_target_properties(${ani_lib_name} PROPERTIES LIBRARY_OUTPUT_DIRECTORY ${ani_lib_dir})

set(
    PANDA_RUN_PREFIX
    LD_LIBRARY_PATH=${ani_lib_dir}
    ${PANDA_RUN_PREFIX}
)

add_custom_target(${suite_target_name}_int)
add_dependencies(${suite_target_name} ${suite_target_name}_int)

function(add_debug_session_attach_test ets_file)
    get_filename_component(test_name ${ets_file} NAME_WE)
    set(target ets_debug_session_attach_${test_name})
    set(dir ${CMAKE_CURRENT_BINARY_DIR}/${test_name})
    set(sources "${CMAKE_CURRENT_SOURCE_DIR}/${ets_file}" "${CMAKE_CURRENT_SOURCE_DIR}/utils.ets")
    set(options --debugger-attach-allowed=true --compiler-enable-jit=false)

    run_int_ets_code(${target}-ets-int ${dir} SOURCES ${sources} RUNTIME_EXTRA_OPTIONS ${options})
    get_ets_int_targets_list(int_targets ${target}-ets-int)
    foreach(int_target ${int_targets})
        add_dependencies(${int_target} ${ani_lib_name})
        add_dependencies(${suite_target_name}_int ${int_target})
    endforeach()

    if (NOT PANDA_TARGET_ARM32 AND NOT CMAKE_CROSSCOMPILING)
        run_aot_ets_code(aot ${target}-ets-aot ${dir} SOURCES ${sources}
                         ENTRYPOINT ${test_name} RUNTIME_EXTRA_OPTIONS ${options})
        add_dependencies(${target}-ets-aot ${ani_lib_name})
        add_dependencies(${suite_target_name} ${target}-ets-aot)
    endif()
endfunction()

add_debug_session_attach_test(test_attach_main_and_throw.ets)
add_debug_session_attach_test(test_attach_main_double_attach.ets)
add_debug_session_attach_test(test_attach_main_loop.ets)
add_debug_session_attach_test(test_attach_main_native_throw.ets)
add_debug_session_attach_test(test_attach_main_prelinked_call.ets)
add_debug_session_attach_test(test_attach_main_proxy.ets)
add_debug_session_attach_test(test_attach_main_return.ets)
add_debug_session_attach_test(test_attach_main_via_ani.ets)
add_debug_session_attach_test(test_attach_main_via_reflection.ets)
add_debug_session_attach_test(test_attach_from_worker.ets)
add_debug_session_attach_test(test_attach_main_with_workers.ets)
add_debug_session_attach_test(test_attach_from_launch.ets)
add_debug_session_attach_test(test_attach_main_with_launch.ets)
