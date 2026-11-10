import { ArktsXComponent } from "arktsxcomponent"

@Entry
@Component
struct Index {
    build() {
        Column(undefined) {
            ArktsXComponent({ appEntryClass: "{{appEntryClass}}" })
        }
        .width("100%")
        .height("100%")
    }
}
