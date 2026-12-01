import { ComponentContent, LengthMetrics, uiMaterial } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { MethodResult } from '@ohos/flutter_ohos';

interface MenuChoice {
  label: string;
  enabled: boolean;
  checked: boolean;
}

interface MenuRequest {
  anchor?: string;
  x: number;
  y: number;
  width: number;
  height: number;
  dark: boolean;
  accent: number;
  choices: MenuChoice[];
}

class MenuContent {
  readonly request: MenuRequest;
  readonly choose: (index: number) => void;
  constructor(request: MenuRequest, choose: (index: number) => void) {
    this.request = request;
    this.choose = choose;
  }
}

@Builder
function choiceMenu(data: MenuContent) {
  WithTheme({ theme: { colors: { brand: data.request.accent } }, colorMode: data.request.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }) {
    Menu() {
      ForEach(data.request.choices, (choice: MenuChoice, index: number) => {
        MenuItem({ content: choice.label })
          .enabled(choice.enabled)
          .selected(choice.checked)
          .selectIcon(choice.checked)
          .onClick(() => data.choose(index))
      }, (_: MenuChoice, index: number) => index.toString())
    }
    .width(224)
    .menuItemDivider({ strokeWidth: LengthMetrics.px(1), color: $r('sys.color.comp_divider'),
      startMargin: LengthMetrics.vp(12), endMargin: LengthMetrics.vp(12) })
  }
}

@ObservedV2
class WindowMenu {
  @Trace request?: MenuRequest;
  context?: UIContext;
  private reply?: MethodResult;
  private sequence: number = 0;
  private menu?: ComponentContent<MenuContent>;

  open(json: string, result: MethodResult): void {
    const ui = this.context;
    if (!ui) { result.notImplemented(); return; }
    this.clear();
    const sequence = this.sequence;
    const request = JSON.parse(json) as MenuRequest;
    this.request = request;
    this.reply = result;
    const data = new MenuContent(request, (index: number) => {
      if (sequence !== this.sequence) return;
      this.finish(index);
    });
    const menu = new ComponentContent(ui, wrapBuilder(choiceMenu), data, { nestingBuilderSupported: true });
    this.menu = menu;
    const options: MenuOptions = {
      placement: Placement.BottomRight,
      onDisappear: () => {
        if (sequence === this.sequence) this.finish(null);
        setTimeout(() => menu.dispose(), 0);
      }
    };
    if (deviceInfo.sdkApiVersion >= 26) {
      options.systemMaterial = new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.THICK });
    }
    // The fallback anchor is positioned in the same window as the Flutter pane.
    setTimeout(() => {
      if (sequence !== this.sequence || this.menu !== menu) { menu.dispose(); return; }
      ui.getPromptAction().openMenu(menu, { id: request.anchor ?? 'danxi-menu-anchor' }, options)
        .catch(() => {
          if (sequence === this.sequence && this.reply) {
            this.reply.error('MENU_UNAVAILABLE', 'Menu anchor unavailable', null);
            this.reply = undefined;
            this.menu = undefined;
          }
          menu.dispose();
        });
    }, request.anchor ? 0 : 24);
  }

  private finish(index: number | null): void {
    this.reply?.success(index);
    this.reply = undefined;
    this.menu = undefined;
  }

  clear(): void {
    this.sequence++;
    const previous = this.menu;
    this.finish(null);
    if (previous && this.context) this.context.getPromptAction().closeMenu(previous).catch(() => {});
  }
}

export const windowMenu = new WindowMenu();

@ComponentV2
export struct WindowMenuAnchor {
  aboutToAppear(): void { windowMenu.context = this.getUIContext(); }
  aboutToDisappear(): void { windowMenu.clear(); windowMenu.context = undefined; }
  build() {
    Row()
      .id('danxi-menu-anchor')
      .width(Math.max(1, this.getUIContext().px2vp(windowMenu.request?.width ?? 1)))
      .height(Math.max(1, this.getUIContext().px2vp(windowMenu.request?.height ?? 1)))
      .position({
        x: this.getUIContext().px2vp(windowMenu.request?.x ?? 0),
        y: this.getUIContext().px2vp(windowMenu.request?.y ?? 0)
      })
      .hitTestBehavior(HitTestMode.None)
  }
}
