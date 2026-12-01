/*
 *     Copyright (C) 2022  DanXi-Dev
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
import 'package:dan_xi/platform/harmony/harmony_controls.dart';
import 'package:dan_xi/platform/harmony/harmony_sheet.dart';
import 'package:dan_xi/platform/harmony/harmony_loading.dart';
import 'package:dan_xi/repository/fdu/library_repository.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/widget/feature_item/feature_progress_indicator.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

class FudanLibraryCrowdednessFeature extends Feature {
  @override
  bool get loadOnTap => false;

  /// The numbers of each library visitors at the moment.
  Map<String, String>? _libraryCrowdedness;
  Map<String, String> get visitorCounts => _libraryCrowdedness ?? const {};

  // The public feed lists the two Handan libraries and the two sections of
  // Fenglin's medical library separately. Keep each reported count intact.
  static Map<String, int> branchesAt(
    Campus campus,
    Map<String, String> values,
  ) {
    final branches = <String, int>{};
    for (final entry in values.entries) {
      final name = entry.key.trim();
      final location = name.startsWith('文科馆') || name.startsWith('理科馆')
          ? Campus.HANDAN_CAMPUS
          : name.startsWith('医科馆')
          ? Campus.FENGLIN_CAMPUS
          : CampusEx.fromChineseName(name);
      final count = int.tryParse(entry.value.trim());
      if (location == campus && count != null && count >= 0)
        branches[name] = count;
    }
    final names = branches.keys.toList()
      ..sort((a, b) {
        if (a.contains('B1') != b.contains('B1'))
          return a.contains('B1') ? -1 : 1;
        return a.compareTo(b);
      });
    return {for (final name in names) name: branches[name]!};
  }

  Future<void> _loadLibraryCrowdedness() async {
    status = const ConnectionConnecting();
    try {
      _libraryCrowdedness = await FudanLibraryRepository.getInstance()
          .getLibraryRawData();
      status = const ConnectionDone();
    } catch (error, stackTrace) {
      status = ConnectionFailed(error, stackTrace);
    }
    notifyUpdate();
  }

  @override
  void buildFeature([Map<String, dynamic>? arguments]) {
    // Only load data once.
    // If user needs to refresh the data, [refreshSelf()] will be called on the whole page,
    // not just FeatureContainer. So the feature will be recreated then.
    if (status is ConnectionNone) {
      loadRequest = _loadLibraryCrowdedness();
    }
  }

  @override
  String get mainTitle => S.of(context!).fudan_library_crowdedness;

  List<String> get _resultText {
    List<String> result = [];
    _libraryCrowdedness!.forEach((key, value) {
      result.add("$key: $value");
    });
    return result;
  }

  @override
  String get subTitle {
    switch (status) {
      case ConnectionNone():
      case ConnectionConnecting():
        return S.of(context!).loading;
      case ConnectionDone():
        if (_libraryCrowdedness!.isEmpty) {
          return S.of(context!).no_data;
        } else {
          return _resultText.join(" ");
        }
      case ConnectionFailed():
      case ConnectionFatalError():
        return S.of(context!).failed;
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
  Widget get icon => PlatformX.isMaterial(context!)
      ? const Icon(Icons.local_library)
      : const Icon(CupertinoIcons.book);

  void refreshData() {
    status = const ConnectionNone();
    notifyUpdate();
  }

  @override
  void onTap() {
    if (PlatformX.isHarmonyOS) {
      final home = SettingsProvider.getInstance().campus;
      showHarmonySheet<void>(
        context!,
        (_) => HarmonyLibrarySheet(
          home: home,
          initialCounts: status is ConnectionDone ? visitorCounts : null,
          load: () async {
            if (status is! ConnectionConnecting)
              loadRequest = _loadLibraryCrowdedness();
            await loadRequest;
            if (status case ConnectionFailed(:final error)) throw error;
            return visitorCounts;
          },
        ),
      );
      return;
    }
    if (_libraryCrowdedness != null && _libraryCrowdedness!.isNotEmpty) {
      Noticing.showModalNotice(
        context!,
        message: _resultText.join("\n"),
        title: S.of(context!).fudan_library_crowdedness,
      );
    } else {
      refreshData();
    }
  }

  @override
  bool get clickable => true;
}

/// Both the local card and the detail sheet use the counts from the same feed.
class HarmonyLibrarySheet extends StatefulWidget {
  const HarmonyLibrarySheet({
    super.key,
    required this.home,
    this.initialCounts,
    required this.load,
  });
  final Campus home;
  final Map<String, String>? initialCounts;
  final Future<Map<String, String>> Function() load;

  @override
  State<HarmonyLibrarySheet> createState() => _HarmonyLibrarySheetState();
}

class _HarmonyLibrarySheetState extends State<HarmonyLibrarySheet> {
  late Campus _campus = widget.home;
  late Future<Map<String, String>> _readings = widget.initialCounts == null
      ? widget.load()
      : Future.value(widget.initialCounts);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), theme = Theme.of(context);
    return Column(
      children: [
        HarmonySheetHeader(
          title: s.fudan_library_crowdedness,
          close: () => Navigator.of(context).pop(),
        ),
        Expanded(
          child: ListView(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: HarmonyCampusChoice(
                  home: widget.home,
                  selected: _campus,
                  select: (campus) => setState(() => _campus = campus),
                ),
              ),
              FutureBuilder<Map<String, String>>(
                initialData: widget.initialCounts,
                future: _readings,
                builder: (_, snapshot) {
                  final feed = snapshot.data;
                  if (snapshot.hasError)
                    return Center(
                      child: TextButton(
                        onPressed: () =>
                            setState(() => _readings = widget.load()),
                        child: Text(s.board_load_failed),
                      ),
                    );
                  if (feed == null)
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(child: DanxiLoading()),
                    );
                  final groups = {
                    for (final c in [...Constant.CAMPUS_VALUES, Campus.NONE])
                      c: FudanLibraryCrowdednessFeature.branchesAt(c, feed),
                  };
                  final local = groups.remove(_campus) ?? {};
                  groups.removeWhere((_, branches) => branches.isEmpty);
                  Widget rows(Map<String, int> branches, {String? heading}) =>
                      HarmonyGroup(
                        children: [
                          if (heading != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 7),
                              child: Semantics(
                                header: true,
                                child: Text(
                                  heading,
                                  style: theme.textTheme.titleSmall,
                                ),
                              ),
                            ),
                          if (branches.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                s.board_no_local_library,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          for (final entry in branches.entries)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 11,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      entry.key,
                                      style: theme.textTheme.bodyLarge,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    '${entry.value} ${s.board_people}',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      rows(local),
                      if (groups.isNotEmpty)
                        HarmonySectionLabel(s.board_other_campuses),
                      for (final entry in groups.entries)
                        rows(
                          entry.value,
                          heading: entry.key == Campus.NONE
                              ? s.board_other_branches
                              : entry.key.displayTitle(context),
                        ),
                      const SizedBox(height: 16),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
