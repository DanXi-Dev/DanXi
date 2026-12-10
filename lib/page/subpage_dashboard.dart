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

import 'package:dan_xi/platform/harmony/harmony_loading.dart';
import 'package:dan_xi/platform/harmony/harmony_scroll.dart';
import 'dart:async';
import 'package:dan_xi/platform/harmony/harmony_campus_board.dart';
import 'package:dan_xi/platform/harmony/harmony_chrome.dart';
import 'package:dan_xi/util/flutter_app.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/widget/dialogs/qr_code_dialog.dart';
import 'package:dan_xi/page/dashboard/empty_classroom_detail.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' as riverpod;
import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/common/feature_registers.dart';
import 'package:dan_xi/feature/next_course_feature.dart';
import 'package:dan_xi/model/time_table.dart';
import 'package:dan_xi/feature/base_feature.dart';
import 'package:dan_xi/feature/custom_shortcut.dart';
import 'package:dan_xi/feature/lan_connection_notification.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/dashboard_card.dart';
import 'package:dan_xi/page/platform_subpage.dart';
import 'package:dan_xi/platform/harmony/harmony_design.dart';
import 'package:dan_xi/provider/notification_provider.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/repository/fdu/empty_classroom_repository.dart';
import 'package:dan_xi/util/io/queued_interceptor.dart';
import 'package:dan_xi/util/master_detail_view.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/public_extension_methods.dart';
import 'package:dan_xi/platform/harmony/harmony_campus_editor.dart';
import 'package:dan_xi/widget/dialogs/new_shortcut_widget_dialog.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart'
    show showPlatformDialog;
import 'package:dan_xi/widget/feature_item/feature_card_item.dart';
import 'package:dan_xi/widget/feature_item/feature_list_item.dart';
import 'package:dan_xi/widget/libraries/with_scrollbar.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

class HomeSubpage extends PlatformSubpage<HomeSubpage> {
  @override
  HomeSubpageState createState() => HomeSubpageState();

  const HomeSubpage({super.key, this.editOnOpen = false});
  final bool editOnOpen;

  @override
  Create<Widget> get title =>
      (cxt) => Text(S.of(cxt).dashboard);

  @override
  Create<List<AppBarButtonItem>> get leading =>
      (cxt) => [
        AppBarButtonItem(
          S.of(cxt).developer_announcement(''),
          Icon(
            PlatformX.isMaterial(cxt)
                ? Icons.notifications
                : CupertinoIcons.bell_circle,
          ),
          () => smartNavigatorPush(cxt, '/announcement/list'),
        ),
      ];

  @override
  Create<List<AppBarButtonItem>> get trailing =>
      (cxt) => [
        AppBarButtonItem(
          S.of(cxt).dashboard_layout,
          Icon(Icons.create_outlined),
          () => smartNavigatorPush(cxt, '/dashboard/reorder').then(
            (value) => RefreshHomepageEvent(onlyRefreshOrder: true).fire(),
          ),
        ),

        AppBarButtonItem(
          S.of(cxt).settings,
          Icon(Icons.settings_outlined),
          () => smartNavigatorPush(cxt, '/settings'),
        ),
      ];
}

class RefreshHomepageEvent {
  /// Tell the page not to rebuild all features, just update the order or visibility of them.
  final bool onlyRefreshOrder;

  RefreshHomepageEvent({this.onlyRefreshOrder = false});
}

class HomeSubpageState extends PlatformSubpageState<HomeSubpage> {
  StreamSubscription<RefreshHomepageEvent>? _refreshSubscription;
  late bool _editing = widget.editOnOpen;
  late Map<String, Widget> widgetMap;

  late NotificationProvider _notificationProvider;
  final _clock = ValueNotifier<DateTime>(DateTime.now());
  Timer? _clockTimer;

  void _startClock() {
    _clockTimer?.cancel();
    if (!PlatformX.isHarmonyOS) return;
    final now = DateTime.now();
    _clock.value = now;
    _clockTimer = Timer(
      Duration(minutes: 1) -
          Duration(seconds: now.second, milliseconds: now.millisecond),
      () {
        if (!mounted) return;
        refreshTodayCourse();
        _startClock();
      },
    );
  }

