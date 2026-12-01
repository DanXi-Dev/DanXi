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
import 'dart:async';
import 'package:dan_xi/platform/harmony/harmony_controls.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/model/room_availability.dart';
import 'package:provider/provider.dart' as legacy;
import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/time_table.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/repository/fdu/empty_classroom_repository.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/viewport_utils.dart';
import 'package:dan_xi/widget/libraries/error_page_widget.dart';
import 'package:dan_xi/widget/libraries/platform_app_bar_ex.dart';
import 'package:dan_xi/widget/libraries/top_controller.dart';
import 'package:dan_xi/widget/libraries/with_scrollbar.dart';
import 'package:dan_xi/widget/forum/tag_selector/selector.dart';
import 'package:dan_xi/widget/forum/tag_selector/tag.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:dan_xi/platform/harmony/harmony_dialogs.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'empty_classroom_detail.g.dart';

@Riverpod(keepAlive: true)
Future<List<RoomInfo>> buildingRoomInfo(
  Ref ref,
  String buildingName,
  DateTime date,
) async {
  return await EmptyClassroomRepository.getInstance().getBuildingRoomInfo(
    buildingName,
    date,
  );
}

/// A list page showing usages of classrooms.
class EmptyClassroomDetailPage extends HookConsumerWidget {
  const EmptyClassroomDetailPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (PlatformX.isHarmonyOS) {
      return const HarmonyBuildingRooms();
    }
    final selectCampusIndex = useState<int>(
      SettingsProvider.getInstance().campus.index,
    );
    final selectCampus = Constant.CAMPUS_VALUES[selectCampusIndex.value];

    final selectBuildingIndex = useState<int>(
      SettingsProvider.getInstance().roomBuildingIndex(selectCampus),
    );
    final selectDate = useState<DateTime>(DateTime.now());
    // Slider value for material date selector. Must be a double to allow smooth sliding.
    final selectDateSliderValue = useState<double>(0);

    final roomInfoProvider = buildingRoomInfoProvider(
      selectCampus.getTeachingBuildings()[selectBuildingIndex.value],
      DateUtils.dateOnly(selectDate.value),
    );
    final roomInfos = ref.watch(roomInfoProvider);

    List<Widget> widgets = _getFixedWidgets(
      context,
      selectCampusIndex,
      selectBuildingIndex,
      selectDate,
      selectDateSliderValue,
    );
    switch (roomInfos) {
      case AsyncData(:final value):
        widgets.add(
          Expanded(
            child: WithScrollbar(
              controller: PrimaryScrollController.of(context),
              child: ListView(
                primary: true,
                children: _getListWidgets(context, value),
              ),
            ),
          ),
        );
      case AsyncLoading():
        widgets.add(Expanded(child: Center(child: DanxiLoading())));
      case AsyncError(:final error, :final stackTrace):
        widgets.add(
          Expanded(
            child: ErrorPageWidget.buildWidget(
              context,
              error,
              stackTrace: stackTrace,
              onTap: () => ref.invalidate(roomInfoProvider),
            ),
          ),
        );
    }

