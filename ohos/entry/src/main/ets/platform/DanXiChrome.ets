import { SymbolGlyphModifier } from '@kit.ArkUI';
import { windowMenu, WindowMenuAnchor } from './DanXiMenu';
import { deviceInfo } from '@kit.BasicServicesKit';
import {
  HdsNavigation, HdsNavigationMenuItemOptions, HdsNavigationTitleMode, HdsTabs, hdsMaterial, TitleSize
} from '@kit.UIDesignKit';
import { BinaryMessenger, MethodCall, MethodCallHandler, MethodChannel, MethodResult } from '@ohos/flutter_ohos';

export function supportsNativeChrome(): boolean {
  return deviceInfo.sdkApiVersion >= 23 && canIUse('SystemCapability.UIDesign.HDSComponent.Core');
}

interface ChromeItem {
  label: string;
  icon: string;
  enabled?: boolean;
  unread?: number;
}

interface ChromeOptions {
  id?: number;
  stamp?: number;
  type?: string;
  x?: number;
  y?: number;
  width?: number;
  height?: number;
  prominent?: boolean;
  title?: string;
  back?: string;
  items: ChromeItem[];
  selected?: number;
  background?: number;
  accent?: number;
  badgeColor?: number;
  badgeTextColor?: number;
  on?: boolean;
  enabled?: boolean;
  dark?: boolean;
}

@ObservedV2
class ChromeModel {
  @Trace options: ChromeOptions = { items: [] };
  @Trace x: number = 0;
  @Trace y: number = 0;

  update(next: ChromeOptions): void {
    this.x = next.x ?? 0;
    this.y = next.y ?? 0;
    // Moving a row should only move its switch. Reapplying WithTheme and
    // Toggle options on every scroll frame interrupts their native styling.
    if (this.options.stamp !== next.stamp) this.options = next;
  }
}

function symbol(name: string): Resource {
  switch (name) {
    case 'home': return $r('sys.symbol.house_fill');
    case 'chat': return $r('sys.symbol.message_fill');
    case 'review': return $r('sys.symbol.book_pages_fill');
    case 'refresh': return $r('sys.symbol.arrow_clockwise');
    case 'calendar': return $r('sys.symbol.calendar_fill');
    case 'settings': return $r('sys.symbol.gearshape');
    case 'notifications': return $r('sys.symbol.bell_fill');
    case 'edit': return $r('sys.symbol.pencil_line');
    case 'add': return $r('sys.symbol.plus');
    case 'share': return $r('sys.symbol.share');
    case 'sort': return $r('sys.symbol.sort');
    case 'subscriptions': return $r('sys.symbol.eye');
    case 'favorites': return $r('sys.symbol.star_fill');
    case 'search': return $r('sys.symbol.search_things');
    case 'reply': return $r('sys.symbol.arrowshape_left');
    case 'send': return $r('sys.symbol.paperplane');
    case 'compose': return $r('sys.symbol.paperplane_fill');
    case 'image': return $r('sys.symbol.picture');
    case 'expand': return $r('sys.symbol.arrow_up_left_and_arrow_down_right');
    case 'collapse': return $r('sys.symbol.arrow_down_right_and_arrow_up_left');
    case 'report': return $r('sys.symbol.exclamationmark_circle');
    case 'date': return $r('sys.symbol.calendar');
    case 'close': return $r('sys.symbol.xmark');
    case 'more': return $r('sys.symbol.dot_grid_2x2');
    case 'back': return $r('sys.symbol.arrow_left');
    default: return $r('sys.symbol.ellipsis_circle');
  }
}

@ComponentV2
struct NativeTabs {
  @Param model: ChromeModel = new ChromeModel();
  @Param select: (index: number) => void = () => {};

  private barWidth(): number {
    return this.getUIContext().px2vp(this.model.options.width ?? 0);
  }