  @override
  void detachItself() {
    super.detachItself();
    if (_editing && mounted && !widget.editOnOpen)
      setState(() => _editing = false);
    _clockTimer?.cancel();
  }

  @override
  void reattachItself() {
    super.reattachItself();
    _startClock();
  }

  @override
  void initState() {
    super.initState();
    _notificationProvider = context.read<NotificationProvider>();
    _refreshSubscription = Constant.eventBus.on<RefreshHomepageEvent>().listen((
      event,
    ) {
      if (event.onlyRefreshOrder) {
        refreshSelf();
      } else {
        triggerRebuildFeatures();
      }
    });
    _rebuildFeatures();
    _startClock();
  }

  Future<void> checkConnection() {
    return EmptyClassroomRepository.getInstance().checkConnection().then((
      connected,
    ) {
      if (!mounted) return;
      if (connected) {
        _notificationProvider.removeNotification(LanConnectionNotification());
      } else {
        _notificationProvider.addNotification(LanConnectionNotification());
      }
    });
  }

  /// This function rebuilds the content of Dashboard.
  ///
  /// Only call this when new (online) data should be loaded.
  void _rebuildFeatures() {
    checkConnection();
    // Get all feature builders from [featureFactory] and build them.
    widgetMap = featureFactory.map(
      (key, value) =>
          MapEntry(key, FeatureListItem(key: ValueKey(key), feature: value())),
    );
    // Add other custom widgets, such as [Divider].
    widgetMap.addAll({Constant.FEATURE_DIVIDER: const Divider()});
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _clock.dispose();
    _refreshSubscription?.cancel();
    super.dispose();
  }

  List<Widget> _notifications(BuildContext context, {bool? campusNetwork}) {
    final widgets = <Widget>[];
    final provider = context.watch<NotificationProvider>();
    for (final e in provider.notifications) {
      if (campusNetwork != null &&
          (e is LanConnectionNotification) != campusNetwork)
        continue;
      final notice = FeatureCardItem(
        key: ValueKey(e.runtimeType),
        feature: e,
        onDismissed: () async {
          final name = e.runtimeType.toString();
          provider.removeNotification(e);
          // Ask the user if he/she wants to hide the notification permanently.
          bool? hide = await Noticing.showConfirmationDialog(
            context,
            S.of(context).hide_notification_description,
            isConfirmDestructive: true,
          );
          if (hide == true && mounted) {
            final provider = context.read<SettingsProvider>();
            final oldList = provider.hiddenNotifications;
            oldList.add(name);
            provider.hiddenNotifications = oldList;
          }
        },
      );
      widgets.add(notice);
    }
    return widgets;
  }

  List<Widget> _buildCards(List<DashboardCard> widgetSequence) {
    final widgets = _notifications(context);
    List<Widget> currentCardChildren = [];
    void finishGroup() {
      if (currentCardChildren.isEmpty) return;
      widgets.add(Card(child: Column(children: currentCardChildren)));
      currentCardChildren = [];
    }

    for (var element in widgetSequence) {
      if (element.enabled != true) continue;
      if (element.internalString == Constant.FEATURE_NEW_CARD) {
        finishGroup();
      } else if (element.internalString == Constant.FEATURE_CUSTOM_CARD) {
        currentCardChildren.add(
          FeatureListItem(
            feature: CustomShortcutFeature(
              title: element.title,
              link: element.link,
            ),
          ),
        );
      } else {
        // Skip incompatible items
        var widget = widgetMap[element.internalString!];
        if (widget == null) continue;
        if (widget is FeatureContainer) {
          FeatureContainer container = widget as FeatureContainer;
          if (!checkFeature(
            container.childFeature,
            StateProvider.personInfo.value?.group,
          )) {
            continue;
          }
        }
        currentCardChildren.add(widget);
      }
    }
    finishGroup();
    return widgets;
  }

