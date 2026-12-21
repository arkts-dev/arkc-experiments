# ArkUI memo compiler plugin

The SDK build compiles this plugin against the bundled libarkts declarations and installs it for both the standalone compiler and ui2abc. The plugin and the driver must load the same libarkts instance because it owns the compilation context.

The implementation is derived from [RRI runtime compiler infrastructure](https://gitcode.com/rri_opensource/runtime/tree/9456c46a68f62cd4bf14693522b09d453a6192cf/arkts-compiler-infra) and its memo plugin entry point, under the [Apache License 2.0](../../../../LICENSE). The adapter uses the SDK's runtime sources, identifies modules by their compiler handles, and preserves source locations for generated parameter reads, cached lambdas and implicit returns.

At the checked hook the plugin describes calls and declarations using their resolved identities. A source entry supplies its own context and ID. A memo function or lifted callback reads them from its physical parameters. Captured values occupy constructor fields and leading implementation slots, outside the invocation signature. Each parameter read subscribes the current scope at the point of use.

The compiler validates the whole group before installing typed bodies. Imported binary methods must match their full prototypes, including instance receivers and return types. A source client that passes a method reference must also agree with the provider's callback signature. After installation the syntax tree is read-only. The final hook is inspection-only.

Callbacks in cached arguments can capture initialized locals by value when no write can change the binding. Groups that require shared mutable storage or other unsupported transformations still use the syntax transformer and recheck. Both paths use the same positional IDs. A declined group restores the position counter.
