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

import 'package:dan_xi/page/home_page.dart';
import 'package:dan_xi/platform/harmony/harmony_sheet.dart';
import 'package:dan_xi/util/master_detail_utils.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';

GlobalKey<NavigatorState>? navigatorGlobalKey;

class PlatformMasterDetailApp extends StatefulWidget {
  final RouteFactory? onGenerateRoute;
  final GlobalKey<NavigatorState>? navigatorKey;
  final ValueListenable<bool>? allowDetailPane;

  const PlatformMasterDetailApp({
    super.key,
    this.onGenerateRoute,
    this.navigatorKey,
    this.allowDetailPane,
  });

  static void showMainPaneFullWidth(BuildContext context, bool fullWidth) {
    final state = context
        .findAncestorStateOfType<_PlatformMasterDetailAppState>();
    state?._showMainPaneFullWidth(fullWidth);
  }

  @override
  State<PlatformMasterDetailApp> createState() =>
      _PlatformMasterDetailAppState();
}

class _PlatformMasterDetailAppState extends State<PlatformMasterDetailApp> {
  bool _mainPaneFullWidth = false;

  void _showMainPaneFullWidth(bool fullWidth) {
    if (_mainPaneFullWidth != fullWidth) {
      if (canShowDetailPane(context)) {
        setState(() => _mainPaneFullWidth = fullWidth);
      } else {
        _mainPaneFullWidth = fullWidth;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    navigatorGlobalKey = widget.navigatorKey;
    final allowDetailPane = widget.allowDetailPane;
    if (allowDetailPane != null) {
      return ValueListenableBuilder<bool>(
        valueListenable: allowDetailPane,
        builder: (context, allowed, _) => _buildLayout(context, allowed),
      );
    }
    return _buildLayout(context, true);
  }

  Widget _buildLayout(BuildContext context, bool allowed) {
    final keepDetailPane = allowed && canShowDetailPane(context);
    final showDetailPane = keepDetailPane && !_mainPaneFullWidth;
    final view = _buildNavigators(context, keepDetailPane, showDetailPane);
    return MasterDetailScope(
      hasDetailPane: showDetailPane,
      child: PlatformX.isCupertino(context)
          ? view
          : PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, _) async {
                if (didPop) return;
                final detail = showDetailPane
                    ? detailNavigatorKey.currentState
                    : null;
                if (detail != null && await detail.maybePop()) return;
                final main = widget.navigatorKey?.currentState;
                if (main != null && await main.maybePop()) return;
                SystemNavigator.pop();
              },
              child: view,
            ),
    );
  }

  Widget _buildNavigators(
    BuildContext context,
    bool keepDetail,
    bool showDetail,
  ) {
    final Widget masterNavigatorWidget = Navigator(
      key: widget.navigatorKey,
      onGenerateRoute: widget.onGenerateRoute,
      initialRoute: '/home',
      observers: [HeroController()],
    );
    if (!keepDetail) return masterNavigatorWidget;

    final masterWidth = masterPaneWidth(context);
    final size = MediaQuery.sizeOf(context);
    final mainWidth = showDetail ? masterWidth : size.width;
    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        children: <Widget>[
          PlatformWidget(
            material: (_, _) => SizedBox(
              width: mainWidth,
              height: size.height,
              child: masterNavigatorWidget,
            ),
            // Dismiss the shadow border on Cupertino
            cupertino: (_, _) => Container(
              clipBehavior: Clip.hardEdge,
              decoration: BoxDecoration(
                border: Border(
                  right: BorderSide(
                    width: 1,
                    color: Theme.of(context).dividerColor,
                  ),
                ),
              ),
              width: mainWidth,
              height: size.height,
              child: masterNavigatorWidget,
            ),
          ),
          Offstage(
            offstage: !showDetail,
            child: TickerMode(
              enabled: showDetail,
              child: ExcludeFocus(
                excluding: !showDetail,
                child: Container(
                  decoration: const BoxDecoration(),
                  clipBehavior: Clip.hardEdge,
                  width: size.width - masterWidth,
                  height: size.height,
                  child: Navigator(
                    key: detailNavigatorKey,
                    onGenerateRoute: widget.onGenerateRoute,
                    initialRoute: '/placeholder',
                    observers: [HeroController()],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<T?> smartNavigatorPush<T extends Object>(
  BuildContext context,
  String routeName, {
  Object? arguments,
  bool forcePushOnMainNavigator = false,
}) {
  if (PlatformX.isHarmonyOS) {
    if (context.findAncestorWidgetOfExactType<HarmonySheetNavigator>() != null) {
      return Navigator.of(context).pushNamed<T>(routeName, arguments: arguments);
    }
    if (routeName == '/settings') {
      final route = navigatorGlobalKey?.currentState?.widget.onGenerateRoute?.call(
          RouteSettings(name: routeName, arguments: arguments));
      if (route != null) {
        return Navigator.of(context, rootNavigator: true).push<dynamic>(route).then((value) => value as T?);
      }
    }
  }
  final detail = detailNavigatorKey.currentState;
  if (detail != null && !forcePushOnMainNavigator && isTablet(detail.context)) {
    return detail.pushNamed<T?>(routeName, arguments: arguments);
  } else if (navigatorGlobalKey?.currentState != null) {
    return navigatorGlobalKey!.currentState!.pushNamed<T?>(
      routeName,
      arguments: arguments,
    );
  } else {
    return Navigator.of(context).pushNamed<T?>(routeName, arguments: arguments);
  }
}

NavigatorState? get auxiliaryNavigatorState => detailNavigatorKey.currentState;
