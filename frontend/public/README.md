# ArkTS compiler plugins

Build a shared library against [arkts/plugin.h](include/arkts/plugin.h) and
link `es2panda-public`. Use the same C++ standard library and a compatible
toolchain as the compiler. Rebuild clients when the headers change.

For `--plugins=example`, export one or both of these entry points from
`libexample.so` with C linkage.

```cpp
#include <arkts/plugin.h>

namespace api = ark::es2panda::plugin;

extern "C" void example_AfterParse(api::Context *context);
extern "C" void example_AfterCheck(api::Context *context);
```

Each hook runs once if the compilation reaches its phase. The loader
rejects a library that exports neither hook.

* After parsing, call `RegisterCallableKind` and keep the
  [callable descriptor](include/arkts/callable.h) alive for the lifetime
  of the plugin. Use the same registration when compiling the library
  and its clients. The [ETSD interface](../docs/declaration-compilation.md)
  supplies source signatures and annotations. Resolving a forwarded
  overload also checks its callable kind. Only the runtime needs the
  library executable.
* Call `RequireModule` for dependencies of the plugin itself. A locator
  must select one provider across the selected inputs. After checking,
  `RequiredModule` takes the same locator and `LookupType` selects an
  exported type, including re-exports. No names enter the source scope.
  Use `ImportNames` only to introduce ordinary source bindings.
* After checking, `RegisterTransforms` provides typed views of modules,
  functions, calls and arguments. Register operations in the callback.
  Returning false discards the plan. A compilation accepts one plan
  across all plugins. After a successful registration, further calls
  return false. Body operations run later when the compiler builds
  the typed IR.
* Report an unrecoverable error with `Fail`. The compiler owns diagnostics,
  phase progression and the lifetime of every node. The context is borrowed
  for the hook invocation. Keep body callbacks and their captures valid
  until compilation ends.

See the [memo implementation](../../runtime/tests/arkui3/memo-plugin/memo.cpp)
and the [ownership contract](../docs/ast-ownership.md). The
`es2panda-api-abi-test` target compiles the memo plugin with only the
public include directory and exercises native loading, source calls,
binary imports and linked execution.
