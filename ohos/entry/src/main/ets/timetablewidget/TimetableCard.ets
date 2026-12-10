const widgetStorage = new LocalStorage();

@Entry(widgetStorage)
@Component
struct TimetableCard {
  @LocalStorageProp('date') date: string = '';
  @LocalStorageProp('available') available: boolean = false;
  @LocalStorageProp('title1') title1: string = '';
  @LocalStorageProp('info1') info1: string = '';
  @LocalStorageProp('title2') title2: string = '';
  @LocalStorageProp('info2') info2: string = '';

  @Builder
  lesson(title: string, info: string) {
    Column({ space: 2 }) {
      Text(title)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.ohos_id_color_text_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(info)
        .fontSize(11)
        .fontColor($r('sys.color.ohos_id_color_text_secondary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    FormLink({
      action: 'router',
      uri: 'danxi://timetable'
    }) {
      Column({ space: 7 }) {
        Row() {
          Text($r('app.string.widget_timetable_title'))
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.timetable_widget_accent'))
          Blank()
          Text(this.date)
            .fontSize(11)
            .fontColor($r('sys.color.ohos_id_color_text_secondary'))
        }
        .width('100%')

        if (this.title1.length > 0) {
          this.lesson(this.title1, this.info1)
          if (this.title2.length > 0) {
            this.lesson(this.title2, this.info2)
          }
        } else {
          Column() {
            Text(this.available
              ? $r('app.string.widget_timetable_empty')
              : $r('app.string.widget_timetable_sync'))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.ohos_id_color_text_primary'))
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .height('100%')
      .padding(12)
      .backgroundColor($r('app.color.timetable_widget_background'))
    }
    .width('100%')
    .height('100%')
  }
}
