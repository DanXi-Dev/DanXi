import 'dart:ui' show FontFeature;
import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/feature/aao_notice_feature.dart';
import 'package:dan_xi/feature/base_feature.dart';
import 'package:dan_xi/feature/bus_feature.dart';
import 'package:dan_xi/feature/custom_shortcut.dart';
import 'package:dan_xi/feature/dining_hall_crowdedness_feature.dart';
import 'package:dan_xi/feature/dorm_electricity_feature.dart';
import 'package:dan_xi/feature/ecard_balance_feature.dart';
import 'package:dan_xi/feature/empty_classroom_feature.dart';
import 'package:dan_xi/feature/fudan_library_crowdedness_feature.dart';
import 'package:dan_xi/feature/next_course_feature.dart';
import 'package:dan_xi/feature/pe_feature.dart';
import 'package:dan_xi/feature/qr_feature.dart';
import 'package:dan_xi/feature/welcome_feature.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/campus_meter_reading.dart';
import 'package:dan_xi/page/platform_subpage.dart';
import 'package:dan_xi/platform/harmony/harmony_campus_board.dart';
import 'package:dan_xi/platform/harmony/harmony_campus_card.dart';
import 'package:dan_xi/platform/harmony/harmony_classroom_card.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/platform/harmony/harmony_today_course_card.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/repository/fdu/bus_repository.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

class CampusFeatureCard extends StatelessWidget {
  const CampusFeatureCard({
    super.key,
    required this.feature,
    required this.onTap,
    this.onLongPress,
  });
  final Feature feature;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final f = feature;
    final strings = S.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final failed =
        f.status is ConnectionFailed || f.status is ConnectionFatalError;
    final state = failed
        ? strings.board_load_failed
        : f.status is ConnectionDone
        ? strings.no_data
        : strings.board_login_read;
    String stamp(DateTime time) {
      final fmt = DateUtils.isSameDay(time, DateTime.now())
          ? DateFormat.Hm()
          : DateFormat.Md(Localizations.localeOf(context).toString());
      return fmt.format(time);
    }

    String number(CampusMeterReading? reading, String pattern) {
      final value = num.tryParse(reading?.value ?? '');
      return value == null
          ? '—'
          : NumberFormat(
              pattern,
              Localizations.localeOf(context).toString(),
            ).format(value);
    }

    String meterCaption(CampusMeterReading? reading, String? live) {
      if (reading == null) return state;
      if (f.status is! ConnectionDone)
        return strings.board_last_read(stamp(reading.time));
      return live?.isNotEmpty == true
          ? live!
          : strings.board_read_at(stamp(reading.time));
    }

