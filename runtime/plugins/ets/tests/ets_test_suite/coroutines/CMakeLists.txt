# Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

add_custom_target(ets_test_suite_coroutines)

add_custom_target(ets_test_suite_coroutines_int)

function(add_ets_coroutines_test file)
    cmake_parse_arguments(ARG "LIST_UNHANDLED;SKIP_ARM32_COMPILER" "" "OPTIONS;WORKERS;MODE" ${ARGN})
    get_filename_component(name "${file}" NAME_WE)
    # Disable profile saving until the counter overflow is fixed (#26403).
    list(APPEND ARG_OPTIONS --profilesaver-enabled=false --incremental-profilesaver-enabled=false)
    if (ARG_LIST_UNHANDLED)
        list(APPEND ARG_OPTIONS --list-unhandled-on-exit:promises=throw)
    endif()
    if (ARG_SKIP_ARM32_COMPILER)
        set(skip_arm32 SKIP_ARM32_COMPILER)
    endif()
    foreach(workers IN LISTS ARG_WORKERS)
        set(test_name "${name}_workers_${workers}")
        add_ets_test(ets_test_suite_coroutines
                     FILE ${file}
                     ${skip_arm32}
                     ENABLE_AN_FORCE
                     TEST_NAME ${test_name}
                     OPTIONS ${ARG_OPTIONS} --coroutine-workers-count=${workers}
                     MODE ${ARG_MODE})
        if ("INT" IN_LIST ARG_MODE)
            add_dependencies(ets_test_suite_coroutines_int ets_test_suite_coroutines_${test_name}-ets-int)
        endif()
    endforeach()
endfunction()

# Disabled with TSan (#29320).
if (NOT PANDA_ENABLE_THREAD_SANITIZER)
    add_ets_coroutines_test(allhandled_rejection.ets SKIP_ARM32_COMPILER LIST_UNHANDLED WORKERS 0 1 MODE INT JIT AOT)
endif()
add_ets_coroutines_test(unhandled_rejection.ets SKIP_ARM32_COMPILER LIST_UNHANDLED WORKERS 0 1 MODE INT JIT AOT)
add_ets_coroutines_test(unhandled_rejection_event.ets SKIP_ARM32_COMPILER LIST_UNHANDLED WORKERS 0 1 MODE INT JIT AOT)
add_ets_coroutines_test(unhandled_rejection_promise.ets SKIP_ARM32_COMPILER WORKERS 0 1 MODE INT JIT AOT)
add_ets_coroutines_test(elauncher_id.ets SKIP_ARM32_COMPILER WORKERS 0 1 MODE INT JIT AOT)
add_ets_coroutines_test(async_call.ets SKIP_ARM32_COMPILER WORKERS 1 MODE INT JIT AOT)
add_ets_coroutines_test(global_timer_in_static_init.ets SKIP_ARM32_COMPILER WORKERS 1 MODE INT JIT AOT)
add_ets_coroutines_test(launch_instruction.ets SKIP_ARM32_COMPILER WORKERS 1 0 MODE INT JIT AOT)
add_ets_coroutines_test(launch_launch.ets SKIP_ARM32_COMPILER WORKERS 0 1 MODE INT JIT)

if (NOT PANDA_TARGET_ARM32)
    add_ets_coroutines_test(await.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT JIT AOT)
    add_ets_coroutines_test(await.ets SKIP_ARM32_COMPILER WORKERS 1 MODE INT JIT)
    add_ets_coroutines_test(launch_exception.ets SKIP_ARM32_COMPILER WORKERS 0 1 MODE INT JIT)
    add_ets_coroutines_test(launch_instr_array.ets SKIP_ARM32_COMPILER WORKERS 0 1 MODE INT JIT AOT)
    add_ets_coroutines_test(class_load_race.ets SKIP_ARM32_COMPILER WORKERS 0 1 MODE INT JIT)
    add_ets_coroutines_test(launch_n_workers.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT JIT AOT)
    if (NOT PANDA_ENABLE_THREAD_SANITIZER AND NOT PANDA_ENABLE_ADDRESS_SANITIZER)
        add_ets_coroutines_test(launch_7000.ets SKIP_ARM32_COMPILER LIST_UNHANDLED WORKERS 0 1 MODE INT JIT AOT)
        add_ets_coroutines_test(coroutine_limits.ets SKIP_ARM32_COMPILER WORKERS 1 MODE INT
                                OPTIONS --coroutines-user-limit=7000)
        add_ets_coroutines_test(coroutine_counter.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT)
    endif()
    # Disabled with TSan (#30627).
    if (NOT PANDA_ENABLE_THREAD_SANITIZER)
        add_ets_coroutines_test(launch_oom.ets SKIP_ARM32_COMPILER WORKERS 1 MODE INT JIT AOT
                                OPTIONS --gc-type=epsilon --coroutines-user-limit=256)
    endif()
    add_ets_coroutines_test(multiple_launch.ets SKIP_ARM32_COMPILER WORKERS 0 1 MODE INT JIT AOT)
    add_ets_coroutines_test(concurrent_await.ets SKIP_ARM32_COMPILER WORKERS 0 1 MODE INT JIT)
    add_ets_coroutines_test(eworker_unlimited.ets SKIP_ARM32_COMPILER WORKERS 1 MODE INT
                            OPTIONS --coroutine-e-workers-limit=100500)
endif()

add_ets_coroutines_test(eworker_id.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT)
add_ets_coroutines_test(launch_return.ets SKIP_ARM32_COMPILER WORKERS 1 MODE INT)
add_ets_coroutines_test(launch_return.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT JIT AOT)
add_ets_coroutines_test(launch_yield.ets SKIP_ARM32_COMPILER WORKERS 1 0 MODE INT JIT AOT)
add_ets_coroutines_test(affinity.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT)
add_ets_coroutines_test(wake_for_another_event.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT JIT AOT)
add_ets_coroutines_test(await_standalone_promise.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT JIT AOT)
add_ets_coroutines_test(stats.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT)
add_ets_coroutines_test(eaworker_coroutines.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT)
add_ets_coroutines_test(eworkers_reached_limit.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT)
add_ets_coroutines_test(launch.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT JIT AOT)
add_ets_coroutines_test(setTimeout.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT)
add_ets_coroutines_test(scale_workers_pool.ets SKIP_ARM32_COMPILER WORKERS 1 MODE INT)
add_ets_coroutines_test(wait_for_completion.ets SKIP_ARM32_COMPILER WORKERS 1 0 MODE INT JIT AOT)
add_ets_coroutines_test(worker_affinity.ets SKIP_ARM32_COMPILER WORKERS 3 MODE INT)
add_ets_coroutines_test(promise_with_resolvers_test.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT)
add_ets_coroutines_test(execution_order.ets SKIP_ARM32_COMPILER WORKERS 1 MODE INT)
add_ets_coroutines_test(eworker_parameter.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT)
add_ets_coroutines_test(await_async_return_reject_promise.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT JIT AOT)
add_ets_coroutines_test(eworker_post_to_main.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT)
add_ets_coroutines_test(worker_group.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT)
add_ets_coroutines_test(sync_primitives.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT)
add_ets_coroutines_test(sync_primitives_shared.ets SKIP_ARM32_COMPILER WORKERS 0 MODE INT)
add_ets_coroutines_test(legacy_atomics_wait_notify.ets SKIP_ARM32_COMPILER WORKERS 3 MODE INT JIT AOT)

add_subdirectory(dfx)
add_subdirectory(await_sync)
add_subdirectory(no_suitable_worker)
