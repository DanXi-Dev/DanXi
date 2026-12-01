import 'dart:convert';
import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/dashboard_card.dart';
import 'package:dan_xi/model/room_availability.dart';
import 'package:dan_xi/platform/harmony/harmony_campus_board.dart';
import 'package:dan_xi/platform/harmony/harmony_controls.dart';
import 'package:dan_xi/platform/harmony/harmony_dialogs.dart'
    show showPlatformModalSheet;
import 'package:dan_xi/platform/harmony/harmony_sheet.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

typedef CampusLayoutEntry = ({String id, DashboardCard card});

List<CampusLayoutEntry> campusLayoutEntries(List<DashboardCard> cards) {
  final occurrences = <String, int>{};
  return [
    for (final card in cards)
      (
        id: card.internalString != Constant.FEATURE_CUSTOM_CARD
            ? card.internalString ?? ''
            : (() {
                final name = jsonEncode([card.title, card.link]);
                final occurrence = occurrences.update(
                  name,
                  (n) => n + 1,
                  ifAbsent: () => 0,
                );
                return 'link:$name:$occurrence';
              })(),
        card: card,
      ),
  ];
}

List<DashboardCard> restoreCampusLayout(List<DashboardCard> cards) => [
  ...Constant.defaultHarmonyCampusCards,
  for (final card in cards)
    if (card.internalString == Constant.FEATURE_CUSTOM_CARD)
      DashboardCard(card.internalString, card.title, card.link, false),
];

List<DashboardCard> moveCampusCard(
  List<CampusLayoutEntry> entries,
  String source,
  String target,
  bool after,
) {
  final order = [...entries];
  final from = order.indexWhere((e) => e.id == source);
  if (source != target && from >= 0 && order.any((e) => e.id == target)) {
    final moved = order.removeAt(from);
    final to = order.indexWhere((e) => e.id == target);
    order.insert(to + (after ? 1 : 0), moved);
  }
  return [for (final e in order) e.card];
}