    switch (f) {
      case EcardBalanceFeature():
        final transaction = f.lastTransaction;
        final location = transaction?.location.trim();
        final note = transaction == null
            ? null
            : [
                if (location != null && location.isNotEmpty) location,
                if (transaction.payment.isNotEmpty)
                  Constant.yuanSymbol(transaction.payment),
              ].join(' · ');
        return CampusReading(
          title: strings.ecard_balance,
          symbol: HarmonySymbols.wallet,
          value: number(f.reading, '0.00'),
          unit: strings.board_money_unit,
          caption: meterCaption(f.reading, note),
          onTap: onTap,
          onLongPress: onLongPress,
        );
      case DormElectricityFeature():
        return CampusReading(
          title: strings.board_meter,
          symbol: HarmonySymbols.bolt,
          value: number(f.reading, '0.##'),
          unit: 'kWh',
          caption: meterCaption(f.reading, null),
          onTap: onTap,
          onLongPress: onLongPress,
        );
      case BusFeature():
        final now = CampusClock.of(context);
        final route = context.select<
          SettingsProvider,
          ({Campus origin, Campus? destination})
        >((p) => p.shuttleRoute);
        final trips = f.departures(
          route.origin,
          destination: route.destination,
        );
        return CampusShuttleCard(
          campus: route.origin.displayTitle(context),
          destination: route.destination?.displayTitle(context),
          trips: trips,
          now: now,
          status: f.status,
          onTap: onTap,
          onLongPress: onLongPress,
        );
      case EmptyClassroomFeature():
        return CampusClassroomCard(onTap: onTap);
      case FudanLibraryCrowdednessFeature():
        final campus = context.select<SettingsProvider, Campus>(
          (p) => p.campus,
        );
        return CampusLibraryCard(
          campus: campus,
          branches: FudanLibraryCrowdednessFeature.branchesAt(
            campus,
            f.visitorCounts,
          ),
          empty: f.status is ConnectionDone
              ? strings.board_no_local_library
              : state,
          onTap: onTap,
        );
      case DiningHallCrowdednessFeature():
        final hall = f.quieterHall;
        final closed = f.status is ConnectionFatalError;
        return CampusReading(
          title: strings.board_dining,
          symbol: HarmonySymbols.dining,
          value: hall?.key ?? (closed ? strings.board_dining_closed : '—'),
          numeric: false,
          caption: hall != null
              ? strings.board_dining_quiet
              : closed
              ? strings.board_same_count
              : state,
          onTap: onTap,
          onLongPress: onLongPress,
        );
      case FudanAAONoticesFeature():
        final latest = f.latest;
        return CampusCard(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CampusCardHeading(
                HarmonySymbols.announcement,
                strings.board_notice,
                detail: latest?.time,
                chevron: true,
              ),
              const SizedBox(height: 10),
              Text(
                latest?.title ?? state,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  height: 1.45,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        );
      case PEFeature():
        return CampusReading(
          title: strings.board_pe,
          symbol: HarmonySymbols.exercise,
          value: f.totalSessions?.toString() ?? '—',
          unit: strings.board_exercises,
          caption: f.totalSessions != null ? strings.board_checkins : state,
          onTap: onTap,
          onLongPress: onLongPress,
        );
      case NextCourseFeature():
        final tab = context.findAncestorWidgetOfExactType<PageWithTab>();
        return HarmonyTodayCourseCard(
          schedule: f.liveCourse,
          fallback: f.customSubtitle,
          onOpenTimetable: tab?.openTimetable,
          onViewExams: f.openExams,
          onLongPress: onLongPress,
        );
      case WelcomeFeature():
        return CampusCard(
          onTap: f.checkPermission,
          onLongPress: onLongPress,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CampusCardHeading(
                HarmonySymbols.access,
                strings.entry_permission,
                chevron: true,
              ),
              const SizedBox(height: 8),
              Text(
                f.status is ConnectionConnecting
                    ? strings.board_login_read
                    : failed
                    ? strings.board_load_failed
                    : f.entryStatus?.isNotEmpty == true
                    ? f.entryStatus!
                    : f.subTitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      default:
        final shortcut = f is CustomShortcutFeature;
        final subtitle = f is QRFeature
            ? strings.board_open_code
            : shortcut
            ? Uri.tryParse(f.link ?? '')?.host
            : f.subTitle;
        return CampusCard(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CampusCardHeading(
                shortcut
                    ? HarmonySymbols.link
                    : f is QRFeature
                    ? HarmonySymbols.qr
                    : HarmonySymbols.bookmark,
                f.mainTitle ?? '',
                chevron: true,
              ),
              if (subtitle?.isNotEmpty == true) ...[
                const SizedBox(height: 8),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        );
    }
  }
}

class CampusLibraryCard extends StatelessWidget {
  const CampusLibraryCard({
    super.key,
    required this.campus,
    required this.branches,
    required this.empty,
    required this.onTap,
  });
  final Campus campus;
  final Map<String, int> branches;
  final String empty;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = S.of(context), theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (branches.length <= 1) {
      return CampusReading(
        title: s.board_library,
        symbol: HarmonySymbols.books,
        value: branches.isEmpty ? '—' : branches.values.single.toString(),
        unit: s.board_people,
        caption: branches.isEmpty
            ? campus.displayTitle(context)
            : branches.keys.single,
        footnote: branches.isEmpty ? empty : null,
        onTap: onTap,
      );
    }
    return CampusCard(
      minHeight: 131,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(15, 15, 15, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          CampusCardHeading(HarmonySymbols.books, s.board_library),
          const SizedBox(height: 9),
          for (final branch in branches.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      branch.key,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        height: 1.18,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    branch.value.toString(),
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 22,
                      height: 1.1,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 2),
                  Text(
                    s.board_people,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 5),
          Text(
            campus.displayTitle(context),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class CampusShuttleCard extends StatelessWidget {
  const CampusShuttleCard({
    super.key,
    required this.campus,
    required this.trips,
    required this.now,
    required this.status,
    required this.onTap,
    this.destination,
    this.onLongPress,
  });
  final String campus;
  final String? destination;
  final List<BusScheduleItem> trips;
  final DateTime now;
  final ConnectionStatus status;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = S.of(context);
    final next = trips
        .where((row) => BusFeature.isUpcoming(row, now))
        .firstOrNull;
    final sameRoute = next == null
        ? const <BusScheduleItem>[]
        : trips
              .where(
                (row) => row.end == next.end && BusFeature.isUpcoming(row, now),
              )
              .skip(1)
              .toList();
    final failed = status is ConnectionFailed || status is ConnectionFatalError;
    final fill = Color.alphaBlend(
      colors.primary.withValues(
        alpha: theme.brightness == Brightness.dark ? .115 : .062,
      ),
      theme.cardColor,
    );
    final state = failed
        ? strings.board_load_failed
        : status is! ConnectionDone
        ? strings.board_login_read
        : trips.isEmpty
        ? strings.board_bus_none
        : strings.board_bus_end;
    final route = destination == null ? campus : '$campus → $destination';
    return CampusCard(
      fill: fill,
      onTap: onTap,
      onLongPress: onLongPress,
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CampusCardHeading(
            HarmonySymbols.shuttle,
            strings.board_shuttle,
            detail: MediaQuery.textScalerOf(context).scale(14) <= 20
                ? strings.board_campus_today
                : null,
            chevron: true,
          ),
          const SizedBox(height: 12),
          if (next != null) ...[
            Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        next.startTime!.toDisplayFormat(),
                        style: theme.textTheme.headlineLarge?.copyWith(
                          fontSize: 42,
                          height: 1.12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -1.3,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  flex: 6,
                  child: _Stops(
                    origin: campus,
                    destination: next.end.displayTitle(context),
                  ),
                ),
              ],
            ),
            if (sameRoute.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 4,
                  spacing: 9,
                  children: [
                    Text(
                      strings.board_departures,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    for (final trip in sameRoute.take(3))
                      Text(
                        trip.startTime!.toDisplayFormat(),
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ),
          ] else ...[
            Text(
              status is ConnectionDone ? state : route,
              style: theme.textTheme.titleLarge?.copyWith(
                height: 1.2,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              status is ConnectionDone
                  ? '$route · ${strings.board_bus_table}'
                  : state,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Stops extends StatelessWidget {
  const _Stops({required this.origin, required this.destination});
  final String origin, destination;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = theme.colorScheme.primary;
    Widget stop(String name, bool first) => Row(
      children: [
        SizedBox(
          width: 10,
          child: Center(
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: tone, width: 1.5),
                color: first ? tone : null,
              ),
            ),
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              height: 1.15,
              fontWeight: first ? FontWeight.w400 : FontWeight.w600,
            ),
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        stop(origin, true),
        Padding(
          padding: const EdgeInsets.only(left: 4.25),
          child: ColoredBox(
            color: tone.withValues(alpha: .42),
            child: const SizedBox(width: 1.5, height: 6),
          ),
        ),
        stop(destination, false),
      ],
    );
  }
}
