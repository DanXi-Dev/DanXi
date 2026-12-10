/*
 *     Copyright (C) 2021  DanXi-Dev
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     This program is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'package:dan_xi/platform/harmony/harmony_chrome.dart';
import 'package:dan_xi/platform/harmony/harmony_scroll.dart';
import 'package:dan_xi/platform/harmony/harmony_sheet.dart';
import 'package:dan_xi/platform/harmony/harmony_controls.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/widget/libraries/top_controller.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';

const Color _kDefaultNavBarBorderColor = Color(0x4C000000);

const Border _kDefaultNavBarBorder = Border(
  bottom: BorderSide(
    color: _kDefaultNavBarBorderColor,
    width: 0.0, // One physical pixel.
    style: BorderStyle.solid,
  ),
);

/// A copy of [PlatformAppBar], solving the issue "iOS navigationBar animation glitch" in commit a540b4f4.
class PlatformAppBarX extends PlatformAppBar {

  const PlatformAppBarX({
    super.key,
    super.widgetKey,
    super.title,
    super.backgroundColor,
    super.leading,
    super.trailingActions,
    super.automaticallyImplyLeading,
    super.material,
    super.cupertino,
  });

  @override
  PreferredSizeWidget createMaterialWidget(BuildContext context) {
    final data = material?.call(context, platform(context));
    final titleWidget = data?.title ?? title;
    final actions = data?.actions ?? trailingActions;
    final plainTitle = switch (titleWidget) {
      Text text => text.data,
      TopController(child: Text text) => text.data,
      _ => null,
    };
    if (PlatformX.isHarmonyOS && plainTitle != null && data?.bottom == null &&
        context.findAncestorWidgetOfExactType<HarmonySheetNavigator>() != null) {
      return PreferredSize(preferredSize: const Size.fromHeight(60), child: HarmonySheetHeader(
        title: plainTitle, close: () => closeHarmonySheet(context),
        back: () => Navigator.of(context).maybePop(), actions: actions ?? const []));
    }
    final canUseNative = PlatformX.isHarmonyOS &&
        plainTitle != null &&
        data?.bottom == null &&
        data?.flexibleSpace == null &&
        data?.leading == null &&
        leading == null;
    final nativeActions = canUseNative
        ? (actions ?? []).map((action) => HarmonyAction.fromToolbarWidget(context, action)).toList()
        : const <HarmonyAction?>[];
    final useNative = canUseNative && nativeActions.every((action) => action != null);

    final appBar = AppBar(
      key: data?.widgetKey ?? widgetKey,
      title: titleWidget,
      backgroundColor: data?.backgroundColor ?? backgroundColor,
      bottom: data?.bottom,
      actions: actions,
      automaticallyImplyLeading:
          data?.automaticallyImplyLeading ?? automaticallyImplyLeading ?? true,
      bottomOpacity: data?.bottomOpacity ?? 1.0,
      toolbarTextStyle: data?.toolbarTextStyle,
      centerTitle: data?.centerTitle,
      elevation: data?.elevation ?? 4.0,
      flexibleSpace: data?.flexibleSpace,
      iconTheme: data?.iconTheme,
      leading: data?.leading ?? leading,
      primary: !useNative && (data?.primary ?? true),
      titleTextStyle: data?.titleTextStyle,
      titleSpacing: data?.titleSpacing ?? NavigationToolbar.kMiddleSpacing,
      toolbarOpacity: data?.toolbarOpacity ?? 1.0,
      actionsIconTheme: data?.actionsIconTheme,
      shape: data?.shape,
      excludeHeaderSemantics: data?.excludeHeaderSemantics ?? false,
      shadowColor: data?.shadowColor,
      toolbarHeight: data?.toolbarHeight,
      leadingWidth: data?.leadingWidth,
      foregroundColor: data?.foregroundColor,
      systemOverlayStyle: data?.systemOverlayStyle,
    );
    if (!PlatformX.isHarmonyOS) return appBar;
    if (!useNative) {
      final back = (data?.automaticallyImplyLeading ?? automaticallyImplyLeading ?? true) &&
          (ModalRoute.of(context)?.impliesAppBarDismissal ?? false);
      return HarmonyToolbar(transparent: _UnderScrollTitle.of(context), title: titleWidget, bottom: data?.bottom, actions: actions ?? const [],
        leading: data?.leading ?? leading ?? (back ? BackButton(onPressed: () => Navigator.maybePop(context)) : null));
    }
    final hasBack = (data?.automaticallyImplyLeading ?? automaticallyImplyLeading ?? true) &&
        (ModalRoute.of(context)?.impliesAppBarDismissal ?? false);
    return HarmonyTitleBar(
      transparent: _UnderScrollTitle.of(context),
      title: plainTitle,
      actions: nativeActions.cast<HarmonyAction>(),
      onBack: hasBack ? () => Navigator.maybePop(context) : null,
    );
  }

  @override
  CupertinoNavigationBar createCupertinoWidget(BuildContext context) {
    final data = cupertino?.call(context, platform(context));
    final defaultData = CupertinoNavigationBarData(
      // Issue with cupertino where a bar with no transparency
      // will push the list down. Adding some alpha value fixes it (in a hacky way)
      //backgroundColor: Colors.white.withAlpha(254),
      leading: MediaQuery(
        data: MediaQueryData(textScaler: MediaQuery.textScalerOf(context)),
        child: CupertinoNavigationBarBackButton(
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      middle: MediaQuery(
          data: MediaQueryData(textScaler: MediaQuery.textScalerOf(context)),
          child: data?.title ?? title!),
    );
    var trailing = trailingActions?.isEmpty ?? true
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: trailingActions!,
          );

    final heroTag = data?.heroTag;
    if (heroTag != null) {
      return CupertinoNavigationBar(
        key: data?.widgetKey ?? widgetKey,
        middle: defaultData.title ?? title,
        backgroundColor: defaultData.backgroundColor ?? backgroundColor,
        automaticallyImplyLeading: data?.automaticallyImplyLeading ??
            automaticallyImplyLeading ??
            true,
        automaticallyImplyMiddle: data?.automaticallyImplyMiddle ?? true,
        previousPageTitle: data?.previousPageTitle,
        padding: data?.padding,
        border: data?.border ?? _kDefaultNavBarBorder,
        leading: defaultData.leading ?? leading,
        trailing: data?.trailing ?? trailing,
        transitionBetweenRoutes: data?.transitionBetweenRoutes ?? true,
        brightness: data?.brightness,
        heroTag: heroTag,
      );
    }

    return CupertinoNavigationBar(
      key: data?.widgetKey ?? widgetKey,
      middle: defaultData.title ?? title,
      backgroundColor: defaultData.backgroundColor ?? backgroundColor,
      automaticallyImplyLeading:
          data?.automaticallyImplyLeading ?? automaticallyImplyLeading ?? true,
      automaticallyImplyMiddle: data?.automaticallyImplyMiddle ?? true,
      previousPageTitle: data?.previousPageTitle,
      padding: data?.padding,
      border: data?.border ?? _kDefaultNavBarBorder,
      leading: defaultData.leading ?? leading,
      trailing: data?.trailing ?? trailing,
      transitionBetweenRoutes: data?.transitionBetweenRoutes ?? true,
      brightness: data?.brightness,
      //heroTag: , used above
    );
  }
}

class _UnderScrollTitle extends InheritedWidget {
  const _UnderScrollTitle({required super.child});
  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_UnderScrollTitle>() != null;
  @override
  bool updateShouldNotify(_UnderScrollTitle oldWidget) => false;
}

/// Scrollable detail screens share the same material as the top-level lists.
class PlatformReadingScaffold extends PlatformScaffold {
  const PlatformReadingScaffold({super.key, super.appBar, super.body, super.backgroundColor,
    super.material, super.iosContentPadding, super.iosContentBottomPadding});
  @override
  Scaffold createMaterialWidget(BuildContext context) {
    if (!PlatformX.isHarmonyOS) return super.createMaterialWidget(context);
    return Scaffold(backgroundColor: backgroundColor, body: HarmonyScrollFrame(
      header: (context, _) => _UnderScrollTitle(child: appBar ?? const SizedBox.shrink()),
      body: Builder(builder: (c) {
        final mq = MediaQuery.of(c);
        return MediaQuery(data: mq.copyWith(padding: mq.padding.copyWith(top: HarmonyScrollInsets.topOf(c))),
          child: body ?? const SizedBox.shrink());
      })));
  }
}
