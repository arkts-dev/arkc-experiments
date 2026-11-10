import { ArktsXComponent } from "arktsxcomponent"

@Entry
@Component
struct Index {
    build() {
        Column(undefined) {
            ArktsXComponent({ appEntryClass: "arktsx.gaze.mirror.MirrorLauncher" })
        }
        .width("100%")
        .height("100%")
    }
}
