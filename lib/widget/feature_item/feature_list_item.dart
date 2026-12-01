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
import 'package:dan_xi/platform/harmony/harmony_campus_services.dart';
import 'package:dan_xi/feature/bus_feature.dart';
import 'package:dan_xi/feature/fudan_library_crowdedness_feature.dart';
import 'package:dan_xi/feature/dining_hall_crowdedness_feature.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/platform/harmony/harmony_campus_board.dart';
import 'package:provider/provider.dart';
import 'package:dan_xi/util/haptic_feedback_util.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/public_extension_methods.dart';
import 'package:flutter/material.dart';

/// A simple implementation of [FeatureContainerState] to show the feature as a [ListTile].
class FeatureListItem extends StatefulWidget implements FeatureContainer {
  final Feature feature;
  final Map<String, dynamic>? arguments;

  @override
  FeatureListItemState createState() => FeatureListItemState();

  const FeatureListItem({required this.feature, this.arguments, super.key});

  @override
  Feature get childFeature => feature;
}

class FeatureListItemState extends State<FeatureListItem>
    with FeatureContainerState {
  /// Control whether this feature is going to be loaded when the container is built
  late bool loadWidget;

  @override
  void didUpdateWidget(covariant FeatureListItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.feature, widget.feature)) {
      widget.feature.initFeature();
      loadWidget = !widget.feature.loadOnTap;
    }
  }

  /// Handle long press event by showing error dialog if the feature is in error status
  void onLongPressHandler() {
    switch (widget.feature.status) {
      case ConnectionFailed(:final error, :final stackTrace):
      case ConnectionFatalError(:final error, :final stackTrace):
        HapticFeedbackUtil.medium();
        Noticing.showErrorDialog(context, error, trace: stackTrace);
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final feature = widget.feature
      ..context = context
      ..container = this;
    if (PlatformX.isHarmonyOS) {
      if (feature is BusFeature) CampusClock.of(context);
      if (feature is DiningHallCrowdednessFeature) context.select<SettingsProvider, Campus>((p) => p.campus);
      feature.buildFeature(widget.arguments);
      feature.onEvent(FeatureEvent.CREATE);
      return CampusFeatureCard(
        feature: feature,
        onTap: () {
          if (feature.status is ConnectionConnecting &&
              feature is! FudanLibraryCrowdednessFeature)
            return;
          HapticFeedbackUtil.light();
          feature.onTap();
        },
      );
    }

    if (loadWidget) {
      feature.buildFeature(widget.arguments);
      List<String?> summary = [];
      summary.add(widget.feature.subTitle ?? "");
      if (widget.feature.tertiaryTitle != null) {
        summary.add(widget.feature.tertiaryTitle);
      }

      final tile = ListTile(
        trailing: widget.feature.trailing,
        isThreeLine: widget.feature.tertiaryTitle != null,
        leading: feature.icon,
        title: Text(
          widget.feature.mainTitle!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: widget.feature.customSubtitle ?? Text(summary.join("\n")),
        onTap: () {
          HapticFeedbackUtil.light();
          widget.feature.onTap.call();
        },
        onLongPress: onLongPressHandler,
      );
      widget.feature.onEvent(FeatureEvent.CREATE);
      return tile;
    } else {
      return ListTile(
        isThreeLine: widget.feature.tertiaryTitle != null,
        leading: feature.icon,
        title: Text(
          widget.feature.mainTitle!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(S.of(context).tap_to_view),
        onTap: () {
          HapticFeedbackUtil.light();
          setState(() {
            loadWidget = true;
          });
        },
        onLongPress: onLongPressHandler,
      );
    }
  }

  @override
  void doUpdate() => refreshSelf();

  @override
  void initState() {
    super.initState();
    widget.feature.initFeature();
    loadWidget = !widget.feature.loadOnTap;
  }
}
