# ArkUI memo compiler plugin

The SDK build compiles this plugin against the bundled libarkts declarations and installs it for both the standalone compiler and ui2abc. The plugin and the driver must load the same libarkts instance because it owns the compilation context.

The implementation is derived from [RRI runtime compiler infrastructure](https://gitcode.com/rri_opensource/runtime/tree/9456c46a68f62cd4bf14693522b09d453a6192cf/arkts-compiler-infra) and its memo plugin entry point, under the [Apache License 2.0](../../../../LICENSE). The adapter uses the SDK's runtime sources, identifies modules by their compiler handles, and preserves source locations for generated parameter reads, cached lambdas and implicit returns.

At the checked hook, an entry function can pass its context and positional ID directly to an imported intrinsic. The compiler checks the complete method prototypes in the provider ABC, including the return types. It accepts a group only when every requested call can use the typed path and the other binary calls have matching prototypes. On success further syntax edits are rejected. The final hook is inspection-only.

Groups requiring source callbacks, capture rewrites, or other unsupported operations still use the syntax transformer and recheck. Both paths use the same positional IDs. A declined group leaves the source, compiler bindings and position counter unchanged.
