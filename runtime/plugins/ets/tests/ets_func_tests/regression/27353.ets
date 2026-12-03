/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

 /*---
 desc: A cast to a type parameter checks the runtime class of its string bound
 name: generic_method_with_char_constraint_and_epoll
 params: 'char'
 ---*/

class EpollSimulator {
  private data: string = "";

  // Simulate adding data to epoll monitored socket
  sendData(data: string): void {
    this.data = data;
  }

  // Simulate reading from epoll
  readData(): string {
    return this.data;
  }
}

// charAt returns a Char. A cast to X must check its String bound.
function onEpollRead<X extends string>(simulator: EpollSimulator): X {
  const data = simulator.readData();
  return data.charAt(0) as X;
}

function main(): void {
  const epollSim = new EpollSimulator();

  // Simulate sending 'N' to the socket
  epollSim.sendData("N");

  arktest.expectThrow(() => { onEpollRead<string>(epollSim); },
                     (error: Error) => error instanceof ClassCastError);
}

// Run the test
main();
