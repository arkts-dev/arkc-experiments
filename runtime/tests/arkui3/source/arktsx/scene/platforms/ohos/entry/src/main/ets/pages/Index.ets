import { ArktsXComponent } from "arktsxcomponent"

@Entry
@Component
struct Index {
    build() {
        Column(undefined) {
            ArktsXComponent({ appEntryClass: "arktsx.scene.main.SceneDemoLauncher" })
        }
        .width("100%")
        .height("100%")
    }
}
