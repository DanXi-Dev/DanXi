import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:dan_xi/platform/harmony/harmony_native_view.dart';
import 'package:flutter/material.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';

/// Large phone sheet and the centered 480 vp sheet used on expanded displays.
class HarmonySheetRoute<T> extends PopupRoute<T> {
  HarmonySheetRoute({
    required this.builder,
    required this.label,
    this.fitContent = false,
    this.barrierDismissible = true,
    super.settings,
  });
  final WidgetBuilder builder;
  final String label;
  final bool fitContent;

  @override
  String get barrierLabel => label;
  @override
  Color get barrierColor => const Color(0x52000000);
  @override
  final bool barrierDismissible;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 340);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 240);

  bool _interactive = false;
  bool _listDrag = false;

  void _drag(double delta, double height) {
    if (!isCurrent || height <= 0) return;
    _interactive = true;
    controller!.value = (controller!.value - delta / height).clamp(.001, 1.0);
  }

  void _release(double velocity) {
    if (!isCurrent) return;
    if (velocity > 700 || controller!.value < .78) {
      navigator!.pop();
    } else {
      controller!
          .animateTo(
            1,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          )
          .whenCompleteOrCancel(() {
            if (controller?.value == 1) _interactive = false;
          });
    }
  }

  bool _scroll(ScrollNotification n, double height) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical || !isCurrent)
      return false;
    if (n is OverscrollNotification &&
        n.dragDetails != null &&
        n.dragDetails!.kind != PointerDeviceKind.mouse &&
        n.dragDetails!.kind != PointerDeviceKind.trackpad &&
        n.overscroll < 0 &&
        n.metrics.extentBefore == 0) {
      _listDrag = true;
      _drag(-n.overscroll, height);
    } else if (_listDrag &&
        n is ScrollUpdateNotification &&
        n.dragDetails != null) {
      _drag(n.dragDetails!.primaryDelta ?? 0, height);
    } else if (_listDrag && n is ScrollEndNotification) {
      _listDrag = false;
      _release(n.dragDetails?.primaryVelocity ?? 0);
    }
    return false;
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final mq = MediaQuery.of(context);
    final wide = mq.size.shortestSide >= 600;
    final landscape = mq.size.width > mq.size.height;
    final reduced = mq.disableAnimations;
    final theme = Theme.of(context);
    final shape = BorderRadius.vertical(
      top: const Radius.circular(32),
      bottom: Radius.circular(wide ? 32 : 0),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        mq.padding.left,
        mq.padding.top + 8,
        mq.padding.right,
        math.max(mq.viewInsets.bottom, wide ? mq.padding.bottom + 8 : 0.0),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final height = wide
              ? math.min(
                  560.0,
                  math.min(box.maxHeight, mq.size.shortestSide * .9),
                )
              : box.maxHeight;
          final width = wide || landscape
              ? math.min(480.0, box.maxWidth)
              : box.maxWidth;
          final canDrag = barrierDismissible && !wide;
          final panel = ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: width,
              maxWidth: width,
              minHeight: fitContent ? 0.0 : height,
              maxHeight: height,
            ),
            child: ClipRRect(
              borderRadius: shape,
              child: Theme(
                data: theme.copyWith(
                  hoverColor: theme.colorScheme.primary.withValues(alpha: .035),
                  highlightColor: theme.colorScheme.primary.withValues(
                    alpha: .06,
                  ),
                ),
                child: Material(
                  color: theme.scaffoldBackgroundColor,
                  child: Padding(
                    padding: EdgeInsets.only(
                      bottom: !wide && mq.viewInsets.bottom == 0
                          ? mq.padding.bottom
                          : 0,
                    ),
                    child: MediaQuery(
                      data: mq.copyWith(
                        padding: EdgeInsets.zero,
                        viewPadding: EdgeInsets.zero,
                        viewInsets: EdgeInsets.zero,
                      ),
                      child: _SheetGestures(
                        close: () => navigator!.pop(),
                        update: canDrag ? (dy) => _drag(dy, height) : null,
                        finish: canDrag ? _release : null,
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (n) =>
                              canDrag && _scroll(n, height),
                          child: HarmonyInlineControls(
                            child: Builder(builder: builder),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          return Align(
            alignment: wide ? Alignment.center : Alignment.bottomCenter,
            child: AnimatedBuilder(
              animation: animation,
              child: panel,
              builder: (context, child) {
                final t = reduced
                    ? 1.0
                    : _interactive
                    ? animation.value
                    : Curves.easeOutCubic.transform(animation.value);
                if (wide)
                  return Opacity(
                    opacity: t,
                    child: Transform.scale(scale: .96 + .04 * t, child: child),
                  );
                return FractionalTranslation(
                  translation: Offset(0, 1 - t),
                  child: child,
                );
              },
            ),
          );
        },
      ),
    );
  }
}

Future<T?> showHarmonySheet<T>(BuildContext context, WidgetBuilder builder) =>
    Navigator.of(context, rootNavigator: true).push(
      HarmonySheetRoute<T>(
        builder: builder,
        label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      ),
    );

class _SheetGestures extends InheritedWidget {
  const _SheetGestures({
    required this.close,
    required this.update,
    required this.finish,
    required super.child,
  });
  final VoidCallback close;
  final ValueChanged<double>? update, finish;
  @override
  bool updateShouldNotify(_SheetGestures old) => true;
}

class HarmonySheetHeader extends StatelessWidget {
  const HarmonySheetHeader({
    super.key,
    required this.title,
    required this.close,
    this.back,
    this.confirm,
    this.confirmLabel,
    this.actions = const [],
  });
  final String title;
  final VoidCallback close;
  final VoidCallback? back, confirm;
  final String? confirmLabel;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = MaterialLocalizations.of(context);
    final gestures = context
        .dependOnInheritedWidgetOfExactType<_SheetGestures>();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: gestures?.update == null
          ? null
          : (d) => gestures!.update!(d.primaryDelta!),
      onVerticalDragEnd: gestures?.finish == null
          ? null
          : (d) => gestures!.finish!(d.primaryVelocity ?? 0),
      onVerticalDragCancel: gestures?.finish == null
          ? null
          : () => gestures!.finish!(0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 6),
        child: Row(
          children: [
            if (back != null || confirmLabel != null)
              HarmonyRoundButton(
                symbol: back != null
                    ? HarmonySymbols.back
                    : HarmonySymbols.close,
                tooltip: back != null
                    ? strings.backButtonTooltip
                    : strings.closeButtonTooltip,
                onPressed: back ?? close,
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            ...actions,
            if (confirmLabel == null)
              HarmonyRoundButton(
                symbol: HarmonySymbols.close,
                tooltip: strings.closeButtonTooltip,
                onPressed: close,
              )
            else
              HarmonyRoundButton(
                symbol: HarmonySymbols.check,
                tooltip: confirmLabel!,
                onPressed: confirm,
                emphasized: true,
              ),
          ],
        ),
      ),
    );
  }
}

void closeHarmonySheet(BuildContext context) =>
    context.getInheritedWidgetOfExactType<_SheetGestures>()!.close();

class HarmonySheetNavigator extends StatefulWidget {
  const HarmonySheetNavigator({
    super.key,
    required this.home,
    required this.routes,
  });
  final Widget home;
  final RouteFactory routes;

  @override
  State<HarmonySheetNavigator> createState() => _HarmonySheetNavigatorState();
}

class _HarmonySheetNavigatorState extends State<HarmonySheetNavigator> {
  final key = GlobalKey<NavigatorState>();
  @override
  Widget build(BuildContext context) => NavigatorPopHandler<Object?>(
    onPopWithResult: (value) => key.currentState!.pop(value),
    child: Navigator(
      key: key,
      onGenerateRoute: (settings) => settings.name == '/'
          ? MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => widget.home,
            )
          : widget.routes(settings),
    ),
  );
}
