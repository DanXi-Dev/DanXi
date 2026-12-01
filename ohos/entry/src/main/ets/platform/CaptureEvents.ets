import { Any, EventSink, StreamHandler } from '@ohos/flutter_ohos';
import { display, window } from '@kit.ArkUI';

export class CaptureEvents implements StreamHandler {
  private activeWindow: window.Window | null = null;
  private sink: EventSink | null = null;
  private screenshotRegistered = false;
  private captureRegistered = false;

  private screenshot = (): void => {
    this.sink?.success('screenshot');
  }

  private captureChanged = (capturing: boolean): void => {
    if (capturing) {
      this.sink?.success('screenCapture');
    }
  }

  setWindow(activeWindow: window.Window | null): void {
    this.stop();
    this.activeWindow = activeWindow;
    this.start();
  }

  onListen(_: Any, events: EventSink): void {
    this.stop();
    this.sink = events;
    this.start();
  }

  onCancel(_: Any): void {
    this.stop();
    this.sink = null;
  }

  private start(): void {
    if (this.activeWindow === null || this.sink === null) {
      return;
    }
    this.activeWindow.on('screenshot', this.screenshot);
    this.screenshotRegistered = true;
    display.on('captureStatusChange', this.captureChanged);
    this.captureRegistered = true;
  }

  private stop(): void {
    if (this.screenshotRegistered) {
      this.activeWindow?.off('screenshot', this.screenshot);
      this.screenshotRegistered = false;
    }
    if (this.captureRegistered) {
      display.off('captureStatusChange', this.captureChanged);
      this.captureRegistered = false;
    }
  }
}
