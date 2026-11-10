function randomColor(): string {
  const r = Math.floor(Math.random() * 256)
  const g = Math.floor(Math.random() * 256)
  const b = Math.floor(Math.random() * 256)
  return `#FF${r.toString(16).toUpperCase().padStart(2, '0')}${g.toString(16).toUpperCase().padStart(2, '0')}${b.toString(16).toUpperCase().padStart(2, '0')}`
}

@Entry
@Component
struct Index {
  @State textColor: string = '#FF000000'

  build() {
    Column(undefined) {
      Text('Hello World!')
        .fontSize(60)
        .fontColor(this.textColor)
        .fontWeight(700)
      Button('say hello')
        .fontSize(24)
        .margin({ top: 32 })
        .onClick(() => {
          this.textColor = randomColor()
        })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#FFFFFFFF')
  }
}
