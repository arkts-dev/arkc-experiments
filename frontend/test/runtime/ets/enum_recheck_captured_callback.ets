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

enum Key { NAME = "name" }
class Scope<T> {
  cached: T;
  unchanged: boolean = false;
  constructor(value: T) { this.cached = value; }
  recache(): T { return this.cached; }
}
class State {
  scope<T>(value: T): Scope<T> { return new Scope<T>(value); }
  compute<T>(cb: () => T): T { return cb(); }
}
interface Style { name: string; }
function component(state: State, cb: (state: State, id: int) => void): void { cb(state, 1); }
function stable(state: State, style: Style, cb?: (state: State, id: int) => void): void { cb?.(state, 2); }
function localScope<T>(state: State, key: string, value: T, cb: (state: State, id: int) => void): void { cb(state, 3); }
function run(state: State, content?: (state: State, id: int) => void): void {
  component(state, (state: State, id: int) => {
    const scope = state.scope<undefined>(undefined);
    if (scope.unchanged) { return scope.cached; }
    if (content) {
      localScope(state, Key.NAME, 42, (state: State, id: int) => {
        const scope = state.scope<undefined>(undefined);
        if (scope.unchanged) { return scope.cached; }
        stable(state, state.compute((): Style => { return { name: "style" }; }), (state: State, id: int) => {
          const scope = state.scope<undefined>(undefined);
          if (scope.unchanged) { return scope.cached; }
          content(state, id);
          return scope.recache();
        });
        return scope.recache();
      });
    }
    return scope.recache();
  });
}
// Enum-to-string conversion rechecks localScope after the guarding if was checked.
// That recheck must preserve the narrowed captured callback inside its lambda.
let calls = 0;
run(new State(), (state: State, id: int) => { calls++; arktest.assertEQ(id, 2); });
arktest.assertEQ(calls, 1);
run(new State());
arktest.assertEQ(calls, 1);
