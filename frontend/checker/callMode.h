/* Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy at http://www.apache.org/licenses/LICENSE-2.0
 */
#ifndef ES2PANDA_CHECKER_CALL_MODE_H
#define ES2PANDA_CHECKER_CALL_MODE_H
namespace ark::es2panda::checker {
// Call scheduling only; never passed to a type judgment.
enum class CallMode { NORMAL, OVERLOAD, TRAILING_LAMBDA };
// A probe selects a signature without moving the original trailing block.
enum class CallCheck { SELECT, PROBE };
}
#endif
