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

import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/page/home_page.dart';
import 'package:dan_xi/platform/harmony/harmony_chrome.dart';
import 'package:dan_xi/platform/harmony/harmony_scroll.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/scroller_fix/mirror_scroll_controller.dart';
import 'package:dan_xi/util/stream_listener.dart';
import 'package:dan_xi/util/haptic_feedback_util.dart';
import 'package:dan_xi/widget/libraries/top_controller.dart';
import 'package:dan_xi/widget/libraries/platform_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';
import 'package:provider/provider.dart';

/// The base class of subpages showing in [HomePage].
///
/// It is equipped with a callback to help the implementation know when its state changes.
///
/// Note: a [PlatformSubpage] must have a parent widget [PageWithTab]. Otherwise, it will
/// suppose that it is NOT in a tab page, and functions like a empty [Container].
abstract class PlatformSubpage<T> extends StatefulWidget {
  const PlatformSubpage({super.key});

  Create<Widget> get title;
  bool get prominentHarmonyTitle => true;

  Create<List<AppBarButtonItem>> get leading => (_) => [];

  Create<List<AppBarButtonItem>> get trailing => (_) => [];
  Iterable<AppBarButtonItem> orderHarmonyActions(
    List<AppBarButtonItem> leading,
    List<AppBarButtonItem> trailing,
  ) => [...leading, ...trailing];

  void onDoubleTapOnTab() {}

  void onFirstShownAsHomepage(BuildContext parentContext) {}

  @mustCallSuper
  void onViewStateChanged(BuildContext parentContext, SubpageViewState state) =>
      Constant.eventBus.fire(_ViewStateChangedNotification<T>(state));
}

/// Mark that the page has some [PlatformSubpage] subwidgets.
class PageWithTab extends StatelessWidget {
  final Widget child;
  final VoidCallback? openTimetable;

  const PageWithTab({super.key, required this.child, this.openTimetable});

  @override
  Widget build(BuildContext context) => child;
}

class _ViewStateChangedNotification<T> {
  final SubpageViewState newState;

  _ViewStateChangedNotification(this.newState);
}

