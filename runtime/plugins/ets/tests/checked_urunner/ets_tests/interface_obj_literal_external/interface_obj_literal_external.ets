/*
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

//! CHECKER      The consumer defines the object literal class for an ambient interface
//! RUN_FRONTEND options: "--dump-assembly --gen-stdlib=false --stdlib=#{File.expand_path('plugins/ets/stdlib', ENV.fetch('ARKCOMPILER_RUNTIME_CORE_PATH'))} --arktsconfig=#{File.expand_path('arktsconfig.json', File.dirname(@options.source))}", output: "interface_obj_literal_external.frontend.abc"
//! BC_METHOD    "interface_obj_literal_external.main"
//! INST         "interface_obj_literal_external.%%literal-interface%2EMyNamespace%2EData"
//! READ_FILE    "console.out"
//! INST         /\.function void interface_obj_literal_external-%%literal-interface%2EMyNamespace%2EData--ctor--/
//! INST         "call.short std.core.Object.<ctor>"
//! INST         "stobj.v.obj v0, a0, interface_obj_literal_external.%%literal-interface%2EMyNamespace%2EData.dynamicRange"
//! INST_NEXT    "return.void"

import MyNamespace from './interface';

function main(): void {
    let data: MyNamespace.Data = {
        dynamicRange: MyNamespace.DecodingDynamicRange.SDR
    };
    let _ = data;
}
