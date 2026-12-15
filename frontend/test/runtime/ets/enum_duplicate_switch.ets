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

enum Action { Start = "go", Resume = "go" }

function dispatch(action: Action): int {
    switch (action) {
        case Action.Start: return 1;
        case Action.Resume: return 2;
    }
}

function main() {
    arktest.assertEQ(dispatch(Action.Start), 1);
    arktest.assertEQ(dispatch(Action.Resume), 2);
}