    return PlatformScaffold(
      iosContentBottomPadding: false,
      iosContentPadding: false,
      appBar: PlatformAppBarX(
        title: TopController(
          controller: PrimaryScrollController.of(context),
          child: Text(S.of(context).empty_classrooms),
        ),
      ),
      body: SafeArea(bottom: false, child: Column(children: widgets)),
    );
  }

  List<Widget> _getFixedWidgets(
    BuildContext context,
    ValueNotifier<int> selectCampusIndex,
    ValueNotifier<int> selectBuildingIndex,
    ValueNotifier<DateTime> selectDate,
    ValueNotifier<double> sliderValue,
  ) {
    final settings = SettingsProvider.getInstance();
    void chooseCampus(int index) {
      selectCampusIndex.value = index;
      selectBuildingIndex.value = settings.roomBuildingIndex(
        Constant.CAMPUS_VALUES[index],
      );
    }

    void chooseBuilding(int index) {
      selectBuildingIndex.value = index;
      settings.chooseRoomBuilding(
        Constant.CAMPUS_VALUES[selectCampusIndex.value],
        index,
      );
    }

    final campusTagWidgets = Constant.CAMPUS_VALUES
        .map(
          (e) => Tag(
            e.displayTitle(context),
            PlatformX.isMaterial(context)
                ? Icons.location_on
                : CupertinoIcons.location,
          ),
        )
        .toList();
    final buildingTagWidgets = Constant.CAMPUS_VALUES[selectCampusIndex.value]
        .getTeachingBuildings()
        .map(
          (e) => Tag(
            e,
            PlatformX.isMaterial(context)
                ? Icons.home_work
                : CupertinoIcons.location,
          ),
        )
        .toList();
    final buildingTextWidgets = Constant.CAMPUS_VALUES[selectCampusIndex.value]
        .getTeachingBuildings()
        .map((e) => Text(e))
        .toList()
        .asMap();

    return <Widget>[
      SizedBox(height: PlatformX.isMaterial(context) ? 0 : 12),
      // Use different widgets on iOS/Android: Tag/Tab.
      PlatformWidget(
        material: (_, _) => TagContainer(
          fillRandomColor: false,
          fixedColor: Theme.of(context).colorScheme.secondary,
          fontSize: 12,
          enabled: true,
          wrapped: false,
          singleChoice: true,
          defaultChoice: selectCampusIndex.value,
          onChoice: (Tag tag, list) {
            int index = campusTagWidgets.indexWhere(
              (element) => element.tagTitle == tag.tagTitle,
            );
            if (index >= 0 && index != selectCampusIndex.value) {
              chooseCampus(index);
            }
          },
          tagList: campusTagWidgets,
        ),
        cupertino: (_, _) => CupertinoSlidingSegmentedControl<int>(
          onValueChanged: (int? value) {
            if (value != null) chooseCampus(value);
          },
          groupValue: selectCampusIndex.value,
          children: Constant.CAMPUS_VALUES
              .map((e) => Text(e.displayTitle(context)))
              .toList()
              .asMap(),
        ),
      ),
      //Building Selector
      SizedBox(height: PlatformX.isMaterial(context) ? 0 : 12),
      PlatformWidget(
        material: (_, _) => TagContainer(
          fillRandomColor: false,
          fixedColor: Theme.of(context).colorScheme.secondary,
          fontSize: 16,
          wrapped: false,
          enabled: true,
          singleChoice: true,
          defaultChoice: selectBuildingIndex.value,
          onChoice: (Tag tag, list) {
            int index = buildingTagWidgets.indexWhere(
              (element) => element.tagTitle == tag.tagTitle,
            );
            if (index >= 0 && index != selectBuildingIndex.value) {
              chooseBuilding(index);
            }
          },
          tagList: buildingTagWidgets,
        ),
        cupertino: (_, _) => CupertinoSlidingSegmentedControl<int>(
          onValueChanged: (int? value) {
            if (value! >= 0 && value != selectBuildingIndex.value) {
              chooseBuilding(value);
            }
          },
          groupValue: selectBuildingIndex.value,
          children: buildingTextWidgets,
        ),
      ),
      const SizedBox(height: 12),

      PlatformWidget(
        cupertino: (_, _) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(S.of(context).current_date),
            TextButton(
              onPressed: () {
                showCupertinoModalPopup(
                  context: context,
                  builder: (BuildContext context) =>
                      _buildCupertinoDatePicker(context, selectDate),
                );
              },
              child: Text("${selectDate.value.month}/${selectDate.value.day}"),
            ),
          ],
        ),
        material: (_, _) => _buildSlider(selectDate, sliderValue),
      ),

      Container(
        padding: const EdgeInsets.fromLTRB(25, 10, 25, 0),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  S.of(context).classroom,
                  style: const TextStyle(fontSize: 18),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Container(
                      alignment: Alignment.centerLeft,
                      width:
                          (ViewportUtils.getMainNavigatorWidth(context) / 32 +
                                  4) *
                              5 +
                          7,
                      child: Text(
                        "| ${S.of(context).morning}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Container(
                      alignment: Alignment.centerLeft,
                      width:
                          (ViewportUtils.getMainNavigatorWidth(context) / 32 +
                                  4) *
                              5 +
                          7,
                      child: Text(
                        "| ${S.of(context).afternoon}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Container(
                      alignment: Alignment.centerLeft,
                      width:
                          (ViewportUtils.getMainNavigatorWidth(context) / 32 +
                              4) *
                          3,
                      child: Text(
                        "| ${S.of(context).evening}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const Divider(),
          ],
        ),
      ),
    ];
  }

  Widget _buildCupertinoDatePicker(
    BuildContext context,
    ValueNotifier<DateTime> selectDate,
  ) => SizedBox(
    height: ViewportUtils.getMainNavigatorHeight(context) / 3,
    child: CupertinoDatePicker(
      backgroundColor: BottomAppBarTheme.of(context).color,
      mode: CupertinoDatePickerMode.date,
      initialDateTime: DateTime.now(),
      minimumDate: DateTime.now().add(const Duration(days: -1)),
      maximumDate: DateTime.now().add(const Duration(days: 14)),
      onDateTimeChanged: (DateTime value) {
        selectDate.value = value;
      },
    ),
  );

  Widget _buildSlider(
    ValueNotifier<DateTime> selectDate,
    ValueNotifier<double> sliderValue,
  ) {
    return Slider(
      value: sliderValue.value,
      onChanged: (v) {
        selectDate.value = DateTime.now().add(Duration(days: v.round()));
        sliderValue.value = v;
      },
      label: DateFormat("MM/dd").format(selectDate.value),
      max: 6,
      min: 0,
      divisions: 6,
    );
  }

  List<Widget> _getListWidgets(BuildContext context, List<RoomInfo> data) {
    List<Widget> widgets = [];
    for (final element in data) {
      widgets.add(
        Container(
          padding: const EdgeInsets.fromLTRB(25, 5, 25, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          element.roomName!,
                          textScaler: TextScaler.linear(1),
                        ),
                        Text(
                          S.of(context).seats(element.seats ?? "?"),
                          textScaler: TextScaler.linear(0.8),
                          style: TextStyle(color: Theme.of(context).hintColor),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: _buildBusinessViewForRoom(context, element),
                  ),
                ],
              ),
              const Divider(),
            ],
            //subtitle: Divider(height: 5,),
          ),
        ),
      );
    }
    return widgets;
  }

  List<Widget> _buildBusinessViewForRoom(
    BuildContext context,
    RoomInfo roomInfo,
  ) {
    final list = <Widget>[];
    int time = 1;
    final slot = TimeTable.defaultNow().slot + 1;

    final accessibilityColoring =
        SettingsProvider.getInstance().useAccessibilityColoring;

    for (final element in roomInfo.busy!) {
      if (accessibilityColoring) {
        list.add(
          Container(
            decoration: BoxDecoration(
              border: slot == time
                  ? Border.all(
                      color: Theme.of(context).textTheme.bodyLarge!.color!,
                      width: 2.5,
                    )
                  : Border.all(
                      color: Theme.of(context).textTheme.bodyLarge!.color!,
                      width: 0.75,
                    ),
              color: element
                  ? Theme.of(context).textTheme.bodyLarge!.color
                  : null,
              borderRadius: const BorderRadius.all(Radius.circular(5.0)),
            ),
            width: ViewportUtils.getMainNavigatorWidth(context) / 32,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            height: 22,
          ),
        );
      } else {
        list.add(
          Container(
            decoration: BoxDecoration(
              border: slot == time
                  ? Border.all(
                      color: Theme.of(context).textTheme.bodyLarge!.color!,
                      width: 1.5,
                    )
                  : null,
              color: element ? Colors.red : Colors.green,
              borderRadius: const BorderRadius.all(Radius.circular(5.0)),
            ),
            width: ViewportUtils.getMainNavigatorWidth(context) / 32,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            height: 22,
          ),
        );
      }

      if (time++ % 5 == 0) {
        list.add(const SizedBox(width: 7));
      }
    }
    return list;
  }
}

