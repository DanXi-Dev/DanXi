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
import 'package:dan_xi/feature/base_feature.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/repository/fdu/bus_repository.dart';
import 'package:dan_xi/util/master_detail_view.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/widget/feature_item/feature_progress_indicator.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';
import 'package:intl/intl.dart';

class BusFeature extends Feature {
  /// The bus schedules retrieved.
  List<BusScheduleItem>? _busList;

  bool? isHoliday;

  @override
  Widget get icon => Icon(PlatformIcons(context!).bus);

  @override
  String get mainTitle => S.of(context!).bus_query;

  @override
  void buildFeature([Map<String, dynamic>? arguments]) {
    final weekend = isTodayHoliday();
    if (isHoliday == weekend && status is! ConnectionNone) return;
    if (isHoliday != weekend) _busList = null;
    isHoliday = weekend;
    loadRequest = _loadBusList(weekend).catchError((error, stackTrace) {
      if (isHoliday != weekend) return;
      status = ConnectionFailed(error, stackTrace);
      notifyUpdate();
    });
  }

  bool isTodayHoliday() {
    final today = DateTime.now().weekday;
    return (today == DateTime.sunday) || (today == DateTime.saturday);
  }

  Future<void> _loadBusList(bool weekend) async {
    status = const ConnectionConnecting();
    final result = await FudanBusRepository.getInstance().loadBusList(holiday: weekend);
    if (isHoliday != weekend) return;
    _busList = result;
    status = const ConnectionDone();
    notifyUpdate();
  }

  @override
  String get subTitle {
    switch (status) {
      case ConnectionNone():
      case ConnectionConnecting():
        return S.of(context!).loading;
      case ConnectionDone():
        return S.of(context!).no_matching_bus;
      case ConnectionFailed():
      case ConnectionFatalError():
        return S.of(context!).failed;
    }
  }

  @override
  Widget? get customSubtitle {
    if (status is ConnectionDone && _busList != null) {
      return buildSubtitle(
          nextBusForCampus(SettingsProvider.getInstance().campus));
    }
    return null;
  }

  Widget? buildSubtitle(BusScheduleItem? element) {
    if (element == null) return null;
    Campus? from, to;
    switch (element.direction) {
      case BusDirection.NONE:
        break;
      case BusDirection.BACKWARD:
        from = element.end;
        to = element.start;
        break;
      case BusDirection.DUAL:
      case BusDirection.FORWARD:
        from = element.start;
        to = element.end;
        break;
    }
    String connectChar = element.direction == BusDirection.DUAL
        ? BusDirectionExtension.DUAL_ARROW
        : BusDirectionExtension.FORWARD_ARROW;
    return Wrap(
      children: [
        Text(
          "${DateFormat("HH:mm").format(element.realStartTime!.toExactTime())} "
          "${from.displayTitle(context!)}"
          "$connectChar"
          "${to.displayTitle(context!)}",
          overflow: TextOverflow.ellipsis,
          softWrap: true,
          maxLines: 1,
        )
      ],
    );
  }

  /// Normalize each published departure to its actual origin and departure time.
  /// A missing time on one side of a two-way row is not a departure from that side.
  static List<BusScheduleItem> departuresFrom(
    Iterable<BusScheduleItem> rows,
    Campus campus, {
    Campus? destination,
  }) {
    final departures = <BusScheduleItem>[];
    for (final row in rows) {
      final reverse = row.end == campus;
      if (row.start != campus && !reverse) continue;
      final item = reverse ? BusScheduleItem.reversed(row) : row;
      if (item.direction != BusDirection.FORWARD && item.direction != BusDirection.DUAL) continue;
      final time = item.startTime;
      if (time == null ||
          item.end == Campus.NONE ||
          (destination != null && item.end != destination)) {
        continue;
      }
      departures.add(BusScheduleItem(item.id, campus, item.end, time, null, BusDirection.FORWARD, item.holidayRun));
    }
    int minutes(BusScheduleItem row) => row.startTime!.hour! * 60 + row.startTime!.minute!;
    departures.sort((a, b) => minutes(a).compareTo(minutes(b)));
    return departures;
  }

  List<BusScheduleItem> departures(Campus campus, {Campus? destination}) =>
      departuresFrom(_busList ?? const [], campus, destination: destination);

  static bool isUpcoming(BusScheduleItem trip, DateTime now) =>
      trip.startTime!.hour! * 60 + trip.startTime!.minute! >= now.hour * 60 + now.minute;

  BusScheduleItem? nextBusForCampus(Campus campus) =>
      departures(campus).where((trip) => isUpcoming(trip, DateTime.now())).firstOrNull;

  void refreshData() {
    status = const ConnectionNone();
    notifyUpdate();
  }

  @override
  void onTap() {
    if (_busList != null) {
      final settings = SettingsProvider.getInstance();
      final route = PlatformX.isHarmonyOS
          ? settings.shuttleRoute
          : (origin: settings.campus, destination: null);
      final destination = route.destination ??
          nextBusForCampus(route.origin)?.end ??
          departures(route.origin).firstOrNull?.end ??
          Constant.CAMPUS_VALUES.firstWhere((c) => c != route.origin);
      smartNavigatorPush(context!, "/bus/detail", arguments: {
        "busList": _busList, "dataIsHoliday": isHoliday,
        if (PlatformX.isHarmonyOS) ...{
          "origin": route.origin,
          "destination": destination,
        },
      });
    } else {
      refreshData();
    }
  }

  @override
  Widget? get trailing {
    if (status is ConnectionConnecting) {
      return const FeatureProgressIndicator();
    }
    return null;
  }

  @override
  bool get clickable => true;
}
