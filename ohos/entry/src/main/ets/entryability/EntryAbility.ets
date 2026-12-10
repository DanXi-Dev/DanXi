import { EventChannel, FlutterAbility, FlutterEngine, MethodChannel } from '@ohos/flutter_ohos';
import { AbilityConstant, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { GeneratedPluginRegistrant } from '../plugins/GeneratedPluginRegistrant';
import { CaptureEvents } from '../platform/CaptureEvents';
import { DanXiPlatform } from '../platform/DanXiPlatform';
import { windowChrome } from '../platform/DanXiChrome';
import { PushTokenEvents } from '../platform/PushTokenEvents';

export default class EntryAbility extends FlutterAbility {
  private platformChannel?: MethodChannel;
  private captureChannel?: EventChannel;
  private captureEvents = new CaptureEvents();
  private pushChannel?: EventChannel;
  private pushEvents?: PushTokenEvents;

  onCreate(want: Want, param: AbilityConstant.LaunchParam): void {
    this.setShortcutUri(want);
    super.onCreate(want, param);
  }

  onNewWant(want: Want, param: AbilityConstant.LaunchParam): void {
    this.setShortcutUri(want);
    super.onNewWant(want, param);
  }

  private setShortcutUri(want: Want): void {
    const shortcut = want.parameters?.['danxi.shortcut'];
    if (shortcut === 'fudan_qr') {
      want.uri = 'danxi://fudan-qr';
    }
  }

  configureFlutterEngine(engine: FlutterEngine): void {
    super.configureFlutterEngine(engine);
    GeneratedPluginRegistrant.registerWith(engine);
    const messenger = engine.getDartExecutor().getBinaryMessenger();
    windowChrome.attach(messenger);
    this.platformChannel = new MethodChannel(messenger, 'com.fduhole.danxi/platform');
    this.platformChannel.setMethodCallHandler(new DanXiPlatform(this.context));
    this.captureChannel = new EventChannel(messenger, 'com.fduhole.danxi/capture');
    this.captureChannel.setStreamHandler(this.captureEvents);
    this.pushEvents = new PushTokenEvents(this);
    this.pushChannel = new EventChannel(messenger, 'com.fduhole.danxi/push_tokens');
    this.pushChannel.setStreamHandler(this.pushEvents);
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    this.captureEvents.setWindow(stage.getMainWindowSync());
    super.onWindowStageCreate(stage);
  }

  onWindowStageDestroy(): void {
    this.captureEvents.setWindow(null);
    super.onWindowStageDestroy();
  }

  cleanUpFlutterEngine(engine: FlutterEngine): void {
    windowChrome.detach();
    this.platformChannel?.setMethodCallHandler(null);
    this.platformChannel = undefined;
    this.captureChannel?.setStreamHandler(null);
    this.captureChannel = undefined;
    this.pushEvents?.stop();
    this.pushEvents = undefined;
    this.pushChannel?.setStreamHandler(null);
    this.pushChannel = undefined;
    super.cleanUpFlutterEngine(engine);
  }
}