class HarmonyBuildingRooms extends HookConsumerWidget {
  const HarmonyBuildingRooms({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context), settings = SettingsProvider.getInstance();
    final (home, location, building) = legacy.SelectContext(context)
        .select<SettingsProvider, (Campus, Campus, String)>((p) {
          final location = p.classroomCampus;
          return (p.campus, location, p.campusBoardBuilding(location));
        });
    final buildings = location.roomFilterBuildings;
    final chosenDate = useState<DateTime?>(null);
    final onlyFree = useState(false);
    final clock = useState(DateTime.now());
    useEffect(() {
      final timer = Timer.periodic(
        const Duration(minutes: 1),
        (_) => clock.value = DateTime.now(),
      );
      return timer.cancel;
    }, const []);
    final today = DateUtils.dateOnly(clock.value);
    final date = chosenDate.value ?? today;
    final family = buildingRoomInfoProvider(building, date);
    final response = ref.watch(family);
    final rooms = response.hasValue ? response.value! : const <RoomInfo>[];
    final slot = DateUtils.isSameDay(today, date)
        ? RoomAvailability.at(rooms, clock.value).slot
        : null;
    final displayed = !onlyFree.value || slot == null
        ? rooms
        : rooms
              .where(
                (r) =>
                    r.busy != null && r.busy!.length > slot && !r.busy![slot],
              )
              .toList();
    Future<void> chooseDate() async {
      final last = DateUtils.addDaysToDate(today, 14);
      final picked = await showPlatformDatePicker(
        context: context,
        firstDate: today,
        lastDate: last,
        initialDate: date.isBefore(today) || date.isAfter(last) ? today : date,
      );
      if (context.mounted && picked != null) {
        chosenDate.value = DateUtils.isSameDay(picked, today)
            ? null
            : DateUtils.dateOnly(picked);
      }
    }

    final theme = Theme.of(context);
    final label = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget field(
      String title,
      String value,
      HarmonySymbols symbol, [
      VoidCallback? action,
    ]) => Material(
      color: theme.cardColor,
      borderRadius: BorderRadius.circular(15),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: action,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: label),
                    const SizedBox(height: 2),
                    Text(value, maxLines: 2, style: theme.textTheme.titleSmall),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              HarmonyGlyph(
                symbol,
                size: 16,
                color: action == null
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.primary,
              ),
            ],
          ),
        ),
      ),
    );
    final activeInk = settings.useAccessibilityColoring
        ? theme.colorScheme.onSurface
        : theme.colorScheme.primary;
    Widget key(Color fill, Color ink, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: fill,
            border: Border.all(color: ink.withValues(alpha: .45)),
            borderRadius: BorderRadius.circular(3),
          ),
          child: const SizedBox(width: 10, height: 10),
        ),
        const SizedBox(width: 4),
        Text(text, style: label),
      ],
    );
    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 3),
          child: Row(
            children: [
              Expanded(
                child: HarmonyCampusChoice(
                  home: home,
                  selected: location,
                  select: settings.chooseClassroomCampus,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: field(
                  s.current_date,
                  MaterialLocalizations.of(context).formatShortMonthDay(date),
                  HarmonySymbols.calendar,
                  chooseDate,
                ),
              ),
            ],
          ),
        ),
        HarmonyFilters<String>(
          values: buildings,
          label: (b) => teachingBuildingLabel(context, b),
          selected: (b) => b == building,
          key: ValueKey(location),
          choose: (b) => settings.chooseRoomBuilding(
            location,
            location.getTeachingBuildings().indexOf(b),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(19, 1, 16, 4),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 9,
                children: [
                  Text(s.classroom, style: theme.textTheme.titleMedium),
                  key(
                    Color.alphaBlend(
                      activeInk.withValues(alpha: .1),
                      theme.cardColor,
                    ),
                    activeInk,
                    s.harmony_available,
                  ),
                  key(
                    theme.colorScheme.surfaceContainerHigh,
                    theme.colorScheme.onSurfaceVariant,
                    s.harmony_occupied,
                  ),
                ],
              ),
              if (slot != null)
                Semantics(
                  toggled: onlyFree.value,
                  child: TextButton.icon(
                    onPressed: () => onlyFree.value = !onlyFree.value,
                    icon: HarmonyGlyph(
                      onlyFree.value
                          ? HarmonySymbols.check
                          : HarmonySymbols.sort,
                      size: 15,
                    ),
                    label: Text(s.board_only_free),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    return PlatformReadingScaffold(
      appBar: PlatformAppBarX(title: Text(s.empty_classrooms)),
      body: Builder(
        builder: (c) {
          final insets = MediaQuery.paddingOf(c);
          return ListView.builder(
            primary: true,
            padding: EdgeInsets.only(
              top: insets.top + 3,
              bottom: insets.bottom + 16,
            ),
            itemCount: 1 + (displayed.isEmpty ? 1 : displayed.length),
            itemBuilder: (_, i) {
              if (i == 0) return controls;
              if (displayed.isNotEmpty)
                return _RoomRow(
                  room: displayed[i - 1],
                  slot: slot,
                  highContrast: settings.useAccessibilityColoring,
                );
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: response.isLoading
                      ? DanxiLoading()
                      : response.hasError
                      ? TextButton(
                          onPressed: () => ref.invalidate(family),
                          child: Text(s.board_load_failed),
                        )
                      : Text(
                          onlyFree.value && slot != null
                              ? s.board_room_busy
                              : s.board_room_empty,
                        ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _RoomRow extends StatelessWidget {
  const _RoomRow({
    required this.room,
    required this.slot,
    required this.highContrast,
  });
  final RoomInfo room;
  final int? slot;
  final bool highContrast;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), s = S.of(context);
    final accent = highContrast
        ? theme.colorScheme.onSurface
        : theme.colorScheme.primary;
    final busy = room.busy ?? const <bool>[];
    final freeFill = Color.alphaBlend(
      accent.withValues(alpha: .10),
      theme.cardColor,
    );
    final busyFill = theme.colorScheme.surfaceContainerHigh;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 7),
      child: Material(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(13, 10, 13, 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      room.roomName ?? '—',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (room.seats?.isNotEmpty == true)
                    Text(
                      s.seats(room.seats!),
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
              if (busy.isNotEmpty) ...[
                const SizedBox(height: 7),
                Wrap(
                  spacing: 3,
                  runSpacing: 4,
                  children: [
                    for (final (period, used) in busy.indexed)
                      Semantics(
                        label:
                            '${s.board_period(period + 1)} · ${used ? s.harmony_occupied : s.harmony_available}',
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: used ? busyFill : freeFill,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: period == slot
                                  ? accent
                                  : Colors.transparent,
                            ),
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 21),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 3,
                              ),
                              child: ExcludeSemantics(
                                child: Text(
                                  '${period + 1}',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    height: 1.1,
                                    color: used
                                        ? theme.colorScheme.onSurfaceVariant
                                        : accent,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
