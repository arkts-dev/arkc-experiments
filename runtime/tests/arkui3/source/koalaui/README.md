# Koala packages for the ArkUI3 compiler workload

These are the ArkTS sources and build manifests used by the 0.4.13 Linux SDK. The original package URLs and integrity values are in [upstream.json](upstream.json). Copyright Huawei Device Co., Ltd. The sources retain their [Apache 2.0 license](../LICENSE) and original notices.

This repository maintains the five packages as local workspace dependencies. Changes from the published sources include explicit runtime imports, typed callbacks, array operations, integer conversions, native annotations and warning directives. The packages use the SDK's original filenames, including the ArkTS inputs with a `.ts` extension. The native memo compiler plugin lives in [memo-plugin](../../memo-plugin).

Keep frontend compatibility changes here. The SDK supplies the driver, tool dependencies and native libraries. Application builds and the memo binary suite resolve these packages through the same workspace configuration.
