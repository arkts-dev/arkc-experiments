import { ArktsXComponent } from "arktsxcomponent"

@Entry
@Component
struct Index {
    build() {
        Column(undefined) {
            ArktsXComponent({ appEntryClass: "arktsx.a2ui.browser.main.BrowserEntry" })
        }
        .width("100%")
        .height("100%")
    }
}
