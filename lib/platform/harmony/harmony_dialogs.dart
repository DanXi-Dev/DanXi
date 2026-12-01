import 'package:dan_xi/platform/harmony/harmony_native_view.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart' as platform;

export 'package:flutter_platform_widgets/flutter_platform_widgets.dart'
    hide PlatformAlertDialog, showPlatformModalSheet, showPlatformDatePicker;

class PlatformAlertDialog extends platform.PlatformAlertDialog {
  const PlatformAlertDialog({
    super.key,
    super.widgetKey,
    super.actions,
    super.content,
    super.title,
    super.material,
    super.cupertino,
  });

  @override
  Widget build(BuildContext context) {
    if (!PlatformX.isHarmonyOS) return super.build(context);
    final data = material?.call(context, platform.platform(context));
    final theme = Theme.of(context);
    final heading = data?.title ?? title;
    final body = data?.content ?? content;
    final buttons = data?.actions ?? actions ?? const <Widget>[];
    return Dialog(
      key: data?.widgetKey ?? widgetKey,
      alignment: Alignment.center,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      constraints: const BoxConstraints(maxWidth: 400, minWidth: 270),
      backgroundColor: theme.cardColor,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (heading != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Semantics(
                    header: true,
                    child: DefaultTextStyle(
                      style: theme.textTheme.titleLarge!.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                      child: heading,
                    ),
                  ),
                ),
              if (body != null)
                Flexible(
                  child: SingleChildScrollView(
                    primary: false,
                    child: DefaultTextStyle(
                      style: theme.textTheme.bodyMedium!.copyWith(fontSize: 16, height: 1.45),
                      child: body,
                    ),
                  ),
                ),
              if (buttons.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: TextButtonTheme(
                    data: TextButtonThemeData(
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.primary,
                        backgroundColor: theme.colorScheme.surfaceContainer,
                        minimumSize: const Size(80, 42),
                        shape: const StadiumBorder(),
                      ),
                    ),
                    child: OverflowBar(
                      alignment: MainAxisAlignment.end,
                      spacing: 8,
                      overflowSpacing: 4,
                      children: buttons,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<T?> showPlatformModalSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  platform.MaterialModalSheetData? material,
  platform.CupertinoModalSheetData? cupertino,
  Offset? anchorPoint,
  bool? requestFocus,
}) {
  if (!PlatformX.isHarmonyOS)
    return platform.showPlatformModalSheet<T>(
      context: context,
      builder: builder,
      material: material,
      cupertino: cupertino,
      anchorPoint: anchorPoint,
      requestFocus: requestFocus,
    );
  final theme = Theme.of(context);
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: material?.useRootNavigator ?? false,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: material?.isDismissible ?? true,
    enableDrag: material?.enableDrag ?? true,
    barrierColor: material?.barrierColor ?? Colors.black38,
    backgroundColor: theme.cardColor,
    elevation: 0,
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    constraints:
        material?.constraints ??
        BoxConstraints(maxWidth: 560, maxHeight: MediaQuery.sizeOf(context).height * .90),
    routeSettings: material?.routeSettings,
    anchorPoint: material?.anchorPoint ?? anchorPoint,
    requestFocus: material?.requestFocus ?? requestFocus,
    showDragHandle: true,
    transitionAnimationController: material?.transitionAnimationController,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: HarmonyInlineControls(child: builder(context)),
      ),
    ),
  );
}

Future<DateTime?> showPlatformDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  platform.PlatformBuilder<platform.MaterialDatePickerData>? material,
  platform.PlatformBuilder<platform.CupertinoDatePickerData>? cupertino,
  platform.DatePickerContentBuilder? cupertinoContentBuilder,
}) async {
  if (PlatformX.isHarmonyOS) {
    List<int> date(DateTime value) => [value.year, value.month, value.day];
    try {
      final result = await const MethodChannel('com.fduhole.danxi/windowChrome')
          .invokeListMethod<int>('date', [
            ...date(initialDate),
            ...date(firstDate),
            ...date(lastDate),
          ]);
      return result == null ? null : DateTime(result[0], result[1], result[2]);
    } on MissingPluginException {
      /* Use the platform calendar on older hosts. */
    }
    if (!context.mounted) return null;
  }
  return platform.showPlatformDatePicker(
    context: context,
    initialDate: initialDate,
    firstDate: firstDate,
    lastDate: lastDate,
    material: material,
    cupertino: cupertino,
    cupertinoContentBuilder: cupertinoContentBuilder,
  );
}
