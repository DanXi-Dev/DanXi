import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/room_availability.dart';
import 'package:dan_xi/page/dashboard/empty_classroom_detail.dart';
import 'package:dan_xi/platform/harmony/harmony_campus_board.dart';
import 'package:dan_xi/platform/harmony/harmony_campus_card.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' as riverpod;
import 'package:provider/provider.dart';

class CampusClassroomCard extends riverpod.ConsumerWidget {
  const CampusClassroomCard({super.key, required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context, riverpod.WidgetRef ref) {
    final (campus, building) = context
        .select<SettingsProvider, (Campus, String)>((p) {
          final campus = p.classroomCampus;
          return (campus, p.campusBoardBuilding(campus));
        });
    final now = CampusClock.of(context);
    final result = ref.watch(
      buildingRoomInfoProvider(building, DateUtils.dateOnly(now)),
    );
    final data = result.hasValue ? result.value : null;
    return CampusClassroomContent(
      campus: campus,
      building: building,
      summary: data == null ? null : RoomAvailability.at(data, now),
      failed: result.hasError,
      onTap: onTap,
    );
  }
}

class CampusClassroomContent extends StatelessWidget {
  const CampusClassroomContent({
    super.key,
    required this.campus,
    required this.building,
    required this.summary,
    required this.failed,
    required this.onTap,
  });
  final Campus campus;
  final String building;
  final RoomAvailability? summary;
  final bool failed;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = S.of(context), reading = summary;
    final slot = reading?.slot;
    final location =
        '${campus.displayTitle(context)} · ${teachingBuildingLabel(context, building)}';
    final caption = slot == null
        ? location
        : '$location · ${s.board_period(slot + 1)}';
    final state = failed
        ? s.board_room_network
        : reading == null
        ? s.board_login_read
        : reading.periods == 0
        ? s.board_room_empty
        : s.board_room_end;
    return CampusReading(
      title: s.empty_classrooms,
      symbol: HarmonySymbols.rooms,
      value: slot == null ? '—' : reading!.free.toString(),
      unit: s.board_room_unit,
      caption: caption,
      footnote: slot == null
          ? state
          : reading!.freeForTwo == null
          ? s.board_rooms_counted(reading.known)
          : s.board_two_periods(reading.freeForTwo!),
      onTap: onTap,
    );
  }
}
