# Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

# Compile a project's ETS sources using arktsconfig.json, returning one ABC per source.
#
# Example usage:
#   compile_arktsconfig_unit(my_target ABC_OUT ${CMAKE_CURRENT_BINARY_DIR}
#                            ${CMAKE_CURRENT_SOURCE_DIR}/arktsconfig.json
#                            "${SRC_ETS_FILES}"
#                            OPT_LEVEL 2)

function(compile_arktsconfig_unit TARGET ABC_FILES WORK_DIR ARKTS_CONFIG ETS_SOURCES)
    set(oneValueArgs OPT_LEVEL)
    set(multiValueArgs "")
    cmake_parse_arguments(ARG "" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

    compile_ets_sources(${WORK_DIR} ${TARGET} RESULT "${ETS_SOURCES}"
                        ARKTS_CONFIG ${ARKTS_CONFIG}
                        OPT_LEVEL ${ARG_OPT_LEVEL}
    )
    set(${ABC_FILES} ${RESULT} PARENT_SCOPE)
endfunction()

# Compile each runtime project once, retaining module order for versioned APIs.
# Declaration projects are copied for checking but contribute no loaded bytecode.
function(add_ets_project_test TARGET SOURCE_DIR OUTPUT_DIR ENTRYPOINT ENTRY_PROJECT)
    cmake_parse_arguments(ARG "" "OPT_LEVEL" "MODES;RUNTIME_PROJECTS" ${ARGN})
    file(GLOB_RECURSE inputs CONFIGURE_DEPENDS RELATIVE "${SOURCE_DIR}"
        "${SOURCE_DIR}/*.ets" "${SOURCE_DIR}/*.json")
    set(copied_inputs "")
    foreach(input ${inputs})
        set(copied "${OUTPUT_DIR}/${input}")
        get_filename_component(parent_dir "${copied}" DIRECTORY)
        file(MAKE_DIRECTORY "${parent_dir}")
        add_custom_command(OUTPUT "${copied}"
            COMMAND ${CMAKE_COMMAND} -E copy_if_different "${SOURCE_DIR}/${input}" "${copied}"
            DEPENDS "${SOURCE_DIR}/${input}" VERBATIM)
        list(APPEND copied_inputs "${copied}")
    endforeach()

    set(abc_files "")
    set(entry_abc "")
    foreach(project ${ARG_RUNTIME_PROJECTS} ${ENTRY_PROJECT})
        file(GLOB sources CONFIGURE_DEPENDS RELATIVE "${SOURCE_DIR}/${project}"
            "${SOURCE_DIR}/${project}/*.ets")
        list(TRANSFORM sources PREPEND "${OUTPUT_DIR}/${project}/")
        compile_arktsconfig_unit(${TARGET}-${project}-abc abcs "${OUTPUT_DIR}"
            "${OUTPUT_DIR}/${project}/arktsconfig.json" "${sources}" OPT_LEVEL ${ARG_OPT_LEVEL})
        foreach(abc ${abcs})
            add_custom_command(OUTPUT "${abc}" APPEND DEPENDS ${copied_inputs})
        endforeach()
        list(APPEND abc_files ${abcs})
        if("${project}" STREQUAL "${ENTRY_PROJECT}")
            list(GET abcs 0 entry_abc)
        endif()
    endforeach()
    list(JOIN abc_files ":" panda_files)

    if(NOT ARG_MODES)
        set(ARG_MODES int)
    endif()
    add_custom_target(${TARGET})
    foreach(mode ${ARG_MODES})
        set(mode_target ${TARGET}-ets-${mode})
        set(dependencies ${abc_files})
        if(mode MATCHES "^int")
            set(runtime_options --compiler-enable-jit=false --compiler-enable-osr=false)
            if(NOT mode STREQUAL "int")
                string(REPLACE "int-" "" interpreter "${mode}")
                string(REPLACE "llvmirtoc" "llvm" interpreter "${interpreter}")
                list(APPEND runtime_options --interpreter-type=${interpreter} --profilesaver-enabled=true)
            endif()
            set(mode_group ets_run_int_ets_code_tests)
        elseif(mode STREQUAL "jit")
            set(runtime_options --compiler-enable-jit=true --no-async-jit=true
                --compiler-hotness-threshold=0 --compiler-ignore-failures=false)
            set(mode_group ets_run_jit_ets_code_tests)
        elseif(mode STREQUAL "jit-osr")
            set(runtime_options --compiler-enable-jit=true --compiler-hotness-threshold=2
                --compiler-enable-osr=true --compiler-ignore-failures=true)
            set(mode_group ets_run_jit_osr_ets_code_tests)
        elseif(mode STREQUAL "aot" OR mode STREQUAL "llvmaot")
            set(paoc_mode aot)
            if(mode STREQUAL "llvmaot")
                set(paoc_mode llvm)
            endif()
            set(an_file "${OUTPUT_DIR}/${mode}.an")
            set(aot_target ${mode_target}-files)
            compile_aot_ets_code(${paoc_mode} "${abc_files}" "${an_file}" ${aot_target} "${abc_files}")
            list(APPEND dependencies ${aot_target})
            set(runtime_options --aot-file=${an_file})
            set(mode_group ets_run_aot_ets_code_tests)
        else()
            message(FATAL_ERROR "Unsupported ETS test mode: ${mode}")
        endif()

        set(runtime_arguments --boot-panda-files=${BOOT_PANDA_FILES} --panda-files=${panda_files}
            --load-runtimes=ets --verification-mode=ahead-of-time ${runtime_options}
            "${entry_abc}" "${ENTRYPOINT}")
        if(mode STREQUAL "int" OR mode MATCHES "aot$" OR PANDA_LLVM_INTERPRETER)
            add_custom_target(${mode_target}
                COMMAND ${PANDA_RUN_PREFIX} $<TARGET_FILE:ark> ${runtime_arguments}
                DEPENDS ark etsstdlib ${dependencies})
        else()
            add_custom_target(${mode_target}
                COMMAND ${PANDA_RUN_PREFIX} $<TARGET_FILE:ark> ${runtime_arguments} --gc-type=g1-gc
                COMMAND ${PANDA_RUN_PREFIX} $<TARGET_FILE:ark> ${runtime_arguments} --gc-type=stw
                DEPENDS ark etsstdlib ${dependencies})
        endif()
        add_dependencies(${TARGET} ${mode_target})
        add_dependencies(${mode_group} ${mode_target})
    endforeach()
endfunction()