  build() {
    WithTheme({ theme: { colors: { brand: this.model.options.accent ?? $r('sys.color.brand') } }, colorMode: this.model.options.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }) {
      Stack({ alignContent: Alignment.TopStart }) {
      HdsTabs({ barPosition: BarPosition.End, index: this.model.options.selected ?? 0 }) {
        ForEach(this.model.options.items, (item: ChromeItem) => {
          TabContent() {
            Column()
          }
          .tabBar(BottomTabBarStyle.of({ normal: new SymbolGlyphModifier(symbol(item.icon)) }, item.label))
        }, (item: ChromeItem) => item.icon)
      }
      .width('100%')
      .height('100%')
      .vertical(false)
      .scrollable(false)
      .barOverlap(true)
      .barHeight(56)
      .barFloatingStyle({
        barBottomMargin: 0,
        gradientMask: { maskHeight: 0, maskColor: Color.Transparent },
        barSideMargin: 0,
        barWidth: { smallWidth: this.barWidth(), mediumWidth: this.barWidth(), largeWidth: this.barWidth() },
        systemMaterialEffect: {
          materialType: hdsMaterial.MaterialType.IMMERSIVE,
          materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
        }
      })
      .onTabBarClick((index: number) => this.select(index))
        ForEach(this.model.options.items, (item: ChromeItem, index: number) => {
          if ((item.unread ?? 0) > 0) {
            Text((item.unread ?? 0) > 99 ? '99+' : String(item.unread))
              .fontSize(10).fontWeight(FontWeight.Medium).fontColor(this.model.options.badgeTextColor ?? Color.White)
              .height(16).constraintSize({ minWidth: 16 })
              .padding({ left: 3, right: 3 }).textAlign(TextAlign.Center)
              .backgroundColor(this.model.options.badgeColor ?? '#C72027').borderRadius(8)
              .position({ x: this.barWidth() * (index + 0.5) / this.model.options.items.length + 6, y: 2 })
              .accessibilityText(item.label + ' ' + String(item.unread))
              .hitTestBehavior(HitTestMode.None)
          }
        }, (item: ChromeItem) => item.icon + '-' + String(item.unread ?? 0))
      }.width('100%').height('100%')
    }
  }
}

@ComponentV2
struct NativeTitle {
  @Param model: ChromeModel = new ChromeModel();
  @Param select: (index: number) => void = () => {};

  build() {
    WithTheme({ theme: { colors: { brand: this.model.options.accent ?? $r('sys.color.brand') } }, colorMode: this.model.options.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }) {
      HdsNavigation() {
        Column()
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.model.options.background)
      .mode(NavigationMode.Stack)
      .titleMode(HdsNavigationTitleMode.MINI)
      .hideBackButton(this.model.options.back === undefined)
      .hideToolBar(true)
      .titleBar({
        content: {
          title: {
            mainTitle: this.model.options.title ?? '',
            mainTitleSize: this.model.options.prominent ? TitleSize.TITLE_ML : TitleSize.TITLE_S
          },
          backIcon: {
            icon: symbol('back'),
            label: this.model.options.back,
            action: () => this.select(-1)
          },
          menu: {
            value: this.model.options.items.map<HdsNavigationMenuItemOptions>((item: ChromeItem, index: number) => ({
              content: {
                icon: symbol(item.icon),
                componentId: 'danxi-action-' + this.model.options.id + '-' + index,
                label: item.label,
                isEnabled: item.enabled ?? true,
                action: () => this.select(index)
              }
            })),
            maxCount: 3
          }
        },
        style: {
          originalStyle: { backgroundStyle: { backgroundColor: this.model.options.background } },
          systemMaterialEffect: {
            materialType: hdsMaterial.MaterialType.IMMERSIVE,
            materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
          }
        }
      })
    }
  }
}

@ObservedV2
export class WindowChrome implements MethodCallHandler {
  @Trace slots: ChromeModel[] = [];
  private channel?: MethodChannel;
  context?: UIContext;

  attach(messenger: BinaryMessenger): void {
    this.detach();
    this.channel = new MethodChannel(messenger, 'com.fduhole.danxi/windowChrome');
    this.channel.setMethodCallHandler(this);
  }

  detach(): void {
    this.channel?.setMethodCallHandler(null);
    this.channel = undefined;
    this.slots = [];
  }

