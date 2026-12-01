/*
 *     Copyright (C) 2023  DanXi-Dev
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

import 'dart:async';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/model/extra.dart';
import 'package:dan_xi/page/forum/hole_search.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/repository/app/announcement_repository.dart';
import 'package:dan_xi/util/browser_util.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/widget/libraries/material_banner.dart';
import 'package:dan_xi/widget/libraries/sized_by_child_builder.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_swiper_view/flutter_swiper_view.dart';
import 'package:provider/provider.dart';

class AutoBanner extends StatefulWidget {
  final Duration refreshDuration;
  final void Function(bool)? onExpand;
  final int maxDisplay;

  const AutoBanner(
      {super.key,
      required this.refreshDuration,
      this.onExpand,
      this.maxDisplay = 5});

  @override
  State<AutoBanner> createState() => AutoBannerState();
}

class AutoBannerState extends State<AutoBanner> {
  // Only shuffle for once each load
  bool _displayAll = false;
  List<int>? shufflePattern;
  late int _maxDisplay;
  void Function(bool)? onExpand;
  List<BannerExtra?>? list;

  static final Map<String, String Function()> placeholderList = Map.unmodifiable({
    "{danta_access_token}": () => SettingsProvider.getInstance().forumToken?.access ?? ""
  });

  @override
  void initState() {
    super.initState();
    onExpand = widget.onExpand;
    _maxDisplay = widget.maxDisplay;
  }

  bool updateBannerList() {
    var newList = AnnouncementRepository.getInstance().getBannerExtras();
    if (newList == null || (!PlatformX.isHarmonyOS && newList.isEmpty)) return false;
  
    setState(() {
      list = (PlatformX.isHarmonyOS ? [...newList] : newList)..shuffle();
    });
    return true;
  }

  String replacePlaceholders(String action, Map<String, String Function()> placeholderList) {
    if (action.isEmpty || placeholderList.isEmpty) {
      return action;
    }

    final pattern = placeholderList.keys.map(RegExp.escape).join('|');
    final regex = RegExp(pattern);

    return action.replaceAllMapped(regex, (match) {
      final placeholder = match.group(0)!;
      final value = placeholderList[placeholder]?.call() ?? placeholder;
      return Uri.encodeComponent(value);
    });
  }

  void onTapAction(String action) {
    try {
      action = replacePlaceholders(action, placeholderList);

      if (action.startsWith("##")) {
        final floorMatch = floorPattern.firstMatch(action);
        int floorId = int.parse(floorMatch!.group(1)!);
        goToFloorIdResultPage(context, floorId);
      } else if (action.startsWith("#")) {
        final pidMatch = pidPattern.firstMatch(action);
        int pid = int.parse(pidMatch!.group(1)!);
        goToPIDResultPage(context, pid);
      } else {
        BrowserUtil.openUrl(action, context);
      }
    } catch (e) {
      Noticing.showErrorDialog(context, e);
    }
  }

  Widget _buildAllList(double bannerHeight) {
    return ConstrainedBox(
      constraints:
          BoxConstraints.loose(Size.fromHeight(bannerHeight * _maxDisplay)),
      child: ListView.builder(
        scrollDirection: Axis.vertical,
        shrinkWrap: true,
        itemCount: list!.length,
        itemBuilder: (context, index) {
          var bannerExtra = list![index];
          return ConstrainedBox(
              constraints: BoxConstraints.loose(Size.fromHeight(bannerHeight)),
              child: bannerExtra == null
                  ? Container()
                  : SlimMaterialBanner(
                      icon: PlatformX.isMaterial(context)
                          ? const Icon(Icons.campaign)
                          : const Icon(CupertinoIcons.bell_circle),
                      title: bannerExtra.title,
                      actionName: bannerExtra.actionName,
                      onTapAction: () => onTapAction(bannerExtra.action)));
        },
      ),
    );
  }

  Widget _buildSingleItem(double bannerHeight) {
    return ConstrainedBox(
        constraints: BoxConstraints.loose(Size.fromHeight(bannerHeight)),
        child: Swiper(
          itemBuilder: (BuildContext context, int index) {
            final bannerExtra = list![index];
            if (bannerExtra == null) return Container();
            return SlimMaterialBanner(
                icon: IconButton(
                    icon: const Icon(Icons.arrow_drop_down),
                    iconSize: 28,
                    padding: EdgeInsets.zero,
                    alignment: Alignment.center,
                    onPressed: () => setState(() {
                          _displayAll = true;
                          if (onExpand != null) {
                            onExpand!(_displayAll);
                          }
                        })),
                title: bannerExtra.title,
                actionName: bannerExtra.actionName,
                onTapAction: () => onTapAction(bannerExtra.action));
          },
          itemCount: list!.length,
          autoplay: true,
          autoplayDelay: widget.refreshDuration.inMilliseconds,
        ));
  }

  @override
  Widget build(BuildContext context) {
    return Selector<SettingsProvider, bool>(
        builder: (BuildContext context, bool bannerEnabled, Widget? child) {
          if (!bannerEnabled) {
            return Container();
          }
          list ??= AnnouncementRepository.getInstance().getBannerExtras();
          // Only update if list is null. And if the update fails, return nil
          if (list == null) {
            return Container();
          }
          // If the list is empty (i.e. no banner), return nil
          if (list!.isEmpty) {
            return Container(); // FIXME: using `nil` here will break the layout. Don't know why.
          }

          if (PlatformX.isHarmonyOS) return _HarmonyAnnouncements(
            items: list!.whereType<BannerExtra>().toList(), interval: widget.refreshDuration,
            onAction: onTapAction, onExpand: widget.onExpand);
          // Since the banner is not a fixed size, we need to use [SizedByChildBuilder]
          // to get the height of the banner. Otherwise, [Swiper] will have infinite
          // height bound and throw an exception during build.
          return SizedByChildBuilder(
              child: (context, key) => SlimMaterialBanner(
                    key: key,
                    icon: PlatformX.isMaterial(context)
                        ? const Icon(Icons.campaign)
                        : const Icon(CupertinoIcons.bell_circle),
                    title: "",
                    actionName: "",
                  ),
              builder: (context, size) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _displayAll
                          ? _buildAllList(size.height)
                          : _buildSingleItem(size.height),
                      if (_displayAll)
                        SizedBox(
                            height: 20,
                            child: InkWell(
                              onTap: () => setState(() {
                                _displayAll = false;
                                if (onExpand != null) {
                                  onExpand!(_displayAll);
                                }
                              }),
                              child: const Icon(Icons.arrow_drop_up),
                            ))
                    ],
                  ));
        },
        selector: (_, model) => model.isBannerEnabled);
  }
}

class _HarmonyAnnouncements extends StatefulWidget {
  const _HarmonyAnnouncements({required this.items, required this.interval, required this.onAction, this.onExpand});
  final List<BannerExtra> items;
  final Duration interval;
  final ValueChanged<String> onAction;
  final ValueChanged<bool>? onExpand;
  @override
  State<_HarmonyAnnouncements> createState() => _HarmonyAnnouncementsState();
}

class _HarmonyAnnouncementsState extends State<_HarmonyAnnouncements> with WidgetsBindingObserver {
  Timer? timer;
  var index = 0;
  var expanded = false;
  bool visible = true;
  bool foreground = true;
  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); }
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    visible = TickerMode.of(context) && (ModalRoute.isCurrentOf(context) ?? true) &&
        !MediaQuery.disableAnimationsOf(context) && !MediaQuery.accessibleNavigationOf(context);
    _cycle();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) { foreground = state == AppLifecycleState.resumed; _cycle(); }
  @override
  void didUpdateWidget(_HarmonyAnnouncements old) {
    super.didUpdateWidget(old);
    final previous = old.items.elementAtOrNull(index);
    final matching = widget.items.indexWhere((e) => e.title == previous?.title && e.action == previous?.action);
    index = matching < 0 ? 0 : matching;
    if (old.items.length != widget.items.length || old.interval != widget.interval) _cycle();
  }
  void _cycle() {
    timer?.cancel();
    if (!visible || !foreground || expanded || widget.items.length < 2) return;
    timer = Timer.periodic(widget.interval, (_) => setState(() => index = (index + 1) % widget.items.length));
  }
  @override
  void dispose() { timer?.cancel(); WidgetsBinding.instance.removeObserver(this); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final strings = S.of(context);
    final item = widget.items[index];
    Widget entry(BannerExtra e, bool full) => InkWell(onTap: e.action.isEmpty ? null : () => widget.onAction(e.action),
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4), child: Row(children: [
        Expanded(child: Text(e.title, maxLines: full ? null : 2, overflow: full ? null : TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(height: 1.35))),
        if (e.actionName.trim().isNotEmpty) Padding(padding: const EdgeInsetsDirectional.only(start: 6),
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 76), child: Text(e.actionName,
            maxLines: full ? 2 : 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary)))),
      ])));
    return Padding(padding: const EdgeInsets.fromLTRB(16, 2, 16, 8), child: Material(
      color: theme.cardColor, borderRadius: BorderRadius.circular(16), clipBehavior: Clip.antiAlias,
      child: Padding(padding: const EdgeInsetsDirectional.only(start: 12, end: 4), child: Row(crossAxisAlignment:
        expanded ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
        Padding(padding: EdgeInsets.only(top: expanded ? 12 : 0, right: 7),
          child: HarmonyGlyph(HarmonySymbols.announcement, size: 18, color: theme.colorScheme.primary)),
        Expanded(child: expanded ? Column(children: [for (final e in widget.items) entry(e, true)]) :
          AnimatedSwitcher(duration: visible ? const Duration(milliseconds: 240) : Duration.zero,
            transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: SlideTransition(
              position: Tween(begin: const Offset(0,.25), end: Offset.zero).animate(animation), child: child)),
            child: ConstrainedBox(key: ValueKey((item.title,item.action)), constraints: BoxConstraints(
              minHeight: 16 + MediaQuery.textScalerOf(context).scale(14) * 1.35 * 2), child: entry(item, false)))),
        if (widget.items.length > 1) HarmonyRoundButton(
          tooltip: expanded ? strings.harmony_hide_announcements : strings.harmony_all_announcements,
          symbol: expanded ? HarmonySymbols.up : HarmonySymbols.down, onPressed: () {
            setState(() => expanded = !expanded); _cycle(); widget.onExpand?.call(expanded);
          }),
      ]))));
  }
}
