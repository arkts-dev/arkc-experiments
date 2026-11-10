import { ArktsXComponent } from "arktsxcomponent"

@Entry
@Component
struct Index {
    build() {
        Column(undefined) {
            ArktsXComponent({ appEntryClass: "arktsx.ui.demo.main.DemoLauncher" })
        }
        .width("100%")
        .height("100%")
    }
}
