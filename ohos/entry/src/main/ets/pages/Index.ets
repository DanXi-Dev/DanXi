import { common } from '@kit.AbilityKit';
import { FlutterPage } from '@ohos/flutter_ohos';
import { NativeChromeLayer, supportsNativeChrome } from '../platform/DanXiChrome';

const storage = LocalStorage.getShared();

@Entry(storage)
@Component
struct Index {
  @LocalStorageLink('viewId') viewId: string = '';

  @Builder
  launchSurface() {
    Stack({ alignContent: Alignment.Center }) {
      Image($r('app.media.danxi_launch_mark'))
        .width(72)
        .height(72)
        .objectFit(ImageFit.Contain)
      LoadingProgress()
        .width(28)
        .height(28)
        .color($r('sys.color.brand'))
        .translate({ y: 74 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.start_window_background'))
    .hitTestBehavior(HitTestMode.None)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      FlutterPage({ viewId: this.viewId, splashScreenView: this.launchSurface })
      if (supportsNativeChrome()) {
        NativeChromeLayer()
      }
    }
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
  }

  onBackPress(): boolean {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    context.eventHub.emit('EVENT_BACK_PRESS');
    return true;
  }
}