abstract class PlatformSubpageState<T extends PlatformSubpage>
    extends State<T> {
  MirrorScrollController? _thisPrimaryScrollController;
  bool _isOnShow = true;
  final StateStreamListener<_ViewStateChangedNotification<T>>
      _viewStateChangedSubscription = StateStreamListener();
  bool _isInTab = true;

  MirrorScrollController _buildPrimaryScrollController(BuildContext context) {
    if (_thisPrimaryScrollController == null) {
      _thisPrimaryScrollController =
          MirrorScrollController(PrimaryScrollController.of(context), context);
      _thisPrimaryScrollController!.addInterceptor(() => _isOnShow);
    }
    return _thisPrimaryScrollController!;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isInTab = context.findAncestorWidgetOfExactType<PageWithTab>() != null;
  }

  @override
  void dispose() {
    super.dispose();
    _viewStateChangedSubscription.cancel();
  }

  Widget buildPage(BuildContext context);
  double harmonyPinnedHeight(BuildContext context) => 56;

  double harmonySearchExtent(BuildContext context) => 0;
  Widget harmonyHeader(BuildContext context, String title, List<HarmonyAction> actions, double progress) =>
      HarmonyTitleBar(title: title, prominent: widget.prominentHarmonyTitle, actions: actions, transparent: true);

  @mustCallSuper
  void detachItself() {
    _isOnShow = false;
    _thisPrimaryScrollController?.detachPosition.call();
  }

  @mustCallSuper
  void reattachItself() {
    _isOnShow = true;
    _thisPrimaryScrollController?.reattachPosition.call();
  }

  @override
  @mustCallSuper
  void initState() {
    super.initState();
    _viewStateChangedSubscription.bindOnlyInvalid(
        Constant.eventBus
            .on<_ViewStateChangedNotification<T>>()
            .listen((event) {
          switch (event.newState) {
            case SubpageViewState.VISIBLE:
              reattachItself();
              break;
            case SubpageViewState.INVISIBLE:
              detachItself();
              break;
          }
        }),
        hashCode);
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInTab) return buildPage(context);

    // Build action buttons.
    Widget? leadingButton;
    List<Widget> trailingButtons = [];
    List<AppBarButtonItem> leadingItems = widget.leading.call(context);
    List<AppBarButtonItem> trailingItems = widget.trailing.call(context);

    if (leadingItems.isNotEmpty) {
      if (leadingItems.first.useCustomWidget) {
        leadingButton = leadingItems.first.widget;
      } else {
        leadingButton = PlatformIconButton(
          material: (_, __) =>
              MaterialIconButtonData(tooltip: leadingItems.first.caption),
          padding: EdgeInsets.zero,
          icon: leadingItems.first.widget,
          onPressed: leadingItems.first.onPressed == null ? null : () {
            HapticFeedbackUtil.light();
            leadingItems.first.onPressed?.call();
          },
        );
      }
    }

    if (trailingItems.isNotEmpty) {
      trailingButtons = trailingItems.map((e) {
        if (e.useCustomWidget) return e.widget;
        return PlatformIconButton(
            material: (_, __) => MaterialIconButtonData(tooltip: e.caption),
            padding: EdgeInsets.zero,
            icon: e.widget,
            onPressed: e.onPressed == null ? null : () {
              HapticFeedbackUtil.light();
              e.onPressed?.call();
            });
      }).toList();
    }

    final title = widget.title(context);
    if (PlatformX.isHarmonyOS && title is Text && title.data != null) {
      final items = widget.orderHarmonyActions(leadingItems, trailingItems);
      final accessories = items.where((item) => item.useCustomWidget && item.widget is! PlatformPopupMenuX);
      final actions = <HarmonyAction>[
        for (final item in items)
          if (item.widget is PlatformPopupMenuX)
            HarmonyAction(label: item.caption, icon: HarmonyAction.symbolFor((item.widget as PlatformPopupMenuX).icon),
              onPressed: () => (item.widget as PlatformPopupMenuX).openFromTitleBar(context),
              openMenu: (button, anchor) => (item.widget as PlatformPopupMenuX).openFromTitleBar(button, anchor: anchor))
          else if (!item.useCustomWidget)
            HarmonyAction(label: item.caption, icon: HarmonyAction.symbolFor(item.widget), onPressed: item.onPressed),
      ];
      return PrimaryScrollController(controller: _buildPrimaryScrollController(context),
        child: Scaffold(body: SafeArea(top: false, bottom: false, child: HarmonyScrollFrame(
          searchExtent: harmonySearchExtent(context), pinnedHeight: harmonyPinnedHeight(context), header: (c, t) => harmonyHeader(c, title.data!, actions, t),
          body: accessories.isEmpty ? Builder(builder: buildPage) : Builder(builder: (c) =>
            Padding(padding: EdgeInsets.only(top: HarmonyScrollInsets.topOf(c)), child: Column(children: [
              Wrap(children: [for (final item in accessories) item.widget]), Expanded(child: Builder(builder: buildPage)),
            ]))),
        ))));
    }

    return PrimaryScrollController(
      controller: _buildPrimaryScrollController(context),
      child: PlatformScaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          appBar: PlatformAppBar(
            cupertino: (_, __) => CupertinoNavigationBarData(
              middle: MediaQuery(
                  data: MediaQueryData(
                      textScaler: MediaQuery.textScalerOf(context)),
                  child: TopController(child: title)),
            ),
            material: (_, __) => MaterialAppBarData(
                title: TopController(child: title)),
            leading: leadingButton,
            trailingActions: trailingButtons,
          ),
          body: SafeArea(child: Builder(builder: buildPage))),
    );
  }
}

class AppBarButtonItem {
  final String caption;
  final Widget widget;
  final VoidCallback? onPressed;
  final bool useCustomWidget;

  AppBarButtonItem(this.caption, this.widget, this.onPressed,
      {this.useCustomWidget = false});
}

enum SubpageViewState { VISIBLE, INVISIBLE }
