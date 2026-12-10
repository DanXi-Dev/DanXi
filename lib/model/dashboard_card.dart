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
import 'package:json_annotation/json_annotation.dart';
import 'package:flutter/foundation.dart' show listEquals;

part 'dashboard_card.g.dart';

@JsonSerializable()
class DashboardCard {
  final String? internalString;
  final String? title;
  final String? link;
  bool? enabled;

  DashboardCard(this.internalString, this.title, this.link, this.enabled);

  factory DashboardCard.fromJson(Map<String, dynamic> json) =>
      _$DashboardCardFromJson(json);

  Map<String, dynamic> toJson() => _$DashboardCardToJson(this);

  static List<DashboardCard> campusLayout(List<DashboardCard> saved) {
    final cards = saved
        .where(
          (c) =>
              c.internalString != Constant.FEATURE_NEW_CARD &&
              c.internalString != Constant.FEATURE_DIVIDER,
        )
        .toList();
    final names = cards.map((c) => c.internalString).toList();
    const oldServices = [
      'ecard_balance_feature',
      'dining_hall_crowdedness_feature',
      'fudan_library_crowdedness_feature',
      'aao_notice_feature',
      'empty_classroom_feature',
      'dorm_electricity_feature',
      'bus_feature',
      'pe_feature',
      'qr_feature',
    ];
    final original =
        cards.every((c) => c.enabled == true) &&
        (listEquals(names, [
              'next_course_feature',
              'welcome_feature',
              ...oldServices,
            ]) ||
            listEquals(names, [
              'welcome_feature',
              'next_course_feature',
              ...oldServices,
            ]));
    const firstBoard = [
      'bus_feature',
      'ecard_balance_feature',
      'dorm_electricity_feature',
      'empty_classroom_feature',
      'fudan_library_crowdedness_feature',
      'dining_hall_crowdedness_feature',
      'aao_notice_feature',
      'next_course_feature',
      'pe_feature',
      'welcome_feature',
      'qr_feature',
    ];
    if (original ||
        (listEquals(names, firstBoard) &&
            cards.indexed.every((e) => e.$2.enabled == (e.$1 < 7)))) {
      return Constant.defaultHarmonyCampusCards;
    }
    final seen = <String?>{};
    return [
      for (final card in cards)
        if (card.internalString != 'qr_feature' &&
            (card.internalString == Constant.FEATURE_CUSTOM_CARD ||
                seen.add(card.internalString)))
          card,
    ];
  }

  bool get isSpecialCard =>
      internalString == Constant.FEATURE_NEW_CARD ||
      internalString == Constant.FEATURE_CUSTOM_CARD ||
      internalString == Constant.FEATURE_DIVIDER;
}
