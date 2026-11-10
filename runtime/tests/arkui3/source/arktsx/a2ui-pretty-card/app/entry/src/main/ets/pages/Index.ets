import { A2UIPrettyCard } from 'a2uiprettycard';

@Entry
@Component
struct Index {
  build() {
    Column(undefined) {
      Text('A2UIPrettyCard sample')
        .fontSize(24)
        .fontColor('#FF000000')
        .margin({ top: 24, bottom: 12 })

      Column(undefined) {
        A2UIPrettyCard({ endpoint: 'ws://smarty-demo.example:4000/smarty/ws' })
      }
      .width('100%')
      .layoutWeight(1)
      .margin({ bottom: 32 })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 32, right: 32 })
    .backgroundColor('#FFE0E0E0')
  }
}
