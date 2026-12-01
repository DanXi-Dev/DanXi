import { Any, EventSink, StreamHandler } from '@ohos/flutter_ohos';
import { Ability } from '@kit.AbilityKit';
import { pushService } from '@kit.PushKit';
import { BusinessError } from '@kit.BasicServicesKit';

export class PushTokenEvents implements StreamHandler {
  private ability: Ability;
  private sink: EventSink | null = null;
  private registered = false;

  constructor(ability: Ability) {
    this.ability = ability;
  }

  private tokenUpdated = (token: string): void => {
    if (token.length > 0) this.sink?.success(null);
  }

  onListen(_: Any, events: EventSink): void {
    this.stop();
    this.sink = events;
    try {
      pushService.on('tokenUpdate', this.ability, this.tokenUpdated);
      this.registered = true;
    } catch (error) {
      events.error('HARMONY_PUSH', 'Push listener unavailable', (error as BusinessError).code);
    }
  }

  onCancel(_: Any): void {
    this.stop();
  }

  stop(): void {
    this.sink = null;
    if (!this.registered) return;
    this.registered = false;
    try {
      pushService.off('tokenUpdate', this.tokenUpdated);
    } catch (_) {}
  }
}
