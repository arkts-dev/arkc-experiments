import { ArktsXComponent } from "arktsxcomponent"

@Entry
@Component
struct Index {
    build() {
        Column(undefined) {
            ArktsXComponent({ appEntryClass: "arktsx.chat.main.ChatLauncher" })
        }
        .width("100%")
        .height("100%")
    }
}