  /// Tell the page to refresh all shown features and rebuild itself.
  Future<void> triggerRebuildFeatures() async {
    if (PlatformX.isHarmonyOS) {
      final settings = SettingsProvider.getInstance();
      await Future.wait<void>([
        checkConnection(),
        if (settings.dashboardWidgetsSequence.any(
          (e) =>
              e.enabled == true &&
              e.internalString == 'empty_classroom_feature',
        ))
          _refreshRooms(settings),
        for (final tile in widgetMap.values.whereType<FeatureListItem>())
          tile.feature.refreshIfLoaded(),
      ]);
      return;
    }
    _rebuildFeatures();
    await refreshSelf();
  }

  Future<void> _refreshRooms(SettingsProvider settings) async {
    final scope = riverpod.ProviderScope.containerOf(context, listen: false);
    final key = buildingRoomInfoProvider(
      settings.campusBoardBuilding(settings.classroomCampus),
      DateUtils.dateOnly(DateTime.now()),
    );
    if (!scope.exists(key)) return;
    scope.invalidate(key);
    // The card and its detail page both present the provider's error state.
    await scope.read(key.future).then<void>((_) {}, onError: (Object _) {});
  }

  void refreshTodayCourse([TimeTable? schedule]) {
    final item = widgetMap['next_course_feature'];
    if (item is FeatureListItem && item.feature is NextCourseFeature) {
      (item.feature as NextCourseFeature).refreshClock(schedule);
    }
  }

  void _editBoard() {
    if (!_editing) setState(() => _editing = true);
  }

