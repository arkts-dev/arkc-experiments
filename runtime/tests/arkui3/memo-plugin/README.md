# ArkUI memo compiler plugin

The C++ plugin defines one callable kind for memo functions and intrinsics. Plain and memo values have distinct source types. A fresh lambda can take its kind from an expected callback type. Existing values retain their kind through assignments, aliases and generic substitutions.

An annotation on a parameter or a property qualifies the callback at that use, including a callback named by an alias. An annotated getter returns a memo callback and an annotated setter accepts one. Both accessors retain their ordinary calling convention. A memo method takes its context and ID after the receiver. Its overrides and generic bridges use the same convention.

The plugin builds against the handwritten [ArkTS plugin API](../../../../frontend/public/include/arkts/plugin.h) and links the compiler library. The positional ID algorithm uses OpenSSL.

The parsed hook requests the runtime provider and registers a callable kind. The plugin reads the provider's exported `__memo_context_type` and `__memo_id_type` without introducing either name in application code. The compiler resolves each annotation to its declaring module and name, including aliases. The plugin recognizes top-level annotations from `arkui.incremental.runtime.annotations`, `arkui.incremental.annotation` and `@koalaui.runtime`, plus `arkui.component.builder.Builder`. A nested declaration such as `custom.memo` has its own identity. The checked hook uses selected call signatures to register typed transformations. The compiler builds hidden parameter slots, captures, invocations and closure classes. The plugin supplies the context, positional IDs, parameter subscriptions, cached arguments and return handling. Entry functions supply their own `__memo_context` and integer `__memo_id`. They cannot also declare a callable kind that adds implicit parameters.

The SDK [driver](../compiler-driver.js) passes the project's source files to the native compiler. Both SDK and standalone builds load `libmemo.so` through `--plugins=memo`. Only the native compiler owns the compilation and calls the hooks.

Run `python3 runtime/tests/arkui3/test-memo-native.py build/default` after a FastVerify build for the standalone interpreter test. It compiles the memo binary fixtures with a small protocol implementation and runs clients with source providers, separate binaries and linked binaries. The fixture allocates the requested number of parameter and closure slots, keeps input handles across renders, and invalidates readers when a value changes. The SDK workload runs `test-memo-binary.py` against the real runtime with source and binary providers.

The optional metadata format stores the plugin kind on both function declarations and callback types. A compiler reading that metadata needs the matching plugin. The SDK continues to publish embedded declarations.

The SDK driver recognizes `contextImport`, `skipParsed`, `trackContentParam` and `verbose`. Source-transform debugging options (`addLogging`, `stableForTests` and `keepTransformed`) are not implemented. Callable type errors are compiler diagnostics and cannot be disabled by skipping plugin diagnostics.

The implementation derives from [RRI runtime compiler infrastructure](https://gitcode.com/rri_opensource/runtime/tree/9456c46a68f62cd4bf14693522b09d453a6192cf/arkts-compiler-infra) under the [Apache License 2.0](../../../../LICENSE).
