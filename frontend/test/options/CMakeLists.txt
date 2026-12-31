# Copyright (c) 2021-2024 Huawei Device Co., Ltd.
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

if(CMAKE_CROSSCOMPILING)
    return()
endif()

add_custom_target(es2panda_tests_options)
add_dependencies(es2panda_tests es2panda_tests_options)

function(check_option_help_otput target_name INPUT_ARGS OUTPUT_HELP_LINE)
    separate_arguments(INPUT_ARGS)
    add_custom_target(es2panda_check_opts_${target_name}
        COMMENT "es2panda: checking option ${INPUT_ARGS}"
        COMMAND es2panda ${INPUT_ARGS} 2> ${CMAKE_BINARY_DIR}/es2panda_check_opts_${target_name}.out 1>&2 || true
        COMMAND grep -q ${OUTPUT_HELP_LINE} ${CMAKE_BINARY_DIR}/es2panda_check_opts_${target_name}.out
        DEPENDS es2panda
    )

    add_dependencies(es2panda_tests_options es2panda_check_opts_${target_name})
endfunction()

check_option_help_otput(bco_opt "--help" "bco-optimizer:")
check_option_help_otput(bco_opt_help "--bco-optimizer --help" "bytecode-opt-peepholes:")
check_option_help_otput(comp_opt "--help" "bco-compiler:")
check_option_help_otput(comp_opt_help "--bco-compiler --help" "compiler-disasm-dump:")
check_option_help_otput(opt_level "--opt-level 7" "F142054: Invalid value \\'7\\' for \\'--opt-level\\'. The value is out of range.")
check_option_help_otput(version "--version" "Es2panda Version")
check_option_help_otput(version_build "--version" "Configured date:")
check_option_help_otput(version_hash "--version" "Last commit hash")
    check_option_help_otput(list_phases "--list-phases" "Available phases:")
    check_option_help_otput(warn_error_path "${CMAKE_CURRENT_SOURCE_DIR}/../ast/compiler/ets/ambient_function.ets --output a.abc --ets-warnings:base-path=${CMAKE_CURRENT_SOURCE_DIR}" "../ast/compiler/ets/ambient_function.ets")

# Exercise the retained language and both explicit/inferred retired-language inputs.
add_custom_target(es2panda-language-profile-test
    COMMAND python3 ${CMAKE_CURRENT_SOURCE_DIR}/language_profile.py
            $<TARGET_FILE:es2panda> ${CMAKE_CURRENT_BINARY_DIR}
    DEPENDS es2panda etsstdlib
    VERBATIM
)
add_dependencies(es2panda_tests_options es2panda-language-profile-test)

add_custom_target(es2panda-startup-test
    COMMAND python3 ${CMAKE_CURRENT_SOURCE_DIR}/startup.py
            $<TARGET_FILE:es2panda> $<TARGET_FILE:ark_disasm> $<TARGET_FILE:ark>
            ${PANDA_BINARY_ROOT}/plugins/ets/etsstdlib.abc
            ${GENERATED_DIR}/arktsconfig.json ${CMAKE_CURRENT_BINARY_DIR}
    DEPENDS es2panda ark_disasm ark etsstdlib
    VERBATIM
)
add_dependencies(es2panda_tests_options es2panda-startup-test)

add_custom_target(es2panda-static-member-bytecode-test
    COMMAND python3 ${CMAKE_CURRENT_SOURCE_DIR}/static_member_bytecode.py
            $<TARGET_FILE:es2panda> $<TARGET_FILE:ark_disasm>
            ${CMAKE_CURRENT_SOURCE_DIR}/../runtime/ets/union_member_without_unchecked_guard.ets
            ${CMAKE_CURRENT_BINARY_DIR}
    DEPENDS es2panda ark_disasm etsstdlib
    VERBATIM
)
add_dependencies(es2panda_tests_options es2panda-static-member-bytecode-test)

add_custom_target(es2panda-module-test
    COMMAND python3 ${CMAKE_CURRENT_SOURCE_DIR}/interfaces.py
            $<TARGET_FILE:es2panda> $<TARGET_FILE:ark>
            ${PANDA_BINARY_ROOT}/plugins/ets/etsstdlib.abc
            ${GENERATED_DIR}/arktsconfig.json ${CMAKE_CURRENT_BINARY_DIR}
    COMMAND python3 ${CMAKE_CURRENT_SOURCE_DIR}/modules.py
            $<TARGET_FILE:es2panda> $<TARGET_FILE:ark>
            ${PANDA_BINARY_ROOT}/plugins/ets/etsstdlib.abc
            ${GENERATED_DIR}/arktsconfig.json ${CMAKE_CURRENT_BINARY_DIR}
    DEPENDS es2panda ark ark_disasm etsstdlib
    VERBATIM
)
add_dependencies(es2panda_tests_options es2panda-module-test)

add_custom_target(es2panda-diagnostics-test
    COMMAND python3 ${CMAKE_CURRENT_SOURCE_DIR}/diagnostics.py
            $<TARGET_FILE:es2panda> ${GENERATED_DIR}/arktsconfig.json ${CMAKE_CURRENT_BINARY_DIR}
    DEPENDS es2panda etsstdlib
    VERBATIM
)
add_dependencies(es2panda_tests_options es2panda-diagnostics-test)