  void _finishEditing() {
    if (widget.editOnOpen) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() => _editing = false);
  }

  List<CampusLayoutEntry> get _entries => campusLayoutEntries(
    SettingsProvider.getInstance().dashboardWidgetsSequence,
  );

  void _resetBoard() {
    final p = SettingsProvider.getInstance();
    p.dashboardWidgetsSequence = restoreCampusLayout(
      p.dashboardWidgetsSequence,
    );
  }

  void _moveCard(String from, String to, bool after) {
    SettingsProvider.getInstance().dashboardWidgetsSequence = moveCampusCard(
      _entries,
      from,
      to,
      after,
    );
  }

  void _visibility(String id, bool show) {
    final entries = _entries;
    final entry = entries.where((e) => e.id == id).firstOrNull;
    if (entry == null) return;
    entry.card.enabled = show;
    SettingsProvider.getInstance().dashboardWidgetsSequence = [
      for (final e in entries) e.card,
    ];
  }

  String _cardName(BuildContext c, DashboardCard card) {
    final s = S.of(c);
    return switch (card.internalString) {
      Constant.FEATURE_CUSTOM_CARD => card.title ?? '',
      'dorm_electricity_feature' => s.board_meter,
      'dining_hall_crowdedness_feature' => s.board_dining,
      'fudan_library_crowdedness_feature' => s.board_library,
      'pe_feature' => s.board_pe,
      'aao_notice_feature' => s.board_notice,
      'bus_feature' => s.board_shuttle,
      _ => Constant.getFeatureName(c)[card.internalString] ?? '',
    };
  }

  @override
  double harmonySearchExtent(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(15) > 21 ? 88 : 76;

  @override
  Widget harmonyHeader(
    BuildContext context,
    String title,
    List<HarmonyAction> actions,
    double progress,
  ) => _editing
      ? CampusEditHeader(
          progress: progress,
          reset: _resetBoard,
          finish: _finishEditing,
        )
      : Selector<SettingsProvider, (Campus, String?)>(
          selector: (_, p) => (p.campus, p.thisSemesterStartDate),
          builder: (c, settings, _) => ValueListenableBuilder<DateTime>(
            valueListenable: _clock,
            builder: (c, now, _) {
              final start = DateTime.tryParse(settings.$2 ?? '');
              final week = start == null
                  ? null
                  : (TimeTable()..startDate = start).now(now).week;
              return ValueListenableBuilder(
                valueListenable: StateProvider.personInfo,
                builder: (context, person, _) => CampusBoardHeader(
                  personName: person?.name,
                  progress: progress,
                  now: now,
                  campus: settings.$1,
                  week: week != null && week > 0 && week <= TimeTable.MAX_WEEK
                      ? week
                      : null,
                  chooseCampus: (campus) =>
                      c.read<SettingsProvider>().campus = campus,
                  openCode: () => QRHelper.showQRCode(c),
                  openSettings: () => smartNavigatorPush(c, '/settings'),
                  openExams: () => smartNavigatorPush(c, '/exam/detail'),
                ),
              );
            },
          ),
        );

  Widget _campusBoard(BuildContext context, List<DashboardCard> sequence) {
    final entries = campusLayoutEntries(sequence).where((e) {
      if (e.card.internalString == Constant.FEATURE_CUSTOM_CARD) return true;
      final tile = widgetMap[e.card.internalString];
      return tile is FeatureListItem &&
          checkFeature(tile.feature, StateProvider.personInfo.value?.group);
    }).toList();
    final visible = entries.where((e) => e.card.enabled == true).toList();
    final hidden = entries.where((e) => e.card.enabled != true);
    final networkNotices = _notifications(context, campusNetwork: true);
    final notices = _notifications(context, campusNetwork: false);
    final inset = HarmonyScrollInsets.topOf(context);
    final padding = MediaQuery.paddingOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(16);
    final strings = S.of(context);
    return CampusClock(
      notifier: _clock,
      child: LayoutBuilder(
        builder: (c, box) {
          final gutter = box.maxWidth > 720
              ? (box.maxWidth - 720) / 2 + HarmonyDesign.gutter
              : HarmonyDesign.gutter;
          final paired = box.maxWidth - gutter * 2 >= 296 && scale <= 22;
          final cells = <Widget>[];
          for (final (i, entry) in visible.indexed) {
            final card = entry.card;
            final name = card.internalString;
            final wide = const {
              'bus_feature',
              'aao_notice_feature',
              'next_course_feature',
              'welcome_feature',
            }.contains(name);
            final tile = name == Constant.FEATURE_CUSTOM_CARD
                ? FeatureListItem(
                    feature: CustomShortcutFeature(
                      title: card.title,
                      link: card.link,
                    ),
                  )
                : widgetMap[name]!;
            cells.add(
              CampusGridCell(
                key: ValueKey(entry.id),
                wide: wide,
                child: CampusMovableCard(
                  id: entry.id,
                  name: _cardName(c, card),
                  editing: _editing,
                  begin: _editBoard,
                  hide: () => _visibility(entry.id, false),
                  move: _moveCard,
                  configure: switch (name) {
                    'empty_classroom_feature' => () =>
                        showCampusCardDisplay(c, shuttle: false),
                    'bus_feature' => () =>
                        showCampusCardDisplay(c, shuttle: true),
                    _ => null,
                  },
                  earlier: i == 0
                      ? null
                      : () => _moveCard(entry.id, visible[i - 1].id, false),
                  later: i + 1 == visible.length
                      ? null
                      : () => _moveCard(entry.id, visible[i + 1].id, true),
                  child: tile,
                ),
              ),
            );
          }
          return PopScope(
            canPop: !_editing || widget.editOnOpen,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && _editing) _finishEditing();
            },
            child: WithScrollbar(
              controller: PrimaryScrollController.of(c),
              child: DanxiRefresh(
                edgeOffset: inset,
                onRefresh: triggerRebuildFeatures,
                notificationPredicate: (n) =>
                    !_editing && defaultScrollNotificationPredicate(n),
                child: ListView(
                  key: const PageStorageKey<String>('campus-board-scroll'),
                  primary: true,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    inset + 4,
                    gutter,
                    padding.bottom + 18,
                  ),
                  children: [
                    IgnorePointer(
                      ignoring: _editing,
                      child: Column(
                        children: [
                          for (final notice in networkNotices)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: notice,
                            ),
                        ],
                      ),
                    ),
                    CampusBoardGrid(
                      key: const ValueKey('campus-cards'),
                      paired: paired,
                      children: cells,
                    ),
                    if (_editing) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
                        child: Text(
                          strings.board_add_cards,
                          style: Theme.of(c).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final entry in hidden)
                            _addButton(
                              c,
                              _cardName(c, entry.card),
                              () => _visibility(entry.id, true),
                              remove:
                                  entry.card.internalString ==
                                      Constant.FEATURE_CUSTOM_CARD
                                  ? () {
                                      SettingsProvider.getInstance()
                                          .dashboardWidgetsSequence = [
                                        for (final e in _entries)
                                          if (e.id != entry.id) e.card,
                                      ];
                                    }
                                  : null,
                            ),
                          _addButton(
                            c,
                            strings.new_shortcut_card,
                            () => showPlatformDialog<void>(
                              context: c,
                              barrierDismissible: true,
                              builder: (_) => const NewShortcutDialog(),
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      for (final notice in notices)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: notice,
                        ),
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: TextButton.icon(
                            onPressed: _editBoard,
                            style: TextButton.styleFrom(
                              minimumSize: const Size(130, 48),
                              foregroundColor: Theme.of(c).colorScheme.primary,
                            ),
                            icon: const HarmonyGlyph(
                              HarmonySymbols.edit,
                              size: 16,
                            ),
                            label: Text(strings.board_edit),
                          ),
                        ),
                      ),
                      Center(
                        child: TextButton(
                          onPressed: () =>
                              smartNavigatorPush(c, '/announcement/list'),
                          child: Text(
                            strings.developer_announcement('').trim(),
                          ),
                        ),
                      ),
                      Text(
                        strings.board_developer('TedLiang'),
                        textAlign: TextAlign.center,
                        style: Theme.of(c).textTheme.bodySmall?.copyWith(
                          color: Theme.of(c).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        FlutterApp.harmonyReleaseLabel,
                        textAlign: TextAlign.center,
                        style: Theme.of(c).textTheme.bodySmall?.copyWith(
                          color: Theme.of(c).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _addButton(
    BuildContext c,
    String name,
    VoidCallback add, {
    VoidCallback? remove,
  }) {
    final theme = Theme.of(c);
    final button = Semantics(
      label: S.of(c).board_add_card(name),
      button: true,
      child: TextButton.icon(
        onPressed: add,
        style: TextButton.styleFrom(
          backgroundColor: theme.cardColor,
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 13),
        ),
        icon: const HarmonyGlyph(HarmonySymbols.add, size: 15),
        label: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
    );
    if (remove == null) return button;
    return Material(
      color: theme.cardColor,
      borderRadius: BorderRadius.circular(24),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: button),
          IconButton(
            tooltip: MaterialLocalizations.of(c).deleteButtonTooltip,
            onPressed: remove,
            icon: HarmonyGlyph(
              HarmonySymbols.trash,
              size: 17,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget buildPage(BuildContext context) {
    if (PlatformX.isHarmonyOS) {
      return Selector<SettingsProvider, String?>(
        selector: (_, p) =>
            p.preferences?.getString(SettingsProvider.KEY_DASHBOARD_WIDGETS),
        builder: (c, _, _) => _campusBoard(
          c,
          SettingsProvider.getInstance().dashboardWidgetsSequence,
        ),
      );
    }
    final widgetList = SettingsProvider.getInstance().dashboardWidgetsSequence;
    return WithScrollbar(
      controller: PrimaryScrollController.of(context),
      child: DanxiRefresh(
        edgeOffset: MediaQuery.paddingOf(context).top,
        color: Theme.of(context).colorScheme.secondary,
        backgroundColor: DialogTheme.of(context).backgroundColor,
        onRefresh: () async {
          if (!PlatformX.isHarmonyOS) {
            HapticFeedback.mediumImpact();
            LimitedQueuedInterceptor.getInstance().dropAllRequest();
          }
          await triggerRebuildFeatures();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: _buildCards(widgetList),
        ),
      ),
    );
  }
}
