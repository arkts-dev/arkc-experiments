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

function kept(tag: string): int {
    return 1;
}

function classify(tag: string): int {
    switch (tag) {
        case "tag00":
        case "tag01":
        case "tag02":
        case "tag03":
        case "tag04":
        case "tag05":
        case "tag06":
        case "tag07":
        case "tag08":
        case "tag09":
        case "tag10":
        case "tag11":
        case "tag12":
        case "tag13":
        case "tag14":
        case "tag15":
        case "tag16":
        case "tag17":
        case "tag18":
        case "tag19":
        case "tag20":
        case "tag21":
        case "tag22":
        case "tag23":
        case "tag24":
        case "tag25":
            return 0;
        case "keep":
            return kept(tag);
        default:
            return 2;
    }
}

function main() {
    arktest.assertEQ(classify("tag00"), 0);
    arktest.assertEQ(classify("tag25"), 0);
    arktest.assertEQ(classify("keep"), 1);
    arktest.assertEQ(classify("other"), 2);
}
