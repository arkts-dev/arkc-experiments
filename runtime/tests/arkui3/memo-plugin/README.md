# ArkUI memo compiler plugin

The C++ plugin defines one callable kind for memo functions and intrinsics. Plain and memo values have distinct source types. A fresh lambda can take its kind from an expected callback type. Existing values retain their kind through assignments, aliases and generic substitutions.

An annotation on a parameter or a property qualifies the callback at that use, including a callback named by an alias. An annotated getter returns a memo callback and an annotated setter accepts one. Both accessors retain their ordinary calling convention. A memo method takes its context and ID after the receiver. Its overrides and generic bridges use the same convention.

Both the plugin and the Node adapter compile against the handwritten [ArkTS plugin API](../../../../frontend/public/include/arkts/plugin.h). They need only the public include directory and the compiler library. The adapter also uses Node headers and the positional ID algorithm uses OpenSSL.

The parsed hook adds the runtime state imports and registers a callable kind. The compiler resolves each annotation to its declaring module and name, including aliases. The plugin decides which declarations mean memo. The checked hook uses selected call signatures to register typed transformations. The compiler builds hidden parameter slots, captures, invocations and closure classes. The plugin supplies the context, positional IDs, parameter subscriptions, cached arguments and return handling. Entry functions supply their own `__memo_context` and integer `__memo_id`. They cannot also declare a callable kind that adds implicit parameters.

The SDK loads the two hooks through its own libarkts instance. The standalone compiler loads the same C++ source as a native plugin. Neither path rewrites checked syntax or requests a recheck.

Run `python3 runtime/tests/arkui3/test-memo-native.py build/default` after a FastVerify build for the standalone interpreter test. It compiles the memo binary fixtures with a small protocol implementation and runs clients with source providers, separate binaries and linked binaries. The fixture allocates the requested number of parameter and closure slots, keeps input handles across renders, and invalidates readers when a value changes. The SDK workload runs `test-memo-binary.py` against the real runtime with source and binary providers.

The optional metadata format stores the plugin kind on both function declarations and callback types. A compiler reading that metadata needs the matching plugin. The SDK continues to publish embedded declarations.

The SDK adapter recognizes `contextImport`, `skipParsed`, `trackContentParam` and `verbose`. Source-transform debugging options (`addLogging`, `stableForTests` and `keepTransformed`) are not implemented. Callable type errors are compiler diagnostics and cannot be disabled by skipping plugin diagnostics.

The implementation derives from [RRI runtime compiler infrastructure](https://gitcode.com/rri_opensource/runtime/tree/9456c46a68f62cd4bf14693522b09d453a6192cf/arkts-compiler-infra) under the [Apache License 2.0](../../../../LICENSE).