  select(id: number, action: number): void {
    this.channel?.invokeMethod('action', [id, action]);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'available') {
      result.success(supportsNativeChrome());
    } else if (call.method === 'toast' && this.context) {
      this.context.getPromptAction().showToast({ message: call.args as string, duration: 2200 });
      result.success(null);
    } else if (call.method === 'confirm' && this.context) {
      const values = call.args as string[];
      const destructive = values[4] === 'destructive';
      let answered = false;
      const finish = (choice: boolean | null): void => {
        if (!answered) { answered = true; result.success(choice); }
      };
      this.context.showAlertDialog({
        title: values[0], message: values[1], autoCancel: true,
        primaryButton: { value: values[2], fontColor: Number(values[6]), defaultFocus: destructive, action: () => finish(false) },
        secondaryButton: { value: values[3], fontColor: Number(values[5]),
          action: () => finish(true) },
        cancel: () => finish(null), onDidDisappear: () => finish(null)
      });
    } else if (call.method === 'date' && this.context) {
      const parts = call.args as number[];
      const date = (index: number): Date => new Date(parts[index], parts[index + 1] - 1, parts[index + 2]);
      let done = false;
      const finish = (value: number[] | null): void => {
        if (!done) { done = true; result.success(value); }
      };
      this.context.showDatePickerDialog({ selected: date(0), start: date(3), end: date(6),
        onDateAccept: (value: Date) => finish([value.getFullYear(), value.getMonth() + 1, value.getDate()]),
        onCancel: () => finish(null), onDidDisappear: () => finish(null) });
    } else if (call.method === 'menu') {
      windowMenu.open(call.args as string, result);
    } else if (call.method === 'layout') {
      const next = JSON.parse(call.args as string) as ChromeOptions[];
      const updated = next.map((options: ChromeOptions) => {
        const model = this.slots.find((slot: ChromeModel) => slot.options.id === options.id) ?? new ChromeModel();
        model.update(options);
        return model;
      });
      if (updated.length !== this.slots.length ||
        updated.some((slot: ChromeModel, index: number) => slot !== this.slots[index])) {
        this.slots = updated;
      }
      result.success(null);
    } else {
      result.notImplemented();
    }
  }
}

export const windowChrome = new WindowChrome();

@ComponentV2
export struct NativeChromeLayer {
  aboutToAppear(): void { windowChrome.context = this.getUIContext(); }
  aboutToDisappear(): void { windowChrome.context = undefined; }
  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      WindowMenuAnchor()
      ForEach(windowChrome.slots, (slot: ChromeModel) => {
        Stack() {
          if (slot.options.type === 'loading') {
            LoadingProgress().width('100%').height('100%').color(slot.options.accent)
              .hitTestBehavior(HitTestMode.None)
          } else if (slot.options.type === 'switch') {
            WithTheme({ colorMode: slot.options.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }) {
              Toggle({ type: ToggleType.Switch, isOn: slot.options.on ?? false })
                .width('100%').height('100%').selectedColor(slot.options.accent)
                .enabled(slot.options.enabled ?? true)
                .onChange((value: boolean) => {
                  if (value !== slot.options.on) windowChrome.select(slot.options.id!, 0);
                })
            }
          } else if (slot.options.type === 'tabs') {
            NativeTabs({ model: slot, select: (i: number) => windowChrome.select(slot.options.id!, i) })
          } else {
            NativeTitle({ model: slot, select: (i: number) => windowChrome.select(slot.options.id!, i) })
          }
        }
        .hitTestBehavior(slot.options.type === 'loading' ? HitTestMode.None : HitTestMode.Default)
        .width(this.getUIContext().px2vp(slot.options.width ?? 0))
        .height(this.getUIContext().px2vp(slot.options.height ?? 0))
        .borderRadius(slot.options.type === 'tabs' ? this.getUIContext().px2vp((slot.options.height ?? 0) / 2) : 0)
        .clip(slot.options.type === 'tabs')
        .position({
          x: this.getUIContext().px2vp(slot.x),
          y: this.getUIContext().px2vp(slot.y)
        })
      }, (slot: ChromeModel) => slot.options.id!.toString())
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