class CampusEditHeader extends StatelessWidget {
  const CampusEditHeader({
    super.key,
    required this.progress,
    required this.reset,
    required this.finish,
  });
  final double progress;
  final VoidCallback reset, finish;
  @override
  Widget build(BuildContext context) {
    final s = S.of(context), theme = Theme.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ClipRect(
          child: Stack(
            children: [
              Positioned(
                top: 0,
                left: 17,
                right: 12,
                height: 56,
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          s.board_edit,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    TextButton(onPressed: reset, child: Text(s.board_default)),
                    TextButton(
                      onPressed: finish,
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.onPrimary,
                        backgroundColor: theme.colorScheme.primary,
                        minimumSize: const Size(56, 40),
                      ),
                      child: Text(s.board_done),
                    ),
                  ],
                ),
              ),
              if (progress < .8)
                Positioned(
                  left: 19,
                  right: 16,
                  top: 61,
                  child: Opacity(
                    opacity: (1 - progress / .8).clamp(0, 1).toDouble(),
                    child: Text(
                      s.board_drag_help,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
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

Future<void> showCampusCardDisplay(
  BuildContext context, {
  required bool shuttle,
}) => showPlatformModalSheet<void>(
  context: context,
  builder: (_) => _CampusCardDisplay(shuttle: shuttle),
);

class _CampusCardDisplay extends StatelessWidget {
  const _CampusCardDisplay({required this.shuttle});
  final bool shuttle;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          HarmonySheetHeader(
            title: shuttle ? s.board_shuttle : s.empty_classrooms,
            close: () => Navigator.of(context).pop(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              children: shuttle
                  ? _shuttleChoices(context)
                  : _classroomChoices(context),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _classroomChoices(BuildContext context) {
    final s = S.of(context);
    final settings = context.read<SettingsProvider>();
    final (preference, campus, building) = context
        .select<SettingsProvider, (Campus?, Campus, String)>((p) {
          final campus = p.classroomCampus;
          return (
            p.classroomCampusPreference,
            campus,
            p.campusBoardBuilding(campus),
          );
        });
    return [
      HarmonyChoice<Campus>(
        title: s.choose_area,
        values: const [Campus.NONE, ...Constant.CAMPUS_VALUES],
        value: preference ?? Campus.NONE,
        label: (option) => option == Campus.NONE
            ? s.board_follow_campus
            : option.displayTitle(context),
        select: (option) => settings.chooseClassroomCampus(
          option == Campus.NONE ? null : option,
        ),
      ),
      const SizedBox(height: 8),
      HarmonyChoice<String>(
        title: s.harmony_building,
        values: campus.roomFilterBuildings,
        value: building,
        label: (option) => teachingBuildingLabel(context, option),
        select: (option) => settings.chooseRoomBuilding(
          campus,
          campus.getTeachingBuildings().indexOf(option),
        ),
      ),
    ];
  }

  List<Widget> _shuttleChoices(BuildContext context) {
    final s = S.of(context);
    final settings = context.read<SettingsProvider>();
    final (from, route) = context.select(
      (SettingsProvider p) => (p.shuttlePreference.origin, p.shuttleRoute),
    );
    return [
      HarmonyChoice<Campus>(
        title: s.bus_start,
        values: [Campus.NONE, ...Constant.CAMPUS_VALUES],
        value: from ?? Campus.NONE,
        label: (option) => option == Campus.NONE
            ? s.board_follow_campus
            : option.displayTitle(context),
        select: (option) => settings.chooseShuttleRoute(
          origin: option == Campus.NONE ? null : option,
          destination: settings.shuttlePreference.destination,
        ),
      ),
      const SizedBox(height: 8),
      HarmonyChoice<Campus>(
        title: s.bus_dest,
        values: [
          Campus.NONE,
          for (final campus in Constant.CAMPUS_VALUES)
            if (campus != route.origin) campus,
        ],
        value: route.destination ?? Campus.NONE,
        label: (option) => option == Campus.NONE
            ? s.board_next_shuttle
            : option.displayTitle(context),
        select: (option) => settings.chooseShuttleRoute(
          origin: from,
          destination: option == Campus.NONE ? null : option,
        ),
      ),
    ];
  }
}

class CampusMovableCard extends StatefulWidget {
  const CampusMovableCard({
    super.key,
    required this.id,
    required this.name,
    required this.editing,
    required this.begin,
    required this.hide,
    required this.move,
    this.earlier,
    this.later,
    this.configure,
    required this.child,
  });
  final String id, name;
  final bool editing;
  final VoidCallback begin, hide;
  final VoidCallback? earlier, later, configure;
  final void Function(String source, String target, bool after) move;
  final Widget child;
  @override
  State<CampusMovableCard> createState() => _CampusMovableCardState();
}

class _CampusMovableCardState extends State<CampusMovableCard>
    with WidgetsBindingObserver {
  CampusBoardRenderBox? _grid;
  EdgeDraggingAutoScroller? _scroller;
  Offset _lastPointer = Offset.zero;
  Offset? _optionsOrigin;
  bool _holding = false;
  bool _pan = false;
  int? _pointerId;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        TickerMode.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    if (!_visible) _finish(commit: false, rebuild: false);
  }

  @override
  void didUpdateWidget(CampusMovableCard old) {
    super.didUpdateWidget(old);
    if (old.editing && !widget.editing) _finish(commit: false, rebuild: false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _finish(commit: false);
  }

  void _pointerEnded(PointerEvent event) {
    if (event.pointer != _pointerId) return;
    if (event is PointerCancelEvent) {
      _finish(commit: false);
    } else if (event is PointerUpEvent || event is PointerPanZoomEndEvent) {
      final configure = _optionsOrigin != null && event is PointerUpEvent
          ? widget.configure
          : null;
      _finish(commit: configure == null);
      configure?.call();
    }
  }

  void _lift(Offset position, {bool pan = false}) {
    final pointer = _pointerId;
    if (!_visible || _holding || pointer == null) return;
    final grid = context.findAncestorRenderObjectOfType<CampusBoardRenderBox>();
    if (grid == null ||
        !grid.lift(widget.id, position, Theme.of(context).colorScheme.primary))
      return;
    _grid = grid;
    _pan = pan;
    _lastPointer = position;
    _optionsOrigin = !pan && widget.editing && widget.configure != null
        ? position
        : null;
    final scroll = Scrollable.maybeOf(context);
    if (scroll != null) {
      _scroller = EdgeDraggingAutoScroller(
        scroll,
        velocityScalar: 11,
        onScrollViewScrolled: () {
          if (_holding) _grid?.track(_lastPointer);
        },
      );
    }
    HapticFeedback.selectionClick();
    setState(() => _holding = true);
    widget.begin();
  }

  void _track(Offset position) {
    final optionsOrigin = _optionsOrigin;
    if (optionsOrigin != null) {
      if ((position - optionsOrigin).distance < kTouchSlop / 2) return;
      _optionsOrigin = null;
    }
    _lastPointer = position;
    if (_grid?.track(position) == true)
      _scroller?.startAutoScrollIfNecessary(
        Rect.fromCenter(center: position, width: 2, height: 148),
      );
  }

  void _finish({required bool commit, bool rebuild = true}) {
    if (!_holding) return;
    _holding = false;
    _optionsOrigin = null;
    _pointerId = null;
    _scroller?.stopAutoScroll();
    _scroller = null;
    final target = _grid?.release(commit: commit);
    _grid = null;
    if (rebuild && mounted) setState(() {});
    if (target != null) widget.move(widget.id, target.$1, target.$2);
  }

  @override
  void deactivate() {
    _finish(commit: false, rebuild: false);
    super.deactivate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), s = S.of(context);
    return Semantics(
      customSemanticsActions: {
        if (widget.editing && widget.earlier != null)
          CustomSemanticsAction(label: s.board_earlier): widget.earlier!,
        if (widget.editing && widget.later != null)
          CustomSemanticsAction(label: s.board_later): widget.later!,
        if (widget.editing && widget.configure != null)
          CustomSemanticsAction(label: s.board_card_display): widget.configure!,
      },
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(
                  supportedDevices: const {
                    PointerDeviceKind.touch,
                    PointerDeviceKind.mouse,
                    PointerDeviceKind.stylus,
                    PointerDeviceKind.invertedStylus,
                    PointerDeviceKind.unknown,
                  },
                ),
                (g) {
                  g.onLongPressStart = (d) => _lift(d.globalPosition);
                  g.onLongPressMoveUpdate = (d) => _track(d.globalPosition);
                  g.onLongPressCancel = () {
                    if (!_pan) _finish(commit: false);
                  };
                },
              ),
          PanGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
                PanGestureRecognizer.new,
                (g) {
                  g.supportedDevices = {
                    PointerDeviceKind.mouse,
                    PointerDeviceKind.trackpad,
                    if (widget.editing) ...{
                      PointerDeviceKind.touch,
                      PointerDeviceKind.stylus,
                      PointerDeviceKind.invertedStylus,
                    },
                  };
                  g.dragStartBehavior = DragStartBehavior.down;
                  g.onStart = (d) => _lift(d.globalPosition, pan: true);
                  g.onUpdate = (d) => _track(d.globalPosition);
                  g.onCancel = () {
                    if (_pan) _finish(commit: false);
                  };
                },
              ),
        },
        child: Listener(
          // Edit mode suppresses the feature's tap targets. This listener must
          // still receive touches across the whole card, including its empty space.
          behavior: HitTestBehavior.opaque,
          // A drag recognizer also ends an accepted drag on PointerCancel.
          // Only an actual lift of the finger or button commits the new slot.
          onPointerDown: (event) {
            if (!_holding) _pointerId = event.pointer;
          },
          onPointerPanZoomStart: (event) {
            if (!_holding) _pointerId = event.pointer;
          },
          onPointerUp: _pointerEnded,
          onPointerCancel: _pointerEnded,
          onPointerPanZoomEnd: _pointerEnded,
          child: Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              IgnorePointer(
                ignoring: widget.editing,
                child: AnimatedScale(
                  scale: _holding ? 1.025 : 1,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 145),
                  curve: Curves.easeOutCubic,
                  child: widget.child,
                ),
              ),
              if (widget.editing && !_holding)
                Positioned(
                  right: 0,
                  top: 0,
                  child: Semantics(
                    button: true,
                    label: s.board_remove_card(widget.name),
                    child: GestureDetector(
                      onTap: widget.hide,
                      behavior: HitTestBehavior.opaque,
                      child: SizedBox.square(
                        dimension: 40,
                        child: Align(
                          alignment: Alignment.topRight,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: theme.colorScheme.onSurface,
                              shape: BoxShape.circle,
                              border: Border.all(
                                width: 2,
                                color: theme.scaffoldBackgroundColor,
                              ),
                            ),
                            child: SizedBox.square(
                              dimension: 24,
                              child: Center(
                                child: Text(
                                  '−',
                                  textScaler: TextScaler.noScaling,
                                  style: TextStyle(
                                    fontSize: 17,
                                    height: 1,
                                    color: theme.cardColor,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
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
